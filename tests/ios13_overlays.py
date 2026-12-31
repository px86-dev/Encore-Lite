#!/usr/bin/env python3
"""Exercise Foundation on macOS and compare a separately compiled iOS client with the shim."""
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts'))
import check_lite_ios13 as audit
import ios13_diff


def run(*args):
    subprocess.run(args, cwd=ROOT, check=True, timeout=90)


def main():
    tests = ROOT / 'tests/ios13'
    shims = ROOT / 'shims/older13'
    with tempfile.TemporaryDirectory() as tmp:
        exe = Path(tmp) / 'check'
        for test in sorted(tests.glob('*Check*.swift')):
            sources = ([shims / 'runtime/Smoke.swift'] if test.stem == 'SmokeCheck'
                       else sorted((shims / 'foundation').glob('*.swift')))
            run('xcrun', 'swiftc', '-swift-version', '5', '-parse-as-library',
                '-enable-library-evolution', '-module-name', 'Encore13', *sources, test, '-o', exe)
            run(exe)

        # Import the probe's own module rather than the host's UTType.
        obj = Path(tmp) / 'Types.o'
        run('xcrun', 'swiftc', '-swift-version', '5', '-module-name', 'EncoreTypes13',
            '-emit-module', '-emit-module-path', Path(tmp) / 'EncoreTypes13.swiftmodule',
            '-parse-as-library', '-emit-object', shims / 'types/UTType.swift', '-o', obj)
        run('xcrun', 'swiftc', '-parse-as-library', '-I', tmp, tests / 'TypesProbe.swift', obj, '-o', exe)
        run(exe)

        obj = Path(tmp) / 'Context.o'
        run('xcrun', 'swiftc', '-swift-version', '5', '-module-name', 'EncoreData13',
            '-emit-module', '-emit-module-path', Path(tmp) / 'EncoreData13.swiftmodule',
            '-parse-as-library', '-emit-object', shims / 'coredata/Context.swift', '-o', obj)
        run('xcrun', 'swiftc', '-parse-as-library', '-I', tmp, tests / 'ContextProbe.swift', obj, '-o', exe)
        run(exe)

        run('xcrun', 'clang', '-fobjc-arc', '-fblocks', '-framework', 'Foundation',
            shims / 'frameworks/ATTrackingManager.m', tests / 'AttTrackingProbe.m', '-o', exe)
        run(exe)

        run('xcrun', 'clang', '-Wall', '-Wextra', '-Werror', '-framework', 'Foundation',
            shims / 'runtime/RuntimeCompat.c', tests / 'RuntimeCompatProbe.c', '-o', exe)
        run(exe)

        sdk = subprocess.check_output(['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'], text=True).strip()
        obj = Path(tmp) / 'client.o'
        run('xcrun', 'swiftc', '-sdk', sdk, '-target', 'arm64-apple-ios15.0', '-swift-version', '5',
            '-parse-as-library', '-emit-object', tests / 'OverlayClient.swift', '-o', obj)
        names = set(subprocess.check_output(['xcrun', 'nm', '-ju', obj], text=True).split())
        host = audit.normalize_exports(ios13_diff.load_folder(audit.TBDS))
        modules = ('SwiftUI', 'Foundation', 'StoreKit', 'CoreData', 'UniformTypeIdentifiers', '_MapKit_SwiftUI')
        needed = {name for name in names if name.startswith('_$s') and any(m in name for m in modules)}
        for provider in (*modules, 'libswiftFoundation', 'libswiftCoreData', 'libswiftUniformTypeIdentifiers'):
            needed.difference_update(host.get(provider, ()))
        for module in modules:
            if not any(module in name for name in needed):
                raise SystemExit('Expected client imports from ' + module)
        exports = audit.read_exports(audit.OUT / audit.MAIN_NAME)
        missing = needed - exports
        if missing:
            raise SystemExit('Unmatched client imports: ' + ', '.join(sorted(missing)))
        required = {
            '_swift_getTypeByMangledNameInContextInMetadataState',
            '_swift_coroFrameAlloc',
            '_swift_willThrowTypedImpl',
            '_swift_stdlib_isStackAllocationSafe',
            '_OBJC_CLASS_$_ATTrackingManager',
            '_$s7SwiftUI14EnvironmentKeyPAAE12_valuesEqualySb5ValueQz_AFtFZ',
            '_$s7SwiftUI14EnvironmentKeyPAASQ5ValueRpzrlE12_valuesEqualySbAE_AEtFZ',
            '_$s7SwiftUI15DynamicPropertyPAAE18_propertyBehaviorss6UInt32VvgZ',
            '_$s7SwiftUI4ViewPAAE10searchable4text9placement6prompt11suggestionsQrAA7BindingVySSG_AA20SearchFieldPlacementVAA18LocalizedStringKeyVqd__yXEtAaBRd__lF',
            '_$s7SwiftUI4ViewPAAE10searchable4text9placement6prompt11suggestionsQrAA7BindingVySSG_AA20SearchFieldPlacementVAA4TextVSgqd__yXEtAaBRd__lF',
            '_$s7SwiftUI4ViewPAAE10searchable4text9placement6prompt11suggestionsQrAA7BindingVySSG_AA20SearchFieldPlacementVqd_0_qd__yXEtAaBRd__SyRd_0_r0_lF',
            '_$s7SwiftUI14InsetListStyleVAA0dE0AAWP',
            '_$s7SwiftUI16PageTabViewStyleVAA0deF0AAWP',
            '_$s7SwiftUI30_SafeAreaRegionsIgnoringLayoutVAA12ViewModifierAAWP',
            '_$s7SwiftUI10FocusStateVACySbGycSbRszrlufC',
            '_$s7SwiftUI10AppStorageV12wrappedValue_5storeACySbGSb_SSSo14NSUserDefaultsCSgtcSbRszlufC',
            '_$s7SwiftUI17EnvironmentValuesV14listRowSpacing12CoreGraphics7CGFloatVSgvg',
            '_$s7SwiftUI17EnvironmentValuesV8textCaseAA4TextV0F0OSgvg',
            '_$s7SwiftUI11ControlSizeO5largeyA2CmFWC',
            '_$s7SwiftUI4FontV9TextStyleO6title2yA2EmFWC',
            '_$s7SwiftUI10ShapeStyleP6_apply2toyAA01_cd1_C0Vz_tFTq',
            '_$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV04FontB0ON',
            '_$s7Combine14AsyncPublisherV8IteratorV4next6OutputQzSgyYaF',
            '_$s2os6LoggerV9subsystem8categoryACSS_SStcfC',
            '_$s8Dispatch0A8WorkItemC5flags5blockAcA0abC5FlagsV_yyXBtcfc',
            '_$s9CryptoKit4P256O7SigningO9PublicKeyV17derRepresentation10Foundation4DataVvg',
            '_$s12AVFoundation22AVPartialAsyncPropertyCAASo7AVAssetCRbzlE8durationAA07AVAsyncD0CyxSo6CMTimeaGvgZ',
        }
        missing = required - exports
        if missing:
            raise SystemExit('Missing runtime compatibility exports: ' + ', '.join(sorted(missing)))
        print(f'{len(needed)} overlay client imports matched')


if __name__ == '__main__':
    main()
