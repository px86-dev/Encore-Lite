import EncoreDTS
// The rest of what iOS 17 and 18 added to SwiftUI. Options that only an iPad with a pencil, a window or a hover has, or that iOS 16
// has no place for, are accepted; the others do what they say.
import Observation
import SwiftUI
import Symbols
import UIKit
import UniformTypeIdentifiers

@available(iOS 17.0, *)
public struct AdaptableTabBarPlacement: Hashable, Sendable {
    let kind: UInt8
    public static var automatic: Self { Self(kind: 0) }
    public static var sidebar: Self { Self(kind: 1) }
    public static var tabBar: Self { Self(kind: 2) }
}

@available(iOS 17.0, *)
public struct ButtonRepeatBehavior: Hashable, Sendable {
    let kind: UInt8
    public static var automatic: Self { Self(kind: 0) }
    public static var enabled: Self { Self(kind: 1) }
    public static var disabled: Self { Self(kind: 2) }
}

@available(iOS 17.0, *)
public struct ContentToolbarPlacement: Hashable, Sendable {
    let kind: UInt8
    public static var tabViewSidebar: Self { Self(kind: 0) }
}

@available(iOS 17.0, *)
public struct DismissBehavior: Sendable {
    let kind: UInt8
    public static var destructive: Self { Self(kind: 0) }
    public static var interactive: Self { Self(kind: 1) }
}

@available(iOS 17.0, *)
public struct HandGestureShortcut: Equatable, Sendable {
    let kind: UInt8
    public static var primaryAction: Self { Self(kind: 0) }
}

@available(iOS 17.0, *)
public struct NavigationSplitViewColumn: Hashable, Sendable {
    let kind: UInt8
    public static var sidebar: Self { Self(kind: 0) }
    public static var content: Self { Self(kind: 1) }
    public static var detail: Self { Self(kind: 2) }
}

@available(iOS 17.0, *)
public struct PencilPreferredAction: Hashable, Sendable {
    let kind: UInt8
    public static var ignore: Self { Self(kind: 0) }
    public static var runSystemShortcut: Self { Self(kind: 1) }
    public static var showColorPalette: Self { Self(kind: 2) }
    public static var showContextualPalette: Self { Self(kind: 3) }
    public static var showInkAttributes: Self { Self(kind: 4) }
    public static var switchEraser: Self { Self(kind: 5) }
    public static var switchPrevious: Self { Self(kind: 6) }
}

@available(iOS 17.0, *)
public struct SceneRestorationBehavior: Sendable {
    let kind: UInt8
    public static var automatic: Self { Self(kind: 0) }
    public static var disabled: Self { Self(kind: 1) }
}

@available(iOS 17.0, *)
public struct ScrollInputBehavior: Equatable, Sendable {
    let kind: UInt8
    public static var automatic: Self { Self(kind: 0) }
    public static var enabled: Self { Self(kind: 1) }
    public static var disabled: Self { Self(kind: 2) }
}

@available(iOS 17.0, *)
public struct ScrollInputKind: Equatable, Sendable {
    let kind: UInt8
}

@available(iOS 17.0, *)
public struct SpringLoadingBehavior: Hashable, Sendable {
    let kind: UInt8
    public static var automatic: Self { Self(kind: 0) }
    public static var enabled: Self { Self(kind: 1) }
    public static var disabled: Self { Self(kind: 2) }
}

@available(iOS 17.0, *)
public struct TabBarPlacement: Hashable, Sendable {
    let kind: UInt8
    public static var bottomBar: Self { Self(kind: 0) }
    public static var ornament: Self { Self(kind: 1) }
    public static var pageIndicator: Self { Self(kind: 2) }
    public static var sidebar: Self { Self(kind: 3) }
    public static var topBar: Self { Self(kind: 4) }
}

@available(iOS 17.0, *)
public struct TabCustomizationBehavior: Equatable, Sendable {
    let kind: UInt8
    public static var automatic: Self { Self(kind: 0) }
    public static var reorderable: Self { Self(kind: 1) }
    public static var disabled: Self { Self(kind: 2) }
}

@available(iOS 17.0, *)
public struct TabPlacement: Hashable, Sendable {
    let kind: UInt8
    public static var automatic: Self { Self(kind: 0) }
    public static var pinned: Self { Self(kind: 1) }
    public static var sidebarOnly: Self { Self(kind: 2) }
}

@available(iOS 17.0, *)
public struct TextInputDictationActivation: Equatable, Sendable {
    let kind: UInt8
    public static var onLook: Self { Self(kind: 0) }
    public static var onSelect: Self { Self(kind: 1) }
}

@available(iOS 17.0, *)
public struct TextInputDictationBehavior: Equatable, Sendable {
    let kind: UInt8
    public static var automatic: Self { Self(kind: 0) }
    public static func inline(activation: EncoreSwiftUIMissing::TextInputDictationActivation) -> Self { Self(kind: 1) }
}

@available(iOS 17.0, *)
public struct ToolbarLabelStyle: Equatable, Sendable {
    let kind: UInt8
    public static var automatic: Self { Self(kind: 0) }
}

@available(iOS 17.0, *)
public struct WindowManagerRole: Sendable {
    let kind: UInt8
    public static var automatic: Self { Self(kind: 0) }
}

@available(iOS 17.0, *)
public struct PaletteSelectionEffect: Equatable, Sendable {
    let kind: UInt8
    public static var automatic: Self { Self(kind: 0) }
    public static var custom: Self { Self(kind: 1) }
    public static func symbolVariant(_ variant: SymbolVariants) -> Self { Self(kind: 2) }
}

@available(iOS 17.0, *)
public struct WritingToolsBehavior: Hashable, Sendable {
    let kind: UInt8
    public static var automatic: Self { Self(kind: 0) }
    public static var complete: Self { Self(kind: 1) }
    public static var limited: Self { Self(kind: 2) }
    public static var disabled: Self { Self(kind: 3) }
}

@available(iOS 17.0, *)
public enum TextSelectionAffinity: Hashable, Sendable { case automatic, upstream, downstream }
@available(iOS 18.0, *)
extension EncoreSwiftUIMissing::TextSelection { public var affinity: EncoreSwiftUIMissing::TextSelectionAffinity { .automatic } }

@available(iOS 18.0, *)
extension TextEditor {
    public init(text: Binding<String>, selection: Binding<EncoreSwiftUIMissing::TextSelection?>) { self.init(text: encoreEditedText17(text, selection)) }
}

@available(iOS 17.0, *)
public struct AccessibilityActionCategory: Equatable, Sendable {
    let name: Text
    public static var `default`: Self { Self(Text(verbatim: "")) }
    public static var edit: Self { Self(Text(verbatim: "Edit")) }
    public init(_ name: Text) { self.name = name }
    public init(_ nameKey: LocalizedStringKey) { name = Text(nameKey) }
    @_disfavoredOverload public init(_ name: some StringProtocol) { self.name = Text(name) }
}

