#!/usr/bin/env python3
"""Build the local, non-tracing iOS 16 UI compatibility library on macOS."""
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
from pathlib import Path
import os
import re
import struct
import subprocess
import sys
import tempfile

import compat_symbols
from apple_platform import target_platform
from macho import lib_leaf
from pack_symbols import package

ROOT = Path(__file__).resolve().parents[1]
SHIMS = ROOT / 'shims'
LOCAL = ROOT / 'local/takeover'
BASE = LOCAL / 'base'
BUNDLE = LOCAL / 'assets-local/Assets_Assets.bundle'
OPUS = Path(os.environ.get('ENCORE_OPUS_PREFIX', '/opt/homebrew/opt/opus')).resolve()
AUDIO_LINK = ['-Wl,-load_hidden,' + str(OPUS / 'lib/libopus.a'), '-framework', 'CoreMedia', '-framework', 'AVFoundation']
AVIF = ROOT / 'build/avif/out/lib'      # scripts/build_avif.sh, for iOS 15
AVIF_LINK = ['-Wl,-load_hidden,' + str(AVIF / n) for n in ('libavif.a', 'libdav1d.a')]
OUTPUT = ROOT / 'build/encorecompat.dylib'

# Keep link order identical between the legacy local build and the mobile build.
# Only the legacy build consumes objects from local/takeover/base.
OBJECTS = """
views.o aliases.o base/dts/dts.o base/dshim/attrs.o base/edinit/initwrapper.o
base/streamcompat/stream.o base/swiftui_shim/support/support.o base/swiftui_shim/swiftui.o
base/swiftui_shim/impl/bridge.o ext.o base/swiftui_ext/alias.o
base/lazystate/ls.o base/lazystate/alias.o resources.o glyphs.o
base/uishim/uikit_shim.o base/array_fix/array_fix.o base/array_fix/trampolines.o observation.o
base/synchronization/sync.o base/financekit/financekit.o base/foundation_shim/fs.o
base/conc/ai_next_thunk.o base/override/override.o base/marketplace/marketplace.o
base/dispatchshim/ds.o base/unitcurve/uc.o base/unitcurve/alias.o
base/staticarray/staticarray.o base/staticarray/helper.o base/arraybridge/bridge.o
base/arraybridge/helper.o coord.o base/coord/alias.o base/photosui/photosui.o
base/photosui/alias.o base/traitbridge/tb.o base/traitbridge/alias.o
base/envtrait/envtrait.o base/envtrait/tramp.o base/sui27/sui27.o base/sui27/alias2.o
base/transitions/tr.o base/transitions/alias.o base/placeholder/ph.o base/placeholder/alias.o
""".split()


REEXPORTS = ('Network', 'UIKit', 'CoreGraphics')


def link_objects(work, mobile):
    objects = [LOCAL / f if not mobile and f.startswith('base/') else work / f for f in OBJECTS]
    if mobile:
        # Mobile supplies its own implementations and uses the system PhotosUI types.
        replaced = {'override.o', 'sync.o', 'financekit.o', 'marketplace.o', 'ai_next_thunk.o'}
        generated = {work / 'base/uishim/uikit_shim.o': work / 'traits.o',
                     work / 'base/lazystate/ls.o': work / 'ls.o'}
        objects = [generated.get(o, o) for o in objects
                   if o.name not in replaced and o.parent.name != 'photosui']
    return objects + [work / 'version.o']


def missing_mobile_inputs(work=None):
    import build_baseline
    work = Path(work) if work else ROOT / 'build/mobile'
    swift = build_baseline.DESKTOP.keys() | build_baseline.CATALYST.keys()
    inputs = [build_baseline.SOURCE / 'dshim' / name for name in ('module.modulemap', 'shim.h')]
    for obj in link_objects(work, True):
        if work / 'base' in obj.parents:
            name = obj.relative_to(work / 'base').with_suffix('').as_posix()
            inputs.append(build_baseline.SOURCE / (name + ('.swift' if name in swift else '.s')))
    return [path.relative_to(ROOT) for path in inputs if not path.is_file()]


