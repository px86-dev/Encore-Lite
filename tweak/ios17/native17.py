"""Select sources for the 17.0 host, before Swift type checking.

The 16.x implementations maintain private fields on replacement types.
Extending the real SwiftUI types with those methods is invalid even when
the compiler accepts it. Check the platform (never shim) descriptors first.
"""
PLATFORM = {
    '7SwiftUI': {
        'VMn': 'KeyframeTimeline KeyframeAnimator KeyframeTrack PhaseAnimator Section Shader '
               'ScrollTarget ListSectionSpacing ScrollBounceBehavior ContainerBackgroundPlacement ContentUnavailableView',
        'Mp': 'CustomAnimation VisualEffect Keyframes ScrollTargetBehavior TransactionKey',
        'OMn': 'ScrollTransitionPhase',
    },
    '5UIKit': {'Mp': 'UITraitChangeObservable UIHoverEffect', 'VMn': 'UIShape'},
    '7Symbols': {'VMn': 'ReplaceSymbolEffect'},
    '17_StoreKit_SwiftUI': {'VMn': 'ProductView', 'Mp': 'ProductViewStyle', 'OMn': 'EntitlementTaskState'},
    '12CoreLocation': {'VMn': 'CLLocationUpdate', 'CMn': 'CLMonitor'},
}
NATIVE = {
    '_$s' + module + str(len(name)) + name + suffix
    for module, kinds in PLATFORM.items()
    for suffix, names in kinds.items() for name in names.split()
} | {'_$s17_StoreKit_SwiftUI012SubscriptionA4ViewVMn',
     '_$s7SwiftUI4ViewP010_StoreKit_aB0E24productDescriptionHiddenyQrSbF',
     '_$s7SwiftUI4ViewP010_StoreKit_aB0E012subscriptionD20PickerItemBackgroundyQrqd__AA10ShapeStyleRd__lF',
     '_$s7SwiftUI4ViewPAAE21springLoadingBehavioryQrAA06SpringeF0VF',
     '_$s7SwiftUI4ViewP010_StoreKit_aB0E24productDescriptionHiddenyQrSbFQOMQ',
     '_$s7SwiftUI17ButtonBorderShapeV6circleACvgZ',
     '_$s7SwiftUI22ContentUnavailableViewVA2A06SearchdC0V5LabelVRszAE11DescriptionVRs_AE7ActionsVRs0_rlE6search4textACyAgiKGSS_tFZ',
     '_$s10Foundation16AttributedStringV4RunsV17NSAttributesSliceVMn',
     '_$s7SwiftUI11TransactionVy5ValueQzxmcAA0C3KeyRzluig',
     '_$s7SwiftUI11TransactionVy5ValueQzxmcAA0C3KeyRzluis'}


def verify_native(have):
    missing = sorted(s for s in NATIVE if s not in have)
    if missing:
        raise SystemExit('Missing native iOS 17 providers: ' + ', '.join(missing))
    print('Validated', len(NATIVE), 'native providers against iOS 17')


# Sources containing both native APIs and later additions. Keep boundary
# checks strict so upstream reorganization fails loudly during the build.
def project(path, text):
    def without(start, end):
        nonlocal text
        i = text.index(start)
        text = text[:i] + text[text.index(end, i):]

    if path == 'missing/uikit/UIKitSwift.swift':
        # Keep UIAction and zoom transitions. Shapes, text items and traits
        # are supplied by UIKit, including its Swift overlay on iOS 17.
        without('// MARK: - Shapes and hover effects', '// MARK: - UIViewController transitions')
        text = text.replace('import EncoreTraitStub\n', '')
    elif path == 'location/LocationSessions.swift':
        # Native async sequences own CLLocationUpdate construction.
        text = text[:text.index('public struct CLLocationUpdate')].rstrip() + '\n'
    elif path == 'subviews/Older16.swift':
        # Preserve four environment accessors and the circle property
        # descriptor. The circle getter itself is native on 17.0.
        without('// SwiftUI of iOS 16.1', 'private struct BounceKey:')
        without('// MARK: - Sheets', 'extension ButtonBorderShape')
        text = text[:text.index('extension Text {')]
    elif path == 'missing/swiftui/Unavailable.swift':
        # iOS 17 has both search getters, but not the later property
        # descriptor. Use the native search(text:) implementation.
        text = 'import SwiftUI\n' + text[text.index('extension EncoreSwiftUIMissing::ContentUnavailableView where Label == EncoreSwiftUIMissing::SearchUnavailableContent.Label,'):]
        text = text[:text.index('    @MainActor public static func search(text:')] + '}\n'
    elif path == 'subviews/Subview.swift':
        without('public protocol VisualEffect {', '// iOS 16 animates SwiftUI values')
        without('public struct ListSectionSpacing {', 'public struct ContentUnavailableView')
    elif path == 'subviews/Effects.swift':
        without('// More of iOS 17', 'public struct LiftHoverEffect')
        without('extension VisualEffect {', 'public struct HighlightHoverEffect')
        without('// Apps have the exact type of this result', '    public func layoutDirectionBehavior')
        text = text.replace('    public func layoutDirectionBehavior', 'extension View {\n    public func layoutDirectionBehavior')
    elif path == 'subviews/Sections.swift':
        without('extension Section: SectionSource', 'extension SwiftUI.Section: SectionSource')
    elif path == 'subviews/MobileScroll.swift':
        # Retain post-17 named gestures. Native target behavior performs snapping.
        without('/// scrollTargetBehavior(_:)', 'extension View {')
    elif path == 'missing/swiftui/CustomAnimations.swift':
        without('    @available(iOS 17.0, *)\n    public init<A:', '    @available(iOS 17.0, *)\n    public static func timingCurve')
    elif path == 'missing/swiftui/MoreAPI.swift':
        without('// MARK: - Conformances', '@available(iOS 17.0, *)\nextension EncoreSwiftUIMissing::ScrollTarget')
        without('@available(iOS 17.0, *)\nextension EncoreSwiftUIMissing::Shader', '// Apps have the use')
        # The existing GraphicsContext filters execute shaders on iOS 17.
        without('// A context has no place', '// MARK: - Controls')
    elif path == 'missing/swiftui/Scrolling.swift':
        # Only 18+ state is backported. Creating native ScrollTarget and
        # BehaviorContext is SwiftUI's job. The 17.0 protocol has no
        # properties(context:) requirement. See Descriptors17.s.
        without('@available(iOS 18.4, *)\nextension ScrollTargetBehavior {',
                '@available(iOS 17.0, *)\nprivate final class EncorePositionView')
        without('/// Where a behaviour', '@available(iOS 17.0, *)\nprivate struct EncorePositionModifier')
    return text
