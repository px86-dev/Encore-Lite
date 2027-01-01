"""Audit the iOS 15 reference library and companion libraries for missing imports and loads."""
from collections import Counter
from pathlib import Path
import re
import struct
import subprocess

from build_local_compat import ROOT, absent_imports, provider_declaration
from macho import lib_leaf

BUILD = ROOT / 'build/ios15/19G71'
out = BUILD / 'compat'
# The library is for all of iOS 15: what it needs has to be in 15.0 too (scripts/ios15_baseline.sh 19A346).
HOSTS = {'iOS 15.0': ROOT / 'build/ios15/19A346/tbds', 'iOS 15.6': BUILD / 'tbds'}
for name, folder in HOSTS.items():
    if not (folder / 'SwiftUI.tbd').is_file():
        raise SystemExit('Missing %s declarations' % name)
MAIN = out / 'EncoreApps16.dylib'
COMPANIONS = [
    BUILD / 'observation/libswiftObservation.dylib',
    BUILD / 'synchronization/libswiftSynchronization.dylib',
    BUILD / 'swift-darwin/libswift_errno.dylib',
    BUILD / 'swift-darwin/libswift_stdio.dylib',
    BUILD / 'swift-signal/libswift_signal.dylib',
    BUILD / 'image-playground/ImagePlayground',
    BUILD / 'contacts/ContactProvider',
]


def audit(path, folder, system):
    listing = subprocess.check_output(['nm', '-m', path], text=True)
    missing = sorted(absent_imports(listing, folder, binary=path))
    providers = set(re.findall(r'\(undefined\) external \S+ \(from ([^)]*)\)', listing))
    unknown = sorted(lib for lib in providers if provider_declaration(folder, lib) is None)
    counts = Counter(line.rsplit(' ', 1)[1] for line in missing)
    summary = [f'{len(missing)} mandatory imports missing from known {system} providers',
               *[f'{provider} {count}' for provider, count in counts.most_common()],
               'Providers without declarations (unchecked): ' + ', '.join(unknown)]

    # Every strong dependency must exist on the host or dyld rejects the dylib before binding symbols.
    data = path.read_bytes()
    ncmds = struct.unpack_from('<I', data, 16)[0]
    offset, absent_loads, minos = 32, [], None
    for _ in range(ncmds):
        command, size = struct.unpack_from('<II', data, offset)
        if command == 0x32:  # LC_BUILD_VERSION
            minos, = struct.unpack_from('<I', data, offset + 12)
        if command in (0xC, 0x8000001F, 0x80000023):  # load, re-export, upward; weak loads are optional
            start = offset + struct.unpack_from('<I', data, offset + 8)[0]
            library = data[start:data.index(b'\0', start)].decode()
            leaf = lib_leaf(library)
            if leaf not in ('EncoreApps16', Path(path).name) and provider_declaration(folder, leaf) is None:
                absent_loads.append(library)
        offset += size
    summary.append('Minimum OS: ' + (('%d.%d' % (minos >> 16, minos >> 8 & 0xff)) if minos is not None else 'missing'))
    summary.append('Strong loads absent from ' + system + ': ' + (', '.join(absent_loads) or 'none'))
    return summary, missing, absent_loads, minos


def check(path, allow_missing=False):
    if not path.is_file():
        if allow_missing:
            return None
        raise SystemExit('Missing iOS 15 library: ' + str(path))
    print(path.relative_to(ROOT))
    for system, folder in HOSTS.items():
        summary, missing, absent_loads, minos = audit(path, folder, system)
        print('\n'.join(summary))
        if absent_loads:
            raise SystemExit('Strong load commands absent from %s in %s: %s' % (system, path.name, ', '.join(absent_loads)))
        if minos is None or minos > 0x0f0000:
            raise SystemExit('Minimum OS is above iOS 15.0 in ' + path.name)
        if missing:
            raise SystemExit(f'{len(missing)} mandatory imports missing from {system} in {path.name}: ' + ', '.join(missing))
    return summary, missing


def check_conformances(library):
    """A conformance that the SDK's own type already has is left out of our object file, and the warning is off (Gradient as a ShapeStyle ended
    ChatGPT, issue 258). Such a type has to be declared in a stub module (shims/older15/swiftui/stub). Here each one written down is looked for."""
    wanted = {}
    for source in sorted((ROOT / 'shims/older15').rglob('*.swift')):
        for kind, protocols in re.findall(r'^(?:@\S+ )*extension ((?:\w|\.|::)+)\s*:(?!:)\s*((?:\w|::|[., &@])+?)\s*(?:where\b[^{]*)?\{', source.read_text(), re.M):
            for protocol in {'Codable': 'Encodable, Decodable'}.get(protocols, protocols).replace('Codable', 'Encodable, Decodable').split(','):
                protocol = protocol.replace('@unchecked', '').replace('@retroactive', '').strip()
                if protocol not in ('Sendable', '') and not kind.startswith(('EncoreToolbar', 'EncoreCommands')):        # no record; gets another name (build_missing.py)
                    wanted[re.split(r'[.:]+', kind)[-1], re.split(r'[.:]+', protocol)[-1]] = source
    names = [n for n in subprocess.check_output(['nm', '-j', library], text=True).split() if n.endswith('Mc')]
    spelled = subprocess.run(['xcrun', 'swift-demangle', '-compact'], input='\n'.join(names), capture_output=True, text=True, check=True).stdout
    there = set()
    for line in spelled.splitlines():
        found = re.match(r'protocol conformance descriptor for (?:<.*?> (?:< where .*?> )?)?(.+?) : ([\w.]+)', re.sub(r'\(extension in \w+\):', '', line))
        if found:
            there.add((re.sub(r'<.*', '', found[1]).split('.')[-1], found[2].split('.')[-1]))
    lost = sorted('%s: %s (%s)' % (*pair, wanted[pair].name) for pair in wanted if pair not in there)
    print(f'{len(wanted) - len(lost)} of {len(wanted)} conformances written for iOS 15 are in the library')
    return lost


main = check(MAIN)
if lost := check_conformances(MAIN):
    raise SystemExit('Conformances left out by the compiler: ' + ', '.join(lost))
(out / 'ios15-imports.txt').write_text('\n'.join(main[0] + [''] + main[1]) + '\n')
companion_lines = []
for path in COMPANIONS:
    result = check(path)
    companion_lines += [str(path.relative_to(ROOT))] + result[0] + [''] + result[1] + ['']
(BUILD / 'companion-imports.txt').write_text('\n'.join(companion_lines) + '\n')