@available(iOS 17.0, *)
public struct FileDialogBrowserOptions: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static var enumeratePackages: Self { Self(rawValue: 1) }
    public static var includeHiddenFiles: Self { Self(rawValue: 2) }
    public static var displayFileExtensions: Self { Self(rawValue: 4) }
}

// MARK: - Apple Pencil: iOS 16 reports a double tap to UIKit only

@available(iOS 17.0, *)
public struct PencilHoverPose: Hashable, Sendable {
    public let location: CGPoint
    public let anchor: UnitPoint
    public let zDistance: CGFloat
    public let altitude: Angle
    public let azimuth: Angle
    public let roll: Angle
}
@available(iOS 17.0, *)
public struct PencilDoubleTapGestureValue: Hashable, Sendable { public let hoverPose: EncoreSwiftUIMissing::PencilHoverPose? }
@available(iOS 17.0, *)
public struct PencilSqueezeGestureValue: Hashable, Sendable { public let hoverPose: EncoreSwiftUIMissing::PencilHoverPose? }
@available(iOS 17.0, *)
@frozen public enum PencilSqueezeGesturePhase: Equatable, Sendable {
    case active(EncoreSwiftUIMissing::PencilSqueezeGestureValue), ended(EncoreSwiftUIMissing::PencilSqueezeGestureValue), failed
}
private struct EncorePencil: UIViewRepresentable {
    let action: () -> Void
    final class Target: NSObject, UIPencilInteractionDelegate {
        var action: () -> Void = {}
        func pencilInteractionDidTap(_ interaction: UIPencilInteraction) { action() }
    }
    func makeCoordinator() -> Target { Target() }
    func makeUIView(context: Context) -> UIView {
        let view = UIView(), interaction = UIPencilInteraction()
        interaction.delegate = context.coordinator
        view.isUserInteractionEnabled = true
        view.addInteraction(interaction)
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { context.coordinator.action = action }
}

// MARK: - Symbol transitions

@available(iOS 17.0, *)
@frozen @MainActor @preconcurrency public struct SymbolEffectTransition: Transition {
    @usableFromInline var config: SymbolEffectConfiguration
    @usableFromInline var options: SymbolEffectOptions
    public func body(content: Content, phase: TransitionPhase) -> some View {
        content.opacity(phase.isIdentity ? 1 : 0).scaleEffect(phase.isIdentity ? 1 : 0.6)
    }
}
@available(iOS 17.0, *)
@frozen public struct _SymbolEffectsRemovedModifier: ViewModifier {
    public var isEnabled: Bool
    public init(isEnabled: Bool) { self.isEnabled = isEnabled }
    public func body(content: Content) -> some View { content }
}

// MARK: - A tab bar the user arranges (a sidebar on iPad)

@available(iOS 17.0, *)
public struct TabViewCustomization: Equatable, Sendable, Codable, RawRepresentable {
    public struct SectionCustomization: Sendable {
        public fileprivate(set) var tabOrder: [String]?
        public mutating func resetTabOrder() { tabOrder = nil }
    }
    public struct TabCustomization: Sendable {
        public var sidebarVisibility: Visibility = .automatic
        public var tabBarVisibility: Visibility = .automatic
    }

    // No dictionary entry means automatic. Explicitly visible and hidden
    // must round-trip independently for the sidebar and the compact bar.
    private struct Settings: Codable, Equatable, Sendable {
        var sidebar: [String: Bool] = [:]
        var bar: [String: Bool] = [:]
        var sections: [String: [String]] = [:]
    }
    private var settings = Settings()
    // The RawRepresentable default compares encoded strings and does not
    // emit the concrete equality function used by iOS 18+ callers.
    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.settings == rhs.settings }
    public init() {}
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        settings = try values.decodeIfPresent(Settings.self, forKey: .settings) ?? Settings()
    }
    private enum Keys: String, CodingKey { case settings }
    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: Keys.self)
        try values.encode(settings, forKey: .settings)
    }
    public init?(rawValue: String) {
        if rawValue.isEmpty { self = Self(); return }
        guard let value = try? JSONDecoder().decode(Self.self, from: Data(rawValue.utf8)) else { return nil }
        self = value
    }
    public var rawValue: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? String(decoding: encoder.encode(self), as: UTF8.self)) ?? "{}"
    }
    private func visibility(_ flag: Bool?) -> Visibility {
        guard let flag else { return .automatic }
        return flag ? .visible : .hidden
    }
    private func stored(_ visibility: Visibility) -> Bool? {
        visibility == .automatic ? nil : visibility == .visible
    }
    public mutating func resetSectionOrder() { settings.sections.removeAll() }
    public mutating func resetSectionOrder(for sectionID: String) { settings.sections[sectionID] = nil }
    public mutating func resetVisibility() {
        settings.bar.removeAll()
        settings.sidebar.removeAll()
    }
    public subscript(tab id: String) -> TabCustomization {
        get { TabCustomization(sidebarVisibility: visibility(settings.sidebar[id]), tabBarVisibility: visibility(settings.bar[id])) }
        set {
            settings.sidebar[id] = stored(newValue.sidebarVisibility)
            settings.bar[id] = stored(newValue.tabBarVisibility)
        }
    }
    public subscript(section id: String) -> SectionCustomization {
        get { SectionCustomization(tabOrder: settings.sections[id]) }
        set { settings.sections[id] = newValue.tabOrder }
    }
    public subscript(sectionID id: String) -> [String]? { settings.sections[id] }
    public subscript(sidebarVisibility id: String) -> Visibility {
        get { visibility(settings.sidebar[id]) }
        set { settings.sidebar[id] = stored(newValue) }
    }
}

// MARK: - Tab customization environment

@available(iOS 17.0, *)
private struct EncoreTabSettings17: EnvironmentKey {
    static let defaultValue = EncoreSwiftUIMissing::TabViewCustomization()
}
@available(iOS 17.0, *)
extension EnvironmentValues {
    var encoreTabSettings17: EncoreSwiftUIMissing::TabViewCustomization {
        get { self[EncoreTabSettings17.self] }
        set { self[EncoreTabSettings17.self] = newValue }
    }
}
@available(iOS 17.0, *)
struct EncoreTabVisibility17: ViewModifier {
    let id: String
    @Environment(\.encoreTabSettings17) var settings
    @ViewBuilder func body(content: Content) -> some View {
        if settings[tab: id].tabBarVisibility != .hidden { content }
    }
}
// MARK: - Pictures from an asset catalog, by their generated names

private extension EncoreDTS.ImageResource { var picture: Image { Image(name, bundle: bundle) } }

@available(iOS 17.0, *)
extension Button where Label == SwiftUI.Label<Text, Image> {
    public init(_ title: LocalizedStringKey, image: EncoreDTS.ImageResource, action: @escaping () -> Void) {
        self.init(action: action) { SwiftUI.Label { Text(title) } icon: { image.picture } }
    }
}

