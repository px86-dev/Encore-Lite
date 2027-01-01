#!/usr/bin/env python3
"""Build EncoreApps17.dylib: what apps for iOS 18 need and iOS 17.0 lacks, and nothing iOS 17.0 has.

  build_compat.py VERSION [WANTED]        VERSION: 17.0, 17.1 ... as given to reference.py, which has to have read that system
                                          WANTED: names some app lacks, one per line, to report which of them are covered

A name is exported if the current SDK has it and iOS 17.0 has not (build/ios17/sdk.txt and ref/VERSION/have.txt), or if it is in FORCED. A source that
declares a type iOS 17.0 has would give that type twice: DEDUPED ones lose the declaration (without_dups.py), others stop the build.
"""
import hashlib, json, re, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent.parent / 'scripts')]
import compat_symbols
import mac_sdk
from without_dups import without_dups
from salvage import salvage, type_names

ROOT = Path(__file__).resolve().parent.parent.parent
VERSION = sys.argv[1]
REF = ROOT / 'build/ios17/ref' / VERSION
SHIMS, OUT = ROOT / 'shims', REF / 'compat'
SWIFT_SOURCES = ROOT / 'build/modern/swiftrt/swift-6.4.2/stdlib/public/core'
TARGET = mac_sdk.target('17.0')
SWIFT = ['xcrun', 'swiftc', *mac_sdk.SWIFT, '-target', TARGET, '-O', '-wmo', '-enable-library-evolution', '-parse-as-library', '-suppress-warnings',
         '-Xfrontend', '-disable-availability-checking', '-Xfrontend', '-disable-autolink-frameworks', '-Xfrontend',
         '-disable-cross-import-overlays']
