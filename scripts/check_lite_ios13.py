#!/usr/bin/env python3
"""Audit the EXPERIMENTAL iOS 13.1 library and staged concurrency companion.

Checks minimum OS, classic dyld fixups, strong load commands and every
mandatory nm import against the generated 17A860 declarations plus the local
exports of the two built libraries. Weak imports from the staged concurrency library are also checked. Unknown
providers, missing symbols and unknown strong loads fail the audit.
"""
import argparse
from pathlib import Path
import re
import struct
import subprocess

import ios13_diff
from macho import lib_leaf

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / 'build/ios13/17A860'
TBDS = BUILD / 'tbds'
OUT = BUILD / 'compat'
MAIN_NAME = 'EncoreApps16.dylib'
COMPANION_NAME = 'libswift_Concurrency.dylib'
MAIN_INSTALL_NAME = '@rpath/EncoreApps16.dylib'
REQUIRED_RPATHS = ('@loader_path', '/usr/lib/swift')
MAXIMUM_MIN_OS = 0x000d0100  # iOS 13.1

MH_MAGIC_64 = 0xFEEDFACF
LC_LOAD_DYLIB = 0x0C
LC_LOAD_WEAK_DYLIB = 0x80000018
LC_REEXPORT_DYLIB = 0x8000001F
LC_LOAD_UPWARD_DYLIB = 0x80000023
LC_LAZY_LOAD_DYLIB = 0x20
LC_ID_DYLIB = 0x0D
LC_RPATH = 0x8000001C
LC_BUILD_VERSION = 0x32
LC_VERSION_MIN_IPHONEOS = 0x25
LC_DYLD_INFO = 0x22
LC_DYLD_INFO_ONLY = 0x80000022
LC_DYLD_CHAINED_FIXUPS = 0x80000034

STRONG_LOAD_COMMANDS = {LC_LOAD_DYLIB, LC_REEXPORT_DYLIB,
                        LC_LOAD_UPWARD_DYLIB, LC_LAZY_LOAD_DYLIB}
COMMAND_NAMES = {
    LC_DYLD_INFO: 'LC_DYLD_INFO',
    LC_DYLD_INFO_ONLY: 'LC_DYLD_INFO_ONLY',
    LC_DYLD_CHAINED_FIXUPS: 'LC_DYLD_CHAINED_FIXUPS',
    LC_BUILD_VERSION: 'LC_BUILD_VERSION',
    LC_VERSION_MIN_IPHONEOS: 'LC_VERSION_MIN_IPHONEOS',
    LC_LOAD_DYLIB: 'LC_LOAD_DYLIB',
    LC_LOAD_WEAK_DYLIB: 'LC_LOAD_WEAK_DYLIB',
    LC_REEXPORT_DYLIB: 'LC_REEXPORT_DYLIB',
    LC_LOAD_UPWARD_DYLIB: 'LC_LOAD_UPWARD_DYLIB',
    LC_LAZY_LOAD_DYLIB: 'LC_LAZY_LOAD_DYLIB',
    LC_ID_DYLIB: 'LC_ID_DYLIB',
    LC_RPATH: 'LC_RPATH',
}


def _string(data, start, end, label):
    if start < 0 or start >= end or end > len(data):
        raise ValueError('invalid %s offset' % label)
    nul = data.find(b'\0', start, end)
    if nul < 0:
        raise ValueError('unterminated %s' % label)
    return data[start:nul].decode('utf-8', 'replace')


