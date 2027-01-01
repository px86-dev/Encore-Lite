// SwiftUI of iOS 26 that apps for it count on, in the looks iOS 17 has: glass is a blurred material, glass buttons are bordered capsules, and
// what only tunes how iOS 26 draws its bars changes nothing. Module SwiftUI (module-abi-name).
import SwiftUI
import UIKit

// MARK: - Several views in a row

// What a view builder of the newer SDK makes. Apps fill it in themselves, so the layout is Apple's; it is that of TupleView, which does the work.
@frozen public struct TupleContent<each Content> {
    public var content: (repeat each Content)
}
extension TupleContent: View where repeat each Content: View {
    public var body: Never { fatalError() }
    nonisolated public static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs {
        TupleView<(repeat each Content)>._makeView(view: unsafeBitCast(view, to: _GraphValue<TupleView<(repeat each Content)>>.self), inputs: inputs)
    }
    nonisolated public static func _makeViewList(view: _GraphValue<Self>, inputs: _ViewListInputs) -> _ViewListOutputs {
        TupleView<(repeat each Content)>._makeViewList(view: unsafeBitCast(view, to: _GraphValue<TupleView<(repeat each Content)>>.self), inputs: inputs)
    }
    nonisolated public static func _viewListCount(inputs: _ViewListCountInputs) -> Int? {
        TupleView<(repeat each Content)>._viewListCount(inputs: inputs)
    }
}

// MARK: - Glass
#if !ENCORE_IOS17_GLASS

public struct Glass: Equatable, Sendable {
    enum Kind { case regular, clear, identity }
    var kind: Kind
    var color: Color?
    public static var regular: Glass { Glass(kind: .regular) }
    public static var clear: Glass { Glass(kind: .clear) }
    public static var identity: Glass { Glass(kind: .identity) }
    public func tint(_ color: Color?) -> Glass { var it = self; it.color = color; return it }
    public func interactive(_ isEnabled: Bool = true) -> Glass { self }
}

public struct DefaultGlassEffectShape: Shape {
    public init() {}
    nonisolated public func path(in rect: CGRect) -> Path { Capsule().path(in: rect) }
    nonisolated public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { Capsule().sizeThatFits(proposal) }
}

private struct GlassLook<S: Shape>: ViewModifier {
    let glass: Glass
    let shape: S
    func body(content: Content) -> some View {
        content.background {
            if glass.kind != .identity {
                shape.fill(glass.kind == .clear ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(.regularMaterial))
                    .overlay { if let color = glass.color { shape.fill(color.opacity(0.7)) } }
            }
        }
    }
}

extension View {
    nonisolated public func glassEffect(_ glass: Glass = .regular, in shape: some Shape = DefaultGlassEffectShape()) -> some View {
        modifier(GlassLook(glass: glass, shape: shape))
    }
    @MainActor @preconcurrency public func glassEffectTransition(_ transition: GlassEffectTransition) -> some View { self }
    nonisolated public func glassEffectID(_ id: (some Hashable & Sendable)?, in namespace: Namespace.ID) -> some View { self }
    @MainActor @preconcurrency public func glassEffectUnion(id: (some Hashable & Sendable)?, namespace: Namespace.ID) -> some View { self }
}

public struct GlassEffectTransition: Sendable {
    public static var matchedGeometry: GlassEffectTransition { GlassEffectTransition() }
    public static var materialize: GlassEffectTransition { GlassEffectTransition() }
    public static var identity: GlassEffectTransition { GlassEffectTransition() }
}

@MainActor @preconcurrency public struct GlassEffectContainer<Content: View>: View {
    let content: Content
    public init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) { self.content = content() }
    public var body: some View { content }
}

public struct GlassButtonStyle: PrimitiveButtonStyle {
    let glass: Glass
    public init() { glass = .regular }
    public init(_ glass: Glass) { self.glass = glass }
    public func makeBody(configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(.bordered).buttonBorderShape(.capsule).tint(glass.color)
    }
}
extension PrimitiveButtonStyle where Self == GlassButtonStyle {
    @MainActor @preconcurrency public static func glass(_ glass: Glass) -> Self { GlassButtonStyle(glass) }
}
public struct GlassProminentButtonStyle: PrimitiveButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
    }
}

// MARK: - Buttons that are named by their role

extension ButtonRole {
    // Neither "cancel" nor "destructive" to iOS 17: an alert may have only one of the first.
    fileprivate static func other(_ number: UInt8) -> ButtonRole {
        MemoryLayout<ButtonRole>.size == 1 ? unsafeBitCast(number, to: ButtonRole.self) : .cancel
    }
    public static var confirm: ButtonRole { other(101) }
    public static var close: ButtonRole { other(102) }
}

