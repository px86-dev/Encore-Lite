// Labeled content, buttons, menus and other small views of iOS 16 for iOS 15.
import SwiftUI
import UIKit

// MARK: - LabeledContent

public struct LabeledContent<Label, Content> {
    let label: Label
    let content: Content
}
extension LabeledContent: View where Label: View, Content: View {
    nonisolated public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) { self.init(label: label(), content: content()) }
    @MainActor @preconcurrency public var body: some View {
        EncoreLabeledContentBody(configuration: LabeledContentStyleConfiguration(label: .init(view: AnyView(label)), content: .init(view: AnyView(content))))
    }
}
extension LabeledContent where Label == Text, Content: View {
    public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content) { self.init(label: Text(titleKey), content: content()) }
    @_disfavoredOverload public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) { self.init(label: Text(title), content: content()) }
}
extension LabeledContent where Label == Text, Content == Text {
    public init<S: StringProtocol>(_ titleKey: LocalizedStringKey, value: S) { self.init(label: Text(titleKey), content: Text(value)) }
    @_disfavoredOverload public init<S1: StringProtocol, S2: StringProtocol>(_ title: S1, value: S2) { self.init(label: Text(title), content: Text(value)) }
    public init<F: FormatStyle>(_ titleKey: LocalizedStringKey, value: F.FormatInput, format: F) where F.FormatInput: Equatable, F.FormatOutput == String {
        self.init(label: Text(titleKey), content: Text(format.format(value)))
    }
    @_disfavoredOverload public init<S: StringProtocol, F: FormatStyle>(_ title: S, value: F.FormatInput, format: F) where F.FormatInput: Equatable, F.FormatOutput == String {
        self.init(label: Text(title), content: Text(format.format(value)))
    }
}
extension LabeledContent where Label == EncoreSwiftUI16::LabeledContentStyleConfiguration.Label, Content == EncoreSwiftUI16::LabeledContentStyleConfiguration.Content {
    public init(_ configuration: EncoreSwiftUI16::LabeledContentStyleConfiguration) { self.init(label: configuration.label, content: configuration.content) }
}
public struct LabeledContentStyleConfiguration {
    @MainActor @preconcurrency public struct Label: View { let view: AnyView; public var body: AnyView { view } }
    @MainActor @preconcurrency public struct Content: View { let view: AnyView; public var body: AnyView { view } }
    public let label: Label
    public let content: Content
}
@preconcurrency @MainActor public protocol LabeledContentStyle {
    associatedtype Body: View
    @ViewBuilder @MainActor @preconcurrency func makeBody(configuration: Configuration) -> Body
    typealias Configuration = EncoreSwiftUI16::LabeledContentStyleConfiguration
}
public struct AutomaticLabeledContentStyle: LabeledContentStyle {
    nonisolated public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline) {
            configuration.label
            Spacer(minLength: 8)
            configuration.content.foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
    }
}
extension LabeledContentStyle where Self == AutomaticLabeledContentStyle { public static var automatic: AutomaticLabeledContentStyle { .init() } }
// The styles around a view, the nearest one last. A style that has a LabeledContent in its own body gets the next one further out for it, as on
// iOS 16; with one style for everything it asked for itself until the stack was used up (ChatGPT's account page, issue 290).
private typealias EncoreLabeledContentMake = @MainActor (EncoreSwiftUI16::LabeledContentStyleConfiguration) -> AnyView
private struct EncoreLabeledContentStyleKey: EnvironmentKey {
    nonisolated(unsafe) static let defaultValue: [EncoreLabeledContentMake] = []
}
extension EnvironmentValues {
    fileprivate var encoreLabeledContentStyles: [EncoreLabeledContentMake] {
        get { self[EncoreLabeledContentStyleKey.self] }
        set { self[EncoreLabeledContentStyleKey.self] = newValue }
    }
}
private struct EncoreLabeledContentBody: View {
    let configuration: EncoreSwiftUI16::LabeledContentStyleConfiguration
    private var styles = Environment(\.encoreLabeledContentStyles)
    init(configuration: EncoreSwiftUI16::LabeledContentStyleConfiguration) { self.configuration = configuration }
    var body: AnyView {
        let around = styles.wrappedValue
        guard let nearest = around.last else { return AnyView(AutomaticLabeledContentStyle().makeBody(configuration: configuration)) }
        return AnyView(nearest(configuration).environment(\.encoreLabeledContentStyles, Array(around.dropLast())))
    }
}
extension View {
    nonisolated public func labeledContentStyle<S: EncoreSwiftUI16::LabeledContentStyle>(_ style: S) -> some View {
        transformEnvironment(\.encoreLabeledContentStyles) { $0.append { AnyView(style.makeBody(configuration: $0)) } }
    }
}

// MARK: - Forms