CLANG = ['clang', '-target', TARGET, *mac_sdk.CLANG, '-O2', '-w', '-DENCORE_SYSTEM=17']
# name, sources, ABI module name (None: the names are given in the source), more flags
MODULES = [
    ('EncoreConcurrency', ['subviews/Concurrency.swift'], None, []),
    ('EncoreAsyncDefault', ['mobile/AsyncIteratorNext.swift'], None, []),
    ('EncoreAsyncNext', ['missing/runtime/AsyncNext.swift'], None, []),
    ('EncoreContinuations', ['mobile/Continuations.swift'], None, []),
    ('EncoreLockFlags', ['missing/runtime/LockFlags.swift'], 'os', []),
    ('EncoreCodable128', ['missing/runtime/CodableInt128.swift'], 'Swift', []),
    ('EncoreCurrency', ['missing/runtime/CurrencyNotation.swift'], None, []),
    ('EncoreTaskExecutors', ['missing/runtime/TaskExecutors.swift'], 'Swift', ['-Xfrontend', '-enable-builtin-module']),
    ('EncoreVDSP', ['missing/runtime/VDSPStatistics.swift'], None, []),
    ('MarketplaceKit', ['marketplace/AppDistributor.swift'], None, []),
    ('ContactProvider', ['contact-provider/Availability.swift', '../tweak/ios17/compat/Contacts17.swift'], None, []),
    ('ImagePlayground', ['image-playground/Availability.swift'], None, []),
    ('EncoreControls', ['controls/ControlCenter.swift'], 'WidgetKit', []),
    ('E17Controls', ['../tweak/ios17/compat/Controls17.swift', '../tweak/ios17/compat/Window17.swift'], 'SwiftUI', []),
    ('E17Scroll', ['../tweak/ios17/compat/Scroll17.swift'], None, []),
    ('E17DiscreteFormat', ['../tweak/ios17/compat/DiscreteFormat17.swift'], 'Foundation', []),
    ('EncoreMobileModifiers', ['subviews/MobileModifiers.swift'], 'SwiftUI', ['-DENCORE_MOBILE']),
    ('EncoreWidgetKitMissing', ['missing/swiftui/Controls.swift', '../tweak/ios17/compat/Widgets17.swift'], 'WidgetKit', []),
    ('EncoreWidgetsMore', ['widgets/Widgets.swift'], 'WidgetKit', []),
    ('EncorePasskeys', ['missing/frameworks/Passkeys.swift'], 'AuthenticationServices', []),
    ('EncoreIntents', ['mobile/StoreKitTransactions.swift'], None, []),
    ('EncoreStoreAdditions', ['missing/uikit/StoreKitAdditions.swift'], None, []),
    ('EncoreTraits17', ['../tweak/ios17/compat/Traits17.swift', '../tweak/ios17/compat/TabTrait26.swift'], 'UIKit', []),
    ('EncoreLockedCamera', ['../tweak/ios17/compat/LockedCamera17.swift'], 'LockedCameraCapture', []),
    ('EncoreParameterDefaults', ['intents/ParameterDefaults.swift'], None, []),
    ('EncoreParameters', ['intents/Parameters.swift'], None, []),
    ('EncoreIntentFiles', ['intents/Files.swift'], None, []),
    ('EncoreIntentDisplay', ['intents/Display.swift'], None, []),
    ('EncoreShortcuts', ['intents/Shortcuts.swift'], None, []),
    ('EncoreAppIntentsAdditions', ['missing/frameworks/AppIntents.swift'], 'AppIntents', []),
    ('EncoreAppShortcuts', ['missing/frameworks/AppShortcuts.swift'], 'AppIntents', []),
    ('EncoreCameraCapture', ['missing/frameworks/CameraCapture.swift'], '_AVKit_SwiftUI', []),
    ('EncoreGameControllerEvents', ['missing/frameworks/GameControllerEvents.swift'], '_GameController_SwiftUI', []),
    ('EncoreLockedCamera', ['missing/frameworks/LockedCamera.swift'], 'LockedCameraCapture', []),
    ('EncoreExportStates', ['missing/frameworks/ExportStates.swift'], 'AVFoundation', []),
    ('EncoreTranslationSeam', ['missing/frameworks/Translation.swift'], 'Translation', []),
    ('EncoreFoundationMore', ['missing/frameworks/FoundationMore.swift'], 'Foundation', []),
    ('EncoreAccessibility', ['missing/small/Accessibility.swift'], 'Accessibility', []),
    ('EncoreAccessibilityMore', ['mobile/Accessibility.swift'], None, []),
    ('EncoreDirections', ['missing/small/Directions.swift'], 'SwiftUI', []),
    ('EncoreToolPicker', ['missing/small/ToolPicker.swift'], 'PencilKit', []),
    ('EncoreIntentControls', ['missing/swiftui/IntentControls.swift'], '_AppIntents_SwiftUI', []),
    ('EncoreUIKitMore', ['missing/uikit/UIKitMore.swift'], 'UIKit', []),
    ('EncoreUIKitOverlay', ['missing/uikit/UIKitOverlay.swift'], None, []),
    ('EncorePassKit', ['missing/uikit/PassKitAdditions.swift'], 'PassKit', ['-import-objc-header', str(SHIMS / 'missing/uikit/PassKitSeam.h')]),
    ('CoreGraphics', ['missing/runtime/CGSizeHashable.swift'], None, ['-Xfrontend', '-import-underlying-module']),
    ('Synchronization', ['synchronization/Atomic.swift', 'synchronization/Mutex.swift', 'synchronization/Representations.swift', 'synchronization/MoreRepresentations.swift',
                         'missing/runtime/AtomicInt.swift'], None, [f for n in ('StaticExclusiveOnly', 'RawLayout', 'BuiltinModule') for f in ('-enable-experimental-feature', n)]),
    ('EncoreTaskGroups', ['mobile/TaskGroups.swift'], None, ['-DENCORE_MOBILE']),
    ('EncoreTaskLocals', ['mobile/TaskLocals.swift'], None, []),
    ('EncoreSymbolImages', ['mobile/SymbolImages.swift'], None, []),
    ('EncoreExecutorDefaults', ['missing/runtime/ExecutorDefaults.swift'], 'Swift', []),
    ('EncoreActivityKit', ['mobile/ActivityKitBackport.swift'], None, ['-DENCORE_MOBILE']),
    ('EncoreAlarmKit', ['older16/AlarmKit.swift'], 'AlarmKit', ['-I', str(OUT)]),
    ('EncoreIntentLists', ['older16/IntentLists.swift'], '_AppIntents_UIKit', []),
    ('EncoreContactAccess', ['missing/swiftui/ported/ContactAccess.swift'], 'ContactsUI', []),
    ('EncoreTranslationTask', ['missing/swiftui/ported/TranslationTask.swift'], '_Translation_SwiftUI', []),
    ('EncoreVision', ['missing/frameworks/Vision.swift'], 'Vision', ['-import-objc-header', str(SHIMS / 'missing/frameworks/VisionBridge.h')]),
    ('EncoreNfc17', ['../tweak/ios17/compat/Nfc17.swift'], 'CoreNFC', []),
    ('EncoreNfcScene17', ['../tweak/ios17/compat/NfcScene17.swift'], '_CoreNFC_UIKit', []),
    ('Encore17', ['../tweak/ios17/compat/Encore17.swift'], None, []),
    ('EncoreSwift26', ['../tweak/ios17/compat/Swift26.swift'], 'Swift', []),
    ('EncoreSpan', ['missing/runtime/Span26.swift'], 'Swift', ['-enable-experimental-feature', 'LifetimeDependence']),
    ('EncoreObservations', ['missing/observation/Observations.swift'], 'Observation', []),
    ('EncoreStringSpan', ['missing/runtime/StringSpan.swift'], None, []),
    ('EncoreStoreKit26', ['../tweak/ios17/compat/StoreKit26.swift'], 'StoreKit', []),
    ('EncoreSmall26', ['../tweak/ios17/compat/Small26.swift'], None, []),
    ('EncoreLineHeight', ['modern/swift/CoreText/CoreTextAttributes.swift', 'modern/swift/CoreText/AdaptiveImageGlyph.swift', '../tweak/ios17/compat/LineHeight26.swift'], 'CoreText', ['-DENCORE_CORETEXT_ATTRS']),
    ('EncoreSearchToolbar26', ['../tweak/ios17/compat/SearchToolbar26.swift'], 'SwiftUI', []),
    ('EncoreBarBadge26', ['../tweak/ios17/compat/BarBadge26.swift'], 'UIKit', ['-enable-experimental-feature', 'ModuleSelector']),
    ('EncoreGlassAccessories', ['../tweak/ios17/compat/GlassGeometry17.swift', '../tweak/ios17/compat/GlassAccessories17.swift'], None, []),
    ('EncoreTipPopover26', ['../tweak/ios17/compat/TipPopover26.swift'], 'TipKit', []),
    ('EncoreSymbolTransition26', ['../tweak/ios17/compat/SymbolTransition26.swift'], 'UIKit', ['-import-objc-header', str(HERE / 'compat/SymbolTransition26.h')]),
    ('SFSymbols', ['modern/swift/SFSymbols/SymbolOrder.swift'], 'SFSymbols', []),
]
# Source -> the types in it that iOS 17.0 has.
DEDUPED = {
    'missing/frameworks/Passkeys.swift': ('ASAuthorizationPublicKeyCredentialLargeBlobAssertionInput', 'ASAuthorizationPublicKeyCredentialLargeBlobRegistrationInput'),
    'missing/frameworks/AppIntents.swift': ('AppIntentsPackage', 'IntentProjection'),
    'missing/frameworks/AppShortcuts.swift': ('AppShortcutOptionsCollection', 'AppShortcutParameterPresentation', 'AppShortcutOptionsCollectionProtocol',
                                              'AppShortcutParameterPresentationSummary', 'AppShortcutOptionsCollectionSpecification', 'AppShortcutParameterPresentationSummaryString',
                                              'AppShortcutOptionsCollectionSpecificationBuilder', 'IntentWidgetFamily', 'IntentCollectionSize', 'ProgressReportingIntent'),
    'missing/frameworks/FoundationMore.swift': ('TermOfAddress', 'InflectionConcept'),
    'missing/uikit/UIKitMore.swift': ('UIImageReader', 'UIWindowScenePlacement', 'UIWindowSceneStandardPlacement', 'UISceneSessionActivationRequest', 'UIWindowSceneProminentPlacement'),
}
# iOS 17.0 makes a picture of a resource itself, whose name and bundle are its own business. Pattern -> replacement; each has to be found.
EDITS = {
    # Share layout geometry with the modern UIKit overlay; disambiguate the nested LayoutRegion on newer SDKs.
    'modern/swift/UIKit/Gaps_Layout.swift': [
        (r'import Foundation', 'import Foundation\nimport UIKit'),
        (r'AdaptivityAxis: Equatable', 'AdaptivityAxis: Hashable'),
        (r'extension UIView\.LayoutRegion\.AdaptivityAxis: Hashable \{\}', ''),
        (r'-> LayoutRegion \{', '-> Self {'),
        (r'LayoutRegion\(kind:', 'Self(kind:'),
        (r'\(a: LayoutRegion, b: LayoutRegion\)', '(a: Self, b: Self)'),
        (r'UIView\.LayoutRegion\b', 'UIView.EncoreUIKit26::LayoutRegion'),
        (r'controlsKey\(\)', 'UnsafeRawPointer(UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1))'),
    ],
    # The library for iOS 16 has IndexedEntity itself; here it is the system's.
    'intents/Spotlight.swift': [(r'import CoreSpotlight\n', 'import AppIntents\nimport CoreSpotlight\n')],
    'missing/uikit/UIKitSwift.swift': [(r'(?s)// MARK: - UIPresentationController\.traitOverrides.*?(?=\n// MARK:)', '')],
    # `tag` and `task` of the SDK are inlined and make these very types. Only a branch for a newer iOS shows one: others need the name.
    'subviews/MobileModifiers.swift': [(r'content\.tag\(tag\)', 'content'), (r'content\.task\([^\n]*, action\)', 'content')],
    'missing/swiftui/Mesh.swift': [(r'EncoreSwiftUIMissing::Resolved', 'Resolved')],
    'missing/swiftui/SmallValues.swift': [(r'EncoreSwiftUIMissing::Resolved', 'Resolved')],
    # Nor has it CustomHoverEffect: nothing here hovers.
    'missing/swiftui/Rest.swift': [(r'(?m)^extension View \{ public func defaultHoverEffect.*$', ''), (r'Image\(name, bundle: bundle\)', 'Image(self)')],
    'missing/swiftui/MoreAPI.swift': [(r'EncoreSwiftUIMissing::Resolved', 'Resolved'), (r'Image\(name, bundle: bundle\)', 'Image(self)')],
    'missing/swiftui/SmallTypes.swift': [(r'Image\(name\(of: resource\), bundle: bundle\(of: resource\)\)', 'Image(resource)'), (r'(?m)^private func (?:name|bundle)\(of resource: ImageResource\).*$', '')],
    'missing/swiftui/Later.swift': [(r'(?m)^    @_disfavoredOverload public init<RowValue: Identifiable>\(wrappedValue.*\n.*\n    \}$', '')],
    'missing/storeui/StoreKitMore.swift': [(r'@_silgen_name\("encore_make_period"\)\nprivate func makePeriod\(.*',
        '''@_silgen_name("encore_period_from_string") private func period(_ text: String) throws -> Product.SubscriptionPeriod
private func makePeriod(_ unit: Product.SubscriptionPeriod.Unit, _ value: Int) -> Product.SubscriptionPeriod {
    try! period("P\\(value)" + (unit == .day ? "D" : unit == .week ? "W" : unit == .month ? "M" : "Y"))
}''')],
    # ScrollGeometry itself is in EncoreViews.
    'missing/swiftui/Scrolling.swift': [(r'(?m)^@_silgen_name\("\$s7SwiftUI14ScrollGeometryV13contentOffset(?:.*\n)+?\}\n', '')],
}
# Groups that mix what this system has with what it lacks: salvage.py takes out what does not fit. In this order: a name an earlier one
# gives is left out of the later ones.
def folder(name, *without): return [str(p.relative_to(SHIMS)) for p in sorted((SHIMS / name).glob('*.swift')) if p.stem not in without]
# What only makes iOS 16 behave like 17 is not among them (observation in windows and representables, scroll targets).
SALVAGED = [
    ('EncoreSwiftUIMissing', folder('missing/swiftui', 'Controls', 'Corners26', 'IntentControls', 'Styles', 'MapKitContent', 'StoreKitSubscriptions'), 'SwiftUI', []),
    ('EncoreViews', folder('subviews', 'Concurrency', 'MobileModifiers', 'RepresentableTracking', 'ScrollTargets', 'MobileWindow', 'Window'), 'SwiftUI', ['-DENCORE_MOBILE']),
    ('CoreLocationSeam', ['location/LocationSessions.swift', 'location/Monitor.swift'], 'CoreLocation', ['-import-objc-header', str(SHIMS / 'location/LocationSessions.h')]),
    ('EncoreChartsMissing', ['missing/frameworks/Charts.swift', 'missing/frameworks/ChartsScroll.swift'], 'Charts', []),
    ('EncoreStoreUI', folder('missing/storeui', 'StoreKitMore') + ['missing/swiftui/StoreKitSubscriptions.swift'], '_StoreKit_SwiftUI', []),
    ('EncoreStoreKitMore', ['missing/storeui/StoreKitMore.swift'], 'StoreKit', []),
    ('EncoreMapKitMissing', ['missing/swiftui/MapKitContent.swift'], '_MapKit_SwiftUI', []),
    ('EncoreMore17', ['../tweak/ios17/compat/More17.swift'], 'SwiftUI', []),
    ('EncoreTextDirection', ['../tweak/ios17/compat/TextDirection17.swift'], 'SwiftUI', ['-enable-experimental-feature', 'ModuleSelector']),
    ('EncoreGlass', ['../tweak/ios17/compat/Glass17.swift', '../tweak/ios17/compat/Text26.swift', 'missing/swiftui/Corners26.swift'], 'SwiftUI', ['-enable-experimental-feature', 'ModuleSelector', '-DENCORE_IOS17_GLASS']),
    ('EncoreGlass26', ['../tweak/ios17/compat/LiquidGlass26.swift', '../tweak/ios17/compat/GlassSurface17.swift'], 'SwiftUI', []),
    ('EncoreUIKit26', ['../tweak/ios17/compat/UIKit26.swift', 'modern/swift/UIKit/Gaps_Layout.swift'], 'UIKit', ['-enable-experimental-feature', 'ModuleSelector']),
    ('EncoreSpeech', ['missing/frameworks/Speech26.swift'], 'Speech', []),
    ('EncoreIntents26', ['missing/frameworks/Intents26.swift'], 'AppIntents', []),
    ('EncoreWidgets17', ['../tweak/ios17/compat/MoreWidgets17.swift'], 'WidgetKit', []),
    ('EncoreStdlib17', ['missing/runtime/StdlibInternals.swift'], 'Swift', []),
    *(('Encore' + n, ['../tweak/ios17/compat/%s.swift' % n], abi, []) for n, abi in (('Symbols17', 'Symbols'), ('StoreKit17', 'StoreKit'), ('Intents17', 'AppIntents'), ('CoreML17', 'CoreML'), ('Vision17', 'Vision'),
      ('Extensions17', 'ExtensionFoundation'), ('Health17', 'HealthKit'), ('Authentication17', 'LocalAuthentication'), ('Location17', 'CoreLocation'))),
    ('EncoreFinance17', ['../tweak/ios17/compat/Finance17.swift'], 'FinanceKit', []),
    ('EncoreSmall17', ['../tweak/ios17/compat/Small17.swift'], None, []),
    ('EncoreRecurrence', ['missing/frameworks/Recurrence.swift'], 'Foundation', []),
    ('EncorePredicate', ['../tweak/ios17/compat/Predicate17.swift'], 'Foundation', []),
    ('EncoreNewer', ['newer/Functions.swift'], None, []),
    ('EncoreData', ['../tweak/ios17/compat/SwiftData17.swift'], 'SwiftData', []),
    ('EncoreTips', ['../tweak/ios17/compat/Tips17.swift'], 'TipKit', []),
    ('EncoreInt128', folder('missing/runtime/Int128'), 'Swift', ['-Onone', '-enable-builtin-module'] + [a for v in ('6.0', '6.2', '6.4') for a in ('-Xfrontend', '-define-availability', '-Xfrontend', 'SwiftStdlib %s:iOS 17.0' % v)]),
    ('EncoreLimitedAvailability', ['older16/LimitedAvailability.swift'], 'SwiftUI', []),
    ('EncoreWebSignIn', ['../tweak/ios17/compat/WebSignIn17.swift'], '_AuthenticationServices_SwiftUI', []),
    ('EncoreConcurrencyMore', ['missing/runtime/ConcurrencyMore.swift', 'missing/runtime/JobPriority.swift'], 'Swift', ['-Xfrontend', '-enable-builtin-module']),
    ('EncoreIntentMore', folder('intents'), 'AppIntents', []),
    ('EncoreFoundationSeam', folder('modern/swift/Foundation'), 'Foundation', []),
    ('UIKitSeam', ['missing/uikit/UIKitSwift.swift'], 'UIKit', ['-import-objc-header', str(SHIMS / 'missing/uikit/UIKitSeam.h'), '-I', str(OUT)]),
    ('EncoreUIKitStates', ['missing/uikit/EmptyStates.swift', 'missing/uikit/ImageEffects.swift'], 'UIKit', []),
    ('PhotosSeam', ['missing/uikit/PhotosAdditions.swift'], 'Photos', ['-import-objc-header', str(SHIMS / 'missing/uikit/PhotosSeam.h')]),
    *(('Encore' + n, ['missing/small/%s.swift' % n], abi, []) for n, abi in (('Dispatch', 'Dispatch'), ('CoreML', 'CoreML'), ('VisionKit', 'VisionKit'),
      ('CoreTransferable', 'CoreTransferable'), ('Codable', 'Swift'), ('WebKitProxies', 'WebKit'), ('PassKitLater', 'PassKit'), ('FileTypes', 'UniformTypeIdentifiers'),
      ('ShazamKit', 'ShazamKit'), ('Contacts', 'Contacts'))),
]
CSOURCES = ['mobile/LocalAuthPolicy.m', 'mobile/ControlTaps.m', 'mobile/SymbolNames.m', 'mobile/ImageAsset.m', 'mobile/NewerInitializers.m', 'mobile/ExecutorCheck.c', 'mobile/HookNotice.c', 'mobile/KernelGuards.c', '../tweak/ios17/compat/System26.m',
            'missing/runtime/StringSpan.c', 'mobile/TaskLocalValues.c', 'mobile/BNNSGraph.c', 'mobile/MetalVersions.m', 'mobile/RetargetMetallib.cpp', 'mobile/HostHitTest.m', 'mobile/SystemGesture.c', 'missing/swiftui/Popover.c', 'missing/swiftui/Popover.s', '../tweak/ios17/compat/Period17.c', '../tweak/ios17/compat/SwiftDataSystem.c', 'mobile/NewerSystem.c', 'mobile/ActivityKitRequest.s', 'missing/runtime/TaskEntries.c', 'missing/runtime/DeinitOnExecutor.c', 'missing/runtime/StartOnMainActor.c', '../tweak/ios17/compat/Glyph17.m', '../tweak/ios17/compat/WebCredentials17.m',
            'missing/small/ToolPicker.m', 'mobile/AsyncIteratorThunk.s', 'mobile/AsyncIteratorThunkSize.c', '../tweak/ios17/compat/AssociatedWitness17.c', 'mobile/NewerConstants.m', 'mobile/NewerFunctions.m',
            'mobile/MissingFunctions.c', 'mobile/MissingFunctionThunks.s', 'mobile/MissingData.c', 'mobile/MissingClasses.m', 'missing/frameworks/Smaller.c',
            'missing/runtime/Descriptors.s', 'runtime/compat.c', 'missing/uikit/UIKitClasses.m', 'missing/uikit/ServiceClasses.m', 'missing/uikit/AVClasses.m',
            'mobile/HealthTypes.m', 'missing/frameworks/VisionBridge.m', 'missing/frameworks/GameControllerInteraction.m', 'missing/runtime/ExecutorWitness.c', 'mobile/OSVersion.m', 'mobile/UIKitSelectors.m', 'mobile/AppSelectorGaps.m', '../tweak/ios17/compat/WebCallback.m', '../tweak/ios17/compat/Traits17.m', '../tweak/ios17/compat/SearchTab17.m', '../tweak/ios17/compat/Resolvers17.s', '../tweak/ios17/compat/StaticArrays17.c', '../tweak/ios17/compat/Descriptors17.s', '../tweak/ios17/compat/ModelContainer17.s', '../tweak/ios17/compat/Finance17.c', '../tweak/ios17/compat/Encore17.c',
            '../tweak/ios17/compat/SymbolTransition26.m', '../tweak/ios17/compat/GlassChrome17.m', '../tweak/ios17/compat/LiquidGlassUIKit26.m', '../tweak/ios17/compat/FrameworkSymbols26.m', '../tweak/ios17/compat/BackgroundContinued26.m', 'modern/uikit/Controls_Glass.m', 'modern/uikit/Controls_Selectors.m', 'mobile/SymbolTransforms.m']