public struct DefaultButtonLabel: View {
    let role: ButtonRole
    public var body: some View {
        // UIKit has these words in every language.
        let words: (String, String) = role == .close ? ("Close", "xmark") : role == .confirm ? ("Done", "checkmark")
            : role == .destructive ? ("Delete", "trash") : ("Cancel", "xmark")
        Label(Bundle(for: UIView.self).localizedString(forKey: words.0, value: words.0, table: nil), systemImage: words.1)
    }
}
extension Button where Label == DefaultButtonLabel {
    @preconcurrency public init(role: ButtonRole, action: @escaping @MainActor () -> Void) {
        self.init(role: role, action: action) { DefaultButtonLabel(role: role) }
    }
}

// MARK: - Toolbars

public struct SpacerSizing: Sendable {
    let isFlexible: Bool
    public static var flexible: SpacerSizing { SpacerSizing(isFlexible: true) }
    public static var fixed: SpacerSizing { SpacerSizing(isFlexible: false) }
}

// iOS 17 places the items of a navigation bar itself; in the bottom bar a spacer is an item.
public struct ToolbarSpacer: ToolbarContent, CustomizableToolbarContent {
    let isFlexible: Bool
    let placement: ToolbarItemPlacement
    public init(_ sizing: SpacerSizing = .flexible, placement: ToolbarItemPlacement = .automatic) {
        isFlexible = sizing.isFlexible; self.placement = placement
    }
    @ToolbarContentBuilder public var body: some CustomizableToolbarContent {
        ToolbarItem(id: "encore.spacer", placement: placement) {
            if isFlexible && String(describing: placement) == String(describing: ToolbarItemPlacement.bottomBar) { Spacer() }
        }
    }
}

extension ToolbarDefaultItemKind {
    public static var search: ToolbarDefaultItemKind { .sidebarToggle }
}
// The search field is where searchable(_:) puts it.
public struct DefaultToolbarItem: ToolbarContent {
    let placement: ToolbarItemPlacement
    public init(kind: ToolbarDefaultItemKind, placement: ToolbarItemPlacement = .automatic) { self.placement = placement }
    public var body: some ToolbarContent { ToolbarItemGroup(placement: placement) {} }
}

public struct ToolbarItemAxisBehavior: Hashable, Sendable {
    let number: UInt8
    public static var automatic: ToolbarItemAxisBehavior { ToolbarItemAxisBehavior(number: 0) }
    public static var horizontalOnly: ToolbarItemAxisBehavior { ToolbarItemAxisBehavior(number: 1) }
    public static var verticalPreferred: ToolbarItemAxisBehavior { ToolbarItemAxisBehavior(number: 2) }
}

public struct ToolbarItemVisibilityPriority: Hashable, Sendable {
    let number: UInt8
    public static var `default`: ToolbarItemVisibilityPriority { ToolbarItemVisibilityPriority(number: 0) }
    public static var high: ToolbarItemVisibilityPriority { ToolbarItemVisibilityPriority(number: 1) }
    public static var low: ToolbarItemVisibilityPriority { ToolbarItemVisibilityPriority(number: 2) }
}

extension ToolbarContent {
    nonisolated public func sharedBackgroundVisibility(_ visibility: Visibility) -> some ToolbarContent { self }
    nonisolated public func axisBehavior(_ behavior: ToolbarItemAxisBehavior) -> some ToolbarContent { self }
    nonisolated public func visibilityPriority(_ priority: ToolbarItemVisibilityPriority) -> some ToolbarContent { self }
}
extension CustomizableToolbarContent {
    nonisolated public func sharedBackgroundVisibility(_ visibility: Visibility) -> some CustomizableToolbarContent { self }
    nonisolated public func axisBehavior(_ behavior: ToolbarItemAxisBehavior) -> some CustomizableToolbarContent { self }
    nonisolated public func visibilityPriority(_ priority: ToolbarItemVisibilityPriority) -> some CustomizableToolbarContent { self }
}

public struct SearchToolbarBehavior: Hashable, Sendable {
    let number: UInt8
    public static var automatic: SearchToolbarBehavior { SearchToolbarBehavior(number: 0) }
    public static var minimize: SearchToolbarBehavior { SearchToolbarBehavior(number: 1) }
}
extension View {
    nonisolated public func searchToolbarBehavior(_ behavior: SearchToolbarBehavior) -> some View { self }
}

// MARK: - Bars and the edges under them