@available(iOS 17.0, *)
extension Button where Label == SwiftUI.Label<Text, Image> {
    @_disfavoredOverload public init<S: StringProtocol>(_ title: S, image: EncoreDTS.ImageResource, action: @escaping () -> Void) {
        self.init(action: action) { SwiftUI.Label { Text(title) } icon: { image.picture } }
    }
}

@available(iOS 17.0, *)
extension Button where Label == SwiftUI.Label<Text, Image> {
    public init(_ title: LocalizedStringKey, image: EncoreDTS.ImageResource, role: ButtonRole?, action: @escaping () -> Void) {
        self.init(role: role, action: action) { SwiftUI.Label { Text(title) } icon: { image.picture } }
    }
}

@available(iOS 17.0, *)
extension Button where Label == SwiftUI.Label<Text, Image> {
    @_disfavoredOverload public init<S: StringProtocol>(_ title: S, image: EncoreDTS.ImageResource, role: ButtonRole?, action: @escaping () -> Void) {
        self.init(role: role, action: action) { SwiftUI.Label { Text(title) } icon: { image.picture } }
    }
}

@available(iOS 17.0, *)
extension Menu where Label == SwiftUI.Label<Text, Image>, Content: View {
    public init(_ title: LocalizedStringKey, image: EncoreDTS.ImageResource, @ViewBuilder content: () -> Content) {
        self.init(content: content) { SwiftUI.Label { Text(title) } icon: { image.picture } }
    }
}

@available(iOS 17.0, *)
extension Menu where Label == SwiftUI.Label<Text, Image>, Content: View {
    @_disfavoredOverload public init<S: StringProtocol>(_ title: S, image: EncoreDTS.ImageResource, @ViewBuilder content: () -> Content) {
        self.init(content: content) { SwiftUI.Label { Text(title) } icon: { image.picture } }
    }
}

@available(iOS 17.0, *)
extension Menu where Label == SwiftUI.Label<Text, Image>, Content: View {
    public init(_ title: LocalizedStringKey, image: EncoreDTS.ImageResource, @ViewBuilder content: () -> Content, primaryAction: @escaping () -> Void) {
        self.init(content: content, label: { SwiftUI.Label { Text(title) } icon: { image.picture } }, primaryAction: primaryAction)
    }
}

@available(iOS 17.0, *)
extension Menu where Label == SwiftUI.Label<Text, Image>, Content: View {
    @_disfavoredOverload public init<S: StringProtocol>(_ title: S, image: EncoreDTS.ImageResource, @ViewBuilder content: () -> Content, primaryAction: @escaping () -> Void) {
        self.init(content: content, label: { SwiftUI.Label { Text(title) } icon: { image.picture } }, primaryAction: primaryAction)
    }
}

@available(iOS 17.0, *)
extension Toggle where Label == SwiftUI.Label<Text, Image> {
    public init(_ title: LocalizedStringKey, image: EncoreDTS.ImageResource, isOn: Binding<Bool>) {
        self.init(isOn: isOn) { SwiftUI.Label { Text(title) } icon: { image.picture } }
    }
}

@available(iOS 17.0, *)
extension Toggle where Label == SwiftUI.Label<Text, Image> {
    @_disfavoredOverload public init<S: StringProtocol>(_ title: S, image: EncoreDTS.ImageResource, isOn: Binding<Bool>) {
        self.init(isOn: isOn) { SwiftUI.Label { Text(title) } icon: { image.picture } }
    }
}

@available(iOS 17.0, *)
extension Picker where Label == SwiftUI.Label<Text, Image> {
    public init(_ title: LocalizedStringKey, image: EncoreDTS.ImageResource, selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) {
        self.init(selection: selection, content: content) { SwiftUI.Label { Text(title) } icon: { image.picture } }
    }
}

@available(iOS 17.0, *)
extension Picker where Label == SwiftUI.Label<Text, Image> {
    @_disfavoredOverload public init<S: StringProtocol>(_ title: S, image: EncoreDTS.ImageResource, selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) {
        self.init(selection: selection, content: content) { SwiftUI.Label { Text(title) } icon: { image.picture } }
    }
}

#if !ENCORE_IOS15
@available(iOS 17.0, *)
extension ControlGroup {
    public init<C: View>(_ title: LocalizedStringKey, image: EncoreDTS.ImageResource, @ViewBuilder content: () -> C) where Content == LabeledControlGroupContent<C, SwiftUI.Label<Text, Image>> {
        self.init(content: content) { SwiftUI.Label { Text(title) } icon: { image.picture } }
    }
}

@available(iOS 17.0, *)
extension ControlGroup {
    @_disfavoredOverload public init<C: View, S: StringProtocol>(_ title: S, image: EncoreDTS.ImageResource, @ViewBuilder content: () -> C) where Content == LabeledControlGroupContent<C, SwiftUI.Label<Text, Image>> {
        self.init(content: content) { SwiftUI.Label { Text(title) } icon: { image.picture } }
    }
}
#endif

// MARK: - Split views that say which column a phone starts with

#if !ENCORE_IOS15
@available(iOS 17.0, *)
extension NavigationSplitView {
    public init(columnVisibility: Binding<NavigationSplitViewVisibility>, preferredCompactColumn: Binding<EncoreSwiftUIMissing::NavigationSplitViewColumn>,
                @ViewBuilder sidebar: () -> Sidebar, @ViewBuilder content: () -> Content, @ViewBuilder detail: () -> Detail) {
        self.init(columnVisibility: columnVisibility, sidebar: sidebar, content: content, detail: detail)
    }
    public init(preferredCompactColumn: Binding<EncoreSwiftUIMissing::NavigationSplitViewColumn>,
                @ViewBuilder sidebar: () -> Sidebar, @ViewBuilder content: () -> Content, @ViewBuilder detail: () -> Detail) {
        self.init(sidebar: sidebar, content: content, detail: detail)
    }
    public init(columnVisibility: Binding<NavigationSplitViewVisibility>, preferredCompactColumn: Binding<EncoreSwiftUIMissing::NavigationSplitViewColumn>,
                @ViewBuilder sidebar: () -> Sidebar, @ViewBuilder detail: () -> Detail) where Content == EmptyView {
        self.init(columnVisibility: columnVisibility, sidebar: sidebar, detail: detail)
    }
    public init(preferredCompactColumn: Binding<EncoreSwiftUIMissing::NavigationSplitViewColumn>,
                @ViewBuilder sidebar: () -> Sidebar, @ViewBuilder detail: () -> Detail) where Content == EmptyView {
        self.init(sidebar: sidebar, detail: detail)
    }
}
#endif

// MARK: - Environment