def compile_foundation(work, sdk, flags, desktop, run, ios15=False):
    if ios15:
        return compile_foundation_ios15(work, sdk, flags, desktop, run)
    # Foundation's Swift API newer than iOS 16 (Predicate and #Predicate, attributed and discrete format styles, sort
    # descriptors over key paths): the port EncoreModern16 uses, under Apple's mangled names (mobile/foundation.txt).
    sys.path.insert(0, str(ROOT / 'scripts/modern/foundation'))
    import build_foundation_seam as seam
    port = work / 'foundation.o'
    upstream = sorted(seam.generate_upstream().glob('*.swift'))
    run(seam.swift_flags(Path(sdk)) + ['-emit-object', *sorted(seam.SEAM_SOURCES.glob('*.swift')), *upstream, '-o', port])
    target_platform(port)
    wanted = (SHIMS / 'mobile/foundation.txt').read_text().split()
    text, aliased, _ = seam.make_aliases(port, wanted)
    (work / 'foundation-names.s').write_text(text)
    run(['clang', *desktop, '-c', 'foundation-names.s', '-o', 'foundation-names.o'])
    (work / 'foundation.unexport').write_text(
        '\n'.join(sorted(set(seam.nm_defined(port)) - set(wanted))) + '\n')
    # TipKit, which iOS 16 lacks altogether: the backport of scripts/build_tipkit.py against that same Predicate.
    run(seam.swift_flags(Path(sdk)) + ['-emit-module', '-emit-module-path', seam.MODULE + '.swiftmodule', *upstream,
                                       *[seam.SEAM_SOURCES / name for name in ('PredicateSupport.swift', 'PredicateCodableConfiguration.swift')]])
    tips = work / 'tips'
    tips.mkdir()
    for source in (SHIMS / 'tipkit').glob('*.swift'):
        (tips / source.name).write_text(source.read_text().replace('TipPredicates', seam.MODULE))
    run(flags + ['-I', work, '-suppress-warnings', '-Xfrontend', '-disable-availability-checking',
                             '-module-name', 'TipKit', '-emit-object', *sorted(tips.glob('*.swift')), '-o', 'tipkit.o'])
    target_platform(work / 'tipkit.o')
    # shims/subviews/Text.swift has its own String(_characters:), which goes through what iOS 16 has.
    run(['ld', '-r', '-arch', 'arm64', '-unexported_symbol', '_$sSS10FoundationE11_charactersSSAA16AttributedStringV13CharacterViewV_tcfC',
         port, '-o', 'foundation-unique.o'])
    return [work / 'foundation-unique.o', work / 'foundation-names.o', work / 'tipkit.o']


def foundation_since_ios15():
    def names(folder):
        return {n for leaf in ('Foundation.tbd', 'libswiftFoundation.dylib.tbd') for n in re.findall(r'_\$s[\w$]+', (folder / leaf).read_text())}
    ios15 = Path(os.environ.get('ENCORE_IOS15_TBDS', str(ROOT / 'build/ios15/19G71/tbds')))
    return names(ROOT / 'build/sdk131/ios16_tbds') - names(ios15)


def compile_foundation_ios15(work, sdk, flags, desktop, run):
    sys.path.insert(0, str(ROOT / 'scripts/modern/foundation'))
    import build_foundation_seam as seam
    port = work / 'foundation.o'
    upstream = sorted(seam.generate_upstream(ios15=True).glob('*.swift'))
    older = sorted((SHIMS / 'older15/foundation').glob('*.swift'))
    ab_source = SHIMS / 'older15/foundation/AttributeRunBoundaries16.swift'
    options_source = SHIMS / 'older15/foundation/LocalizationOptions16.swift'
    separately = {ab_source, options_source}
    run(seam.swift_flags(Path(sdk)) + ['-D', 'ENCORE_IOS15', '-emit-object',
                                      *sorted(seam.SEAM_SOURCES.glob('*.swift')),
                                      *(p for p in older if p not in separately), *upstream, '-o', port])
    target_platform(port)
    ab = work / 'foundation-ab.o'
    run(seam.swift_flags(Path(sdk)) + ['-D', 'ENCORE_IOS15', '-emit-object', ab_source, '-o', ab])
    target_platform(ab)
    import ios15_foundation16
    duration = work / 'foundation16.o'
    duration.write_bytes(ios15_foundation16.objects()[0].read_bytes())
    target_platform(duration)
    options = work / 'foundation-localization.o'
    run(seam.swift_flags(Path(sdk)) + ['-D', 'ENCORE_IOS15', '-emit-object', options_source, '-o', options])
    target_platform(options)
    # Also everything that Foundation got with iOS 16, for what is defined here.
    wanted = sorted(set((SHIMS / 'mobile/foundation.txt').read_text().split()) | foundation_since_ios15())
    here = {n for o in (port, ab, duration, options) for n in seam.nm_defined(o)}
    text, aliased, _ = seam.make_aliases(port, [n for n in wanted if n not in here])
    ab_text, _, _ = seam.make_aliases(ab, [n for n in wanted if n not in here])
    duration_text, _, _ = seam.make_aliases(duration, [n for n in wanted if n not in here])
    options_text, _, _ = seam.make_aliases(options, [n for n in wanted if n not in here])
    (work / 'foundation-names.s').write_text(text + ab_text + duration_text + options_text)
    run(['clang', *desktop, '-c', 'foundation-names.s', '-o', 'foundation-names.o'])
    defined = (set(seam.nm_defined(port)) | set(seam.nm_defined(ab))
               | set(seam.nm_defined(duration)) | set(seam.nm_defined(options)))
    (work / 'foundation.unexport').write_text('\n'.join(sorted(defined - set(wanted))) + '\n')
    run(seam.swift_flags(Path(sdk)) + ['-emit-module', '-emit-module-path', seam.MODULE + '.swiftmodule', *upstream,
                                       *[seam.SEAM_SOURCES / name for name in ('PredicateSupport.swift', 'PredicateCodableConfiguration.swift')]])
    tips = work / 'tips'
    tips.mkdir()
    for source in (SHIMS / 'tipkit').glob('*.swift'):
        (tips / source.name).write_text(source.read_text().replace('TipPredicates', seam.MODULE))
    run(flags + ['-I', work, '-suppress-warnings', '-Xfrontend', '-disable-availability-checking',
                             '-module-name', 'TipKit', '-emit-object', *sorted(tips.glob('*.swift')), '-o', 'tipkit.o'])
    target_platform(work / 'tipkit.o')
    run(['ld', '-r', '-arch', 'arm64', '-unexported_symbol', '_$sSS10FoundationE11_charactersSSAA16AttributedStringV13CharacterViewV_tcfC',
         port, '-o', 'foundation-unique.o'])
    descriptors = work / 'foundation-key-descriptors.o'
    run(['clang', *desktop, '-c', SHIMS / 'older15/foundation/AttributedStringKeyDescriptors.s', '-o', descriptors])
    return [work / 'foundation-unique.o', work / 'foundation-names.o', work / 'tipkit.o', descriptors, ab, duration, options]


