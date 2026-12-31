#!/usr/bin/env python3
"""EXPERIMENTAL iOS 13.1 (17A860) EncoreApps16 initial-subset build.

This is an isolated, opt-in build for the initial iOS 13.1 shim subset under
shims/older13. It does not claim full iOS 13
coverage and does not use the iOS 15 or iOS 16 prerequisite inputs.
"""
import argparse
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SHIMS = ROOT / 'shims/older13'
OUT = ROOT / 'build/ios13/17A860/compat'
TBDS = ROOT / 'build/ios13/17A860/tbds'
LIBRARY_NAME = 'EncoreApps16.dylib'
COMPANION_NAME = 'libswift_Concurrency.dylib'
TARGET = 'arm64-apple-ios13.1'
INSTALL_NAME = '@rpath/EncoreApps16.dylib'
RPATHS = ('@loader_path', '/usr/lib/swift')
# Source directories, local module, client ABI module, optional alias manifest.
# Types must precede SwiftUI because the document picker imports EncoreTypes13.
MODULES = (
    (('runtime', 'foundation'), 'Encore13', 'Foundation', 'foundation/date-symbols.txt'),
    (('types',), 'EncoreTypes13', 'UniformTypeIdentifiers', None),
    (('uikit',), 'EncoreUIKit13', 'UIKit', None),
    (('swiftui',), 'EncoreUI13', 'SwiftUI', 'swiftui/extension-symbols.txt'),
    (('storekit',), 'EncoreStore13', 'StoreKit', None),
    (('mapkit',), 'EncoreMap13', '_MapKit_SwiftUI', None),
    (('avkit',), 'EncoreAVKit13', '_AVKit_SwiftUI', None),
    (('photos',), 'EncorePhotos13', 'PhotosUI', None),
    (('avfoundation',), 'EncoreAVFoundation13', 'AVFoundation', None),
    (('combine',), 'EncoreCombine13', 'Combine', None),
    (('os',), 'EncoreOS13', 'os', None),
    (('dispatch',), 'EncoreDispatch13', 'Dispatch', None),
    (('cryptokit',), 'EncoreCryptoKit13', 'CryptoKit', None),
    (('quartzcore',), 'EncoreQuartzCore13', 'QuartzCore', None),
    (('swiftcore',), 'EncoreSwift13', 'Swift', None),
    (('cloudkit',), 'EncoreCloud13', 'CloudKit', None),
    (('coredata',), 'EncoreData13', 'CoreData', None),
    (('musickit',), 'EncoreMusicKit13', 'MusicKit', None),
    (('groupactivities',), 'EncoreGroupActivities13', 'GroupActivities', None),
    (('pencilkit',), 'EncorePencilKit13', 'PencilKit', None),
    (('widgetkit',), 'EncoreWidgetKit13', 'WidgetKit', None),
    (('naturallanguage',), 'EncoreNL13', 'NaturalLanguage', None),
    (('oslog',), 'EncoreOSLog13', 'OSLog', None),
    (('vision',), 'EncoreVision13', 'Vision', None),
    (('webkit',), 'EncoreWebKit13', 'WebKit', None),
    # No Foundation import here, otherwise the SDK supplies its own conformance.
    (('rounding',), 'EncoreRounding', 'Foundation', None),
)
SWIFT_AREAS = tuple(area for areas, *_ in MODULES for area in areas)
C_AREAS = ('frameworks',)
AREAS = tuple(dict.fromkeys(SWIFT_AREAS + C_AREAS))
SOURCE_SUFFIXES = ('.c', '.m', '.swift')


def run(args, **kwargs):
    command = [str(arg) for arg in args]
    print('+ ', ' '.join(command), flush=True)
    subprocess.run(command, check=True, **kwargs)


def find_sources(base=None):
    """Return all .c, .m and .swift sources in older13's source areas."""
    base = Path(SHIMS if base is None else base)
    sources = []
    for area in AREAS:
        folder = base / area
        if not folder.is_dir():
            continue
        sources.extend(sorted(path for path in folder.iterdir()
                              if path.is_file() and path.suffix in SOURCE_SUFFIXES))
    return sources


def sdk_path():
    return subprocess.check_output(
        ['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'], text=True).strip()


def swift_compile_command(sdk, output, sources, module='Encore13', abi='Foundation'):
    return [
        'xcrun', '--sdk', 'iphoneos', 'swiftc',
        '-sdk', str(sdk),
        '-target', TARGET,
        '-target-cpu', 'apple-a9',
        '-swift-version', '5',
        '-O', '-whole-module-optimization', '-enable-library-evolution',
        '-parse-as-library',
        '-module-name', module,
        '-Xfrontend', '-module-abi-name', '-Xfrontend', abi,
        '-emit-object',
        *[str(path) for path in sources],
        '-o', str(output),
    ]


def clang_compile_command(sdk, source, output):
    command = [
        'xcrun', '--sdk', 'iphoneos', 'clang',
        '-target', TARGET,
        '-isysroot', str(sdk),
        '-mcpu=apple-a9',
        '-O2',
    ]
    if Path(source).suffix == '.m':
        command += ['-fobjc-arc', '-fblocks']
    return command + ['-c', str(source), '-o', str(output)]


