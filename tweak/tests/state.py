#!/usr/bin/env python3
"""Check how `encore-patch auto` starts and ends, with a made-up phone on the Mac: a state folder that is a link to nowhere, and runs that
are started although nothing is new (issue 110). On RootHide such a run must not write anything, or launchd starts the next one for it.
"""
import os
import plistlib
import shutil
import sqlite3
import struct
import subprocess
import sys
import tempfile
import threading
import time
import zipfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

TOOL = Path(__file__).resolve().parents[2] / 'build/tweak/host/encore-patch'


class Phone:
    def __init__(self, root, system='16'):
        self.root, self.system, self.more, self.tool = root, system, {}, TOOL
        self.apps, self.state = root / 'var/containers/Bundle/Application', root / 'var/lib/encore-lite'
        self.choices, self.log = root / 'private/var/tmp/encore-choices', root / 'var/log/encore-patch.log'
        for p in (self.apps / '.jbroot-0123', self.state.parent, self.choices.parent, self.log.parent):
            p.mkdir(parents=True)

    def rootless(self):
        self.tool, jb = TOOL.with_name('encore-patch-rootless'), self.root / 'var/jb'
        self.state, self.shared = self.root / 'var/root/Library/encore-lite', jb / 'var/lib/encore-lite'
        self.log = jb / 'var/log/encore-patch.log'
        for p in (self.state.parent, self.shared.parent, self.log.parent): p.mkdir(parents=True)

    def auto(self):
        """As launchd starts it. Says whether it was a whole run: that takes four seconds at least."""
        began = time.time()
        with self.log.open('a') as log:
            self.code = subprocess.run([self.tool, 'auto'], stdout=log, stderr=log, timeout=50,
                                       env={**os.environ, 'ENCORE_TEST_ROOT': str(self.root), 'ENCORE_SYSTEM': self.system, **self.more}).returncode
        return time.time() - began > 3.5

    def app(self, uuid, program=True, *, identifier=None, minimum='99.0', encrypted=True, load=None, version='1'):
        """One for an iOS that no Mac has either: it is listed, and nothing is done to it."""
        path = self.apps / uuid / 'App.app'
        path.mkdir(parents=True)
        (path / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleExecutable': 'App', 'CFBundleIdentifier': identifier or 'com.example.' + uuid.lower(),
                                                          'MinimumOSVersion': minimum, 'CFBundleVersion': version}))
        if program:
            self.program(path, encrypted=encrypted, load=load)
        return path

    @staticmethod
    def program(path, encrypted=True, load=None):
        commands = struct.pack('<6I', 0x32, 24, 2, 15 << 16, 0, 0) + struct.pack('<6I', 0x2c, 24, 0x4000, 0x4000, 1 if encrypted else 0, 0)
        ncmds = 2
        if load:
            raw = load.encode() + b'\0'
            size = (24 + len(raw) + 7) & ~7
            commands += struct.pack('<6I', 0xc, size, 24, 0, 0, 0) + raw.ljust(size - 24, b'\0')
            ncmds += 1
        (path / 'App').write_bytes(struct.pack('<8I', 0xFEEDFACF, 0x100000C, 0, 2, ncmds, len(commands), 0, 0) + commands)

    def listed(self):
        return {a['id'] for a in plistlib.loads((self.state / 'status.plist').read_bytes())}

    def everything(self):
        """What launchd would take for a change."""
        return {p: (s.st_ino, s.st_mtime_ns, s.st_ctime_ns, s.st_size) for p in [self.root, *self.root.rglob('*')] for s in [p.lstat()]}


def quiet(phone, what):
    before = phone.everything()
    assert not phone.auto() and phone.code == 0, what + ': a whole run, although nothing is new'
    assert phone.everything() == before, what + ': it wrote something'


def whole(phone, what):
    assert phone.auto() and phone.code == 0, what + ': should have been a whole run'


def link(phone, target, aside=True):
    phone.state.symlink_to(target)
    phone.app('A')
    whole(phone, 'first')
    assert phone.state.is_symlink() != aside and phone.listed() == {'com.example.a'}
    kept = phone.state.with_name('encore-lite.broken')
    assert kept.is_symlink() == aside
    if aside:
        assert os.readlink(kept) == str(target) and str(target) in phone.log.read_text()
    quiet(phone, 'after a link')


def nowhere(phone): link(phone, phone.root / 'var/gone/encore-lite')
def itself(phone): link(phone, phone.state)


def somewhere(phone):
    (phone.root / 'kept').mkdir()
    (phone.root / 'kept/skip.plist').write_bytes(plistlib.dumps(['com.example.a']))
    link(phone, phone.root / 'kept', aside=False)
    assert plistlib.loads((phone.state / 'skip.plist').read_bytes()) == ['com.example.a']


def a_file(phone):
    phone.state.write_text('x')
    phone.state.with_name('encore-lite.broken').write_text('older')
    whole(phone, 'file')
    assert phone.state.is_dir() and phone.state.with_name('encore-lite.broken-2').read_text() == 'x'
    assert phone.state.with_name('encore-lite.broken').read_text() == 'older'


def impossible(phone):
    """Its reason is said once, not each time: the log is below what launchd watches."""
    phone.state.parent.rmdir()
    phone.state.parent.write_text('')
    assert not phone.auto() and phone.code == 1
    said = phone.log.read_text()
    assert said.startswith('encore-patch: cannot create ') and said.count('\n') == 1 and 'irectory' in said, said
    before = phone.everything()
    assert not phone.auto() and phone.code == 1 and phone.everything() == before, phone.log.read_text()