def compile_swiftdata(work, common, catalyst, run):
    """SwiftData and its SwiftUI half, which iOS 16 lacks altogether, over Core Data (tests: shims/swiftdata/tests/run.sh)."""
    data = SHIMS / 'swiftdata'
    flags = common + catalyst + ['-suppress-warnings', '-Xfrontend', '-disable-availability-checking']
    run(flags + ['-enable-testing', '-module-name', 'SwiftData', '-emit-module', '-emit-module-path', 'SwiftData.swiftmodule',
                 '-emit-object', *sorted(data.glob('*.swift')), '-o', 'swiftdata.o'])
    run(flags + ['-I', work, '-module-name', '_SwiftData_SwiftUI', '-emit-object', *sorted((data / 'swiftui').glob('*.swift')),
                 '-o', 'swiftdata-ui.o'])
    objects = [work / 'swiftdata.o', work / 'swiftdata-ui.o']
    for obj in objects:
        target_platform(obj)
    return objects


IOS15_WEAK_IMPORTS = {
    '_$s7SwiftUI29UIViewControllerRepresentableP12sizeThatFits_06uiViewD07contextSo6CGSizeVSgAA08ProposedJ4SizeV_0cD4TypeQzAA0cdE7ContextVyxGtFTq',
    '_$s7SwiftUI14EnvironmentKeyP12_valuesEqualySb5ValueQz_AFtFZTq',
    '_$s7SwiftUI14EnvironmentKeyPAAE12_valuesEqualySb5ValueQz_AFtFZ',
    '_$s7SwiftUI14EnvironmentKeyPAASQ5ValueRpzrlE12_valuesEqualySbAE_AEtFZ',
    '_$s7SwiftUI14ToolbarContentP05_makeC07content6inputsAA01_C7OutputsVAA11_GraphValueVyxG_AA01_C6InputsVtFZTq',
    '_$s7SwiftUI14ToolbarContentPAAE05_makeC07content6inputsAA01_C7OutputsVAA11_GraphValueVyxG_AA01_C6InputsVtFZ',
    '_$s7SwiftUI19UIViewRepresentableP12sizeThatFits_6uiView7contextSo6CGSizeVSgAA08ProposedI4SizeV_0C4TypeQzAA0cD7ContextVyxGtFTq',
    '_$s7SwiftUI19UIViewRepresentablePAAE12sizeThatFits_6uiView7contextSo6CGSizeVSgAA08ProposedI4SizeV_0C4TypeQzAA0cD7ContextVyxGtF',
    '_$s7SwiftUI5ShapeP12sizeThatFitsySo6CGSizeVAA16ProposedViewSizeVFTq',
    '_$s7SwiftUI5ShapePAAE12sizeThatFitsySo6CGSizeVAA16ProposedViewSizeVF',
    '_$s5UIKit13UIContentViewP8supportsySbAA0B13Configuration_pFTq',
    '_$s5UIKit13UIContentViewPAAE8supportsySbAA0B13Configuration_pF',
}


