#!/usr/bin/env python3
"""Build the iOS 13.1 arm64 UIKit fixup fixtures: Classic and Format2.

Both variants start as classic-fixup binaries linked with -no_fixup_chains.
The Format2 executable and embedded @rpath dylib are passed through the host
converter as `CONVERTER chain2 INPUT OUTPUT` (classic -> format 6 -> format 2).
Both variants are signed with ldid -S (dylib, then app) and packaged as
separate IPAs under build/ios13/fixture. Nothing is installed.
"""
import argparse
from dataclasses import dataclass
import os
from pathlib import Path
import plistlib
import re
import shlex
import shutil
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'diagnostics/ios13-fixture'
DEFAULT_OUT = ROOT / 'build/ios13/fixture'
DYLIB_NAME = 'EncoreIOS13Fixture.dylib'
DYLIB_INSTALL_NAME = '@rpath/' + DYLIB_NAME
APP_RPATH = '@executable_path/Frameworks'
DEPLOYMENT_TARGET = '13.1'
FIXUP_COMMANDS = {'LC_DYLD_INFO', 'LC_DYLD_INFO_ONLY', 'LC_DYLD_CHAINED_FIXUPS'}
FIXUP_LINE = re.compile(
    r'^\s*(\S+)\s+(\S+)\s+0x[0-9A-Fa-f]+\s+(\S+)\s+(.*?)\s*$')
POINTER_FORMAT = re.compile(r'^\s*pointer_format:\s+(\d+)\s+\(')


@dataclass(frozen=True)
class Variant:
    name: str
    app_name: str
    bundle_id: str
    display_name: str
    expected_format: str
    result_file: str


VARIANTS = (
    Variant('Classic', 'EncoreIOS13Classic', 'dev.px86.encoreios13fixture.classic',
            'iOS13 Classic', 'classic', 'EncoreIOS13Fixture-Classic.json'),
    Variant('Format2', 'EncoreIOS13Format2', 'dev.px86.encoreios13fixture.format2',
            'iOS13 Format2', '2', 'EncoreIOS13Fixture-Format2.json'),
)


def run(args, **kwargs):
    command = [str(arg) for arg in args]
    print('+ ' + shlex.join(command), flush=True)
    subprocess.run(command, check=True, **kwargs)


def capture(args):
    command = [str(arg) for arg in args]
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode:
        raise SystemExit(f"{shlex.join(command)} failed ({result.returncode}):\n"
                         f'{result.stderr.strip()}')
    return result.stdout


def resolve_converter(value):
    path = Path(value).expanduser()
    if path.is_file() and os.access(path, os.X_OK):
        return path.resolve()
    found = shutil.which(str(value))
    if found:
        return Path(found).resolve()
    raise SystemExit(f'--converter is not an executable file: {value}')


def parse_otool_listing(listing):
    commands = set()
    minos = None
    rpaths = []
    for block in re.split(r'(?=^Load command \d+)', listing, flags=re.M):
        match = re.search(r'^\s*cmd (LC_\w+)\s*$', block, re.M)
        if not match:
            continue
        command = match.group(1)
        commands.add(command)
        if command == 'LC_BUILD_VERSION':
            version = re.search(r'^\s*minos\s+(\S+)\s*$', block, re.M)
            if version:
                minos = version.group(1)
        elif command == 'LC_VERSION_MIN_IPHONEOS':
            version = re.search(r'^\s*version\s+(\S+)\s*$', block, re.M)
            if version:
                minos = version.group(1)
        elif command == 'LC_RPATH':
            path = re.search(r'^\s*path\s+(\S+)', block, re.M)
            if path:
                rpaths.append(path.group(1))
    return commands, minos, rpaths


def otool_listing(path):
    return parse_otool_listing(capture(['xcrun', 'otool', '-l', path]))


def parse_pointer_formats(listing):
    formats = set()
    for line in listing.splitlines():
        match = POINTER_FORMAT.match(line)
        if match:
            formats.add(int(match.group(1)))
    return formats