def parse_macho(data):
    """Read the relevant load commands from a thin arm64 Mach-O."""
    if isinstance(data, (str, Path)):
        data = Path(data).read_bytes()
    if len(data) < 32 or struct.unpack_from('<II', data, 0) != (MH_MAGIC_64, 0x0100000C):
        raise ValueError('expected thin arm64 Mach-O')
    if struct.unpack_from('<I', data, 8)[0] & 0xffffff:
        raise ValueError('expected generic arm64 for the A9')
    end = 32 + struct.unpack_from('<I', data, 20)[0]
    if end > len(data):
        raise ValueError('truncated load command table')
    info = {
        'commands': set(),
        'platform': None,
        'minos': None,
        'classic': False,
        'chained': False,
        'strong_loads': [],
        'weak_loads': [],
        'install_name': None,
        'rpaths': [],
    }
    offset = 32
    for _ in range(struct.unpack_from('<I', data, 16)[0]):
        if offset + 8 > end:
            raise ValueError('truncated Mach-O load command')
        command, size = struct.unpack_from('<II', data, offset)
        if size < 8 or offset + size > end:
            raise ValueError('invalid Mach-O load command size')
        if command in STRONG_LOAD_COMMANDS or command in (LC_ID_DYLIB, LC_LOAD_WEAK_DYLIB, LC_RPATH):
            minimum = 12 if command == LC_RPATH else 24
            if size < minimum or struct.unpack_from('<I', data, offset + 8)[0] < minimum:
                raise ValueError('invalid path command')
        name = COMMAND_NAMES.get(command)
        if name:
            info['commands'].add(name)
        if command == LC_BUILD_VERSION:
            if size < 24:
                raise ValueError('short LC_BUILD_VERSION')
            info['platform'] = struct.unpack_from('<I', data, offset + 8)[0]
            info['minos'] = struct.unpack_from('<I', data, offset + 12)[0]
        elif command == LC_VERSION_MIN_IPHONEOS:
            if size < 16:
                raise ValueError('short LC_VERSION_MIN_IPHONEOS')
            if info['minos'] is None:
                info['minos'] = struct.unpack_from('<I', data, offset + 8)[0]
                info['platform'] = 2
        elif command in (LC_DYLD_INFO, LC_DYLD_INFO_ONLY):
            info['classic'] = True
        elif command == LC_DYLD_CHAINED_FIXUPS:
            info['chained'] = True
        elif command == LC_ID_DYLIB:
            str_offset = struct.unpack_from('<I', data, offset + 8)[0]
            info['install_name'] = _string(data, offset + str_offset, offset + size, 'install name')
        elif command in STRONG_LOAD_COMMANDS:
            str_offset = struct.unpack_from('<I', data, offset + 8)[0]
            info['strong_loads'].append(_string(data, offset + str_offset, offset + size, 'load path'))
        elif command == LC_LOAD_WEAK_DYLIB:
            str_offset = struct.unpack_from('<I', data, offset + 8)[0]
            info['weak_loads'].append(_string(data, offset + str_offset, offset + size, 'weak load path'))
        elif command == LC_RPATH:
            str_offset = struct.unpack_from('<I', data, offset + 8)[0]
            info['rpaths'].append(_string(data, offset + str_offset, offset + size, 'rpath'))
        offset += size
    if offset != end:
        raise ValueError('inconsistent load command count')
    return info


# Swift 6 emits weak references to newer resilient protocol requirements
# in AsyncSequence/AsyncIteratorProtocol conformance records. The older
# runtime has no slots for these requirements. Never exempt strong binds.
OPTIONAL_CONCURRENCY_DESCRIPTORS = {
    '_$s7FailureScITl', '_$s7FailureSciTl', '_$sScI7FailureScI_s5ErrorTn',
    '_$sScI4next9isolation7ElementQzSgScA_pSgYi_tYa7FailureQzYKFTq',
}


def parse_imports(listing):
    """Return mandatory (symbol, provider) imports from `nm -m`; include back-deployed concurrency symbols."""
    imports = []
    for line in listing.splitlines():
        match = re.match(r'\s*\(undefined\)\s+(.*?)\bexternal\s+(\S+)(.*)$', line)
        if not match:
            continue
        attrs, symbol, rest = match.groups()
        provider = re.search(r'\(from ([^)]+)\)', rest)
        # Swift weak-links concurrency for back-deployment, even when a Task uses it.
        if ('weak' in attrs.split() or 'weak import' in rest) and not (
                provider and provider.group(1) == 'libswift_Concurrency'
                and symbol not in OPTIONAL_CONCURRENCY_DESCRIPTORS):
            continue
        imports.append((symbol, provider.group(1).strip() if provider else None))
    return imports


def min_os_string(value):
    return '%d.%d' % (value >> 16, value >> 8 & 0xff)


def normalize_exports(table):
    result = {}
    for name, symbols in table.items():
        result.setdefault(lib_leaf(name), set()).update(symbols)
    return result