def compile_all(work, *, mobile=False, diagnostics=(), ios15=False):
    sdk = Path(subprocess.check_output(['xcrun', '--show-sdk-path'], text=True).strip())
    ios = sdk / 'System/iOSSupport'
    frameworks = ios / 'System/Library/Frameworks'
    common = ['swiftc', '-sdk', sdk, '-O', '-whole-module-optimization', '-enable-library-evolution', '-parse-as-library']
    if mobile:
        common += ['-D', 'ENCORE_MOBILE']
        if ios15:
            common += ['-D', 'ENCORE_IOS15']
        common += ['-target-cpu', 'apple-a9', '-Xfrontend', '-disable-autolink-framework', '-Xfrontend', 'ActivityKit']
    catalyst = ['-target', 'arm64-apple-ios16.0-macabi', '-F', frameworks, '-I', ios / 'usr/include']
    desktop = ['-target', 'arm64-apple-macosx13.0']

    def run(args):
        subprocess.run(args, cwd=work, check=True)

    if mobile:      # independent of the rest: compiled alongside it
        import build_baseline
        import build_missing
        pool = ThreadPoolExecutor(4)
        baseline = pool.submit(build_baseline.compile_objects, work / 'base', sdk, ios15=ios15)
        newer_foundation = pool.submit(compile_foundation, work, sdk, common + catalyst, desktop, run, ios15=ios15)
        swiftdata = pool.submit(compile_swiftdata, work, common, catalyst, run)
        missing_api = pool.submit(build_missing.compile_objects, work, ios15=ios15)

    resources = SHIMS / 'resources'
    run(common + catalyst + ['-module-name', 'EncoreDTS', '-Xfrontend', '-module-abi-name',
                             '-Xfrontend', 'DeveloperToolsSupport', '-emit-module',
                             '-emit-module-path', 'EncoreDTS.swiftmodule', resources / 'dts.swift'])
    for module, files, obj in [
        ('Observation', (SHIMS / 'observation').glob('*.swift'), 'observation.o'),
        ('EncoreSwiftUIExt', [SHIMS / 'extensions/ext.swift'], 'ext.o'),
        ('EncoreCoord', [SHIMS / 'coordinate/coord.swift'], 'coord.o'),
        ('EncoreResources', resources.glob('*wrappers.swift'), 'resources.o'),
        ('EncoreViews', (SHIMS / 'subviews').glob('*.swift'), 'views.o')
    ]:
        flags = desktop if module == 'Observation' else catalyst
        run(common + flags + ['-I', work, '-module-name', module, '-emit-object', *sorted(files), '-o', obj])
        if module != 'Observation':
            target_platform(work / obj)

    if mobile:
        # Use each app's own asset catalog. No ChatGPT resources in this build.
        (work / 'glyphs.c').write_text('const void *encore_symbol(const char *s, long *len) { *len=0; return 0; }\n')
        mobile_swift = [path for path in sorted((SHIMS / 'mobile').glob('*.swift')) if not ios15 or path.name != 'Regex.swift']
        if ios15:
            run(common + catalyst + ['-module-name', 'EncoreIntents', '-emit-object', *mobile_swift, '-o', 'intents.o'])
        else:
            run(common + catalyst + ['-module-name', 'EncoreIntents', '-emit-object',
                                     *sorted((SHIMS / 'intents').glob('*.swift')), *mobile_swift,
                                     SHIMS / 'widgets/IntentConfiguration.swift', '-o', 'intents.o'])
        target_platform(work / 'intents.o')
    else:
        package(BUNDLE, work / 'glyphs.c')
    run(['clang', *desktop, '-O2', '-c', 'glyphs.c', '-o', 'glyphs.o'])
    if mobile:
        compat_symbols.keep_system_names(work / 'views.o')
    compat_symbols.resolve(SHIMS, BASE, work, mobile=mobile)
    if mobile:
        with (work / 'aliases.s').open('a') as aliases:
            for folder in (('mobile',) if ios15 else ('intents', 'mobile', 'widgets')):
                for pair in (SHIMS / folder / 'aliases.txt').read_text().splitlines():
                    if not pair.strip():
                        continue
                    target, source = pair.split()
                    aliases.write(f'\n.globl {target}\n.set {target}, {source}\n')
        # Use the same names for the exported aliases and extension-only weak bindings.
        if ios15:
            widget_names = [line for line in (SHIMS / 'widgets/weak.txt').read_text().splitlines()
                            if line.strip() and '_AppIntents_' not in line]
        else:
            widget_names = (SHIMS / 'widgets/aliases.txt').read_text().splitlines()
            widget_names.extend((SHIMS / 'widgets/weak.txt').read_text().splitlines())
        (work / 'WidgetBindings.inc').write_text(''.join(
            f'WIDGET_BINDING(widgetRef{i}, "{pair.split()[0]}")\n'
            for i, pair in enumerate(widget_names) if pair.strip()))
    run(['clang', *desktop, '-c', 'aliases.s', '-o', 'aliases.o'])
    run(['clang', *desktop, '-c', SHIMS / 'subviews/Version.s', '-o', 'version.o'])
    objects = link_objects(work, mobile)
    reexports = [f'-Wl,-reexport_library,{BASE}/rx/libswift{lib}.tbd' for lib in REEXPORTS] if not mobile else []
    install_name = '/usr/lib/encorecompat.dylib'
    if mobile:
        objects.append(work / 'intents.o')
        traits = SHIMS / 'trait-storage'
        run(common + desktop + ['-module-name', 'UIKit', '-import-objc-header', traits / 'Traits.h',
                                '-emit-object', traits / 'Traits.swift', '-o', 'traits.o'])
        run(common + catalyst + ['-module-name', 'EncoreLazyState', '-emit-object',
                                 SHIMS / 'lazystate/LazyState.swift', '-o', 'ls.o'])
        target_platform(work / 'ls.o')
        run(common + desktop + ['-module-name', 'EncoreWidgets', '-emit-object',
                                SHIMS / 'widgets/Widgets.swift', '-o', 'widgets.o'])
        objects.append(work / 'widgets.o')
        run(common + desktop + ['-module-name', 'WidgetKit', '-emit-object',
                                SHIMS / 'controls/ControlCenter.swift', '-o', 'controls.o'])
        run(common + desktop + ['-module-name', 'EncorePlacement', '-Xfrontend', '-module-abi-name',
                                '-Xfrontend', 'WidgetKit', '-emit-object', SHIMS / 'widgets/Configuration.swift',
                                SHIMS / 'widgets/Placement.swift', '-o', 'placement.o'])
        objects.append(work / 'placement.o')
        run(common + desktop + ['-module-name', 'EncoreWidgetControls', '-Xfrontend', '-module-abi-name',
                                '-Xfrontend', 'SwiftUI', '-emit-object', SHIMS / 'widgets/ControlWidget.swift',
                                '-o', 'widget-controls.o'])
        objects.append(work / 'widget-controls.o')
        if not ios15:
            run(common + desktop + ['-module-name', 'EncoreIntentButton', '-Xfrontend', '-module-abi-name',
                                    '-Xfrontend', '_AppIntents_SwiftUI', '-emit-object', SHIMS / 'widgets/IntentButton.swift',
                                    '-o', 'intent-button.o'])
            objects.append(work / 'intent-button.o')
        objects.append(work / 'controls.o')
        run(common + catalyst + ['-Xfrontend', '-disable-autolink-frameworks', '-module-name', 'CoreLocationSeam',
                                 '-module-abi-name', 'CoreLocation', '-emit-object',
                                 '-import-objc-header', ROOT / 'shims/location/LocationSessions.h', ROOT / 'shims/location/LocationSessions.swift', ROOT / 'shims/location/Monitor.swift', '-o', 'location.o'])
        target_platform(work / 'location.o')
        objects.append(work / 'location.o')
        run(common + desktop + ['-module-name', 'FinanceKit', '-emit-object',
                                SHIMS / 'finance/FinanceStore.swift', '-o', 'finance.o'])
        objects.append(work / 'finance.o')
        run(common + desktop + ['-module-name', 'MarketplaceKit', '-emit-object',
                                SHIMS / 'marketplace/AppDistributor.swift', '-o', 'marketplace.o'])
        objects.append(work / 'marketplace.o')
        run(common + catalyst + ['-module-name', 'WorkoutKit', '-Xfrontend', '-disable-autolink-framework', '-Xfrontend', 'HealthKit',
                                 '-emit-object', SHIMS / 'workoutkit/WorkoutKit.swift', '-o', 'workoutkit.o'])
        target_platform(work / 'workoutkit.o')
        objects.append(work / 'workoutkit.o')
        objects.extend(newer_foundation.result())
        objects.extend(swiftdata.result())
        objects.extend(sorted((SHIMS / 'mobile').glob('*.c')))
        objects.append(SHIMS / 'modern/runtime/Availability.c')   # `#available` for widget extensions (rewrite_app.py)
        mobile_sources = sorted((SHIMS / 'mobile').glob('*.m'))
        if not ios15:
            import grok_web
            grok_web.write_header(work)
            mobile_sources.append(grok_web.GROK / 'GrokWeb.m')
        for source in mobile_sources:
            obj = work / (source.stem + '.o')
            extra = ['-iquote', work] if source.name == 'GrokWeb.m' else []
            if mobile and not ios15 and source.name == 'OSVersion.m':
                extra.extend(['-DENCORE_SURGE_NE1=1', '-DENCORE_SURGE_NE2=1'])
            run(['clang', *catalyst, '-isysroot', sdk, '-mcpu=apple-a9', '-fobjc-arc', '-fblocks',
                 '-I', OPUS / 'include', *extra, '-O2', '-Wno-deprecated-declarations', '-c', source, '-o', obj])
            target_platform(obj)
            objects.append(obj)
        for source in sorted((SHIMS / 'mobile').glob('*.cpp')):
            obj = work / (source.stem + '.o')
            run(['clang++', *catalyst, '-isysroot', sdk, '-mcpu=apple-a9', '-std=c++17', '-O2', '-fvisibility=hidden',
                 '-fvisibility-inlines-hidden', '-c', source, '-o', obj])
            target_platform(obj)
            objects.append(obj)
        for source in sorted((SHIMS / 'mobile').glob('*.s')):
            obj = work / (source.stem + '.o')
            run(['clang', *desktop, '-c', source, '-o', obj])
            objects.append(obj)
        baseline.result()
        objects.extend(diagnostics)
        if mobile:
            missing = missing_api.result()
            # The local baseline has empty stand-ins for part of the keyframe and phase animators, of the animations and
            # transactions with a body, and of UIKit gestures. Mixed with the real ones from shims/missing they do not conform
            # to each other's protocols, and the first use ends the app.
            real = {n for o in missing if o.suffix == '.o' for n in build_missing.defined(o)
                    if re.search('[kK]eyframe|[pP]haseAnimator|9animation_4body|11transaction_4body|22PlaceholderContentView|GestureRecognizerRepresentable|23UIGestureRecognizerType|^_[$]s7Symbols|22ContentUnavailableView|UnavailableContent', n)}
            objects = build_missing.hide(objects, real, work)
            if ios15:       # whole frameworks (inert_module.py): what other parts have of them, for an iOS that lacks a few names, steps back
                import inert_module
                parts = [o for o in missing if Path(o).name in ['inert-%s.o' % m for m in inert_module.YIELD]]
                whole = [o for o in missing if Path(o).name.startswith('inert-') and o not in parts]
                names = set().union(*(build_missing.defined(o) for o in whole))
                others = [o for o in missing if o not in whole and o not in parts]
                (work / 'apart').mkdir()
                objects, missing = build_missing.hide(objects, names, work), whole + build_missing.hide(others, names, work / 'apart')
                # Of a framework that iOS 15 has in part, what is written by hand goes first, and a type is never made of both.
                have = set().union(*(build_missing.defined(o) for o in [*objects, *missing] if str(o).endswith('.o')))
                # Nor is anything that iOS 15 has: the rest of the library would find the empty one here instead of the system's.
                have |= build_missing.swift_names(os.environ.get('ENCORE_IOS15_TBDS', ROOT / 'build/ios15/19G71/tbds'))
                for o in parts:
                    name = Path(o).stem[len('inert-'):]
                    module = '_$s%d%s' % (len(name), name)
                    (work / ('part-' + name)).mkdir()
                    types = tuple({n[:-2] for n in have if n.startswith(module) and n.endswith(('Mn', 'Mp')) and n[:-2] + n[-2:] in build_missing.defined(o)})
                    missing += build_missing.hide([o], {n for n in build_missing.defined(o) if n in have or types and n.startswith(types)}, work / ('part-' + name))
            taken = set().union(*(build_missing.defined(o) for o in objects if str(o).endswith('.o')))
            objects.extend(build_missing.without_duplicates(missing, taken, work))
            objects.extend(build_missing.name_the_rest(objects, work, os.environ.get('ENCORE_IOS15_TBDS', ROOT / 'build/ios15/19G71/tbds') if ios15 else None))
        (work / 'stubs.s').write_text('.text\n')
        install_name = '/usr/lib/EncoreApps16.dylib'
        # The host SDK cannot resolve the device-only framework symbols in
        # these objects. Bind against the actual iOS 16 declarations so this
        # library also loads for a client that hasn't imported SwiftUI yet.
        declarations = Path(os.environ.get('ENCORE_IOS16_TBDS', str(Path(__file__).resolve().parent.parent / 'build/sdk131/ios16_tbds'))).resolve()
        for framework in ('SwiftUI', 'UIKit', 'WidgetKit', 'StoreKit', 'libswiftNetwork.dylib', 'libswiftUIKit.dylib'):
            name = framework + '.tbd'
            source = (declarations / name).read_text()
            swift = framework.endswith('.dylib')
            path = ('/usr/lib/swift/' + framework if swift else
                    f'/System/Library/Frameworks/{framework}.framework/{framework}')
            if f"'{path}'" not in source or 'arm64-ios' not in source:
                raise ValueError(f'Expected an iOS 16 declaration for {framework}')
            declaration = work / name
            declaration.write_text(source.replace('arm64-ios', 'arm64-macos'))
            if swift:
                reexports.append(f'-Wl,-reexport_library,{declaration}')
            else:
                objects.append(declaration)
        stubs = None
        extra_frameworks = []
        if ios15:
            import ios15_foundation
            ios15_tbds = Path(os.environ.get('ENCORE_IOS15_TBDS', str(ROOT / 'build/ios15/19G71/tbds'))).resolve()
            stubs = ios15_foundation.prepare_link_stubs(work, ios15_tbds, declarations)
        for overlay in ('CoreGraphics', 'HealthKit', 'PhotosUI'):
            decl = work / f'libswift{overlay}.tbd'
            symbols = ['_encore_reexport_dummy']
            if overlay == 'CoreGraphics' and stubs:
                symbols = sorted(set(symbols) | stubs['moved_coregraphics'])
            entries = ', '.join("'%s'" % name for name in symbols)
            decl.write_text(f"""--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: '/usr/lib/swift/libswift{overlay}.dylib'
current-version: 1.0.0
exports:
  - targets: [ arm64-macos ]
    symbols: [ {entries} ]
...
""")
            reexports.append(f'-Wl,-reexport_library,{decl}')
    if mobile and stubs:
        objects.extend(stubs['libraries'])
        extra_frameworks = ['-F', str(stubs['frameworks'])]
    if mobile:
        compat_symbols.check_system_names()
    link_extra = [*AUDIO_LINK, *(AVIF_LINK if ios15 else ()), '-licucore', '-lc++', '-I', work, '-DENCORE_WIDGET_BINDINGS'] + (['-DENCORE_IOS15'] if ios15 else []) if mobile else []
    if mobile and not ios15:
        link_extra.append('-DENCORE_SURGE_NE2=1')
    run(['clang', '-target', 'arm64-apple-macosx14.0', '-mcpu=apple-a9', '-isysroot', sdk, *extra_frameworks, '-F', frameworks,
         '-dynamiclib', '-install_name', install_name,
         '-Wl,-undefined,dynamic_lookup', '-Wl,-not_for_dyld_shared_cache', *reexports,
         *(['-Wl,-unexported_symbols_list,foundation.unexport'] if mobile else []),
         '-o', 'compat.dylib', SHIMS / 'runtime/compat.c', SHIMS / 'subviews/Traits.c', 'stubs.s',
         *objects, *link_extra, '-L' + str(sdk / 'usr/lib/swift'), '-lswiftCore', '-lswiftDispatch', '-lswift_Concurrency'])
    result = work / 'compat.dylib'
    target_platform(result, device=True, minimum=0x0f0000 if (mobile and ios15) else None)
    if mobile and ios15:
        import macho
        macho.weaken_imports(result, IOS15_WEAK_IMPORTS)
    if mobile:
        # Non-lazy weakening cannot fix lazy calls under RTLD_NOW. Require
        # named providers for every mandatory reference in the mobile build.
        imports = subprocess.check_output(['nm', '-m', result], text=True)
        flat = [line.strip() for line in imports.splitlines()
                if '(undefined)' in line and '(dynamically looked up)' in line
                and 'weak external' not in line]
        if flat:
            raise ValueError('Unbound mandatory mobile imports: ' + repr(flat))
        # iOS 16.0 has it as a private framework: its names come from the one the app loaded (encore_present_path in the patcher).
        if '(from ActivityKit)' in imports:
            raise ValueError('ActivityKit is bound to its public path, which iOS 16.0 does not have')
        # The first and the last iOS 15: scripts/ios15_baseline.sh 19A346 makes the list of 15.0.
        folders = {'iOS 15.0': ROOT / 'build/ios15/19A346/tbds', 'iOS 15.6': Path(os.environ.get('ENCORE_IOS15_TBDS', str(ROOT / 'build/ios15/19G71/tbds'))).resolve()} if ios15 \
            else {'iOS 16': ROOT / 'build/sdk131/ios16_tbds'}
        for system, folder in folders.items():
            absent = absent_imports(imports, folder=folder, binary=result)
            if absent:
                raise ValueError(system + ' does not have: ' + repr(absent))
    weaken_flat_imports(result)
    run(['codesign', '-f', '-s', '-', result])
    run(['codesign', '-v', result])
    return result


