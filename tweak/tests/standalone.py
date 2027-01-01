#!/usr/bin/env python3
"""An exported IPA runs without the package: everything it loads is in it or in iOS, nothing is encrypted, and iOS 16 accepts it.

  standalone.py [bundle id ...]

Exports apps the way exportApp in patcher/main.mm does, from their decrypted copies, once as the App Store delivers them and once from the copy a
rootless phone has after patching. Needs the package's components built (tweak/build.py) and ldid.
"""
import argparse
import os
import plistlib
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tweak/tests'))
from embed_macho import LIBRARIES, PROVIDED, commands  # noqa: E402
from parity_macho import COMPAT_LIB, DATA, TOOL, findings  # noqa: E402
import macho  # noqa: E402
import rewrite_app as ra  # noqa: E402

APPS = ['com.todoist.ios', 'com.anthropic.claude', 'com.getdropbox.Dropbox', 'org.linuxdo.community']
JAILBREAK = {'platform-application', 'get-task-allow', 'run-unsigned-code', 'com.apple.private.skip-library-validation'}
MACHO = b'\xcf\xfa\xed\xfe'


def rpaths(raw):
    return [c[12:].split(b'\0')[0].decode() for c in raw if isinstance(c, bytes) and struct.unpack_from('<I', c)[0] == 0x8000001C]


def check(ipa, app_name, minimums):
    bad = []
    with zipfile.ZipFile(ipa) as z:
        broken = z.testzip()
        assert broken is None, broken
        infos = {i.filename: i for i in z.infolist()}
        top = 'Payload/%s/' % app_name
        if not all(n.startswith('Payload/') for n in infos):
            bad.append('files outside Payload')
        names = {n.removeprefix(top) for n in infos if not n.endswith('/')}
        for n in names:
            if set(n.split('/')) & {'SC_Info', '_CodeSignature', 'Watch'} or n.startswith('Frameworks/encore-lite'):
                bad.append('left in: ' + n)
        programs = 0
        for n in sorted(names):
            with z.open(top + n) as f:
                head = f.read(4)
                if head != MACHO:
                    continue
                data = head + f.read()
            programs += 1
            raw, _, _ = commands(data)
            for c in raw:
                if isinstance(c, bytes) and struct.unpack_from('<I', c)[0] == 0x2C and struct.unpack_from('<I', c, 16)[0]:
                    bad.append(n + ': encrypted')
            kind = struct.unpack_from('<I', data, 12)[0]
            if n == 'Frameworks/e/EncoreApps16.dylib' or any(not isinstance(c, bytes) and c[2].endswith('/EncoreApps16.dylib') for c in raw):
                try:
                    hooked = {e['name'] for e in macho.parse_imports(data)['entries'] if not (e['libpath'] or '').endswith('/EncoreApps16.dylib')} &       \
                        {'_swift_getGenericMetadata', '_swift_getWitnessTable'}
                except ValueError as e:
                    hooked = {str(e)} if n.startswith('Frameworks/e/') else set()
                bad += ['%s: calls %s, which has to be hooked' % (n, h) for h in hooked]
            if kind == 2 and not infos[top + n].external_attr >> 16 & 0o111:
                bad.append(n + ': cannot be run')
            for c in raw:
                if isinstance(c, bytes) or c[0] == 0xD:
                    continue
                path, weak = c[2], c[0] == 0x80000018
                base = os.path.basename(path)
                if path in PROVIDED.values() or path.startswith(('/usr/lib/encore', '/var/jb')):
                    bad.append('%s: loads %s' % (n, path))
                elif base in PROVIDED or base == 'EncoreUIKit16.dylib':
                    folder, near = os.path.dirname(n), set()
                    for place in rpaths(raw) if path.startswith('@rpath/') else ['']:
                        whole = path.replace('@rpath', place) if place else path
                        near.add(os.path.normpath(whole.replace('@loader_path', folder or '.').replace('@executable_path', folder or '.')))
                    if not near & names:
                        bad.append('%s: %s is not in the app' % (n, path))
                elif not weak and path.startswith('@') and not base.startswith('libswift') and not any(m.endswith('/' + base) or m == base for m in names):
                    bad.append('%s: %s is not in the app' % (n, path))
        for n in names:
            if os.path.basename(n) != 'Info.plist' or not (n == 'Info.plist' or n.count('/') == 2 and os.path.dirname(n).endswith('.appex')):
                continue
            info = plistlib.loads(z.read(top + n))
            low = tuple(map(int, info.get('MinimumOSVersion', '0').split('.')))
            if low > (16, 7) or 'UISupportedDevices' in info:
                bad.append(n + ': iOS 16 refuses it')
            before = minimums.get(n)
            if before and tuple(map(int, before.split('.'))) > (16, 7) and info.get('EncoreMinimumOSVersion') != before:
                bad.append(n + ': forgot that it needed ' + before)
        for want in ('Frameworks/e/EncoreApps16.dylib', 'Frameworks/e/EncoreUIKit16.dylib'):
            if want not in names:
                bad.append('without ' + want)
        with tempfile.TemporaryDirectory() as d:          # what it is signed with
            main = plistlib.loads(z.read(top + 'Info.plist'))['CFBundleExecutable']
            program = Path(d) / 'main'
            program.write_bytes(z.read(top + main))
            given = subprocess.run(['ldid', '-e', program], capture_output=True).stdout
            if JAILBREAK & set(plistlib.loads(given) if given.strip() else {}):
                bad.append('signed with entitlements only a jailbreak has')
            library = Path(d) / 'EncoreApps16.dylib'
            library.write_bytes(z.read(top + 'Frameworks/e/EncoreApps16.dylib'))
            if subprocess.run(['codesign', '-v', library], capture_output=True).returncode:
                bad.append('EncoreApps16 has no valid signature')
    return programs, bad