def link_command(sdk, output, objects, companion):
    return [
        'xcrun', '--sdk', 'iphoneos', 'swiftc',
        '-sdk', str(sdk),
        '-target', TARGET,
        '-swift-version', '5',
        '-emit-library',
        '-no-stdlib-rpath',
        '-Xlinker', '-no_fixup_chains',
        '-Xlinker', '-install_name', '-Xlinker', INSTALL_NAME,
        '-Xlinker', '-rpath', '-Xlinker', RPATHS[0],
        '-Xlinker', '-rpath', '-Xlinker', RPATHS[1],
        '-Xlinker', '-framework', '-Xlinker', 'PassKit',
        '-Xlinker', '-framework', '-Xlinker', 'Vision',
        '-o', str(output),
        *[str(path) for path in objects],
        str(companion),
    ]


def add_aliases(work, sdk, objects, obj, wanted, abi):
    """Match client names only after removing the external module extension marker."""
    from modern.foundation.build_foundation_seam import make_aliases
    assembly, _, missing = make_aliases(obj, wanted, extension_module=abi)
    if missing:
        raise SystemExit('Missing %s backports: %s' % (abi, ', '.join(missing)))
    if assembly:
        aliases = work / (obj.stem + 'Aliases.s')
        aliases.write_text(assembly)
        run(clang_compile_command(sdk, aliases, aliases.with_suffix('.o')), cwd=work)
        objects.append(aliases.with_suffix('.o'))


def compile_sources(work, sdk, sources):
    objects = []
    for areas, module, abi, manifest in MODULES:
        swift_sources = [path for path in sources if path.suffix == '.swift'
                         and path.parent.name in areas]
        if not swift_sources:
            continue
        obj = work / (module + '.o')
        command = swift_compile_command(sdk, obj, swift_sources, module, abi)
        if module == 'EncoreTypes13':
            command += ['-emit-module', '-emit-module-path', work / (module + '.swiftmodule')]
        elif module == 'EncoreUI13':
            command += ['-I', work]
        run(command, cwd=work)
        objects.append(obj)
        if manifest:
            add_aliases(work, sdk, objects, obj, (SHIMS / manifest).read_text().splitlines(), abi)
    for index, source in enumerate(path for path in sources if path.suffix != '.swift'):
        obj = work / ('%03d-%s-%s.o' % (index, source.parent.name, source.stem))
        run(clang_compile_command(sdk, source, obj), cwd=work)
        objects.append(obj)
    # These existing backports compile against the 13.1 SDK surface. Keep each
    # Swift extension in the module whose ABI its clients expect.
    older = ROOT / 'shims/older15'
    for source, module, abi in (
            ('foundation/URL16.swift', 'EncoreFoundationSeam', 'Foundation'),
            ('runtime/Lock16.swift', 'EncoreLock', 'os')):
        obj = work / (module + '.o')
        run(swift_compile_command(sdk, obj, [older / source], module, abi), cwd=work)
        objects.append(obj)
        if module == 'EncoreFoundationSeam':
            wanted = [name for name in (ROOT / 'shims/mobile/foundation.txt').read_text().splitlines()
                      if name.startswith('_$s10Foundation3URLV')]
            add_aliases(work, sdk, objects, obj, wanted, abi)
    retain = work / 'ObjCRetainThunks.o'
    run(clang_compile_command(sdk, older / 'runtime/ObjCRetainThunks.s', retain), cwd=work)
    objects.append(retain)
    return objects


def stage_runtime(out, module=None):
    """Stage libswift_Concurrency.dylib into out and return its path."""
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    if module is None:
        try:
            import ios13_runtime as module
        except ImportError as exc:
            raise SystemExit('Missing ios13_runtime module required to stage %s: %s'
                             % (COMPANION_NAME, exc))
    module.stage(out)
    companion = out / COMPANION_NAME
    if not companion.is_file():
        raise SystemExit('ios13_runtime.stage(%s) did not produce %s' % (out, companion))
    return companion


def build(out=None, tbds=None, runtime_module=None):
    out = Path(OUT if out is None else out).resolve()
    tbds = Path(TBDS if tbds is None else tbds)
    if not (tbds / 'Foundation.tbd').is_file():
        raise SystemExit('Missing iOS 13.1 declarations under %s; run scripts/ios15_baseline.sh 17A860' % tbds)
    out.mkdir(parents=True, exist_ok=True)
    sources = find_sources()
    if not sources:
        raise SystemExit('No experimental iOS 13 shim sources found')
    sdk = sdk_path()
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        work = Path(tmp)
        objects = compile_sources(work, sdk, sources)
        companion = stage_runtime(work, module=runtime_module)
        built = work / LIBRARY_NAME
        run(link_command(sdk, built, objects, companion), cwd=work)
        import check_lite_ios13
        check_lite_ios13.check_outputs(built, companion, tbds)
        exports = sorted(check_lite_ios13.read_exports(built))
        (work / 'exports.txt').write_text(''.join(name + '\n' for name in exports))
        companion.replace(out / COMPANION_NAME)
        built.replace(out / LIBRARY_NAME)
        (work / 'exports.txt').replace(out / 'exports.txt')
    return out / LIBRARY_NAME


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, default=OUT)
    parser.add_argument('--tbds', type=Path, default=TBDS)
    args = parser.parse_args(argv)
    print('EXPERIMENTAL iOS 13.1 initial-subset build (no full coverage claimed)', flush=True)
    result = build(args.out, args.tbds)
    print(result)


if __name__ == '__main__':
    main()