# Linked whatever is wanted: they work by themselves.
ALWAYS = ['TypeNames17', '../tweak/ios17/compat/SwiftDataSystem.c', 'mobile/HookNotice.c', 'mobile/KernelGuards.c', 'mobile/MissingFunctions.c', 'mobile/MissingData.c', 'mobile/MissingClasses.m', 'runtime/compat.c', '../tweak/ios17/compat/AssociatedWitness17.c', 'mobile/AsyncIteratorThunk.s',
          'mobile/AsyncIteratorThunkSize.c', 'mobile/MissingFunctionThunks.s', 'mobile/UIKitSelectors.m', 'mobile/AppSelectorGaps.m', 'mobile/OSVersion.m',
          '../tweak/ios17/compat/WebCallback.m', '../tweak/ios17/compat/Traits17.m', 'mobile/LocalAuthPolicy.m', 'mobile/HostHitTest.m', 'mobile/ControlTaps.m', 'mobile/SystemGesture.c',
          'mobile/SymbolNames.m', 'mobile/SymbolTransforms.m', 'mobile/ImageAsset.m', 'mobile/NewerInitializers.m', 'mobile/MetalVersions.m',
          '../tweak/ios17/compat/Period17.c',
          '../tweak/ios17/compat/Encore17.c',
          '../tweak/ios17/compat/GlassChrome17.m', '../tweak/ios17/compat/LiquidGlassUIKit26.m',
          '../tweak/ios17/compat/FrameworkSymbols26.m', '../tweak/ios17/compat/BackgroundContinued26.m',
          'modern/uikit/Controls_Glass.m', 'modern/uikit/Controls_Selectors.m']