private struct EncoreValue<Name>: EnvironmentKey { static var defaultValue: Any? { nil } }
@available(iOS 17.0, *)
extension EnvironmentValues {
    public var isSceneCaptured: Bool { UIScreen.main.isCaptured }
    public var accessibilityAssistiveAccessEnabled: Bool { false }
    public var buttonRepeatBehavior: EncoreSwiftUIMissing::ButtonRepeatBehavior {
        get { self[EncoreValue<Encore_buttonRepeatBehavior>.self] as? EncoreSwiftUIMissing::ButtonRepeatBehavior ?? .automatic }
        set { self[EncoreValue<Encore_buttonRepeatBehavior>.self] = newValue }
    }
    public var isFocusEffectEnabled: Bool {
        get { self[EncoreValue<Encore_isFocusEffectEnabled>.self] as? Bool ?? true }
        set { self[EncoreValue<Encore_isFocusEffectEnabled>.self] = newValue }
    }
    public var isHoverEffectEnabled: Bool {
        get { self[EncoreValue<Encore_isHoverEffectEnabled>.self] as? Bool ?? true }
        set { self[EncoreValue<Encore_isHoverEffectEnabled>.self] = newValue }
    }
    public var isTabBarShowingSections: Bool { false }
    public var isUserAuthenticationEnabled: Bool { false }
    public var labelsVisibility: Visibility {
        get { self[EncoreValue<Encore_labelsVisibility>.self] as? Visibility ?? .automatic }
        set { self[EncoreValue<Encore_labelsVisibility>.self] = newValue }
    }
    public var preferredPencilDoubleTapAction: EncoreSwiftUIMissing::PencilPreferredAction { .switchEraser }
    public var preferredPencilSqueezeAction: EncoreSwiftUIMissing::PencilPreferredAction { .showContextualPalette }
    public var springLoadingBehavior: EncoreSwiftUIMissing::SpringLoadingBehavior {
        get { self[EncoreValue<Encore_springLoadingBehavior>.self] as? EncoreSwiftUIMissing::SpringLoadingBehavior ?? .automatic }
        set { self[EncoreValue<Encore_springLoadingBehavior>.self] = newValue }
    }
    public var tabBarPlacement: EncoreSwiftUIMissing::TabBarPlacement? { .bottomBar }
    public var textSelectionAffinity: EncoreSwiftUIMissing::TextSelectionAffinity {
        get { self[EncoreValue<Encore_textSelectionAffinity>.self] as? EncoreSwiftUIMissing::TextSelectionAffinity ?? .automatic }
        set { self[EncoreValue<Encore_textSelectionAffinity>.self] = newValue }
    }
    public var toolbarLabelStyle: EncoreSwiftUIMissing::ToolbarLabelStyle? {
        get { self[EncoreValue<Encore_toolbarLabelStyle>.self] as? EncoreSwiftUIMissing::ToolbarLabelStyle ?? nil }
        set { self[EncoreValue<Encore_toolbarLabelStyle>.self] = newValue }
    }
    public var writingToolsBehavior: EncoreSwiftUIMissing::WritingToolsBehavior? {
        get { self[EncoreValue<Encore_writingToolsBehavior>.self] as? EncoreSwiftUIMissing::WritingToolsBehavior ?? nil }
        set { self[EncoreValue<Encore_writingToolsBehavior>.self] = newValue }
    }
}
private enum Encore_buttonRepeatBehavior {}
private enum Encore_isFocusEffectEnabled {}
private enum Encore_isHoverEffectEnabled {}
private enum Encore_labelsVisibility {}
private enum Encore_springLoadingBehavior {}
private enum Encore_textSelectionAffinity {}
private enum Encore_toolbarLabelStyle {}
private enum Encore_writingToolsBehavior {}

// MARK: - Accessibility, only when enabled