_provider_files = {}


def _provider_leaf(install_name):
    base = install_name.rsplit('/', 1)[-1]
    if base.endswith('.dylib'):
        base = base[:-6]
        if '.' in base:
            base = base.split('.', 1)[0]
    return base


def provider_declarations(folder, library):
    """All .tbd files for an nm provider name (versioned /usr/lib names included)."""
    folder = Path(folder)
    key = str(folder)
    if key not in _provider_files:
        index = {}
        for path in sorted(folder.glob('*.tbd')):
            text = path.read_text(errors='ignore')
            match = re.search(r"install-name:\s*'([^']+)'", text)
            leaf = _provider_leaf(match.group(1) if match else path.name[:-4])
            index.setdefault(leaf, []).append(path)
        _provider_files[key] = index
    return _provider_files[key].get(library, [])


def provider_declaration(folder, library):
    """The first .tbd for an nm provider name, or None."""
    files = provider_declarations(folder, library)
    return files[0] if files else None


def reexported_libraries(binary):
    """Install names of libraries a thin arm64 dylib re-exports."""
    data = Path(binary).read_bytes()
    if len(data) < 32 or struct.unpack_from('<I', data, 0)[0] != 0xfeedfacf:
        return []
    ncmds = struct.unpack_from('<I', data, 16)[0]
    off, paths = 32, []
    for _ in range(ncmds):
        cmd, size = struct.unpack_from('<II', data, off)
        if cmd == 0x8000001F:  # LC_REEXPORT_DYLIB
            start = off + struct.unpack_from('<I', data, off + 8)[0]
            end = data.index(b'\0', start, off + size)
            paths.append(data[start:end].decode())
        off += size
    return paths