# Exported although iOS 17.0 has them (the reasons are in docs/REWRITE-IOS16.md), and the stand-ins the patcher names.
FORCED = ['_swift_getAssociatedTypeWitness', '_swift_getAssociatedConformanceWitness', '_swift_getTypeByMangledNameInContext',
          '_swift_getTypeByMangledNameInContextInMetadataState', '_swift_getTypeByMangledNameInContext2',
          '_swift_getTypeByMangledNameInContextInMetadataState2', '_$sSa10FoundationE19_bridgeToObjectiveCSo7NSArrayCyF']
# iOS 17.0's SwiftUI has a type of its own called Tab.
FORCED += [l.split()[0] for l in (SHIMS / 'mobile/forced.txt').read_text().splitlines() if l.startswith('_$s7SwiftUI3TabV')]
# SwiftData takes the entries of #Index and #Unique for properties (compat/SwiftData17.swift).
FORCED += ['_$s9SwiftData6SchemaC16PropertyMetadataV4name7keypath12defaultValue8metadataAESS_s10AnyKeyPathCypSgAA0cD0_pSgtcfC']
# Bank data, which FinanceKit has since iOS 17.4 (compat/Finance17.c).
FORCED += ['_$s10FinanceKit0A5StoreC15isDataAvailableySbAC0E4TypeOFZ']
# What our own function replaces although the system has one, which it calls itself (scripts/compat_symbols.py, shims/mobile/SystemGesture.c).
REPLACED = {
    **{'_$s7SwiftUI4ViewPAAE25encoreHighPriorityGesture_9includingQrqd___AA0G4MaskVtAA0G0Rd__lF' + end:
       '_$s7SwiftUI4ViewPAAE19highPriorityGesture_9includingQrqd___AA0F4MaskVtAA0F0Rd__lF' + end for end in ('', 'QOMQ')},
    # iOS 17.0-17.3's SwiftUI.Spring.update omits the initial value when writing `value` back.
    '_$s7SwiftUI6SpringVAAE12encoreUpdate5value8velocity6target9deltaTimeyxz_xzxSdtAA16VectorArithmeticRzlF':
        '_$s7SwiftUI6SpringV6update5value8velocity6target9deltaTimeyxz_xzxSdtAA16VectorArithmeticRzlF',
}
# The same for functions of the runtime and SwiftUI that have Apple's name in our sources, and those the patcher renames calls to.
OWN = ['_swift_task_isCurrentExecutor', '_swift_task_localValuePush', '_swift_task_localValuePop',
       '_$ss9TaskLocalC9withValue_9operation4file4lineqd__x_qd__yKXESSSutKlF', '_$ss9TaskLocalC9withValue_9operation4file4lineqd__x_qd__yYaKXESSSutYaKlF',
       '_$ss9TaskLocalC9withValue_9operation4file4lineqd__x_qd__yYaKXESSSutYaKlFTu',
       '_$s7SwiftUI5LabelVA2A4TextVRszAA5ImageVRs_rlE_06systemE0ACyAeGGAA18LocalizedStringKeyV_SStcfC',
       '_$s7SwiftUI5LabelVA2A4TextVRszAA5ImageVRs_rlE_06systemE0ACyAeGGqd___SStcSyRd__lufC', '_$encoreImageSystemName', '_$encoreImageSystemVariable']
# iOS 17.2 and later end an app whose crash reporter asks for its exceptions the usual way.
if tuple(map(int, VERSION.split('.'))) >= (17, 2):
    CSOURCES.append('../tweak/ios17/compat/ExceptionPorts17.c')
    ALWAYS.append('../tweak/ios17/compat/ExceptionPorts17.c')
    OWN += ['_%s_%s_exception_ports' % (who, what) for who in ('task', 'thread') for what in ('set', 'swap')]
STANDINS = ['_encore_async_stub', '_encore_async_fp_stub']

# iOS 26 Liquid Glass, toolbar, TipKit, CoreText and UIKit symbols that apps import directly
# (including opaque result descriptors and witness tables not always listed in Mac Catalyst stubs).
TIP_POPOVER = ('_$s7SwiftUI4ViewP6TipKitE07popoverD0_11isPresented16attachmentAnchor9arrowEdge6action'
               'QrAD0D0_pSg_AA7BindingVySbGSgAA017PopoverAttachmentJ0OAA0L0OSgyAD4TipsO6ActionVctF')