def arrival(phone):
    phone.app('A')
    whole(phone, 'first')
    (phone.apps / '.jbroot-0123/new').write_text('x')
    quiet(phone, "RootHide's folder")
    phone.app('B')
    whole(phone, 'new app')
    assert phone.listed() == {'com.example.a', 'com.example.b'}
    quiet(phone, 'after an app')


def replaced(phone):
    path = phone.app('A')
    whole(phone, 'first')
    phone.program(path)
    whole(phone, 'another program')
    phone.state.joinpath('status.plist').unlink()
    whole(phone, 'no list')
    quiet(phone, 'after a list')


def asked(phone):
    whole(phone, 'first')
    (phone.choices / 'clean').write_text('clean')
    whole(phone, 'request')
    (phone.choices / '.manual').write_text('')
    whole(phone, 'manual')
    quiet(phone, 'after manual')
    setting = phone.root / 'usr/share/encore-lite/settings/patches.manual'          # where it lasts
    assert setting.exists() and not (phone.choices / '.manual').exists()
    setting.unlink()
    whole(phone, 'not manual any more')


def later(phone):
    whole(phone, 'first')
    seen = phone.state / 'seen'
    began, rest = seen.read_text().split('\n', 1)
    seen.write_text('%d\n%s' % (int(began) - 1600, rest))
    quiet(phone, 'after 27 minutes')
    for other in (int(began) - 1750, int(began) + 9000):
        seen.write_text('%d\n%s' % (other, rest))
        whole(phone, 'time')


def late(phone):
    """iOS 17: the program comes long after its folder, which stays as it was."""
    path = phone.app('A', program=False)
    timer = threading.Timer(8, phone.program, [path])
    timer.start()
    whole(phone, 'waiting')
    assert (path / 'App').exists() and phone.listed() == {'com.example.a'}
    quiet(phone, 'after waiting')