def absent_imports(listing, folder=ROOT / 'build/sdk131/ios16_tbds', binary=None):
    """Mandatory imports that the host does not have in the library they are bound to. One of them keeps every app from launching."""
    names = {}

    def exported(library):
        if library not in names:
            files = provider_declarations(folder, library)
            names[library] = set()      # libraries can re-export each other
            for file in files:
                text = file.read_text(errors='ignore')
                names[library] = names[library] | set(re.findall(r'[\w$.]+', text))
                for listed in re.findall(r'reexported-libraries:.*?libraries:\s*\[(.*?)\]', text, re.S):
                    for path in re.findall(r"'([^']+)'", listed):
                        names[library] = names[library] | exported(Path(path).name.replace('.dylib', '') if not path.endswith('.dylib') else Path(path).stem)
        return names[library]
    missing = ['%s (%s)' % (name, library) for name, library in re.findall(r'\(undefined\) external (\S+) \(from ([^)]*)\)', listing)
               if exported(library) and name not in exported(library) and name.replace('_OBJC_CLASS_$_', '') not in exported(library)
               and name.replace('_OBJC_METACLASS_$_', '') not in exported(library)]
    if binary:
        # Ordinal-zero imports resolve through the dylib's own exports and re-exports.
        available = set()
        for path in reexported_libraries(binary):
            available |= exported(lib_leaf(path))
        for name in re.findall(r'^\s*\(undefined\) external (\S+)\s*$', listing, re.M):
            if name in available or name.replace('_OBJC_CLASS_$_', '') in available or name.replace('_OBJC_METACLASS_$_', '') in available:
                continue
            missing.append('%s (%s)' % (name, lib_leaf(binary)))
    return missing