def verify_binary(path, expected_format):
    commands, minos, _ = otool_listing(path)
    if minos != DEPLOYMENT_TARGET:
        raise SystemExit(f'{path}: expected minos {DEPLOYMENT_TARGET}, got {minos!r}')

    if expected_format == 'classic':
        classic = commands & {'LC_DYLD_INFO', 'LC_DYLD_INFO_ONLY'}
        if not classic or 'LC_DYLD_CHAINED_FIXUPS' in commands:
            raise SystemExit(f'{path}: expected classic LC_DYLD_INFO_ONLY, got '
                             f'{sorted(commands & FIXUP_COMMANDS)}')
    elif expected_format == '2':
        if 'LC_DYLD_CHAINED_FIXUPS' not in commands:
            raise SystemExit(f'{path}: expected LC_DYLD_CHAINED_FIXUPS, got '
                             f'{sorted(commands & FIXUP_COMMANDS)}')
        if commands & {'LC_DYLD_INFO', 'LC_DYLD_INFO_ONLY'}:
            raise SystemExit(f'{path}: both classic and chained fixup load commands are present')
    else:
        raise ValueError(f'unknown expected format: {expected_format}')

    fixups = capture(['xcrun', 'dyld_info', '-fixups', path])
    kinds = set()
    for line in fixups.splitlines():
        match = FIXUP_LINE.match(line)
        if match:
            kind = match.group(3)
            kinds.add('bind' if kind == 'lazy-bind' else kind)
    if 'bind' not in kinds or 'rebase' not in kinds:
        raise SystemExit(f'{path}: expected bind and rebase fixups, got {sorted(kinds)}')

    if expected_format == '2':
        chains = capture(['xcrun', 'dyld_info', '-fixup_chains', path])
        formats = parse_pointer_formats(chains)
        if formats != {2}:
            raise SystemExit(f'{path}: expected chained pointer format 2, got {sorted(formats)}')


def verify_linkage(app_executable, app_dylib):
    dylib_id = capture(['xcrun', 'otool', '-D', app_dylib]).splitlines()
    install_name = dylib_id[1].strip() if len(dylib_id) > 1 else ''
    if install_name != DYLIB_INSTALL_NAME:
        raise SystemExit(f'{app_dylib}: expected install name {DYLIB_INSTALL_NAME}, got {install_name!r}')

    loads = []
    for line in capture(['xcrun', 'otool', '-L', app_executable]).splitlines()[1:]:
        loads.append(line.strip().split(' (compatibility version', 1)[0])
    if DYLIB_INSTALL_NAME not in loads:
        raise SystemExit(f'{app_executable}: does not load {DYLIB_INSTALL_NAME}; loads {loads}')
    _, _, rpaths = otool_listing(app_executable)
    if APP_RPATH not in rpaths:
        raise SystemExit(f'{app_executable}: missing LC_RPATH {APP_RPATH}, got {rpaths}')


def compile_dylib(output, sdk):
    run(['xcrun', '--sdk', 'iphoneos', 'clang', '-mcpu=apple-a9',
         '-target', 'arm64-apple-ios' + DEPLOYMENT_TARGET, '-isysroot', sdk,
         '-dynamiclib', '-fobjc-arc', '-O2', '-Wall', '-Werror',
         '-install_name', DYLIB_INSTALL_NAME,
         '-Wl,-no_fixup_chains',
         '-framework', 'Foundation',
         SOURCE / 'FixtureDylib.m', '-o', output])


def compile_executable(output, variant, dylib, sdk):
    run(['xcrun', '--sdk', 'iphoneos', 'clang', '-mcpu=apple-a9',
         '-target', 'arm64-apple-ios' + DEPLOYMENT_TARGET, '-isysroot', sdk,
         '-fobjc-arc', '-O2', '-Wall', '-Werror',
         f'-DFIXTURE_VARIANT_ID="{variant.name}"',
         f'-DFIXTURE_RESULT_FILE="{variant.result_file}"',
         f'-DFIXTURE_EXPECTED_FORMAT="{variant.expected_format}"',
         '-Wl,-no_fixup_chains',
         '-Wl,-rpath,' + APP_RPATH,
         '-framework', 'UIKit', '-framework', 'Foundation',
         SOURCE / 'main.m', dylib, '-o', output])


def convert_binary(converter, source, destination):
    destination.parent.mkdir(parents=True, exist_ok=True)
    if destination.exists():
        destination.unlink()
    run([converter, 'chain2', source, destination])
    if not destination.is_file() or destination.stat().st_size == 0:
        raise SystemExit(f'converter did not produce {destination}')