SUBTITLE = '_$s7SwiftUI4ViewPAAE18navigationSubtitleyQrAA4TextVF'
GLASS_EFFECT = '_$s7SwiftUI4ViewPAAE11glassEffect_2inQrAA5GlassV_qd__tAA5ShapeRd__lF'
GLASS_MODIFIERS = {
    GLASS_EFFECT,
    '_$s7SwiftUI4ViewPAAE13glassEffectID_2inQrqd__Sg_AA9NamespaceV0F0VtSHRd__s8SendableRd__lF',
    '_$s7SwiftUI4ViewPAAE16glassEffectUnion2id9namespaceQrqd__Sg_AA9NamespaceV2IDVtSHRd__lF',
    '_$s7SwiftUI4ViewPAAE21glassEffectTransitionyQrAA05GlasseF0VF',
}
BAR_MODIFIERS = {
    '_$s7SwiftUI26CustomizableToolbarContentPAAE26sharedBackgroundVisibilityyQrAA0H0OF',
    '_$s7SwiftUI4ViewPAAE12buttonSizingyQrAA06ButtonE0VF',
    '_$s7SwiftUI4ViewPAAE03tabC15BottomAccessory7contentQrqd__yXE_tAaBRd__lF',
    '_$s7SwiftUI4ViewPAAE03tabC15BottomAccessory9isEnabled7contentQrSb_qd__yXEtAaBRd__lF',
    '_$s7SwiftUI4ViewPAAE21scrollEdgeEffectStyle_3forQrAA06ScrollefG0VSg_AA0E0O3SetVtF',
    '_$s7SwiftUI4ViewPAAE22scrollEdgeEffectHidden_3forQrSb_AA0E0O3SetVtF',
    '_$s7SwiftUI4ViewPAAE22tabBarMinimizeBehavioryQrAA03TabefG0VF',
    '_$s7SwiftUI4ViewPAAE26listSectionIndexVisibilityyQrAA0G0OF',
    '_$s7SwiftUI4ViewPAAE21sliderThumbVisibilityyQrAA0F0OF',
}
SEARCH_MODIFIERS = {
    '_$s7SwiftUI4ViewPAAE21searchToolbarBehavioryQrAA06SearcheF0VF',
    '_$s7SwiftUI14ToolbarContentPAAE12axisBehavioryQrAA0c8ItemAxisF0VF',
    '_$s7SwiftUI14ToolbarContentPAAE18visibilityPriorityyQrAA0c14ItemVisibilityF0VF',
    '_$s7SwiftUI26CustomizableToolbarContentPAAE12axisBehavioryQrAA0d8ItemAxisG0VF',
    '_$s7SwiftUI26CustomizableToolbarContentPAAE18visibilityPriorityyQrAA0d14ItemVisibilityG0VF',
}
LINE_KEY = '_$s10Foundation15AttributeScopesO8CoreTextE0dE10AttributesV010LineHeightB0O'
REQUIRED_UI = {
    SUBTITLE, SUBTITLE + 'QOMQ',
    TIP_POPOVER, TIP_POPOVER + 'QOMQ',
    '_$sSo20CTAdaptiveImageGlyphC8CoreTextE09_adaptivebC014convertingFromAB10Foundation16AttributedStringVACE08AdaptivebC0V_tFZ',
    '_OBJC_CLASS_$_UIBackgroundExtensionView', '_OBJC_METACLASS_$_UIBackgroundExtensionView',
    '_$s7SwiftUI4ViewPAAE25backgroundExtensionEffect9isEnabledQrSb_tF',
    '_$s7SwiftUI4ViewPAAE25backgroundExtensionEffect9isEnabledQrSb_tFQOMQ',
    '_$s7SwiftUI6ButtonVA2A07DefaultC5LabelVRszrlE4role6actionACyAEGAA0C4RoleV_yyctcfC',
    '_$s7SwiftUI10ButtonRoleV5closeACvgZ', '_$s7SwiftUI10ButtonRoleV7confirmACvgZ',
    '_$s7SwiftUI31TabViewBottomAccessoryPlacementOMn',
    '_$s7SwiftUI12ButtonSizingVMn',
    '_$s7SwiftUI23DefaultGlassEffectShapeVACycfC',
    '_$s7SwiftUI23DefaultGlassEffectShapeVMa',
    '_$s7SwiftUI23DefaultGlassEffectShapeVMn',
    '_$s7SwiftUI16GlassButtonStyleVyAcA0C0VcfC',
    '_$s7SwiftUI20PrimitiveButtonStylePA2A05GlassdE0VRszrlE5glassAEvgZ',
    '_$s7SwiftUI20PrimitiveButtonStylePA2A014GlassProminentdE0VRszrlE05glassG0AEvgZ',
    '_$s7SwiftUI20PrimitiveButtonStylePA2A05GlassdE0VRszrlE5glassyAeA0F0VFZ',
    '_$s7SwiftUI5GlassV5clearACvgZ', '_$s7SwiftUI5GlassV7regularACvgZ',
    '_$s7SwiftUI5GlassV4tintyAcA5ColorVSgF', '_$s7SwiftUI5GlassV11interactiveyACSbF',
    '_OBJC_CLASS_$_UIGlassEffect', '_OBJC_METACLASS_$_UIGlassEffect',
    '_OBJC_CLASS_$_UIGlassContainerEffect', '_OBJC_METACLASS_$_UIGlassContainerEffect',
    '_OBJC_CLASS_$_UIScrollEdgeEffect', '_OBJC_METACLASS_$_UIScrollEdgeEffect',
    '_OBJC_CLASS_$_UIScrollEdgeEffectStyle', '_OBJC_METACLASS_$_UIScrollEdgeEffectStyle',
    '_OBJC_CLASS_$_UIScrollEdgeElementContainerInteraction', '_OBJC_METACLASS_$_UIScrollEdgeElementContainerInteraction',
    '_OBJC_CLASS_$_UITabAccessory', '_OBJC_METACLASS_$_UITabAccessory',
    '_$sSo8UIButtonC5UIKitE13ConfigurationV5glassAEyFZ',
    '_$sSo8UIButtonC5UIKitE13ConfigurationV14prominentGlassAEyFZ',
    '_$sSo8UIButtonC5UIKitE13ConfigurationV10clearGlassAEyFZ',
    '_$sSo8UIButtonC5UIKitE13ConfigurationV19prominentClearGlassAEyFZ',
    '_$sSo8UIButtonC5UIKitE13ConfigurationV23symbolContentTransitionSo08UISymboleF0CSgvg',
    '_$sSo8UIButtonC5UIKitE13ConfigurationV23symbolContentTransitionSo08UISymboleF0CSgvs',
    '_$s7SwiftUI21SearchToolbarBehaviorV4hash4intoys6HasherVz_tF',
    '_$s7SwiftUI21SearchToolbarBehaviorV9hashValueSivg',
    '_$s7SwiftUI21SearchToolbarBehaviorV8minimizeACvgZ',
    '_$s7SwiftUI21SearchToolbarBehaviorV9automaticACvgZ',
    '_$s7SwiftUI21SearchToolbarBehaviorVMa',
    '_$s7SwiftUI22ToolbarDefaultItemKindV6searchACvgZ',
    '_$s7SwiftUI18DefaultToolbarItemV4kind9placementAcA0dcE4KindV_AA0dE9PlacementVtcfC',
    '_$s7SwiftUI18DefaultToolbarItemVAA0D7ContentAAMc',
    '_$s7SwiftUI18DefaultToolbarItemVMa', '_$s7SwiftUI18DefaultToolbarItemVMn',
    '_$s7SwiftUI13ToolbarSpacerVAA012CustomizableC7ContentAAWP',
    '_$s7SwiftUI12TupleContentVMa', '_$s7SwiftUI12TupleContentVMn',
    '_$s7SwiftUI12TupleContentVyxxQp_QPGAA4ViewAARvzAaERzlMc',
    '_$s7SwiftUI13ToolbarSpacerV_9placementAcA0D6SizingV_AA0C13ItemPlacementVtcfC',
    '_$s7SwiftUI12SpacerSizingV5fixedACvgZ',
    '_$s6TipKit0A0PAAE16resetEligibilityyyYaF',
    '_$s6TipKit0A0PAAE16resetEligibilityyyYaFTu',
    '_$s6TipKit0A23UIPopoverViewControllerC_10sourceItem13actionHandlerAcA0A0_p_So0c12Presentatione6SourceG0_pyAA4TipsO6ActionVctcfC',
    '_OBJC_CLASS_$_UISymbolContentTransition', '_OBJC_METACLASS_$_UISymbolContentTransition',
    '_$sSo25UISymbolContentTransitionC5UIKitE_7optionsAB7Symbols0bC12SymbolEffect_AE0gH0p_AE0gH7OptionsVtcfC',
    '_$sSo10UITextViewC5UIKitE14selectedRangesSaySo8_NSRangeVGvg',
    '_$sSo10UITextViewC5UIKitE14selectedRangesSaySo8_NSRangeVGvs',
    '_$sSo6UIViewC5UIKitE10edgeInsets3forSo06UIEdgeD0VAbCE12LayoutRegionV_tF',
    '_$sSo6UIViewC5UIKitE12LayoutRegionVMa',
    '_$sSo6UIViewC5UIKitE12LayoutRegionV3bar6onEdge6extentAESo06UIRectG0V_12CoreGraphics7CGFloatVtFZ',
    '_OBJC_CLASS_$_BGContinuedProcessingTask', '_OBJC_METACLASS_$_BGContinuedProcessingTask',
    '_OBJC_CLASS_$_BGContinuedProcessingTaskRequest', '_OBJC_METACLASS_$_BGContinuedProcessingTaskRequest',
    '_WKWebsiteDataTypeScreenTime', '_os_security_config_get',
    '_CADynamicRangeAutomatic', '_CADynamicRangeStandard', '_CADynamicRangeConstrainedHigh', '_CADynamicRangeHigh',
}
REQUIRED_UI.update(s for m in (GLASS_MODIFIERS | BAR_MODIFIERS | SEARCH_MODIFIERS) for s in (m, m + 'QOMQ'))
REQUIRED_UI.update(LINE_KEY + suffix for suffix in (
    '13runBoundariesAA16AttributedStringV0b3RunJ0OSgvgZ',
    '13runBoundariesAA16AttributedStringV0b3RunJ0OSgvpZMV',
    '4nameSSvgZ', '4nameSSvpZMV', 'AA19AttributedStringKeyADMc', 'Ma', 'Mn', 'N'))


def defined_names(path):        # also those that only are another name of something the system has ("I")
    lines = [l.split() for l in subprocess.check_output(['nm', '-g', path], text=True).splitlines()]
    return [w[2] if len(w[0]) == 16 else w[1] for w in lines if len(w) > 1 and w[0] != 'U' and (len(w[0]) == 16 or w[0] == 'I')]


def enumerated(run, objects):         # compat/Enumerated26.swift
    # The SDK has these conformances itself, which leaves no room for others: they are taken out of a copy of its interface.
    # Swift 6.4 writes Swift::EnumeratedSequence there, and Swift.EnumeratedSequence before.
    plain = REF.parent / 'swift-plain'; home = plain / 'Swift.swiftmodule'; home.mkdir(parents=True, exist_ok=True)
    source = Path(mac_sdk.SDK) / 'usr/lib/swift/Swift.swiftmodule/arm64e-apple-ios-macabi.swiftinterface'
    text, times = re.subn(r'(?m)^extension Swift(?:\.|::)EnumeratedSequence(?: : Swift(?:\.|::)(?:Bidirectional|RandomAccess)?Collection|\.(?:Swift::)?Index)\b[^\n]*\{(?:\n(?!\}).*)*\n\}$', '', source.read_text())
    if times < 4: return 'Enumerated26', 1, 'error: the SDK has no enumerated collections'
    if not (home / source.name).exists() or (home / source.name).read_text() != text: (home / source.name).write_text(text)
    objects['Enumerated26'] = OUT / 'Enumerated26.o'
    return run('Enumerated26', [*SWIFT, '-I', plain, '-module-cache-path', plain / 'cache', '-Xfrontend', '-disable-implicit-concurrency-module-import',
                                '-Xfrontend', '-disable-implicit-string-processing-module-import', '-module-name', 'EncoreEnumerated', '-Xfrontend', '-module-abi-name',
                                '-Xfrontend', 'Swift', '-emit-object', HERE / 'compat/Enumerated26.swift', '-o', objects['Enumerated26']])