def weaken_flat_imports(path):
    """Mark every flat-namespace (dynamic_lookup) non-lazy bind weak.

    The compat library references some optional framework symbols through
    -undefined dynamic_lookup. A process that never loads that framework must still be able
    to load the library; only code paths of apps that use the framework touch those slots."""
    import struct
    data = bytearray(Path(path).read_bytes())
    ncmds = struct.unpack_from('<I', data, 16)[0]
    off, info = 32, None
    for _ in range(ncmds):
        cmd, size = struct.unpack_from('<II', data, off)
        if cmd in (0x22, 0x80000022):
            info = struct.unpack_from('<10I', data, off + 8)
        off += size
    if not info:
        return 0
    bind_off, bind_size = info[2], info[3]
    p, end, flat, changed = bind_off, bind_off + bind_size, False, 0

    def uleb(q):
        while data[q] & 0x80:
            q += 1
        return q + 1
    while p < end:
        b = data[p]
        op, imm = b & 0xF0, b & 0x0F
        p += 1
        if op == 0x10:
            flat = False
        elif op == 0x20:
            flat = False
            p = uleb(p)
        elif op == 0x30:
            flat = imm == 0x0E
        elif op == 0x40:
            if flat and not imm & 1:
                data[p - 1] = b | 1
                changed += 1
            while data[p]:
                p += 1
            p += 1
        elif op in (0x60, 0x70, 0x80, 0xA0):
            p = uleb(p)
        elif op == 0xC0:
            p = uleb(uleb(p))
    Path(path).write_bytes(bytes(data))
    return changed