@available(iOS 17.0, *)
extension View {
    public func accessibilityLabel(_ label: Text, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityLabel(label) : accessibilityAddTraits([])
    }
    public func accessibilityLabel(_ label: LocalizedStringKey, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityLabel(label) : accessibilityAddTraits([])
    }
    @_disfavoredOverload public func accessibilityLabel<S: StringProtocol>(_ label: S, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityLabel(label) : accessibilityAddTraits([])
    }
    public func accessibilityHint(_ hint: Text, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityHint(hint) : accessibilityAddTraits([])
    }
    public func accessibilityHint(_ hint: LocalizedStringKey, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityHint(hint) : accessibilityAddTraits([])
    }
    @_disfavoredOverload public func accessibilityHint<S: StringProtocol>(_ hint: S, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityHint(hint) : accessibilityAddTraits([])
    }
    public func accessibilityValue(_ value: Text, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityValue(value) : accessibilityAddTraits([])
    }
    public func accessibilityValue(_ value: LocalizedStringKey, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityValue(value) : accessibilityAddTraits([])
    }
    @_disfavoredOverload public func accessibilityValue<S: StringProtocol>(_ value: S, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityValue(value) : accessibilityAddTraits([])
    }
    public func accessibilityInputLabels(_ inputLabels: [Text], isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityInputLabels(inputLabels) : accessibilityAddTraits([])
    }
    public func accessibilityInputLabels(_ inputLabels: [LocalizedStringKey], isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityInputLabels(inputLabels) : accessibilityAddTraits([])
    }
    @_disfavoredOverload public func accessibilityInputLabels<S: StringProtocol>(_ inputLabels: [S], isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityInputLabels(inputLabels) : accessibilityAddTraits([])
    }
    public func accessibilityActivationPoint(_ activationPoint: CGPoint, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityActivationPoint(activationPoint) : accessibilityAddTraits([])
    }
    public func accessibilityActivationPoint(_ activationPoint: UnitPoint, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityActivationPoint(activationPoint) : accessibilityAddTraits([])
    }
    public func accessibilityHidden(_ hidden: Bool, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityHidden(hidden) : accessibilityAddTraits([])
    }
    public func accessibilityIdentifier(_ identifier: String, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityIdentifier(identifier) : accessibilityAddTraits([])
    }
    public func accessibilityRespondsToUserInteraction(_ respondsToUserInteraction: Bool, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityRespondsToUserInteraction(respondsToUserInteraction) : accessibilityAddTraits([])
    }
    public func accessibilityDragPoint(_ point: UnitPoint, description: Text, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { accessibilityAddTraits([]) }
    public func accessibilityDragPoint(_ point: UnitPoint, description: LocalizedStringKey, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { accessibilityAddTraits([]) }
    @_disfavoredOverload public func accessibilityDragPoint<S: StringProtocol>(_ point: UnitPoint, description: S, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { accessibilityAddTraits([]) }
    public func accessibilityDropPoint(_ point: UnitPoint, description: Text, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { accessibilityAddTraits([]) }
    public func accessibilityDropPoint(_ point: UnitPoint, description: LocalizedStringKey, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { accessibilityAddTraits([]) }
    @_disfavoredOverload public func accessibilityDropPoint<S: StringProtocol>(_ point: UnitPoint, description: S, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { accessibilityAddTraits([]) }
}

@available(iOS 17.0, *)
extension ModifiedContent where Modifier == AccessibilityAttachmentModifier {
    public func accessibilityLabel(_ label: Text, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityLabel(label) : accessibilityAddTraits([])
    }
    public func accessibilityLabel(_ label: LocalizedStringKey, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityLabel(label) : accessibilityAddTraits([])
    }
    @_disfavoredOverload public func accessibilityLabel<S: StringProtocol>(_ label: S, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityLabel(label) : accessibilityAddTraits([])
    }
    public func accessibilityHint(_ hint: Text, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityHint(hint) : accessibilityAddTraits([])
    }
    public func accessibilityHint(_ hint: LocalizedStringKey, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityHint(hint) : accessibilityAddTraits([])
    }
    @_disfavoredOverload public func accessibilityHint<S: StringProtocol>(_ hint: S, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityHint(hint) : accessibilityAddTraits([])
    }
    public func accessibilityValue(_ value: Text, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityValue(value) : accessibilityAddTraits([])
    }
    public func accessibilityValue(_ value: LocalizedStringKey, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityValue(value) : accessibilityAddTraits([])
    }
    @_disfavoredOverload public func accessibilityValue<S: StringProtocol>(_ value: S, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityValue(value) : accessibilityAddTraits([])
    }
    public func accessibilityInputLabels(_ inputLabels: [Text], isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityInputLabels(inputLabels) : accessibilityAddTraits([])
    }
    public func accessibilityInputLabels(_ inputLabels: [LocalizedStringKey], isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityInputLabels(inputLabels) : accessibilityAddTraits([])
    }
    @_disfavoredOverload public func accessibilityInputLabels<S: StringProtocol>(_ inputLabels: [S], isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityInputLabels(inputLabels) : accessibilityAddTraits([])
    }
    public func accessibilityActivationPoint(_ activationPoint: CGPoint, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityActivationPoint(activationPoint) : accessibilityAddTraits([])
    }
    public func accessibilityActivationPoint(_ activationPoint: UnitPoint, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityActivationPoint(activationPoint) : accessibilityAddTraits([])
    }
    public func accessibilityHidden(_ hidden: Bool, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityHidden(hidden) : accessibilityAddTraits([])
    }
    public func accessibilityIdentifier(_ identifier: String, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityIdentifier(identifier) : accessibilityAddTraits([])
    }
    public func accessibilityRespondsToUserInteraction(_ respondsToUserInteraction: Bool, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityRespondsToUserInteraction(respondsToUserInteraction) : accessibilityAddTraits([])
    }
    public func accessibilityDragPoint(_ point: UnitPoint, description: Text, isEnabled: Bool) -> ModifiedContent<Content, Modifier> { accessibilityAddTraits([]) }
    public func accessibilityDragPoint(_ point: UnitPoint, description: LocalizedStringKey, isEnabled: Bool) -> ModifiedContent<Content, Modifier> { accessibilityAddTraits([]) }
    @_disfavoredOverload public func accessibilityDragPoint<S: StringProtocol>(_ point: UnitPoint, description: S, isEnabled: Bool) -> ModifiedContent<Content, Modifier> { accessibilityAddTraits([]) }
    public func accessibilityDropPoint(_ point: UnitPoint, description: Text, isEnabled: Bool) -> ModifiedContent<Content, Modifier> { accessibilityAddTraits([]) }
    public func accessibilityDropPoint(_ point: UnitPoint, description: LocalizedStringKey, isEnabled: Bool) -> ModifiedContent<Content, Modifier> { accessibilityAddTraits([]) }
    @_disfavoredOverload public func accessibilityDropPoint<S: StringProtocol>(_ point: UnitPoint, description: S, isEnabled: Bool) -> ModifiedContent<Content, Modifier> { accessibilityAddTraits([]) }
}

// MARK: - Modifiers

private struct EncoreInspectorWidth: PreferenceKey {
    static var defaultValue: CGFloat { 270 }
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
/// Beside the content where there is room, a sheet where there is not.
private struct EncoreInspector<Panel: View>: ViewModifier {
    let isPresented: Binding<Bool>
    let panel: Panel
    private var size = Environment(\.horizontalSizeClass)
    private var width = State(initialValue: CGFloat(270))
    init(isPresented: Binding<Bool>, panel: Panel) {
        self.isPresented = isPresented
        self.panel = panel
    }
    func body(content: Content) -> some View {
        if size.wrappedValue == .compact {
#if ENCORE_IOS15
            content.sheet(isPresented: isPresented) { panel }
#else
            content.sheet(isPresented: isPresented) { panel.presentationDetents([.medium, .large]) }
#endif
        } else {
            HStack(spacing: 0) {
                content.frame(maxWidth: .infinity)
                if isPresented.wrappedValue {
                    Divider()
                    panel.frame(width: width.wrappedValue).onPreferenceChange(EncoreInspectorWidth.self) { width.wrappedValue = $0 }
                }
            }
        }
    }
}
private struct EncoreCancelled: ViewModifier {
    let isPresented: Binding<Bool>
    let cancelled: () -> Void
    let finished: () -> Bool
    // iOS 16 closes a file picker without a word when the user cancels.
    func body(content: Content) -> some View {
        content.onChange(of: isPresented.wrappedValue) { shown in
            if !shown { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if !finished() { cancelled() } } }
        }
    }
}
private final class EncoreFlag { var value = false }
private struct EncoreHover: ViewModifier {
    let effect: HoverEffect?
    func body(content: Content) -> some View { if let effect { content.hoverEffect(effect) } else { content } }
}

@available(iOS 17.0, *)
extension View {
    public func inspector<V: View>(isPresented: Binding<Bool>, @ViewBuilder content: () -> V) -> some View {
        modifier(EncoreInspector(isPresented: isPresented, panel: content()))
    }
    public func inspectorColumnWidth(_ width: CGFloat) -> some View { preference(key: EncoreInspectorWidth.self, value: width) }
    public func inspectorColumnWidth(min: CGFloat? = nil, ideal: CGFloat, max: CGFloat? = nil) -> some View {
        preference(key: EncoreInspectorWidth.self, value: ideal)
    }
    public func fileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType], allowsMultipleSelection: Bool,
                             onCompletion: @escaping (Result<[URL], any Error>) -> Void, onCancellation: @escaping () -> Void) -> some View {
        let done = EncoreFlag()
        return fileImporter(isPresented: isPresented, allowedContentTypes: allowedContentTypes, allowsMultipleSelection: allowsMultipleSelection) {
            done.value = true
            onCompletion($0)
        }.modifier(EncoreCancelled(isPresented: isPresented, cancelled: onCancellation, finished: { done.value }))
    }
    public func fileMover(isPresented: Binding<Bool>, file: URL?, onCompletion: @escaping (Result<URL, any Error>) -> Void,
                          onCancellation: @escaping () -> Void) -> some View {
        fileMover(isPresented: isPresented, file: file, onCompletion: onCompletion)
    }
    public func fileMover<C: Collection>(isPresented: Binding<Bool>, files: C, onCompletion: @escaping (Result<[URL], any Error>) -> Void,
                                         onCancellation: @escaping () -> Void) -> some View where C.Element == URL {
        fileMover(isPresented: isPresented, files: files, onCompletion: onCompletion)
    }
    public func fileExporter<D: ReferenceFileDocument>(isPresented: Binding<Bool>, document: D?, contentTypes: [UTType] = [], defaultFilename: String? = nil,
                                                       onCompletion: @escaping (Result<URL, any Error>) -> Void,
                                                       onCancellation: @escaping () -> Void = {}) -> some View {
        fileExporter(isPresented: isPresented, document: document, contentType: contentTypes.first ?? D.writableContentTypes.first ?? .data,
                     defaultFilename: defaultFilename, onCompletion: onCompletion)
    }
    public func fileExporter<C: Collection>(isPresented: Binding<Bool>, documents: C, contentTypes: [UTType] = [],
                                            onCompletion: @escaping (Result<[URL], any Error>) -> Void,
                                            onCancellation: @escaping () -> Void = {}) -> some View where C.Element: FileDocument {
        fileExporter(isPresented: isPresented, documents: documents, contentType: contentTypes.first ?? C.Element.writableContentTypes.first ?? .data,
                     onCompletion: onCompletion)
    }

    public func hoverEffect(_ effect: HoverEffect = .automatic, isEnabled: Bool = true) -> some View {
        modifier(EncoreHover(effect: isEnabled ? effect : nil))
    }
    public func onPencilDoubleTap(perform action: @escaping (EncoreSwiftUIMissing::PencilDoubleTapGestureValue) -> Void) -> some View {
        background(EncorePencil { action(.init(hoverPose: nil)) })
    }
    public func accessibilityActions<C: View>(category: EncoreSwiftUIMissing::AccessibilityActionCategory, @ViewBuilder _ content: () -> C) -> some View {
#if ENCORE_IOS15
        self
#else
        accessibilityActions(content)
#endif
    }

    // The result type of this one is compiled into apps (it is inlinable in the SDK).
    public func writingToolsBehavior(_ behavior: EncoreSwiftUIMissing::WritingToolsBehavior) -> some View { environment(\.writingToolsBehavior, behavior) }
    public func allowsWindowActivationEvents(_ value: Bool? = true) -> some View { self }
    public func defaultAdaptableTabBarPlacement(_ defaultPlacement: EncoreSwiftUIMissing::AdaptableTabBarPlacement = .automatic) -> some View { self }
    public func defaultHoverEffect(_ effect: HoverEffect?) -> some View { self }
    public func dialogSuppressionToggle(_ titleKey: LocalizedStringKey, isSuppressed: Binding<Bool>) -> some View { self }
    public func dialogSuppressionToggle<S: StringProtocol>(_ title: S, isSuppressed: Binding<Bool>) -> some View { self }
    public func dialogSuppressionToggle(_ label: Text, isSuppressed: Binding<Bool>) -> some View { self }
    public func dialogSuppressionToggle(isSuppressed: Binding<Bool>) -> some View { self }
    public func documentBrowserContextMenu<C: View>(@ViewBuilder _ menu: @escaping ([URL]?) -> C) -> some View { self }
    public func fileDialogBrowserOptions(_ options: EncoreSwiftUIMissing::FileDialogBrowserOptions) -> some View { self }
    public func fileDialogConfirmationLabel<S: StringProtocol>(_ label: S) -> some View { self }
    public func fileDialogConfirmationLabel(_ label: Text?) -> some View { self }
    public func fileDialogConfirmationLabel(_ labelKey: LocalizedStringKey) -> some View { self }
    public func fileDialogCustomizationID(_ id: String) -> some View { self }
    public func fileDialogDefaultDirectory(_ defaultDirectory: URL?) -> some View { self }
    public func fileDialogImportsUnresolvedAliases(_ imports: Bool) -> some View { self }
    public func fileDialogMessage(_ message: Text?) -> some View { self }
    public func fileDialogMessage(_ messageKey: LocalizedStringKey) -> some View { self }
    public func fileDialogMessage<S: StringProtocol>(_ message: S) -> some View { self }
    public func fileDialogURLEnabled(_ predicate: Predicate<URL>) -> some View { self }
    public func fileExporterFilenameLabel(_ label: Text?) -> some View { self }
    public func fileExporterFilenameLabel(_ labelKey: LocalizedStringKey) -> some View { self }
    public func fileExporterFilenameLabel<S: StringProtocol>(_ label: S) -> some View { self }
    public func handGestureShortcut(_ shortcut: EncoreSwiftUIMissing::HandGestureShortcut, isEnabled: Bool = true) -> some View { self }
    public func onKeyPress(characters: CharacterSet, phases: KeyPress.Phases = [.down, .repeat], action: @escaping (KeyPress) -> KeyPress.Result) -> some View { self }
    public func onPencilSqueeze(perform action: @escaping (EncoreSwiftUIMissing::PencilSqueezeGesturePhase) -> Void) -> some View { self }
    public func paletteSelectionEffect(_ effect: EncoreSwiftUIMissing::PaletteSelectionEffect) -> some View { self }
    public func scrollInputBehavior(_ behavior: EncoreSwiftUIMissing::ScrollInputBehavior, for input: EncoreSwiftUIMissing::ScrollInputKind) -> some View { self }
    public func searchDictationBehavior(_ dictationBehavior: EncoreSwiftUIMissing::TextInputDictationBehavior) -> some View { self }
    @_silgen_name("$s7SwiftUI4ViewPAAE21springLoadingBehavioryQrAA06SpringeF0VF")
    public func springLoadingBehavior(_ behavior: EncoreSwiftUIMissing::SpringLoadingBehavior) -> some View {
        environment(\.springLoadingBehavior, behavior)
    }
    public func tabViewCustomization(_ customization: Binding<EncoreSwiftUIMissing::TabViewCustomization>?) -> some View {
        environment(\.encoreTabSettings17, customization?.wrappedValue ?? .init())
    }
    public func buttonRepeatBehavior(_ behavior: EncoreSwiftUIMissing::ButtonRepeatBehavior) -> some View { self }
    public func focusEffectDisabled(_ disabled: Bool = true) -> some View { self }
    public func hoverEffectDisabled(_ disabled: Bool = true) -> some View { self }
    public func contentToolbar<C: View>(for placement: EncoreSwiftUIMissing::ContentToolbarPlacement, @ViewBuilder content: () -> C) -> some View {
        let controls = content()
        return toolbar { ToolbarItemGroup(placement: .automatic) { controls } }
    }
    public func contentToolbar<C: ToolbarContent>(for placement: EncoreSwiftUIMissing::ContentToolbarPlacement, @ToolbarContentBuilder content: () -> C) -> some View {
        let controls = content()
        return toolbar { controls }
    }
}

@available(iOS 18.0, *)
extension View { public func defaultHoverEffect(_ effect: some CustomHoverEffect) -> some View { self } }
@available(iOS 17.0, *)
extension Scene {
    public func environmentObject<T: ObservableObject>(_ object: T) -> some Scene { self }
    public func persistentSystemOverlays(_ preferredVisibility: Visibility) -> some Scene { self }
    public func restorationBehavior(_ behavior: EncoreSwiftUIMissing::SceneRestorationBehavior) -> some Scene { self }
    public func windowManagerRole(_ role: EncoreSwiftUIMissing::WindowManagerRole) -> some Scene { self }
    public func documentBrowserContextMenu<C: View>(@ViewBuilder _ menu: @escaping ([URL]?) -> C) -> some Scene { self }
}

@available(iOS 17.0, *)
extension Transaction { public var dismissBehavior: EncoreSwiftUIMissing::DismissBehavior { get { .interactive } set {} } }
@available(iOS 17.0, *)
extension TabViewStyle where Self == EncoreSwiftUIMissing::TabBarOnlyTabViewStyle { public static var tabBarOnly: Self { Self() } }
#if !ENCORE_IOS15
@available(iOS 17.0, *)
extension ContentTransition { public static var symbolEffect: ContentTransition { .opacity } }
#endif
@available(iOS 17.0, *)
extension ContentShapeKinds { public static var accessibility: ContentShapeKinds { .interaction } }
@available(iOS 17.0, *)
extension UIView {
    @available(iOS 18.0, *)
    @MainActor public static func animate(with animation: Animation = .default, changes: () -> Void, completion: (() -> Void)? = nil) {
        UIView.animate(animation, changes: changes, completion: completion)
    }
}
@available(iOS 17.0, *)
extension Text {
    public struct Scale: Sendable, Hashable {
        let isSecondary: Bool
        public static var `default`: Self { Self(isSecondary: false) }
        public static var secondary: Self { Self(isSecondary: true) }
    }
    // A smaller size only for text whose size is known: iOS 16 has no scale of its own.
    public func textScale(_ scale: Text.EncoreSwiftUIMissing::Scale, isEnabled: Bool = true) -> Text { self }
    public func typesettingLanguage(_ language: Locale.Language, isEnabled: Bool = true) -> Text { self }
    public func typesettingLanguage(_ language: EncoreSwiftUIMissing::TypesettingLanguage, isEnabled: Bool = true) -> Text { self }
}
@available(iOS 17.0, *)
extension View {
    public func textScale(_ scale: Text.EncoreSwiftUIMissing::Scale, isEnabled: Bool = true) -> some View { self }
    public func gesture<G: Gesture>(_ gesture: G, name: String?, isEnabled: Bool = true) -> some View { self.gesture(gesture, including: isEnabled ? .all : .subviews) }
    public func highPriorityGesture<G: Gesture>(_ gesture: G, name: String?, isEnabled: Bool = true) -> some View {
        self.highPriorityGesture(gesture, including: isEnabled ? .all : .subviews)
    }
}

@available(iOS 17.0, *)
extension EncoreSwiftUIMissing::TabContent {
    nonisolated public func accessibilityHint<S: StringProtocol>(_ hint: S, isEnabled: Bool = true) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { view in Group { if isEnabled { view.accessibilityHint(Text(verbatim: String(hint))) } else { view } } }
    }
    nonisolated public func accessibilityHint(_ hintKey: LocalizedStringKey, isEnabled: Bool = true) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { view in Group { if isEnabled { view.accessibilityHint(Text(hintKey)) } else { view } } }
    }
    nonisolated public func accessibilityLabel<S: StringProtocol>(_ label: S, isEnabled: Bool = true) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { view in Group { if isEnabled { view.accessibilityLabel(Text(verbatim: String(label))) } else { view } } }
    }
    nonisolated public func accessibilityValue(_ valueKey: LocalizedStringKey, isEnabled: Bool = true) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { view in Group { if isEnabled { view.accessibilityValue(Text(valueKey)) } else { view } } }
    }
    nonisolated public func accessibilityValue<S: StringProtocol>(_ value: S, isEnabled: Bool = true) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { view in Group { if isEnabled { view.accessibilityValue(Text(verbatim: String(value))) } else { view } } }
    }
    nonisolated public func accessibilityInputLabels(_ inputLabels: [Text], isEnabled: Bool = true) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { view in Group { if isEnabled { view.accessibilityInputLabels(inputLabels) } else { view } } }
    }
    nonisolated public func accessibilityInputLabels(_ inputLabelKeys: [LocalizedStringKey], isEnabled: Bool = true) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { view in Group { if isEnabled { view.accessibilityInputLabels(inputLabelKeys.map { Text($0) }) } else { view } } }
    }
    nonisolated public func accessibilityInputLabels<S: StringProtocol>(_ inputLabels: [S], isEnabled: Bool = true) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { view in Group { if isEnabled { view.accessibilityInputLabels(inputLabels.map { Text(verbatim: String($0)) }) } else { view } } }
    }
    nonisolated public func contextMenu<M: View>(@ViewBuilder menuItems: () -> M) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        let items = menuItems()
        return with { $0.contextMenu { items } }
    }
    nonisolated public func customizationBehavior(_ behavior: EncoreSwiftUIMissing::TabCustomizationBehavior, for placements: EncoreSwiftUIMissing::AdaptableTabBarPlacement...) -> some EncoreSwiftUIMissing::TabContent<TabValue> { self }
    nonisolated public func defaultVisibility(_ visibility: Visibility, for placements: EncoreSwiftUIMissing::AdaptableTabBarPlacement...) -> some EncoreSwiftUIMissing::TabContent<TabValue> { self }