def write_info_plist(app, variant):
    info = {
        'CFBundleName': variant.app_name,
        'CFBundleDisplayName': variant.display_name,
        'CFBundleIdentifier': variant.bundle_id,
        'CFBundleExecutable': variant.app_name,
        'CFBundlePackageType': 'APPL',
        'CFBundleShortVersionString': '1.0',
        'CFBundleVersion': '1',
        'CFBundleInfoDictionaryVersion': '6.0',
        'CFBundleDevelopmentRegion': 'en',
        'MinimumOSVersion': DEPLOYMENT_TARGET,
        'LSRequiresIPhoneOS': True,
        'CFBundleSupportedPlatforms': ['iPhoneOS'],
        'UIDeviceFamily': [1],
        'UISupportedInterfaceOrientations': ['UIInterfaceOrientationPortrait'],
        'EncoreIOS13FixtureVariant': variant.name,
        'EncoreIOS13FixtureExpectedFormat': variant.expected_format,
        'EncoreIOS13FixtureResultFile': variant.result_file,
    }
    (app / 'Info.plist').write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_XML, sort_keys=True))


def package_app(out, stage, variant):
    ipa = out / (variant.app_name + '.ipa')
    run(['ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', 'Payload', ipa], cwd=stage)
    expected = {
        f'Payload/{variant.app_name}.app/{variant.app_name}',
        f'Payload/{variant.app_name}.app/Frameworks/{DYLIB_NAME}',
        f'Payload/{variant.app_name}.app/Info.plist',
    }
    with zipfile.ZipFile(ipa) as archive:
        missing = expected - set(archive.namelist())
    if missing:
        raise SystemExit(f'{ipa}: missing packaged entries {sorted(missing)}')
    return ipa


def build_variant(converter, ldid, out, sdk, variant):
    work = out / 'work' / variant.name
    initial = work / 'initial'
    initial.mkdir(parents=True)

    initial_dylib = initial / DYLIB_NAME
    initial_executable = initial / variant.app_name
    compile_dylib(initial_dylib, sdk)
    compile_executable(initial_executable, variant, initial_dylib, sdk)
    verify_binary(initial_dylib, 'classic')
    verify_binary(initial_executable, 'classic')

    if variant.expected_format == '2':
        converted = work / 'converted'
        final_dylib = converted / DYLIB_NAME
        final_executable = converted / variant.app_name
        convert_binary(converter, initial_dylib, final_dylib)
        convert_binary(converter, initial_executable, final_executable)
    else:
        final_dylib = initial_dylib
        final_executable = initial_executable

    stage = work / 'stage'
    app = stage / 'Payload' / (variant.app_name + '.app')
    frameworks = app / 'Frameworks'
    frameworks.mkdir(parents=True)
    app_dylib = frameworks / DYLIB_NAME
    app_executable = app / variant.app_name
    shutil.copy2(final_dylib, app_dylib)
    shutil.copy2(final_executable, app_executable)
    app_dylib.chmod(0o755)
    app_executable.chmod(0o755)
    write_info_plist(app, variant)

    # Sign after conversion, dylib first and then the app executable.
    run([ldid, '-S', app_dylib])
    run([ldid, '-S', app_executable])

    verify_binary(app_dylib, variant.expected_format)
    verify_binary(app_executable, variant.expected_format)
    verify_linkage(app_executable, app_dylib)
    return package_app(out, stage, variant)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--converter', required=True, type=Path,
                        help='host fixup converter invoked as: CONVERTER chain2 INPUT OUTPUT')
    parser.add_argument('--out', type=Path, default=DEFAULT_OUT,
                        help=f'IPA output directory (default: {DEFAULT_OUT})')
    args = parser.parse_args()

    converter = resolve_converter(args.converter)
    for tool in ('xcrun', 'ldid', 'ditto'):
        if shutil.which(tool) is None:
            raise SystemExit(f'missing required host tool: {tool}')
    sdk = capture(['xcrun', '--sdk', 'iphoneos', '--show-sdk-path']).strip()
    if not sdk:
        raise SystemExit('xcrun --sdk iphoneos --show-sdk-path returned nothing')
    ldid = shutil.which('ldid')

    out = args.out.expanduser().resolve()
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        ipas = [build_variant(converter, ldid, Path(tmp), sdk, v) for v in VARIANTS]
        for variant, ipa in zip(VARIANTS, ipas):
            dest = ipa.replace(out / ipa.name)
            print(f'{variant.name}: {dest}')

    return 0


if __name__ == '__main__':
    raise SystemExit(main())