def with_demangler(run, objects, name, sources, exported, more=()):         # sources of ours with a private copy of Swift's demangler
    swift, proto, out, parts = SWIFT_SOURCES.parents[2], ROOT / 'scripts/modern/swiftrt/proto', OUT / (name + '.o'), []
    cxx = ['clang++', '-std=c++17', '-O2', '-w', '-fno-exceptions', '-fno-rtti', '-target', TARGET, *mac_sdk.CLANG, '-DNDEBUG', '-fvisibility=hidden',
           '-fvisibility-inlines-hidden', '-ffile-prefix-map=%s/=' % ROOT, '-DSWIFT_INLINE_NAMESPACE=__encore', '-DSWIFT_RUNTIME_STDLIB_INTERNAL',
           '-DSWIFT_TARGET_LIBRARY_NAME=swiftRuntimeCore', '-D__SWIFT_CURRENT_DYLIB=swiftCore', *more, '-iquote', proto, '-I', proto / 'gen',
           *(a for f in ('include', 'stdlib/public/SwiftShims', 'stdlib/public/runtime', 'stdlib/include') for a in ('-I', swift / f)), '-c']
    for source in [*sources, *(swift / 'stdlib/public/LLVMSupport' / (n + '.cpp') for n in ('SmallVector', 'ErrorHandling')),
                   *(swift / 'lib/Demangling' / (n + '.cpp') for n in ('Demangler', 'ManglingUtils', 'Punycode', 'Remangler', 'OldRemangler', 'NodeDumper',
                                                                       'NodePrinter', 'DemanglingErrorHandling', 'CrashReporter'))]:
        parts.append(OUT / ('%s_%s.part' % (name, source.stem)))
        _, code, error = run(name, [*cxx, source, '-o', parts[-1]])
        if code: return name, code, error
    objects[name] = out
    return run(name, ['ld', '-r', '-arch', 'arm64', '-exported_symbol', exported, *parts, '-o', out])