#if !ENCORE_IOS15
    nonisolated public func draggable<T: Transferable>(_ payload: @autoclosure @escaping () -> T) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { $0.draggable(payload()) }
    }
    nonisolated public func dropDestination<T: Transferable>(for payloadType: T.Type = T.self, action: @escaping ([T]) -> Void) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { $0.dropDestination(for: payloadType) { items, _ in action(items); return true } }
    }
#endif
    nonisolated public func popover<Content: View>(isPresented: Binding<Bool>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds), arrowEdge: Edge? = nil, @ViewBuilder content: @escaping () -> Content) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { $0.popover(isPresented: isPresented, attachmentAnchor: attachmentAnchor, arrowEdge: arrowEdge ?? .top, content: content) }
    }
    nonisolated public func popover<Item: Identifiable, Content: View>(item: Binding<Item?>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds), arrowEdge: Edge? = nil, @ViewBuilder content: @escaping (Item) -> Content) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { $0.popover(item: item, attachmentAnchor: attachmentAnchor, arrowEdge: arrowEdge ?? .top, content: content) }
    }
    nonisolated public func sectionActions<Content: View>(@ViewBuilder content: () -> Content) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        let actions = content()
        return with { $0.contextMenu { actions } }
    }
    nonisolated public func springLoadingBehavior(_ behavior: EncoreSwiftUIMissing::SpringLoadingBehavior) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { $0.springLoadingBehavior(behavior) }
    }
    nonisolated public func swipeActions<T: View>(edge: HorizontalEdge = .trailing, allowsFullSwipe: Bool = true, @ViewBuilder content: () -> T) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        let actions = content()
        return with { $0.swipeActions(edge: edge, allowsFullSwipe: allowsFullSwipe) { actions } }
    }
    nonisolated public func tabPlacement(_ placement: EncoreSwiftUIMissing::TabPlacement) -> some EncoreSwiftUIMissing::TabContent<TabValue> { self }
}