def validate(result):
    required = {
        '_$s7SwiftUI18SubviewsCollectionVAA4ViewAAMc',
        '_$s7EncoreX7SectionVMa',
        '_$s7SwiftUI24ZoomNavigationTransitionVMa',
        '_$s7SwiftUI14ScrollGeometryVMa',
        '_$s7SwiftUI4ViewPAAE16onGeometryChange3for2of6actionQrqd__m_qd__AA0E5ProxyVcyqd___qd__tctSQRd__lFQOMQ',
        '_$s7SwiftUI4ViewPAAE22onScrollGeometryChange3for2of6actionQrqd__m_qd__AA0eF0Vcyqd___qd__tctSQRd__lFQOMQ',
        '_$s7SwiftUI17_ShapeSubtractionVMn',
        '_$s7Symbols19SymbolEffectOptionsVMa',
        '_$s7SwiftUI4ViewPAAE10searchable4text11isPresented9placement6promptQrAA7BindingVySSG_AJySbGAA20SearchFieldPlacementVAA4TextVSgtFQOMQ',
        '_$s7SwiftUI4ViewPAAE14scrollPosition2id6anchorQrAA7BindingVyqd__SgG_AA9UnitPointVSgtSHRd__lFQOMQ',
        '_$s7SwiftUI24SearchUnavailableContentV5LabelVMn',
        '_encore_quote_changed', '_encore_symbol', '_encore_observation_changed', '_encore_row_actions_changed',
    }
    stubs = set(re.findall(r'^\.globl (.+)$', (result.parent / 'stubs.s').read_text(), re.MULTILINE))
    exports = set(subprocess.check_output(['nm', '-gjU', result], text=True).splitlines())
    missing = required - (exports - stubs)
    if missing:
        raise ValueError(f'Unresolved compatibility functions: {sorted(missing)}')
    data = result.read_bytes()
    for token in (b'/private/var/tmp/', b'/tmp/encorecompat', b'RESTORE CHECK', b'OPENED ROW', b'MUT ', b'ROW flags ', b'RECONFIG ', b'REFIT ', b'GALLERY ', b'ACTION MODEL ', b'FOOT SwiftUI', b'HOST true'):
        if token in data:
            raise ValueError(f'Unexpected tracing code: {token!r}')


if __name__ == '__main__':
    if not (BASE / 'encorecompat/stubs.s').is_file() or not (BUNDLE / 'Assets.car').is_file():
        raise SystemExit(f'Missing local baseline or symbol bundle under {LOCAL}')
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=OUTPUT.parent) as folder:
        result = compile_all(Path(folder))
        validate(result)
        result.replace(OUTPUT)
    print(sha256(OUTPUT.read_bytes()).hexdigest(), OUTPUT)