public struct ScrollEdgeEffectStyle: Hashable, Sendable {
    let number: UInt8
    public static var automatic: ScrollEdgeEffectStyle { ScrollEdgeEffectStyle(number: 0) }
    public static var hard: ScrollEdgeEffectStyle { ScrollEdgeEffectStyle(number: 1) }
    public static var soft: ScrollEdgeEffectStyle { ScrollEdgeEffectStyle(number: 2) }
}
extension View {
    nonisolated public func scrollEdgeEffectStyle(_ style: ScrollEdgeEffectStyle?, for edges: Edge.Set) -> some View { self }
    nonisolated public func scrollEdgeEffectHidden(_ hidden: Bool = true, for edges: Edge.Set = .all) -> some View { self }
    @MainActor @preconcurrency public func backgroundExtensionEffect() -> some View { self }
    @MainActor @preconcurrency public func backgroundExtensionEffect(isEnabled: Bool) -> some View { self }
    nonisolated public func safeAreaBar(edge: VerticalEdge, alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> some View) -> some View {
        safeAreaInset(edge: edge, alignment: alignment, spacing: spacing) { content().background(.bar) }
    }
    nonisolated public func safeAreaBar(edge: HorizontalEdge, alignment: VerticalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> some View) -> some View {
        safeAreaInset(edge: edge, alignment: alignment, spacing: spacing) { content().background(.bar) }
    }
}

// MARK: - Tabs

public struct TabBarMinimizeBehavior: Hashable, Sendable {
    let number: UInt8
    public static var automatic: TabBarMinimizeBehavior { TabBarMinimizeBehavior(number: 0) }
    public static var onScrollDown: TabBarMinimizeBehavior { TabBarMinimizeBehavior(number: 1) }
    public static var onScrollUp: TabBarMinimizeBehavior { TabBarMinimizeBehavior(number: 2) }
    public static var never: TabBarMinimizeBehavior { TabBarMinimizeBehavior(number: 3) }
}
public enum TabViewBottomAccessoryPlacement: Hashable, Sendable { case inline, expanded }
extension EnvironmentValues {
    public var tabViewBottomAccessoryPlacement: TabViewBottomAccessoryPlacement? { .expanded }
    public var toolbarVerticalEdge: HorizontalEdge? { nil }
}
extension View {
    nonisolated public func tabBarMinimizeBehavior(_ behavior: TabBarMinimizeBehavior) -> some View { self }
    nonisolated public func tabViewBottomAccessory<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { content().background(.bar) }
    }
    nonisolated public func tabViewBottomAccessory<Content: View>(isEnabled: Bool, @ViewBuilder content: () -> Content) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { if isEnabled { content().background(.bar) } }
    }
}

// MARK: - Small modifiers

public struct ButtonSizing: Hashable, Sendable {
    let number: UInt8
    public static var automatic: ButtonSizing { ButtonSizing(number: 0) }
    public static var flexible: ButtonSizing { ButtonSizing(number: 1) }
    public static var fitted: ButtonSizing { ButtonSizing(number: 2) }
}
extension EnvironmentValues {
    public var buttonSizing: ButtonSizing { .automatic }
    public var labelReservedIconWidth: CGFloat? { nil }
    public var labelIconToTitleSpacing: CGFloat? { nil }
}
extension View {
    nonisolated public func buttonSizing(_ sizing: ButtonSizing) -> some View { self }
    nonisolated public func labelReservedIconWidth(_ value: CGFloat) -> some View { self }
    nonisolated public func labelIconToTitleSpacing(_ value: CGFloat) -> some View { self }
    nonisolated public func listSectionIndexVisibility(_ visibility: Visibility) -> some View { self }
    nonisolated public func sliderThumbVisibility(_ visibility: Visibility) -> some View { self }
    nonisolated public func navigationSubtitle(_ subtitle: Text) -> some View { self }
    nonisolated public func navigationSubtitle(_ subtitleKey: LocalizedStringKey) -> some View { self }
    @_disfavoredOverload nonisolated public func navigationSubtitle<S: StringProtocol>(_ subtitle: S) -> some View { self }
}
#endif
extension Font {
    public func bold(_ isActive: Bool) -> Font { isActive ? bold() : self }
    public func italic(_ isActive: Bool) -> Font { isActive ? italic() : self }
    public func monospaced(_ isActive: Bool) -> Font { isActive ? monospaced() : self }
    public func smallCaps(_ isActive: Bool) -> Font { isActive ? smallCaps() : self }
    public func lowercaseSmallCaps(_ isActive: Bool) -> Font { isActive ? lowercaseSmallCaps() : self }
    public func uppercaseSmallCaps(_ isActive: Bool) -> Font { isActive ? uppercaseSmallCaps() : self }
}
extension ControlSize: Comparable {
    private var place: Int { ControlSize.allCases.firstIndex(of: self) ?? 0 }
    public static func < (a: ControlSize, b: ControlSize) -> Bool { a.place < b.place }
}