// MARK: - Clocks written the way the system writes them (iOS 18)

@available(iOS 18.0, *)
public enum SystemFormatStyle: Sendable {
    private static func clock(_ seconds: Double, hours: Bool, fields: Int, precision: Duration, locale: Locale) -> AttributedString {
        let fraction = Double(precision.components.seconds) + Double(precision.components.attoseconds) / 1e18
        let step = max(fraction, 0.001), rounded = (seconds / step).rounded(.towardZero) * step, whole = Int(rounded)
        var parts: [String] = []
        let h = whole / 3600, m = whole / 60 % 60, s = whole % 60
        if hours, h > 0 || fields > 3 && whole >= 3600 { parts = [String(h), String(format: "%02d", m), String(format: "%02d", s)] }
        else { parts = [String(whole / 60), String(format: "%02d", s)] }
        var text = parts.prefix(max(2, fields)).joined(separator: ":")
        if step < 1, parts.count < fields || h == 0 {
            let digits = min(3, max(1, Int((-log10(step)).rounded(.up))))
            text += (locale.decimalSeparator ?? ".") + String(String(format: "%.\(digits)f", rounded - Double(whole)).dropFirst(2))
        }
        return AttributedString(text)
    }

    public struct Timer: FormatStyle, DiscreteFormatStyle, Sendable {
        let interval: Range<Date>, down: Bool, showsHours: Bool, fields: Int, precision: Duration
        var locale = Locale.autoupdatingCurrent
        public init(countingDownIn interval: Range<Date>, showsHours: Bool = true, maxFieldCount: Int = 3, maxPrecision: Duration = .seconds(1)) {
            (self.interval, down, self.showsHours, fields, precision) = (interval, true, showsHours, maxFieldCount, maxPrecision)
        }
        public init(countingUpIn interval: Range<Date>, showsHours: Bool = true, maxFieldCount: Int = 3, maxPrecision: Duration = .seconds(1)) {
            (self.interval, down, self.showsHours, fields, precision) = (interval, false, showsHours, maxFieldCount, maxPrecision)
        }
        public func format(_ input: Date) -> AttributedString {
            let now = min(max(input, interval.lowerBound), interval.upperBound)
            return SystemFormatStyle.clock(down ? interval.upperBound.timeIntervalSince(now) : now.timeIntervalSince(interval.lowerBound),
                                           hours: showsHours, fields: fields, precision: precision, locale: locale)
        }
        public func locale(_ locale: Locale) -> Timer { var copy = self; copy.locale = locale; return copy }
        public func discreteInput(before input: Date) -> Date? { input <= interval.lowerBound ? nil : input.addingTimeInterval(-0.5) }
        public func discreteInput(after input: Date) -> Date? { input >= interval.upperBound ? nil : input.addingTimeInterval(1) }
    }
    public struct Stopwatch: FormatStyle, DiscreteFormatStyle, Sendable {
        let start: Date, showsHours: Bool, fields: Int, precision: Duration
        var locale = Locale.autoupdatingCurrent
        public init(startingAt startDate: Date, showsHours: Bool = true, maxFieldCount: Int = 4, maxPrecision: Duration = .milliseconds(10)) {
            (start, self.showsHours, fields, precision) = (startDate, showsHours, maxFieldCount, maxPrecision)
        }
        public func format(_ input: Date) -> AttributedString {
            SystemFormatStyle.clock(max(0, input.timeIntervalSince(start)), hours: showsHours, fields: fields, precision: precision, locale: locale)
        }
        public func locale(_ locale: Locale) -> Stopwatch { var copy = self; copy.locale = locale; return copy }
        public func discreteInput(before input: Date) -> Date? { input <= start ? nil : input.addingTimeInterval(-0.1) }
        public func discreteInput(after input: Date) -> Date? { input.addingTimeInterval(0.1) }
    }
    public struct DateReference: FormatStyle, DiscreteFormatStyle, Sendable {
        let date: Date
        var style: Date.RelativeFormatStyle
        public init(to date: Date, allowedFields: Set<Date.RelativeFormatStyle.Field> = [.year, .month, .day, .hour, .minute], maxFieldCount: Int = 2,
                    thresholdField: Date.RelativeFormatStyle.Field = .day) {
            self.date = date
            style = Date.RelativeFormatStyle(presentation: .named)
        }
        public func format(_ referenceDate: Date) -> AttributedString {
            let days = style.calendar.dateComponents([.day], from: style.calendar.startOfDay(for: referenceDate),
                                                       to: style.calendar.startOfDay(for: date)).day ?? 0
            if abs(days) > 7 {
                var absolute = Date.FormatStyle(date: .abbreviated, time: .omitted)
                absolute.locale = style.locale
                absolute.calendar = style.calendar
                return AttributedString(absolute.format(date))
            }
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = style.locale
            formatter.calendar = style.calendar
            formatter.dateTimeStyle = .named
            return AttributedString(formatter.localizedString(for: date, relativeTo: referenceDate))
        }
        public func locale(_ locale: Locale) -> DateReference { var copy = self; copy.style = style.locale(locale); return copy }
        public func calendar(_ calendar: Calendar) -> DateReference {
            var copy = self
            copy.style.calendar = calendar
            return copy
        }
        public func discreteInput(before referenceDate: Date) -> Date? { referenceDate.addingTimeInterval(-60) }
        public func discreteInput(after referenceDate: Date) -> Date? { referenceDate.addingTimeInterval(60) }
    }
    public struct DateOffset: FormatStyle, DiscreteFormatStyle, Sendable {
        let anchor: Date
        var style: Date.ComponentsFormatStyle
        public init(to anchor: Date, allowedFields: Set<Date.ComponentsFormatStyle.Field> = [.year, .month, .week, .day, .hour, .minute, .second],
                    maxFieldCount: Int = 2, sign: NumberFormatStyleConfiguration.SignDisplayStrategy = .automatic) {
            self.anchor = anchor
            style = Date.ComponentsFormatStyle(style: .abbreviated, fields: allowedFields)
        }
        public func format(_ referenceDate: Date) -> AttributedString {
            AttributedString(style.format(min(anchor, referenceDate)..<max(anchor, referenceDate)))
        }
        public func locale(_ locale: Locale) -> DateOffset { var copy = self; copy.style = style.locale(locale); return copy }
        public func calendar(_ calendar: Calendar) -> DateOffset {
            var copy = self
            copy.style.calendar = calendar
            return copy
        }
        public func discreteInput(before referenceDate: Date) -> Date? { referenceDate.addingTimeInterval(-1) }
        public func discreteInput(after referenceDate: Date) -> Date? { referenceDate.addingTimeInterval(1) }
    }
}