def audit_binary(path, providers, local_exports, *, listing=None, main=False):
    """Audit one built dylib. `providers` maps install names or leaves to symbols."""
    path = Path(path)
    info = parse_macho(path)
    if listing is None:
        listing = subprocess.check_output(['nm', '-m', str(path)], text=True)
    providers = normalize_exports(providers)
    local_exports = normalize_exports(local_exports)
    errors, missing, unknown_providers, absent_loads = [], [], [], []
    summary = []

    minos = info['minos']
    if minos is None:
        errors.append('missing minimum OS')
        summary.append('Minimum OS: missing')
    else:
        summary.append('Minimum OS: ' + min_os_string(minos))
        if minos > MAXIMUM_MIN_OS:
            errors.append('minimum OS %s is above iOS 13.1' % min_os_string(minos))
        if info['platform'] != 2:
            errors.append('Mach-O platform is not iOS')

    if info['chained']:
        errors.append('chained fixups present (LC_DYLD_CHAINED_FIXUPS)')
    if not info['classic']:
        errors.append('missing classic LC_DYLD_INFO load command')
    summary.append('Fixup format: ' +
                   ('classic' if info['classic'] and not info['chained'] else 'not classic'))

    if main:
        if info['install_name'] != MAIN_INSTALL_NAME:
            errors.append('install name is %r, expected %r' %
                          (info['install_name'], MAIN_INSTALL_NAME))
        for rpath in REQUIRED_RPATHS:
            if rpath not in info['rpaths']:
                errors.append('missing LC_RPATH ' + rpath)
        summary.append('Install name: ' + str(info['install_name']))
        summary.append('Rpaths: ' + (', '.join(info['rpaths']) or 'none'))

    known_leaves = set(providers) | set(local_exports)
    for load in info['strong_loads']:
        if lib_leaf(load) not in known_leaves:
            absent_loads.append(load)
    for load in absent_loads:
        errors.append('strong load absent from iOS 13.1 tbds/local outputs: ' + load)
    summary.append('Strong loads: ' + (', '.join(info['strong_loads']) or 'none'))
    summary.append('Strong loads absent: ' + (', '.join(absent_loads) or 'none'))

    for symbol, provider in parse_imports(listing):
        if provider is None:
            unknown_providers.append((symbol, '<flat>'))
            continue
        leaf = lib_leaf(provider)
        table = local_exports.get(leaf, providers.get(leaf))
        if table is None:
            unknown_providers.append((symbol, leaf))
        elif symbol not in table:
            missing.append((symbol, leaf))
    for symbol, leaf in unknown_providers:
        errors.append('unknown import provider %s for %s' % (leaf, symbol))
    for symbol, leaf in missing:
        errors.append('required import %s missing from %s' % (symbol, leaf))
    summary.append('%d mandatory imports missing from known providers' % len(missing))
    summary.append('Providers without declarations: ' +
                   (', '.join(sorted({leaf for _, leaf in unknown_providers})) or 'none'))
    return {
        'path': path,
        'info': info,
        'summary': summary,
        'errors': errors,
        'missing': missing,
        'unknown_providers': unknown_providers,
        'absent_loads': absent_loads,
        'minos': minos,
    }


def read_exports(path):
    return set(subprocess.check_output(['nm', '-gjU', str(path)], text=True).split())


def reference_gaps(listing, providers, main_exports, concurrency_exports):
    """Compare required names only. Matching an export does not redirect a client."""
    gaps, remaining = set(), set()
    for line in listing.splitlines():
        match = re.match(r'\s*\(undefined\) external (\S+) \(from ([^)]+)\)', line)
        if not match:
            continue
        symbol, provider = match.groups()
        if symbol in providers.get(provider, ()):
            continue
        gaps.add((provider, symbol))
        if symbol in main_exports or (provider == 'libswift_Concurrency' and symbol in concurrency_exports):
            continue
        remaining.add((provider, symbol))
    return gaps, remaining


def check_outputs(main, companion, tbds=TBDS, *, app=None, reference=None):
    """Audit the built main dylib and companion, raising SystemExit on any failure."""
    main, companion, tbds = Path(main), Path(companion), Path(tbds)
    for path in (main, companion):
        if not path.is_file():
            raise SystemExit('Missing iOS 13.1 build artifact: %s' % path)
    try:
        libraries = ios13_diff.load_folder(tbds)
    except (OSError, UnicodeError, ValueError) as exc:
        raise SystemExit('Invalid iOS 13.1 declarations under %s: %s' % (tbds, exc))
    providers = normalize_exports(libraries)
    local_exports = {
        lib_leaf(MAIN_INSTALL_NAME): read_exports(main),
        lib_leaf('/usr/lib/swift/' + COMPANION_NAME): read_exports(companion),
    }
    results = []
    targets = [(main, True), (companion, False)]
    if app:
        targets.append((Path(app), False))
    for path, is_main in targets:
        print(path)
        result = audit_binary(path, providers, {} if path == app else local_exports, main=is_main)
        for load in result['info']['strong_loads']:
            if load.startswith('/') and load not in libraries:
                result['errors'].append('missing exact install name: ' + load)
        print('\n'.join(result['summary']))
        if result['errors']:
            raise SystemExit('iOS 13.1 audit failed for %s:\n%s' %
                             (path.name, '\n'.join(result['errors'])))
        results.append(result)
    if reference:
        listing = subprocess.check_output(['nm', '-arch', 'arm64', '-m', str(reference)], text=True)
        gaps, remaining = reference_gaps(listing, providers, local_exports['EncoreApps16'],
                                         local_exports['libswift_Concurrency'])
        if not gaps:
            raise SystemExit('No reference gaps found. Check the reference binary and nm output.')
        report = main.parent / 'reference-remaining.tsv'
        report.write_text(''.join(f'{lib}\t{sym}\n' for lib, sym in sorted(remaining)))
        print(f'{len(remaining)} of {len(gaps)} reference gaps still lack matching exports in {report}')
    return results


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--tbds', type=Path, default=TBDS)
    parser.add_argument('--main', type=Path, default=OUT / MAIN_NAME)
    parser.add_argument('--companion', type=Path, default=OUT / COMPANION_NAME)
    parser.add_argument('--app', type=Path, help='Also audit the standalone control app executable')
    parser.add_argument('--reference', type=Path, help='Report remaining iOS 15 reference library gaps')
    args = parser.parse_args(argv)
    check_outputs(args.main, args.companion, args.tbds, app=args.app, reference=args.reference)


if __name__ == '__main__':
    main()