public struct FormStyleConfiguration {
    @MainActor @preconcurrency public struct Content: View { let view: AnyView; public var body: AnyView { view } }
    public let content: Content
}
@preconcurrency @MainActor public protocol FormStyle {
    associatedtype Body: View
    @ViewBuilder @MainActor @preconcurrency func makeBody(configuration: Configuration) -> Body
    typealias Configuration = EncoreSwiftUI16::FormStyleConfiguration
}
nonisolated public struct GroupedFormStyle: FormStyle {
    nonisolated public init() {}
    public func makeBody(configuration: Configuration) -> some View { Form { configuration.content } }
}
nonisolated public struct AutomaticFormStyle: FormStyle {
    nonisolated public init() {}
    public func makeBody(configuration: Configuration) -> some View { Form { configuration.content } }
}
nonisolated public struct ColumnsFormStyle: FormStyle {
    nonisolated public init() {}
    public func makeBody(configuration: Configuration) -> some View { VStack(alignment: .leading) { configuration.content } }
}
extension FormStyle where Self == GroupedFormStyle { public static var grouped: GroupedFormStyle { .init() } }
extension FormStyle where Self == AutomaticFormStyle { public static var automatic: AutomaticFormStyle { .init() } }
extension FormStyle where Self == ColumnsFormStyle { public static var columns: ColumnsFormStyle { .init() } }
extension View { nonisolated public func formStyle<S: EncoreSwiftUI16::FormStyle>(_ style: S) -> some View { self } }

// MARK: - Buttons and menus

nonisolated public struct ButtonMenuStyle: MenuStyle {
    nonisolated public init() {}
    nonisolated public func makeBody(configuration: Configuration) -> some View { Menu(configuration) }
}
public struct MenuOrder: Equatable, Hashable, Sendable {
    let kind: UInt8
    public static let automatic = MenuOrder(kind: 0)
    public static let priority = MenuOrder(kind: 1)
    public static let fixed = MenuOrder(kind: 2)
}
private struct MenuOrderKey: EnvironmentKey { static var defaultValue: EncoreSwiftUI16::MenuOrder { .automatic } }
extension EnvironmentValues {
    public var menuOrder: EncoreSwiftUI16::MenuOrder { get { self[MenuOrderKey.self] } set { self[MenuOrderKey.self] = newValue } }
}
extension View {
    /// iOS 15.4: no shortcut for nil.
    @ViewBuilder nonisolated public func keyboardShortcut(_ shortcut: KeyboardShortcut?) -> some View {
        if let shortcut { keyboardShortcut(shortcut.key, modifiers: shortcut.modifiers) } else { self }
    }
    nonisolated public func menuOrder(_ order: EncoreSwiftUI16::MenuOrder) -> some View { self }
    nonisolated public func contextMenu<M: View, P: View>(@ViewBuilder menuItems: () -> M, @ViewBuilder preview: () -> P) -> some View { contextMenu(menuItems: menuItems) }
    nonisolated public func accessibilityActions<Content: View>(@ViewBuilder _ content: () -> Content) -> some View { self }
    nonisolated public func defersSystemGestures(on edges: Edge.Set) -> some View { self }
}
extension HorizontalAlignment {
    private enum Leading: AlignmentID { static func defaultValue(in d: ViewDimensions) -> CGFloat { d[.leading] } }
    private enum Trailing: AlignmentID { static func defaultValue(in d: ViewDimensions) -> CGFloat { d[.trailing] } }
    public static let listRowSeparatorLeading = HorizontalAlignment(Leading.self)
    public static let listRowSeparatorTrailing = HorizontalAlignment(Trailing.self)
}

// MARK: - A view behind another that depends on what it reports

@frozen public struct _BackgroundPreferenceModifier<Key: PreferenceKey, Background: View>: ViewModifier {
    public var transform: (Key.Value) -> Background
    public var alignment: Alignment
    @inlinable public init(alignment: Alignment, @ViewBuilder transform: @escaping (Key.Value) -> Background) { (self.alignment, self.transform) = (alignment, transform) }
    public func body(content: Content) -> some View { Key._delay { value in content.background(value._force { EncoreAligned(alignment: alignment, content: transform($0)) }) } }
}
private struct EncoreAligned<Content: View>: View {
    let alignment: Alignment, content: Content
    var body: some View { alignment == .center ? AnyView(content) : AnyView(Color.clear.overlay(content, alignment: alignment)) }
}

// MARK: - A tap with its place

nonisolated public struct SpatialTapGesture: Gesture {
    public struct Value: Equatable, @unchecked Sendable { public var location: CGPoint }
    public var count: Int
    public var coordinateSpace: CoordinateSpace
    @_disfavoredOverload nonisolated public init(count: Int = 1, coordinateSpace: CoordinateSpace = .local) { (self.count, self.coordinateSpace) = (count, coordinateSpace) }
    nonisolated public init(count: Int = 1, coordinateSpace: some CoordinateSpaceProtocol = .local) { (self.count, self.coordinateSpace) = (count, coordinateSpace.coordinateSpace) }
    public var body: some Gesture<Value> {
        TapGesture(count: max(count, 1)).simultaneously(with: DragGesture(minimumDistance: 0, coordinateSpace: coordinateSpace)).map { Value(location: $0.second?.location ?? .zero) }
    }
}