def libraries(phone):
    """An app for an old iOS is listed if a library in it was built for a newer one than this and cannot start without what this one lacks."""
    stub = phone.root / 'System.tbd'
    stub.write_text("--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\ninstall-name: '/usr/lib/libSystem.B.dylib'\nexports:\n"
                    "  - targets: [ arm64-ios ]\n    symbols: [ _encore_not_there, _getpid, dyld_stub_binder ]\n...\n")
    code = {'lacks': 'int encore_not_there(void); int f(void) { return encore_not_there(); }', 'has': 'int getpid(void); int f(void) { return getpid(); }',
            'weak': 'int encore_not_there(void) __attribute__((weak_import)); int f(void) { return encore_not_there ? 1 : 0; }'}
    for name, version in (('lacks', '99.0'), ('has', '99.0'), ('weak', '99.0'), ('old', '15.0')):
        path = phone.app(name)
        info = plistlib.loads((path / 'Info.plist').read_bytes())
        (path / 'Info.plist').write_bytes(plistlib.dumps({**info, 'MinimumOSVersion': '15.0'}))
        framework = path / 'Frameworks/Kit.framework'
        framework.mkdir(parents=True)
        (framework / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleExecutable': 'Kit'}))
        (framework / 'Kit.c').write_text(code.get(name, code['lacks']))
        subprocess.run(['clang', '-target', 'arm64-apple-ios' + version, '-dynamiclib', '-nostdlib', '-isysroot', '/', framework / 'Kit.c', stub, '-o', framework / 'Kit'], check=True, capture_output=True)
    whole(phone, 'libraries')
    listed = {a['id']: a for a in plistlib.loads((phone.state / 'status.plist').read_bytes())}
    assert set(listed) == {'com.example.lacks'} and listed['com.example.lacks']['minimum'] == '99.0', listed
    waits = plistlib.loads((phone.choices.parent / 'encore-launch.plist').read_bytes())['waits']
    assert [Path(p).parent.name for p in waits] == ['lacks'], waits


def encrypted(program):
    """Says that a program is encrypted, as the App Store's are. What is in it stays readable, the lists of names are in the App Store's too."""
    d, at = bytearray(program.read_bytes()), 32
    for _ in range(struct.unpack_from('<I', d, 16)[0]):
        command, size = struct.unpack_from('<II', d, at)
        if command == 0x2c:
            struct.pack_into('<I', d, at + 16, 1)
            program.write_bytes(d)
            return
        at += size
    raise AssertionError('no LC_ENCRYPTION_INFO_64')


def programs(phone):
    """So is one whose program says that it runs on this iOS, and names a function that this one lacks (Linktree, issue 318). What was found is kept."""
    phone.more = {'ENCORE_TEST_IOS': '16.7'}
    stub = phone.root / 'System.tbd'
    stub.write_text("--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\ninstall-name: '/usr/lib/libSystem.B.dylib'\nexports:\n"
                    "  - targets: [ arm64-ios ]\n    symbols: [ _encore_not_there, _getpid, dyld_stub_binder ]\n...\n")
    lacks, weak = 'int encore_not_there(void); int main(void) { return encore_not_there(); }', 'int encore_not_there(void) __attribute__((weak_import)); int main(void) { return encore_not_there ? 1 : 0; }'
    # name: source, the SDK it was made with, how it names functions. The older way looks a function up when it is called, so the app opens.
    cases = {'lacks': (lacks, '99.0', '-fixup_chains'), 'has': ('int getpid(void); int main(void) { return getpid(); }', '99.0', '-fixup_chains'), 'weak': (weak, '99.0', '-fixup_chains'),
             'old': (lacks, '15.0', '-fixup_chains'), 'lazy': (lacks, '99.0', '-no_fixup_chains')}
    for name, (source, sdk, fixups) in cases.items():
        path = phone.app(name, minimum='15.0')
        (path.parent / 'main.c').write_text(source)
        subprocess.run(['clang', '-target', 'arm64-apple-ios15.0', '-nostdlib', '-isysroot', '/', '-Wl,-platform_version,ios,15.0,' + sdk, '-Wl,' + fixups, path.parent / 'main.c', stub, '-o', path / 'App'],
                       check=True, capture_output=True)
        encrypted(path / 'App')
    whole(phone, 'programs')
    listed = {a['id'] for a in plistlib.loads((phone.state / 'status.plist').read_bytes())}
    assert listed == {'com.example.lacks'}, listed
    kept = {Path(k).parent.name: v[1] for k, v in plistlib.loads((phone.state / 'programs.plist').read_bytes()).items()}
    assert kept == {n: n == 'lacks' for n in cases}, kept
    shutil.rmtree(phone.apps / 'lacks')
    phone.auto()
    assert not phone.listed(), phone.listed()


def left_out(phone):
    """The App Store leaves Swift's Span library out for iOS 26, which the phone reports. An app that fits this iOS does not open without it."""
    span = 'libswiftCompatibilitySpan.dylib'
    for name, own, load in (('A', False, '@rpath/' + span), ('B', True, '@rpath/' + span), ('C', False, None)):
        path = phone.app(name, identifier='com.example.' + name.lower(), minimum='15.0', load=load)
        (path / 'Frameworks').mkdir()
        if own: (path / 'Frameworks' / span).write_bytes(b'')
    phone.auto()
    listed = {a['id']: a for a in plistlib.loads((phone.state / 'status.plist').read_bytes())}
    assert set(listed) == {'com.example.a'} and listed['com.example.a']['minimum'] == '26.0', listed


def anyway(phone):
    """An app that runs without a patch is left as it is, unless that is asked for or it was patched before (HEPIQ, which lost its patch in an update)."""
    phone.more = {'ENCORE_TEST_IOS': '16.7' if phone.system == '16' else '17.3'}
    path = phone.app('A')
    (path / 'Info.plist').write_bytes(plistlib.dumps({**plistlib.loads((path / 'Info.plist').read_bytes()), 'MinimumOSVersion': '18.0'}))

    def state():
        return {a['id']: a['state'] for a in plistlib.loads((phone.state / 'status.plist').read_bytes())}['com.example.a']

    whole(phone, 'first')
    assert state() == 'runs' and 'decrypting' not in phone.log.read_text()
    (phone.choices / 'com.example.a').write_text('adapt')
    whole(phone, 'asked for')           # as far as it gets here: there is no helper that decrypts
    error = plistlib.loads((phone.state / 'result.plist').read_bytes())['com.example.a']['error']
    assert error.startswith('decryption failed') and state() == 'runs', (error, state())
    # What the helper says about it is told to the user.
    helper = phone.root / 'usr/libexec/encore-lite/decrypt'
    helper.parent.mkdir(parents=True, exist_ok=True)
    helper.write_text('#!/bin/sh\necho encore-decrypt: packaging\necho "encore-decrypt: reason: the network is down"\nexit 1\n')
    helper.chmod(0o755)
    (phone.choices / 'com.example.a').write_text('adapt')
    whole(phone, 'asked for again')
    error = plistlib.loads((phone.state / 'result.plist').read_bytes())['com.example.a']['error']
    assert error == 'decryption failed (1): the network is down', error
    helper.unlink()
    record = phone.state / 'apps/com.example.a/record.plist'
    record.parent.mkdir(parents=True, exist_ok=True)
    record.write_bytes(plistlib.dumps({'path': 'of the version before', 'version': '0', 'files': [], 'embedded': [], 'decrypted': False}))
    (phone.state / 'failures.plist').unlink()       # of asking: it counts as three tries
    tried = phone.log.read_text().count('decrypting')
    phone.program(path)
    os.utime(path)
    whole(phone, 'patched before')
    assert state() in ('waiting', 'failed') and phone.log.read_text().count('decrypting') > tried, state()


FIXTURE = 'dev.px86.encorecompatpatched'


def snapshot(path):
    return {str(p.relative_to(path)): (s.st_ino, s.st_mtime_ns, s.st_ctime_ns, s.st_size, p.read_bytes() if p.is_file() and not p.is_symlink() else None)
            for p in [path, *sorted(path.rglob('*'))] for s in [p.lstat()]}


def isolated(phone):
    """iOS 15.6 has no allowlist: unrelated apps are listed, stale launch records are cleared and their files stay untouched."""
    phone.more = {'ENCORE_TEST_IOS': '15.6'}
    fixture = phone.app('F', identifier=FIXTURE, minimum='15.6', encrypted=False,
                        load='@loader_path/Frameworks/encore-lite/EncoreApps16.dylib')
    encrypted = phone.app('E', identifier='com.example.encrypted', minimum='17.0', encrypted=True)
    unrelated = phone.app('U', identifier='com.example.unrelated', minimum='16.0', encrypted=False)
    phone.state.mkdir(parents=True)
    state = phone.choices.parent / 'encore-launch.plist'
    state.write_bytes(plistlib.dumps({
        'left': [str(unrelated), str(encrypted)], 'waits': [str(unrelated), str(encrypted)],
        'failed': {str(unrelated): 'stale', str(encrypted): 'stale'},
    }))
    (phone.state / 'status.plist').write_bytes(plistlib.dumps([
        {'id': 'com.example.unrelated', 'name': 'Unrelated', 'minimum': '16.0', 'state': 'waiting',
         'restorable': False, 'kept': 0, 'version': '1'},
    ]))
    before = {p: snapshot(p) for p in (fixture, encrypted, unrelated)}
    whole(phone, 'iOS 15 first')
    assert phone.listed() == {FIXTURE, 'com.example.encrypted', 'com.example.unrelated'}, phone.listed()
    now = plistlib.loads(state.read_bytes())            # all three programs were built for iOS 15: nothing more to do for them
    assert sorted(now.pop('settled')) == sorted(map(str, (fixture, encrypted, unrelated))) and now == {'left': [], 'waits': [], 'signed': [], 'failed': {}}, now
    assert all(snapshot(p) == before[p] for p in before), 'iOS 15 changed an unrelated app'
    quiet(phone, 'iOS 15 after unrelated apps')


def allApps(phone):
    """iOS 15.6 lists every third-party app regardless of bundle identifier or version, without touching its files."""
    phone.more = {'ENCORE_TEST_IOS': '15.6'}
    patched = '@loader_path/Frameworks/encore-lite/EncoreApps16.dylib'
    fixture = phone.app('F', identifier=FIXTURE, minimum='15.6', encrypted=False, load=patched)
    first = phone.app('A', identifier='com.example.first', minimum='16.0', encrypted=False, load=patched, version='1')
    second = phone.app('B', identifier='com.example.second', minimum='17.0', encrypted=False, load=patched, version='2')
    unrelated = phone.app('U', identifier='com.example.unrelated', minimum='16.0', encrypted=False, load=patched)
    before = {p: snapshot(p) for p in (fixture, first, second, unrelated)}
    whole(phone, 'iOS 15 all apps')
    assert phone.listed() == {FIXTURE, 'com.example.first', 'com.example.second', 'com.example.unrelated'}, phone.listed()
    assert all(snapshot(p) == before[p] for p in before), 'listing changed an app'
    status = {a['id']: a for a in plistlib.loads((phone.state / 'status.plist').read_bytes())}
    assert set(status) == {FIXTURE, 'com.example.first', 'com.example.second', 'com.example.unrelated'}, status
    quiet(phone, 'iOS 15 after listing all apps')


def exportFails(phone):
    """Exporting on iOS 15 without the package's files fails and changes nothing, from the command line and from a queued request."""
    phone.more = {'ENCORE_TEST_IOS': '15.6'}
    fixture = phone.app('F', identifier=FIXTURE, minimum='15.6', encrypted=False,
                        load='@loader_path/Frameworks/encore-lite/EncoreApps16.dylib')
    before = snapshot(fixture)
    env = {**os.environ, 'ENCORE_TEST_ROOT': str(phone.root), 'ENCORE_SYSTEM': '15.6', 'ENCORE_TEST_IOS': '15.6'}
    result = subprocess.run([TOOL, 'export', FIXTURE], capture_output=True, text=True, timeout=20, env=env)
    assert result.returncode == 1 and 'missing' in result.stderr, (result.returncode, result.stderr)
    exports = phone.root / 'private/var/tmp/encore-exports'
    assert not list(exports.glob('*.ipa')) and snapshot(fixture) == before
    phone.choices.mkdir()
    (phone.choices / FIXTURE).write_text('export')
    whole(phone, 'iOS 15 export request')
    said = plistlib.loads((phone.state / 'result.plist').read_bytes())[FIXTURE]
    assert said['action'] == 'export' and 'missing' in said['error'], said
    assert not list(exports.glob('*.ipa')) and snapshot(fixture) == before


def _decryptingApp(phone):
    """An encrypted App Store app whose helper hands over the same app decrypted; what comes after is cut off at the missing package data."""
    phone.more = {'ENCORE_TEST_IOS': '16.7'}
    fixture = phone.app('F', identifier='com.example.orig', minimum='18.0', encrypted=True, version='1')
    info = plistlib.loads((fixture / 'Info.plist').read_bytes())
    (fixture / 'Info.plist').write_bytes(plistlib.dumps({**info, 'CFBundleShortVersionString': '1.2.3'}))
    info_bytes = (fixture / 'Info.plist').read_bytes()
    plain = bytearray((fixture / 'App').read_bytes())
    struct.pack_into('<I', plain, 56 + 16, 0)          # LC_ENCRYPTION_INFO_64: cryptid, what decrypting clears
    before = snapshot(fixture)
    plain_app = phone.root / 'plain' / fixture.name
    plain_app.parent.mkdir()
    shutil.copytree(fixture, plain_app)
    (plain_app / 'App').write_bytes(bytes(plain))
    helper = phone.root / 'usr/libexec/encore-lite/decrypt'
    helper.parent.mkdir(parents=True)
    helper.write_text('#!/bin/sh\ncp -R "%s" "$6/%s" || exit 1\n' % (plain_app, fixture.name))
    helper.chmod(0o755)
    env = {**os.environ, 'ENCORE_TEST_ROOT': str(phone.root), 'ENCORE_SYSTEM': '16', **phone.more}
    return fixture, info_bytes, bytes(plain), before, env


def decryptedSaved(phone):
    """With "Keep decrypted original IPA" on, the decrypted App Store files are kept in Documents/Encore-Lite/Decrypted, once per version."""
    fixture, info_bytes, plain, before, env = _decryptingApp(phone)
    (phone.root / 'private/var/tmp/encore-keep-decrypted.on').write_bytes(b'')
    result = subprocess.run([TOOL, 'patch', 'com.example.orig'], capture_output=True, text=True, timeout=30, env=env)
    folder = phone.root / 'private/var/mobile/Documents/Encore-Lite/Decrypted'
    ipa = folder / 'App_1.2.3-Decrypted.ipa'
    assert ipa.is_file(), (result.returncode, (result.stdout + result.stderr)[-400:])
    with zipfile.ZipFile(ipa) as z:
        names = z.namelist()
        assert 'Payload/App.app/App' in names and 'Payload/App.app/Info.plist' in names, names
        assert z.read('Payload/App.app/App') == plain, 'the program in it is not the decrypted one'
        assert z.read('Payload/App.app/Info.plist') == info_bytes
    owner = 501 if os.geteuid() == 0 else os.geteuid()
    assert folder.stat().st_uid == owner and folder.stat().st_mode & 0o777 == 0o755, (folder.stat().st_uid, oct(folder.stat().st_mode))
    assert ipa.stat().st_uid == owner and ipa.stat().st_mode & 0o777 == 0o644, (ipa.stat().st_uid, oct(ipa.stat().st_mode))
    assert snapshot(fixture) == before, 'keeping the decrypted original changed the app'

    # There already: it is not packed again.
    ipa.write_bytes(b'kept')
    subprocess.run([TOOL, 'patch', 'com.example.orig'], capture_output=True, text=True, timeout=30, env=env)
    assert ipa.read_bytes() == b'kept' and snapshot(fixture) == before


def decryptedNotSavedWhenOff(phone):
    """With "Keep decrypted original IPA" off by default, patching keeps no decrypted copy and creates no folder."""
    fixture, _, _, before, env = _decryptingApp(phone)
    result = subprocess.run([TOOL, 'patch', 'com.example.orig'], capture_output=True, text=True, timeout=30, env=env)
    said = result.stdout + result.stderr
    assert not (phone.root / 'private/var/mobile/Documents/Encore-Lite/Decrypted').exists(), (result.returncode, said[-400:])
    assert 'not keeping the decrypted original' in said, said[-400:]
    assert snapshot(fixture) == before


def decryptedInputNotSaved(phone):
    """An app that came already decrypted (imported IPA, decrypt.day) has no decryption here, and nothing is kept for it."""
    phone.more = {'ENCORE_TEST_IOS': '16.7'}
    fixture = phone.app('D', identifier='com.example.decrypted', minimum='18.0', encrypted=False)
    marks = phone.root / 'private/var/tmp/encore-decrypted'
    marks.mkdir(parents=True)
    (marks / 'com.example.decrypted').write_bytes(b'')
    before = snapshot(fixture)
    env = {**os.environ, 'ENCORE_TEST_ROOT': str(phone.root), 'ENCORE_SYSTEM': '16', **phone.more}
    subprocess.run([TOOL, 'patch', 'com.example.decrypted'], capture_output=True, text=True, timeout=30, env=env)
    assert not list(phone.root.glob('private/var/mobile/Documents/Encore-Lite/Decrypted/*.ipa'))
    assert snapshot(fixture) == before


def oldIPAsRemoved(phone):
    """A run removes what is older than a day in Documents/Encore-Lite (Decrypted and Patched) and in the tmp folder of older versions."""
    library = phone.root / 'private/var/mobile/Documents/Encore-Lite'
    old = time.time() - 25 * 3600
    old_files, kept_files = [], []
    for folder, name in ((library / 'Decrypted', 'Old_1.0-Decrypted.ipa'), (library / 'Patched', 'Old_1.0-Patched.ipa'),
                         (phone.root / 'private/var/tmp/encore-exports', 'Old legacy.ipa')):
        folder.mkdir(parents=True, exist_ok=True)
        p = folder / name
        p.write_bytes(b'x'); os.utime(p, (old, old)); old_files.append(p)
    for folder in (library / 'Decrypted', library / 'Patched'):
        p = folder / 'New.ipa'
        p.write_bytes(b'y'); kept_files.append(p)
    phone.app('A')
    whole(phone, 'cleanup')
    assert all(not p.exists() for p in old_files), [str(p) for p in old_files if p.exists()]
    assert all(p.exists() for p in kept_files), [str(p) for p in kept_files if not p.exists()]


def stopped(phone):
    """Stop ends the helper, leaves the app as it is and is no failure. The app is not tried again until that is asked for."""
    phone.more = {'ENCORE_TEST_IOS': '16.7' if phone.system == '16' else '17.3'}
    path = phone.app('A')
    (path / 'Info.plist').write_bytes(plistlib.dumps({**plistlib.loads((path / 'Info.plist').read_bytes()), 'MinimumOSVersion': '18.0'}))
    record = phone.state / 'apps/com.example.a/record.plist'
    record.parent.mkdir(parents=True)
    record.write_bytes(plistlib.dumps({'path': 'of the version before', 'version': '0', 'files': [], 'embedded': [], 'decrypted': False}))
    helper = phone.root / 'usr/libexec/encore-lite/decrypt'
    helper.parent.mkdir(parents=True)
    helper.write_text('#!/bin/sh\necho $$ > "%s/helper"\nexec sleep 40\n' % phone.root)
    helper.chmod(0o755)
    before, seen = (path / 'App').read_bytes(), {}

    def stop():
        while not (phone.root / 'helper').exists():
            time.sleep(0.1)
        seen.update(plistlib.loads((phone.state / 'working.plist').read_bytes()))
        (phone.choices / 'com.example.a').write_text('stop')
    threading.Thread(target=stop, daemon=True).start()
    began = time.time()
    whole(phone, 'stopped')
    assert time.time() - began < 30, 'it did not stop'
    assert seen['step'] == 'Decrypting' and seen['stoppable'] and not seen['keeps'], seen
    pid = int((phone.root / 'helper').read_text())
    assert subprocess.run(['ps', '-p', str(pid)], capture_output=True).returncode, 'the helper still runs'
    listed = plistlib.loads((phone.state / 'status.plist').read_bytes())[0]
    assert listed['state'] == 'restored' and 'reason' not in listed, listed
    result = plistlib.loads((phone.state / 'result.plist').read_bytes())['com.example.a']
    assert result['action'] == 'stop' and not result['error'], result
    assert (path / 'App').read_bytes() == before and not (phone.state / 'working.plist').exists()
    assert not list((phone.root / 'private/var/tmp').glob('encore-patch-*')) and not list(phone.choices.iterdir())
    assert phone.log.read_text().count('decrypting') == 1, 'it was tried again'
    newer(phone, 'B')
    (phone.choices / 'com.example.b').write_text('stop')        # before its turn
    whole(phone, 'another app')
    assert phone.log.read_text().count('decrypting') == 1 and 'com.example.b' in plistlib.loads((phone.state / 'skip.plist').read_bytes())


def newer(phone, uuid, minimum='18.0', version='1'):
    """An app that needs `minimum`, whose program says so too, or another version of it: that has another folder, as on the phone."""
    old = [p.parent for p in phone.apps.glob('*/App.app') if p.parent.name.split('-')[0] == uuid]
    path = phone.app(uuid + '-' + version)
    (path / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleExecutable': 'App', 'CFBundleIdentifier': 'com.example.' + uuid.lower(), 'MinimumOSVersion': minimum, 'CFBundleVersion': version}))
    program = bytearray((path / 'App').read_bytes())
    struct.pack_into('<I', program, 32 + 12, int(minimum.split('.')[0]) << 16)
    (path / 'App').write_bytes(program)
    for p in old: shutil.rmtree(p)
    return path


def told(phone):
    """The states, what EncoreInstaller asks the store for as a newer iOS, what EncoreLaunch lets open, and what was tried so far."""
    launch = plistlib.loads((phone.choices.parent / 'encore-launch.plist').read_bytes())
    return ({a['id'][12:]: a['state'] for a in plistlib.loads((phone.state / 'status.plist').read_bytes())}, sorted(i[12:] for i in plistlib.loads((phone.root / 'usr/share/encore-lite/patched.plist').read_bytes())),
            sorted(Path(p).parent.name for p in launch['left'] if p not in launch['failed']), phone.log.read_text().count('decrypting'))


def patched_before(phone, identifier):
    record = phone.state / 'apps' / identifier / 'record.plist'
    record.parent.mkdir(parents=True)
    record.write_bytes(plistlib.dumps({'path': 'of the version before', 'version': '0', 'files': [], 'embedded': [], 'decrypted': False}))


def already(phone):
    """What was here before is not patched, whatever the App Store makes of it, and what comes is. Deleted and installed again is new."""
    phone.more = {'ENCORE_TEST_IOS': '16.7' if phone.system == '16' else '17.3'}
    newer(phone, 'A'); newer(phone, 'B', '15.0')
    whole(phone, 'first')
    assert told(phone) == ({'a': 'restored'}, [], ['A-1'], 0), told(phone)
    newer(phone, 'A', version='2'); newer(phone, 'B', version='2')          # the App Store updates both
    whole(phone, 'updates')
    assert told(phone) == ({'a': 'restored', 'b': 'restored'}, [], ['A-2', 'B-2'], 0), told(phone)
    assert phone.log.read_text().count('needs a newer iOS since it was updated') == 1
    quiet(phone, 'after updates')
    newer(phone, 'C'); newer(phone, 'D', '15.0')
    whole(phone, 'new apps')            # as far as it gets here: there is no helper that decrypts
    states, patched, left, tried = told(phone)
    assert (states, patched, left) == ({'a': 'restored', 'b': 'restored', 'c': 'failed'}, ['c'], ['A-2', 'B-2']) and tried, told(phone)
    newer(phone, 'D', version='2')      # it ran without a patch when it came
    shutil.rmtree(phone.apps / 'A-2')
    whole(phone, 'one goes')
    assert told(phone)[0]['d'] == 'restored' and told(phone)[1] == ['c'], told(phone)
    newer(phone, 'A', version='2')
    whole(phone, 'and comes back')
    assert told(phone)[0]['a'] == 'failed' and told(phone)[1] == ['a', 'c'], told(phone)
    (phone.choices / 'com.example.b').write_text('adapt')
    whole(phone, 'asked for')
    assert told(phone)[1] == ['a', 'b', 'c'], told(phone)
    (phone.choices / 'com.example.b').write_text('leave')
    whole(phone, 'left alone')
    assert told(phone)[1] == ['a', 'c'] and told(phone)[0]['b'] == 'restored', told(phone)


def picked(phone):
    """An app that runs here is updated to a version for a newer iOS once that is asked for, and patched when that version is there, not before."""
    phone.more = {'ENCORE_TEST_IOS': '16.7' if phone.system == '16' else '17.3'}
    for name in 'ABC': newer(phone, name, '15.0')
    newer(phone, 'D')
    whole(phone, 'first')
    assert told(phone) == ({'d': 'restored'}, [], ['D-1'], 0), told(phone)
    for name in 'abd': (phone.choices / ('com.example.' + name)).write_text('want')
    whole(phone, 'picked')
    assert told(phone) == ({'d': 'restored'}, ['a', 'b'], ['D-1'], 0), told(phone)
    assert plistlib.loads((phone.state / 'result.plist').read_bytes())['com.example.d']['error'] == 'App does not run without a patch'
    (phone.choices / 'com.example.b').write_text('unwant')
    whole(phone, 'not any more')
    newer(phone, 'A', '16.0', version='2')          # one that runs here too: it goes on waiting for the other
    whole(phone, 'an update for this iOS')
    assert told(phone) == ({'d': 'restored'}, ['a'], ['D-1'], 0), told(phone)
    for name in 'ABC': newer(phone, name, version='3')
    whole(phone, 'updates')                         # as far as it gets here: there is no helper that decrypts
    states, patched, left, tried = told(phone)
    assert states == {'a': 'failed', 'b': 'restored', 'c': 'restored', 'd': 'restored'} and patched == ['a'] and left == ['B-3', 'C-3', 'D-1'] and tried, told(phone)
    assert 'com.example.a' not in plistlib.loads((phone.state / 'here.plist').read_bytes())
    quiet(phone, 'after updates')


def read(phone, name):
    return plistlib.loads((phone.state / name).read_bytes())


def forgotten(phone):
    """An app that is deleted takes along that it was left alone and how often its patch failed: installed again it is new."""
    phone.more = {'ENCORE_TEST_IOS': '16.7' if phone.system == '16' else '17.3'}
    newer(phone, 'Z', '15.0')
    whole(phone, 'first')
    newer(phone, 'A'); newer(phone, 'B')
    whole(phone, 'new apps')                        # as far as it gets here: there is no helper that decrypts
    (phone.choices / 'com.example.a').write_text('leave')
    whole(phone, 'left alone')
    assert read(phone, 'skip.plist') == ['com.example.a'] and 'com.example.b' in read(phone, 'failures.plist') and told(phone)[1] == ['b'], told(phone)
    for name in 'AB': shutil.rmtree(phone.apps / (name + '-1'))
    whole(phone, 'deleted')
    assert read(phone, 'skip.plist') == [] and read(phone, 'failures.plist') == {}
    tried = told(phone)[3]
    for name in 'AB': newer(phone, name)
    whole(phone, 'back')
    states, patched, left, now = told(phone)
    assert states == {'a': 'failed', 'b': 'failed'} and patched == ['a', 'b'] and now >= tried + 2, told(phone)


def same_version(phone):
    """The same version again, with what the App Store had left out for another iOS: what is noted about it has to follow."""
    phone.more = {'ENCORE_TEST_IOS': '16.7' if phone.system == '16' else '17.3'}
    span = 'libswiftCompatibilitySpan.dylib'

    def install(uuid, own):
        path = phone.app(uuid, identifier='com.example.a', minimum='15.0', load='@rpath/' + span)
        (path / 'Frameworks').mkdir()
        if own: (path / 'Frameworks' / span).write_bytes(b'')
        (path.parent / 'iTunesMetadata.plist').write_bytes(plistlib.dumps({'softwareVersionExternalIdentifier': 7, 'itemId': 5, 's': 143441}))

    phone.app('Z', minimum='15.0')
    # It says that it needs iOS 18 and was built for 15: it runs (Surest).
    fits = phone.app('F', minimum='18.0')
    install('ONE', False)
    whole(phone, 'library left out')
    note = read(phone, 'versions.plist')
    assert note['com.example.a']['now']['minimum'] == '26.0' and note['com.example.a']['now']['runs'] is False, note
    assert note['com.example.f']['now']['minimum'] == '18.0' and note['com.example.f']['now']['runs'] is True, note
    shutil.rmtree(phone.apps / 'ONE')
    whole(phone, 'deleted')
    install('TWO', True)
    whole(phone, 'with the library')
    note = read(phone, 'versions.plist')['com.example.a']
    assert note['now'] == {'version': '1', 'build': '1', 'minimum': '15.0', 'runs': True, 'store': '7'} and 'before' not in note, note
    (phone.apps / 'TWO/iTunesMetadata.plist').unlink()
    phone.app('Y', minimum='15.0')
    whole(phone, 'without what iOS noted')
    assert read(phone, 'versions.plist')['com.example.a'] == note
    quiet(phone, 'after the same version')
    assert fits.exists()


def switches(phone):
    """What the control app could only ask for in /private/var/tmp goes to where a restart leaves it, whether that turns something off or on again."""
    root = phone.root / 'var/jb' if phone.tool != TOOL else phone.root
    settings, tmp = root / 'usr/share/encore-lite/settings', phone.root / 'private/var/tmp'
    phone.app('A')
    whole(phone, 'first')
    for setting, older, asked in (('store.off', 'encore-installer.off', 'encore-installer.on'), ('patches.manual', 'encore-choices/.manual', 'encore-choices/.automatic')):
        (tmp / older).write_text('')
        whole(phone, 'off')
        assert (settings / setting).exists() and not (tmp / older).exists(), setting
        quiet(phone, 'after off')
        for both in (False, True):
            (settings / setting).write_text('')
            if both: (tmp / older).write_text('')
            (tmp / asked).write_text('')
            whole(phone, 'on')
            assert not any(p.exists() for p in (settings / setting, tmp / older, tmp / asked)), setting
            quiet(phone, 'after on')


def switchesRootless(phone):
    phone.rootless()
    switches(phone)


def removed(phone):
    """Removing the package takes the updates back that the App Store was given because of it, while its daemon has the list open."""
    phone.app('A')
    whole(phone, 'first')
    folder = phone.root / 'private/var/containers/Data/System/0123/Documents/Persistence'
    folder.mkdir(parents=True)
    (phone.root / 'private/var/containers/Data/System/4567/Documents').mkdir(parents=True)
    daemon = sqlite3.connect(folder / 'storeSystem.db', isolation_level=None)
    daemon.execute('PRAGMA journal_mode=WAL')
    for table in ('app_updates', 'mapi_app_update'):
        daemon.execute('CREATE TABLE %s (bundle_id TEXT, update_state INTEGER NOT NULL DEFAULT 0)' % table)
        daemon.executemany('INSERT INTO %s VALUES (?, ?)' % table, [('waits', 0), ('waits too', 0), ('installed', 1), ('installing', 2)])

    def remove():
        return subprocess.run([phone.tool, 'restore-all'], env={**os.environ, 'ENCORE_TEST_ROOT': str(phone.root), 'ENCORE_SYSTEM': phone.system}, capture_output=True, text=True)

    r = remove()
    assert not r.returncode and 'forgets 4 waiting updates' in r.stdout + r.stderr, r
    for table in ('app_updates', 'mapi_app_update'):
        assert daemon.execute('SELECT bundle_id FROM %s ORDER BY update_state' % table).fetchall() == [('installed',), ('installing',)]
    daemon.close()
    r = remove()                                    # and when the daemon does not run
    assert not r.returncode and 'forgets 0 waiting updates' in r.stdout + r.stderr, r
    (folder / 'storeSystem.db').write_text('this is no database' * 100)     # the apps are put back all the same
    assert not remove().returncode


def upgraded(phone):
    """From a version without the list: patched apps go on being patched, the first patch that the update cut off is tried again, all else stays."""
    phone.more = {'ENCORE_TEST_IOS': '16.7' if phone.system == '16' else '17.3'}
    for name in 'ABC': newer(phone, name)
    patched_before(phone, 'com.example.a')          # and the App Store has updated it
    (phone.state / 'working.plist').write_bytes(plistlib.dumps({'id': 'com.example.b', 'step': 'Decrypting', 'keeps': False}))
    whole(phone, 'first')
    states, patched, left, tried = told(phone)
    assert patched == ['a', 'b'] and left == ['C-1'] and states == {'a': 'failed', 'b': 'failed', 'c': 'restored'} and tried, told(phone)
    subprocess.run([phone.tool, 'restore-all'], env={**os.environ, 'ENCORE_TEST_ROOT': str(phone.root), 'ENCORE_SYSTEM': phone.system, **phone.more}, capture_output=True)
    assert not (phone.state / 'here.plist').exists() and not (phone.choices.parent / 'encore-launch.plist').exists()
    assert not (phone.root / 'usr/share/encore-lite/patched.plist').exists()


def shared(phone):
    """Rootless: the lists are also where the control app can read them, if it is not let into root's folder (issue 143)."""
    phone.rootless()
    phone.app('A')
    whole(phone, 'first')
    lists = {p.name for p in phone.shared.iterdir()}
    assert (phone.root / 'var/jb/usr/share/encore-lite/patched.plist').stat().st_mode & 0o777 == 0o644
    assert {'status.plist', 'names.plist'} <= lists and 'working.plist' not in lists, lists
    assert phone.shared.stat().st_mode & 0o777 == 0o755 and all(p.stat().st_mode & 0o777 == 0o644 for p in phone.shared.iterdir())
    for p in phone.shared.iterdir():
        assert p.read_bytes() == (phone.state / p.name).read_bytes(), p.name
    quiet(phone, 'rootless')
    (phone.choices / 'com.example.a').write_text('leave')
    whole(phone, 'a request')
    assert plistlib.loads((phone.shared / 'skip.plist').read_bytes()) == ['com.example.a']
    assert (phone.shared / 'result.plist').read_bytes() == (phone.state / 'result.plist').read_bytes()
    for p in phone.shared.iterdir(): p.unlink()             # as before the first run of a version that has it
    whole(phone, 'without the lists')
    assert (phone.shared / 'status.plist').exists()


def main():
    cases = [(c, '16') for c in (already, picked, forgotten, same_version, switches, switchesRootless, removed, upgraded, shared, stopped, anyway, libraries, programs, left_out, nowhere, itself, somewhere, a_file, impossible, arrival, replaced, asked, later, decryptedSaved, decryptedNotSavedWhenOff, decryptedInputNotSaved, oldIPAsRemoved)] + [(c, '17') for c in (already, picked, forgotten, same_version, switchesRootless, removed, upgraded, nowhere, late, arrival, anyway, stopped)]
    cases += [(c, '15.6') for c in (isolated, allApps, exportFails)]

    def one(case):
        with tempfile.TemporaryDirectory(prefix='encore-state') as d:
            phone = Phone(Path(d).resolve(), case[1])
            try:
                case[0](phone)
            except Exception as e:
                return '%s on iOS %s: %r\n%s' % (case[0].__name__, case[1], e, phone.log.read_text() if phone.log.exists() else '')

    with ThreadPoolExecutor(len(cases)) as pool:         # they mostly sleep
        wrong = [w for w in pool.map(one, cases) if w]
    print('\n'.join(wrong) or '%d cases of how a run starts and ends' % len(cases))
    sys.exit(bool(wrong))


if __name__ == '__main__':
    main()