def main():
    if not SWIFT_SOURCES.exists(): sys.exit('no sources of Swift: run scripts/modern/swiftrt/fetch_sources.sh')
    wanted = {l.strip() for l in open(sys.argv[2]) if l.strip()} if len(sys.argv) > 2 else set()
    have17, sdk = (set(p.read_text().split('\n')) for p in (REF / 'have.txt', ROOT / 'build/ios17/sdk.txt'))
    # What real apps name, and what iOS 18.6 has: the SDK's stubs leave many names out.
    wanted |= {l.split()[0] for l in (SHIMS / 'missing/wanted.txt').read_text().splitlines() if l.strip()}
    wanted |= set((HERE / 'sdk-names.txt').read_text().split())         # which the SDK of iOS lists and the Mac's does not
    wanted |= REQUIRED_UI
    exists18 = set((REF.parent / '18.6/have.txt').read_text().split('\n'))
    def source(s):          # @State is a macro in the SDK, and its plug-in comes with Xcode only. The type under it does the same.
        path = edited(s); text = path.read_text(); plain = re.sub(r'@State\b', '@EncorePlainState', text)
        if plain == text: return path
        path = OUT / ('plain_' + s.replace('/', '_')); path.write_text(plain + '\nfileprivate typealias EncorePlainState = SwiftUI.State\n'); return path
    def edited(s):
        text = (SHIMS / s).read_text()
        # EncoreDTS is a stand-in for the module with the resources of an app, which iOS 17 has.
        plain = text.replace('import EncoreDTS', 'import DeveloperToolsSupport').replace('EncoreDTS.', '')
        if s not in DEDUPED and s not in EDITS and plain == text: return SHIMS / s
        path = OUT / ('deduped_' + s.replace('/', '_')); text = plain
        if s in DEDUPED or s in EDITS:
            module, home = next((n.split('@')[0], a) for n, ss, a, _ in MODULES + SALVAGED if s in ss)
            text = without_dups(text, module, home, DEDUPED.get(s, ()))
        for pattern, replacement in EDITS.get(s, ()):
            text, times = re.subn(pattern, replacement, text)
            if not times: sys.exit('%s: nothing to replace: %s' % (s, pattern))
        path.write_text(text); return path
    OUT.mkdir(parents=True, exist_ok=True)
    def own_names(text):            # a class this system has too gets a name of its own here: of two with one name, chance decides
        return re.sub(r'(?m)^( *(?:@objc|RUNTIME)\()(\w+)\)', lambda m: '%sEncoreOwn_%s)' % (m[1], m[2]) if '_OBJC_CLASS_$_' + m[2] in have17 else m[0], text)
    def objc(s):
        text = (SHIMS / s).read_text(); cut = own_names(text)
        if cut == text: return [SHIMS / s]
        path = OUT / ('trimmed_' + s.replace('/', '_')); path.write_text(cut)
        return ['-iquote', (SHIMS / s).parent, path]
    def run(name, args):
        r = subprocess.run([str(a) for a in args], cwd=OUT, capture_output=True, text=True)
        return name, r.returncode, r.stderr
    # What the SDK keeps from Catalyst (shims/older16/stub).
    _, code, error = run('EncoreActivityStub', SWIFT + ['-module-name', 'EncoreActivityStub', '-Xfrontend', '-module-abi-name', '-Xfrontend', 'ActivityKit', '-enable-library-evolution',
        '-emit-module', '-emit-module-path', OUT / 'EncoreActivityStub.swiftmodule', SHIMS / 'older16/stub/ActivityKit.swift'])
    if code: sys.exit(error)
    jobs, objects = [], {}
    with ThreadPoolExecutor(6) as pool:
        for name, sources, abi, more in MODULES:
            objects[name] = OUT / (name.replace('@', '_') + '.o')
            jobs.append(pool.submit(run, name, SWIFT + more + ['-module-name', name.split('@')[0]] + (['-Xfrontend', '-module-abi-name', '-Xfrontend', abi] if abi else [])
                                    + ['-emit-object', *[source(s) for s in sources], '-o', objects[name]]))
        for s in CSOURCES:
            objects[s] = OUT / (Path(s).stem + Path(s).suffix.replace('.', '_') + '.o')
            jobs.append(pool.submit(run, s, CLANG + (['-fobjc-arc'] if s.endswith('.m') else ['-std=c++17', '-fvisibility=hidden', '-fvisibility-inlines-hidden'] if s.endswith('.cpp') else []) + ['-c', *(objc(s) if s.endswith('.m') else [SHIMS / s]), '-o', objects[s]]))
        # RangeSet (iOS 18): Swift's own sources with one change, as in scripts/build_missing.py.
        ranges = [OUT / (n + '.swift') for n in ('RangeSet', 'RangeSetRanges', 'DiscontiguousSlice')]
        for path in ranges:
            text = (SWIFT_SOURCES / path.name).read_text()
            path.write_text(text.replace('subranges.ranges.enumerated().reversed()', 'Array(subranges.ranges.enumerated()).reversed()'))
        objects['RangeSet'] = OUT / 'RangeSet.o'
        jobs.append(pool.submit(run, 'RangeSet', ['xcrun', 'swiftc', '-target', mac_sdk.target('26.0'), *mac_sdk.SWIFT, '-enable-upcoming-feature', 'ConciseMagicFile', '-parse-as-library', '-module-name', 'EncoreRangeSet', '-module-abi-name', 'Swift',
            '-O', '-wmo', '-enable-library-evolution', '-enable-builtin-module', '-suppress-warnings', '-Xfrontend', '-disable-availability-checking',
            *(f for v in ('5.9', '6.0', '6.1', '6.2') for f in ('-Xfrontend', '-define-availability', '-Xfrontend', 'SwiftStdlib %s:iOS 17.0' % v)),
            '-emit-object', ROOT / 'scripts/modern/swiftrt/proto/StdlibInternals.swift', *ranges, SHIMS / 'missing/runtime/RangeSetOperations.swift', '-o', objects['RangeSet']]))
        jobs.append(pool.submit(with_demangler, run, objects, 'PackNames17', [HERE / 'compat/PackNames17.cpp'], '_encore_pack_conformances'))
        proto = ROOT / 'scripts/modern/swiftrt/proto'
        jobs.append(pool.submit(with_demangler, run, objects, 'TypeNames17', [HERE / 'compat/TypeNames17.cpp', proto / 'lookup.cpp', proto / 'conformances.cpp'],
                                '_encore_resolve_type_name', ['-DENCORE_SYSTEM_17']))
        jobs.append(pool.submit(enumerated, run, objects))
        failed = [(n, e) for n, c, e in (j.result() for j in jobs) if c]
    for name, error in failed:
        print('NOT COMPILED', name, '|', '\n   '.join([l.rsplit('/', 1)[-1] for l in error.splitlines() if 'error:' in l and l[:1] != ' '][:14])[:1800])
        objects.pop(name)
    defined = {s for p in objects.values() for s in defined_names(p)}
    system = have17 - set(FORCED)
    system_types = type_names(system)

    def rescue(name, sources, abi, more, defined):
        out, work = OUT / (name + '.o'), OUT / name
        work.mkdir(exist_ok=True)
        command = SWIFT + more + ['-module-name', name, '-Xfrontend', '-module-abi-name', '-Xfrontend', abi, '-emit-object']
        texts = {Path(s).stem: own_names(source(s).read_text()) for s in sources}
        # The library for iOS 16 has all of these two itself: the files are parts of them and import nothing.
        if abi in ('SwiftData', 'TipKit'): texts = {n: t if 'import %s\n' % abi in t else 'import %s\n%s' % (abi, t) for n, t in texts.items()}
        key = hashlib.sha256(json.dumps([texts, [str(c) for c in command], (HERE / 'salvage.py').read_text(), VERSION, len(have17), FORCED, sorted(defined)]).encode()).hexdigest()
        if not (out.exists() and (work / 'key').exists() and (work / 'key').read_text() == key):
            def compile_(texts):
                for f in work.glob('*.swift'): f.unlink()
                files = []
                for n, text in texts.items(): files.append(work / (n + '.swift')); files[-1].write_text(text)
                _, code, error = run(name, command + [*files, '-o', out])
                if not code: return []
                found = [(m[1], int(m[2]), m[3]) for m in re.finditer(r'^\S*?(\w+)\.swift:(\d+):\d+: error: (.*)$', error, re.M)]
                # some errors have no position of their own: the note under them has it
                found += [(m[2], int(m[3]), m[1]) for m in re.finditer(r'^<unknown>:0: error: (.*)\n\S*?(\w+)\.swift:(\d+):\d+: note:', error, re.M)]
                if not found: raise SystemExit(error[-1500:])
                return found
            try: _, log = salvage(texts, name, abi, system | defined, system_types | type_names(defined), compile_)
            except SystemExit as e: print('NOT SALVAGED', name, str(e)[-1500:]); return name, None, set(), 0, 0
            (work / 'log').write_text('\n'.join(log) + '\n'); (work / 'key').write_text(key)
        new = set(defined_names(out))
        return name, out, new, len((new & sdk) - have17 - defined), len((work / 'log').read_text().splitlines())

    run('EncoreTraitStub', SWIFT + ['-module-name', 'EncoreTraitStub', '-Xfrontend', '-module-abi-name', '-Xfrontend', 'UIKit', '-import-objc-header',
                                    SHIMS / 'missing/uikit/UIKitSeam.h', '-emit-module', '-emit-module-path', OUT / 'EncoreTraitStub.swiftmodule', SHIMS / 'missing/uikit/stub/TraitStub.swift'])

    def chain(groups):              # of one module of the system, one after another; the others at the same time
        seen, results = set(defined), []
        for g in groups: results.append(rescue(*g, seen)); seen |= results[-1][2]
        return results
    chains = [[g for g in SALVAGED if g[2] == abi] for abi in dict.fromkeys(g[2] for g in SALVAGED)]
    with ThreadPoolExecutor(4) as pool:
        for results in pool.map(chain, chains):
            for name, out, _, count, left_out in results:
                if not out: continue
                objects[name] = out
                print('salvaged', name, count, 'names;', left_out, 'declarations left out')
    views = OUT / 'EncoreViews_own.o'; views.write_bytes(objects['EncoreViews'].read_bytes()); objects['EncoreViews'] = views      # the other is kept for next time
    compat_symbols.keep_system_names(views, compat_symbols.SYSTEM_NAMES['views.o'])
    aliases = dict(reversed(l.split()) for l in (SHIMS / 'mobile/aliases.txt').read_text().splitlines() if l.strip())      # source -> name
    # Our type for a variadic one of iOS 18, under its names (compat/Resolvers17.s has the function that goes with it).
    ours, theirs = '_$s10AppIntents27EncoreResolverSpecificationV', '_$s10AppIntents28ResolverSpecificationBuilderO0D0V'
    aliases.update({ours + 'Ma': theirs + 'Ma', ours + 'Mn': theirs + 'Mn', ours + 'AA0dE0AAMc': theirs + 'yx_qd__qd_0_qd_0_Qp_QPGAA0cD0AAMc'})
    # A function that returns `some` has a descriptor, which @_silgen_name does not rename: it is told by the function's own name.
    opaque, mapped = {}, {}         # the second: functions named in a comment, as the compiler takes them for the SDK's
    for s in (s for _, ss, _, _ in MODULES + SALVAGED for s in ss):
        for given, own in re.findall(r'@_silgen_name\("([^"]+)"\)\s+(?:@\S+\s+)*public (?:nonisolated )?func (\w+)', (SHIMS / s).read_text()):
            opaque['%d%s' % (len(own), own)] = '_' + given + 'QOMQ'
        for given, own in re.findall(r'// mapped_name\("([^"]+)"\)\s+public nonisolated func (\w+)', (SHIMS / s).read_text()):
            mapped['%d%s' % (len(own), own)] = '_' + given
    provided, alias, twice, clash = {}, {}, [], []
    for name, path in objects.items():
        for line in subprocess.check_output(['nm', '-mU', path], text=True).splitlines():
            if ' external ' not in line: continue
            s = line.split()[-1]
            if s.endswith(('Mn', 'Mp')) and s in have17 and s not in FORCED: twice.append((name, s))
            if s in provided: clash.append((s, provided[s], name))
            if ' private external ' in line: continue
            provided.setdefault(s, name)
            if s.endswith(('QOMQ', 'lF')) and s not in sdk:
                given = [v for k, v in opaque.items() if k in s and s.endswith('QOMQ')] + [v + 'QOMQ' * s.endswith('QOMQ') for k, v in mapped.items() if k in s]
                if len(given) == 1 and given[0] in sdk and given[0] not in have17: provided.setdefault(given[0], name); alias[s] = given[0]
            if s in aliases: provided.setdefault(aliases[s], name); alias[s] = aliases[s]
    for name, path in objects.items():
        for s in defined_names(path): provided.setdefault(s, name) if s.endswith('QOMQ') else None      # the aliases
    classes = [(n, s) for s, n in provided.items() if s.startswith('_OBJC_CLASS_$_') and s in have17]
    twice += classes
    for name, s in twice: print('TYPE TWICE', name, s)
    for s, one, two in clash:
        if s in sdk and s not in have17: print('DEFINED TWICE', s, one, two)
    # The same thing under another spelling. A module that stands for the system's has its name in ours; Swift has short forms for its own
    # types (Sch: TaskExecutor), which only the real module gets; and a property whose accessors have given names has a name of its own,
    # so its descriptor has that too. What is told by the demangled text is found by it.
    readable = lambda names: dict(zip(names, subprocess.run(['xcrun', 'swift-demangle', '--compact'], input='\n'.join(names), capture_output=True, text=True).stdout.split('\n')))
    unknown = [s for s in provided if s.startswith('_$s') and s not in sdk and s not in alias]
    lacking = [s for s in sdk | wanted if s.startswith('_$s') and s not in have17 and s not in provided]
    homes = {n.split('@')[0]: abi for n, _, abi, _ in MODULES + SALVAGED if abi}
    homes.update(EncoreIntents='AppIntents', EncoreIntentFiles='AppIntents', EncoreIntentDisplay='AppIntents', EncoreParameters='AppIntents', EncoreShortcuts='AppIntents')
    rename = re.compile(r'\b(%s)\b' % '|'.join(sorted(homes, key=len, reverse=True)))
    renamed = {}
    for s in (s for _, ss, _, _ in MODULES + SALVAGED for s in ss):
        for own, given in re.findall(r'public (?:static )?var (\w+)[^{\n]*\{\s*(?:nonisolated\s*)?@_silgen_name\("\$s([^"]+)v[gs]"\)', (SHIMS / s).read_text()):
            renamed[own] = '_$s' + given + 'vpMV'
    # An addition to a type of the module it is in: the system's own is part of the type, or of an extension, as it likes.
    same = lambda text: re.sub(r'\(extension in (\w+)\):(?=\1\.)', '', text)
    plain = {}
    for s, text in readable(unknown).items():
        if s.endswith('vpMV'):
            m = re.search(r'\.(\w+) : ', text)
            if m and m[1] in renamed and renamed[m[1]] in sdk and renamed[m[1]] not in provided and renamed[m[1]] not in have17:
                alias[s] = renamed[m[1]]; provided.setdefault(renamed[m[1]], provided[s]); continue
        plain.setdefault(same(rename.sub(lambda m: homes[m[1]], text)), s)
    spelled = 0
    for s, text in readable(lacking).items():
        text = same(text)
        # Of a class there are two: fC, which makes the object, and fc, which gets it. An extension's fC reads like the class's fc.
        if text not in plain: text = text.replace('.__allocating_init(', '.init(', 1)
        if s in provided or text not in plain or plain[text] in alias or s[-2:] == 'fc' != plain[text][-2:]: continue
        alias[plain[text]] = s; provided[s] = provided[plain[text]]; spelled += 1
    print('told by their text', spelled)
    # Apps call the methods of a class through dispatch thunks. A method added to a class the system has is an extension's, which has none, but
    # takes the same arguments: the thunk's name is one more name of the method. (A protocol's thunk is not: it takes a witness table.)
    source_of = {b: a for a, b in alias.items()}
    thunks, calls = {}, {}
    for s in sdk | wanted | exists18:
        method = s[:-4] + 'Tu' if s.endswith('TjTu') else s[:-2] if s.endswith('Tj') else None
        if not method or s in have17 or s in provided or not s.startswith('_$s'): continue
        if any(s[i] == 'C' and s[:i + 1] + 'Mn' in have17 for i in range(4, len(s) - 2)): calls[s] = method
    text_of = readable(sorted(set(calls.values())))
    for s, method in calls.items():
        ours = source_of.get(method, method) if method in provided else plain.get(same(text_of[method]))
        if ours: thunks[s] = ours
    for s, method in thunks.items(): provided[s] = provided[method]
    print('dispatch thunks', len(thunks))
    # A witness table that apps name directly: the compiler makes no symbol for one of another module's protocol, so it is filled at load.
    tables = [s for s in sorted(sdk | wanted) if s.startswith('_$s') and s.endswith('WP') and s not in have17 and s not in provided and s[:-2] + 'Mc' in provided]
    if tables:
        (OUT / 'tables.c').write_text('#define ENCORE_TABLES(X) %s\n#include "%s"\n' % (' '.join('X(t%d, "%s", "%s")' % (i, n, n[:-2] + 'Mc') for i, n in enumerate(tables)),
                                      SHIMS / 'missing/swiftui/WitnessTableList.c'))
        _, code, error = run('tables', CLANG + ['-c', OUT / 'tables.c', '-o', OUT / 'tables.o'])
        if code: sys.exit(error)
        objects['tables'] = OUT / 'tables.o'
        for s in tables: provided[s] = 'tables'
    print('witness tables filled at load', len(tables))
    alias.update(REPLACED)
    have = sorted(s for s in provided if (s in wanted or s in sdk or s in exists18) and s not in have17)
    # A salvaged group that gives nothing the system lacks is not linked.
    idle = {g[0] for g in SALVAGED} - {provided[s] for s in have}
    use = set(objects) - idle
    print('not needed:', ' '.join(sorted(n for n in idle if n in objects)))
    (OUT / 'exports').write_text('\n'.join(have + [s for s in [*FORCED, *REPLACED.values(), *OWN, *STANDINS] if s not in have]) + '\n')
    (OUT / 'aliases').write_text(''.join('%s %s\n' % (a, b) for a, b in [*alias.items(), *((m, s) for s, m in thunks.items())] if b in have or b in REPLACED.values()))
    frameworks = 'CoreLocation Foundation Combine UIKit CoreGraphics StoreKit AppIntents WidgetKit SwiftUI HealthKit AuthenticationServices Contacts CryptoKit AVFoundation CoreMedia ImageIO IOSurface VideoToolbox Metal QuartzCore Charts Translation AVKit Accessibility PencilKit PassKit Symbols Accelerate ExtensionFoundation CoreSpotlight Network Security _AppIntents_SwiftUI _AVKit_SwiftUI _AuthenticationServices_SwiftUI _MapKit_SwiftUI MapKit VisionKit Vision CoreML LocalAuthentication UniformTypeIdentifiers CoreTransferable WebKit ShazamKit Photos JavaScriptCore SwiftData CoreData TipKit CoreText ActivityKit Intents MediaPlayer AudioToolbox CoreAudio CoreVideo QuickLook PhotosUI ContactsUI EventKit UserNotifications BackgroundTasks CoreBluetooth SpriteKit SceneKit ARKit RealityKit GameKit NaturalLanguage Speech CloudKit CoreMotion CoreImage AVFAudio'.split()
    linked = [mac_sdk.as_ios(objects[n], OUT / ('ios_' + objects[n].name)) for n in sorted(use)]
    # Swift asks by another name whether the system is new enough in code for Catalyst, which iOS does not have.
    _, code, error = run('Version', ['clang', '-target', 'arm64-apple-ios17.0', '-c', SHIMS / 'subviews/Version.s', '-o', OUT / 'Version.o'])
    if code: sys.exit(error)
    link = mac_sdk.link_library(OUT / 'EncoreApps17.dylib', [*linked, OUT / 'Version.o'], '/usr/lib/EncoreApps16.dylib', '17.0', REF / 'tbds', REF.parent / '18.6/tbds', frameworks,
                                ['-exported_symbols_list', OUT / 'exports', '-alias_list', OUT / 'aliases'])
    _, code, error = run('link', link)
    print('linked' if not code else 'LINK FAILED\n' + error[-6000:], len(have), 'names from', len(use), 'sources')
    if not code:            # a hidden one is not exported although it is asked for, and an app would get NULL
        real = set(defined_names(OUT / 'EncoreApps17.dylib'))
        hidden = [n for n in [*have, *FORCED, *REPLACED.values(), *OWN, *STANDINS] if n not in real]
        for n in hidden: print('HIDDEN', n)
        missing_ui = sorted(REQUIRED_UI - have17 - real)
        for n in missing_ui: print('MISSING UI', n)
        code = bool(hidden or missing_ui)
    # iOS 18 split these off libswiftDarwin, which iOS 17.0 has whole.
    darwin = REF / 'tbds/libswiftDarwin.dylib.tbd'
    split = set()
    _, empty, error = run('empty', ['clang', '-target', 'arm64-apple-ios17.0', '-x', 'c', '-c', '/dev/null', '-o', OUT / 'empty.o'])
    if empty: sys.exit(error)
    for leaf in ('libswift_errno', 'libswift_stdio', 'libswift_signal'):
        name, code2, error = run(leaf, ['xcrun', 'ld', '-dylib', '-arch', 'arm64', '-platform_version', 'ios', '17.0', mac_sdk.SDK_VERSION, OUT / 'empty.o', '-o', OUT / (leaf + '.dylib'),
                                       '-install_name', '/usr/lib/swift/%s.dylib' % leaf, '-reexport_library', darwin, REF / 'tbds/libSystem.B.dylib.tbd'])
        if code2: print('LINK FAILED', leaf, error[-600:]); code = code or code2
    whole = set(re.findall(r"_\$s[\w$]+", darwin.read_text()))
    for n in (1, 2, 3):
        split |= whole & {'_' + x.lstrip('_') for x in re.findall(r"_\$s[\w$]+", (Path(mac_sdk.SDK) / ('usr/lib/swift/libswift_DarwinFoundation%d.tbd' % n)).read_text())}
    data = OUT / 'data'; data.mkdir(exist_ok=True)
    (data / 'split-overlays.txt').write_text('\n'.join(sorted(split)) + '\n')
    (data / 'forced.txt').write_text('\n'.join([*FORCED, *REPLACED.values(), *OWN]) + '\n')
    (data / 'catalog.tsv').write_text('')
    print('split overlay names', len(split))
    print('of the wanted', len(wanted), 'missing still', len(wanted - set(have)))
    (OUT / 'left').write_text('\n'.join(sorted(wanted - set(have))) + '\n')
    return code or bool(twice)


sys.exit(main())