def export(args):
    bundle, patched = args
    work = ROOT / 'local/rewrite' / bundle
    app = next((work / 'decrypted/Payload').glob('*.app'))
    with tempfile.TemporaryDirectory(prefix='encore-standalone') as d:
        d = Path(d)
        copy, libraries, found = d / app.name, d / 'libraries', d / 'f.tsv'
        subprocess.run(['cp', '-cR', app, copy], check=True)
        shutil.copytree(LIBRARIES, libraries)
        shutil.copy(ROOT / 'build/uikit/EncoreUIKit16.dylib', libraries)
        found.write_text(findings(work)[3])
        minimums = {str(p.relative_to(app)): plistlib.loads(p.read_bytes()).get('MinimumOSVersion') for p in [app / 'Info.plist', *app.glob('*/*.appex/Info.plist')]}
        if patched:
            subprocess.run([TOOL, 'rewrite', app, d / 'new', DATA, COMPAT_LIB, '--tbds', ra.IOS16_TBDS, '--findings', found, '--embed', LIBRARIES], check=True, capture_output=True)
            subprocess.run(['cp', '-R', str(d / 'new') + '/.', copy], check=True)
        r = subprocess.run([TOOL, 'standalone', copy, d / 'app.ipa', DATA, libraries, ra.IOS16_TBDS, found, *(['again'] if patched else [])], capture_output=True, text=True)
        name = '%s, %s' % (bundle, 'patched' if patched else 'as delivered')
        if r.returncode:
            return name, 0, [(r.stderr or r.stdout)[-400:]]
        return name, *check(d / 'app.ipa', app.name, minimums)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('apps', nargs='*')
    wrong = 0
    with ThreadPoolExecutor(4) as pool:
        for name, programs, bad in pool.map(export, [(b, p) for b in ap.parse_args().apps or APPS for p in (False, True)]):
            print('%-46s %3d programs, %d wrong' % (name, programs, len(bad)), flush=True)
            for line in bad[:8]:
                print('    ' + line)
            wrong += len(bad) or not programs
    return 1 if wrong else 0


if __name__ == '__main__':
    sys.exit(main())
