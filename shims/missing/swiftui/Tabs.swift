// iOS 18's TabView { Tab(...) { ... } } on iOS 16's TabView. As in Apple's version, each piece of TabContent offers itself as
// an ordinary view: for a Tab that is its content with a tab item and a tag, which is all the older TabView needs.
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
// The SDK's public Swift interface omits the _forEachField SPI. Use the
// reflection entry points that back it, all present in the 17.0 runtime.
// Field info follows swift/shims/Reflection.h (_FieldReflectionMetadata).
private struct EncoreTabFieldInfo17 {
    var name: UnsafePointer<CChar>?
    var releaseName: (@convention(c) (UnsafePointer<CChar>?) -> Void)?
    var strong = false
    var mutable = false
}
@_silgen_name("swift_getMetadataKind")
private func encoreTabKind17(_ type: Any.Type) -> UInt
@_silgen_name("swift_reflectionMirror_recursiveCount")
private func encoreTabCount17(_ type: Any.Type) -> Int
@_silgen_name("swift_reflectionMirror_recursiveChildOffset")
private func encoreTabOffset17(_ type: Any.Type, _ index: Int) -> Int
@_silgen_name("swift_reflectionMirror_recursiveChildMetadata")
private func encoreTabType17(_ type: Any.Type, _ index: Int,
                             _ info: UnsafeMutablePointer<EncoreTabFieldInfo17>) -> Any.Type

@available(iOS 17.0, *)
@MainActor @preconcurrency public protocol TabContent<TabValue> {
    associatedtype TabValue: Hashable where TabValue == Body.TabValue
    associatedtype _IdentifiedView: View = _TabContentBodyAdaptor<Self>
    var _identifiedView: _IdentifiedView { get }
    associatedtype Body: EncoreSwiftUIMissing::TabContent
    var body: Body { get }
}
// A custom TabContent is not itself a View. Storing it as an ordinary
// field leaves @Environment, @EnvironmentObject and @State uninstalled
// when body reads them. Register its direct dynamic fields in this view's
// property buffer. SwiftUI owns their storage, updates and invalidation.
private struct EncoreTabFields17<Value>: DynamicProperty {
    var value: Value

    static func _makeProperty<Container>(in buffer: inout _DynamicPropertyBuffer,
            container: _GraphValue<Container>, fieldOffset: Int, inputs: inout _GraphInputs) {
        guard let offset = MemoryLayout<Self>.offset(of: \.value) else { return }
        let base = fieldOffset + offset
        if let property = Value.self as? any DynamicProperty.Type {
            property._makeProperty(in: &buffer, container: container, fieldOffset: base, inputs: &inputs)
            return
        }
        // Reflect the value type only. Do not traverse referenced objects or
        // child views, whose properties belong to a different graph node.
        guard encoreTabKind17(Value.self) == 0x200 else { return } // struct
        let count = encoreTabCount17(Value.self)
        guard count > 0 else { return }
        for index in 0..<count {
            var info = EncoreTabFieldInfo17()
            let field = encoreTabType17(Value.self, index, &info)
            defer { info.releaseName?(info.name) }
            guard info.strong, let property = field as? any DynamicProperty.Type else { continue }
            let position = encoreTabOffset17(Value.self, index)
            guard position >= 0, position <= MemoryLayout<Value>.size else { continue }
            property._makeProperty(in: &buffer, container: container,
                                   fieldOffset: base + position, inputs: &inputs)
        }
    }
}

@available(iOS 17.0, *)
public struct _TabContentBodyAdaptor<C: EncoreSwiftUIMissing::TabContent>: View {
    private var fields: EncoreTabFields17<C>
    init(content: C) { fields = EncoreTabFields17(value: content) }
    public var body: C.Body._IdentifiedView { fields.value.body._identifiedView }
}
@available(iOS 17.0, *)
extension EncoreSwiftUIMissing::TabContent where _IdentifiedView == EncoreSwiftUIMissing::_TabContentBodyAdaptor<Self> {
    public var _identifiedView: EncoreSwiftUIMissing::_TabContentBodyAdaptor<Self> { .init(content: self) }
}

@available(iOS 17.0, *)
@resultBuilder public struct TabContentBuilder<TabValue: Hashable> {
    public struct Content<C: EncoreSwiftUIMissing::TabContent>: View {
        let content: C
        public var body: some View { content._identifiedView }
    }
    public static func buildBlock<C: EncoreSwiftUIMissing::TabContent>(_ content: C) -> C where C.TabValue == TabValue { content }
}

@available(iOS 17.0, *)
public struct TabRole: Hashable, Sendable {
    let name: String
    public static var search: TabRole { TabRole(name: "search") }
}

@available(iOS 17.0, *)
public struct DefaultTabLabel: View {
    enum Picture { case none, system(String), asset(String) }
    let title: Text?
    let picture: Picture
    public var body: some View {
        Label { title ?? Text(verbatim: "") } icon: {
            switch picture {
            case .none: EmptyView()
            case .system(let name): Image(systemName: name)
            case .asset(let name): Image(name)
            }
        }
    }
    static func plain(_ role: EncoreSwiftUIMissing::TabRole?) -> Self {
        guard role == .search else { return Self(title: nil, picture: .none) }
        let title = Bundle(for: UIView.self).localizedString(forKey: "Search", value: "Search", table: nil)
        return Self(title: Text(verbatim: title), picture: .system("magnifyingglass"))
    }
}

@available(iOS 17.0, *)
nonisolated public struct Tab<Value, Content, Label> {
    let value: Value?
    let role: EncoreSwiftUIMissing::TabRole?
    let content: Content
    let label: Label
}

@available(iOS 17.0, *)
extension EncoreSwiftUIMissing::Tab: EncoreSwiftUIMissing::TabContent where Value: Hashable, Content: View, Label: View {
    public typealias TabValue = Value
    @MainActor public var _identifiedView: some View { content.tabItem { label }.encoreTag(value) }
    @MainActor public var body: EncoreSwiftUIMissing::Tab<Value, Content, Label> { self }

    // Values
    public init(value: Value, @ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self.init(value: value, role: nil, content: content(), label: label())
    }
    public init(value: Value, role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self.init(value: value, role: role, content: content(), label: label())
    }
    public init<V: Hashable>(value: V, @ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) where Value == V? {
        self.init(value: .some(value), role: nil, content: content(), label: label())
    }
    public init<V: Hashable>(value: V, role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content,
                             @ViewBuilder label: () -> Label) where Value == V? {
        self.init(value: .some(value), role: role, content: content(), label: label())
    }
    public init(value: Value, @ViewBuilder content: () -> Content) where Label == EmptyView {
        self.init(value: value, role: nil, content: content(), label: EmptyView())
    }
    public init<V: Hashable>(value: V, @ViewBuilder content: () -> Content) where Value == V?, Label == EmptyView {
        self.init(value: .some(value), role: nil, content: content(), label: EmptyView())
    }
}

@available(iOS 17.0, *)
extension View {
    @ViewBuilder func encoreTag<Value: Hashable>(_ value: Value?) -> some View {
        if let value { tag(value) } else { self }
    }
}

@available(iOS 17.0, *)
extension EncoreSwiftUIMissing::Tab where Value: Hashable, Content: View, Label: View {
    init(_ title: Text, _ picture: EncoreSwiftUIMissing::DefaultTabLabel.Picture, _ value: Value?,
         _ role: EncoreSwiftUIMissing::TabRole?, _ content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(value: value, role: role, content: content(), label: EncoreSwiftUIMissing::DefaultTabLabel(title: title, picture: picture))
    }
}
@available(iOS 17.0, *)
extension EncoreSwiftUIMissing::Tab where Value: Hashable, Content: View, Label: View {
    public init<S: StringProtocol>(_ title: S, image: String, value: Value, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .asset(image), value, nil, content)
    }
    public init<S: StringProtocol>(_ title: S, image: String, value: Value, role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .asset(image), value, role, content)
    }
    public init<S: StringProtocol, T: Hashable>(_ title: S, image: String, value: T, @ViewBuilder content: () -> Content) where Value == T?, Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .asset(image), .some(value), nil, content)
    }
    public init<S: StringProtocol, T: Hashable>(_ title: S, image: String, value: T, role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content) where Value == T?, Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .asset(image), .some(value), role, content)
    }
    public init(_ title: LocalizedStringKey, image: String, value: Value, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .asset(image), value, nil, content)
    }
    public init(_ title: LocalizedStringKey, image: String, value: Value, role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .asset(image), value, role, content)
    }
    public init<T: Hashable>(_ title: LocalizedStringKey, image: String, value: T, @ViewBuilder content: () -> Content) where Value == T?, Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .asset(image), .some(value), nil, content)
    }
    public init<T: Hashable>(_ title: LocalizedStringKey, image: String, value: T, role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content) where Value == T?, Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .asset(image), .some(value), role, content)
    }
    public init<S: StringProtocol>(_ title: S, systemImage: String, value: Value, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .system(systemImage), value, nil, content)
    }
    public init<S: StringProtocol>(_ title: S, systemImage: String, value: Value, role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .system(systemImage), value, role, content)
    }
    public init<S: StringProtocol, T: Hashable>(_ title: S, systemImage: String, value: T, @ViewBuilder content: () -> Content) where Value == T?, Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .system(systemImage), .some(value), nil, content)
    }
    public init<S: StringProtocol, T: Hashable>(_ title: S, systemImage: String, value: T, role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content) where Value == T?, Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .system(systemImage), .some(value), role, content)
    }
    public init(_ title: LocalizedStringKey, systemImage: String, value: Value, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .system(systemImage), value, nil, content)
    }
    public init(_ title: LocalizedStringKey, systemImage: String, value: Value, role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .system(systemImage), value, role, content)
    }
    public init<T: Hashable>(_ title: LocalizedStringKey, systemImage: String, value: T, @ViewBuilder content: () -> Content) where Value == T?, Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .system(systemImage), .some(value), nil, content)
    }
    public init<T: Hashable>(_ title: LocalizedStringKey, systemImage: String, value: T, role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content) where Value == T?, Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .system(systemImage), .some(value), role, content)
    }
    public init(value: Value, role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(value: value, role: role, content: content(), label: .plain(role))
    }
    public init<V: Hashable>(value: V, role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content) where Value == V?, Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(value: .some(value), role: role, content: content(), label: .plain(role))
    }
}
@available(iOS 17.0, *)
extension EncoreSwiftUIMissing::Tab where Value == Never, Content: View, Label: View {
    public init<S: StringProtocol>(_ title: S, image: String, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .asset(image), nil, nil, content)
    }
    public init<S: StringProtocol>(_ title: S, image: String, role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .asset(image), nil, role, content)
    }
    public init(_ title: LocalizedStringKey, image: String, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .asset(image), nil, nil, content)
    }
    public init(_ title: LocalizedStringKey, image: String, role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .asset(image), nil, role, content)
    }
    public init<S: StringProtocol>(_ title: S, systemImage: String, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .system(systemImage), nil, nil, content)
    }
    public init<S: StringProtocol>(_ title: S, systemImage: String, role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .system(systemImage), nil, role, content)
    }
    public init(_ title: LocalizedStringKey, systemImage: String, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .system(systemImage), nil, nil, content)
    }
    public init(_ title: LocalizedStringKey, systemImage: String, role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(Text(title), .system(systemImage), nil, role, content)
    }
    public init(role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content) where Label == EncoreSwiftUIMissing::DefaultTabLabel {
        self.init(value: nil, role: role, content: content(), label: .plain(role))
    }
}
@available(iOS 17.0, *)
extension EncoreSwiftUIMissing::Tab where Value == Never, Content: View, Label: View {
    public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self.init(value: nil, role: nil, content: content(), label: label())
    }
    public init(role: EncoreSwiftUIMissing::TabRole?, @ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self.init(value: nil, role: role, content: content(), label: label())
    }
    public init(@ViewBuilder content: () -> Content) where Label == EmptyView {
        self.init(value: nil, role: nil, content: content(), label: EmptyView())
    }
}

// Several tabs. Apps build the tuple of identified views themselves.
@available(iOS 17.0, *)
@frozen @MainActor public struct _TupleTabContent<T: Hashable, U>: EncoreSwiftUIMissing::TabContent {
    public typealias TabValue = T
    public let _identifiedView: TupleView<U>
    public init(_ content: U) { _identifiedView = .init(content) }
    public var body: EncoreSwiftUIMissing::_TupleTabContent<T, U> { self }
}

@available(iOS 17.0, *)
public struct AnyTabContent<SelectionValue: Hashable>: EncoreSwiftUIMissing::TabContent {
    public typealias TabValue = SelectionValue
    public let _identifiedView: AnyView
    public init<T: EncoreSwiftUIMissing::TabContent>(_ tabContent: T) where SelectionValue == T.TabValue {
        _identifiedView = AnyView(tabContent._identifiedView)
    }
    public var body: EncoreSwiftUIMissing::AnyTabContent<SelectionValue> { self }
}

@available(iOS 17.0, *)
public struct TabSection<Header, Content, Footer, SelectionValue> {
    let content: Content
}
@available(iOS 17.0, *)
extension EncoreSwiftUIMissing::TabSection: EncoreSwiftUIMissing::TabContent
    where Header: View, Content: EncoreSwiftUIMissing::TabContent, Footer: View, SelectionValue == Content.TabValue {
    public typealias TabValue = SelectionValue
    public var _identifiedView: some View { content._identifiedView }       // a sidebar's sections; a tab bar shows their tabs
    public var body: EncoreSwiftUIMissing::TabSection<Header, Content, Footer, SelectionValue> { self }
}
@available(iOS 17.0, *)
extension EncoreSwiftUIMissing::TabSection where Content: EncoreSwiftUIMissing::TabContent, SelectionValue: Hashable {
    public init(@EncoreSwiftUIMissing::TabContentBuilder<SelectionValue> content: () -> Content, @ViewBuilder header: () -> Header)
        where Header: View, Footer == EmptyView { self.content = content() }
    public init(@EncoreSwiftUIMissing::TabContentBuilder<SelectionValue> content: () -> Content)
        where Header == EmptyView, Footer == EmptyView { self.content = content() }
    public init<S: StringProtocol>(_ title: S, @EncoreSwiftUIMissing::TabContentBuilder<SelectionValue> content: () -> Content)
        where Header == Text, Footer == EmptyView { self.content = content() }
    public init(_ titleKey: LocalizedStringKey, @EncoreSwiftUIMissing::TabContentBuilder<SelectionValue> content: () -> Content)
        where Header == Text, Footer == EmptyView { self.content = content() }
    // The same for a selection that can be empty.
    public init<V: Hashable>(@EncoreSwiftUIMissing::TabContentBuilder<V?> content: () -> Content, @ViewBuilder header: () -> Header)
        where Header: View, Footer == EmptyView, SelectionValue == V? { self.content = content() }
    public init<V: Hashable>(@EncoreSwiftUIMissing::TabContentBuilder<V?> content: () -> Content)
        where Header == EmptyView, Footer == EmptyView, SelectionValue == V? { self.content = content() }
    public init<V: Hashable, S: StringProtocol>(_ title: S, @EncoreSwiftUIMissing::TabContentBuilder<V?> content: () -> Content)
        where Header == Text, Footer == EmptyView, SelectionValue == V? { self.content = content() }
    public init<V: Hashable>(_ titleKey: LocalizedStringKey, @EncoreSwiftUIMissing::TabContentBuilder<V?> content: () -> Content)
        where Header == Text, Footer == EmptyView, SelectionValue == V? { self.content = content() }
}

@available(iOS 17.0, *)
extension Never: EncoreSwiftUIMissing::TabContent {
    public typealias TabValue = Never
    public var _identifiedView: Never { fatalError() }
}
@available(iOS 17.0, *)
extension Optional: EncoreSwiftUIMissing::TabContent where Wrapped: EncoreSwiftUIMissing::TabContent {
    public typealias TabValue = Wrapped.TabValue
    @MainActor public var _identifiedView: Wrapped._IdentifiedView? { map { $0._identifiedView } }
    @MainActor public var body: Wrapped? { self }
}
@available(iOS 17.0, *)
extension _ConditionalContent: EncoreSwiftUIMissing::TabContent
    where TrueContent: EncoreSwiftUIMissing::TabContent, FalseContent: EncoreSwiftUIMissing::TabContent, TrueContent.TabValue == FalseContent.TabValue {
    public typealias TabValue = TrueContent.TabValue
    @MainActor public var _identifiedView: _ConditionalContent<TrueContent._IdentifiedView, FalseContent._IdentifiedView> {
        // iOS 16 keeps the branch in a private field.
        for child in Mirror(reflecting: self).children {
            for branch in Mirror(reflecting: child.value).children {
                if let yes = branch.value as? TrueContent, branch.label == "trueContent" { return ViewBuilder.buildEither(first: yes._identifiedView) }
                if let no = branch.value as? FalseContent, branch.label == "falseContent" { return ViewBuilder.buildEither(second: no._identifiedView) }
            }
        }
        fatalError("unknown _ConditionalContent")
    }
    @MainActor public var body: _ConditionalContent<TrueContent, FalseContent> { self }
}
// ForEach over tabs. ForEach's own initializers want views, so one is made of a view with the same layout as the content.
private struct EncoreLifted<Content>: View {
    let content: Content
    var body: Never { fatalError() }
}
@available(iOS 17.0, *)
extension ForEach where Content: EncoreSwiftUIMissing::TabContent {
    init(encoreTabs data: Data, id: KeyPath<Data.Element, ID>, content: @escaping (Data.Element) -> Content) {
        let made = ForEach<Data, ID, EncoreLifted<Content>>(data, id: id) { EncoreLifted(content: content($0)) }
        self = withUnsafePointer(to: made) { UnsafeRawPointer($0).assumingMemoryBound(to: Self.self).pointee }
    }
    public init<V>(_ data: Data, id: KeyPath<Data.Element, ID>, @EncoreSwiftUIMissing::TabContentBuilder<V> content: @escaping (Data.Element) -> Content)
        where V == Content.TabValue { self.init(encoreTabs: data, id: id, content: content) }
    public init<V: Hashable>(_ data: Data, id: KeyPath<Data.Element, ID>, @EncoreSwiftUIMissing::TabContentBuilder<V?> content: @escaping (Data.Element) -> Content)
        where Content.TabValue == V? { self.init(encoreTabs: data, id: id, content: content) }
}
@available(iOS 17.0, *)
extension ForEach where ID == Data.Element.ID, Content: EncoreSwiftUIMissing::TabContent, Data.Element: Identifiable {
    public init<V>(_ data: Data, @EncoreSwiftUIMissing::TabContentBuilder<V> content: @escaping (Data.Element) -> Content)
        where V == Content.TabValue { self.init(encoreTabs: data, id: \.id, content: content) }
    public init<V: Hashable>(_ data: Data, @EncoreSwiftUIMissing::TabContentBuilder<V?> content: @escaping (Data.Element) -> Content)
        where Content.TabValue == V? { self.init(encoreTabs: data, id: \.id, content: content) }
}
@available(iOS 17.0, *)
extension ForEach where Data == Range<Int>, ID == Int, Content: EncoreSwiftUIMissing::TabContent {
    public init<V>(_ data: Range<Int>, @EncoreSwiftUIMissing::TabContentBuilder<V> content: @escaping (Int) -> Content)
        where V == Content.TabValue { self.init(encoreTabs: data, id: \.self, content: content) }
    public init<V: Hashable>(_ data: Range<Int>, @EncoreSwiftUIMissing::TabContentBuilder<V?> content: @escaping (Int) -> Content)
        where Content.TabValue == V? { self.init(encoreTabs: data, id: \.self, content: content) }
}
@available(iOS 17.0, *)
extension ForEach: EncoreSwiftUIMissing::TabContent where Content: EncoreSwiftUIMissing::TabContent {
    public typealias TabValue = Content.TabValue
    @MainActor public var _identifiedView: ForEach<Data, ID, Content._IdentifiedView> {
        let content = self.content
        for child in Mirror(reflecting: self).children {
            for part in Mirror(reflecting: child.value).children {
                if let id = part.value as? KeyPath<Data.Element, ID> {
                    return ForEach<Data, ID, Content._IdentifiedView>(data, id: id) { content($0)._identifiedView }
                }
            }
        }
        fatalError("ForEach without an identity")
    }
    @MainActor public var body: ForEach<Data, ID, Content> { self }
}
@available(iOS 17.0, *)
struct EncoreTabWith<Base: EncoreSwiftUIMissing::TabContent, Result: View>: EncoreSwiftUIMissing::TabContent {
    typealias TabValue = Base.TabValue
    let base: Base
    let change: (Base._IdentifiedView) -> Result
    var _identifiedView: Result { change(base._identifiedView) }
    var body: EncoreTabWith<Base, Result> { self }
}
@available(iOS 17.0, *)
extension EncoreSwiftUIMissing::TabContent {
    nonisolated func with<R: View>(_ change: @escaping (_IdentifiedView) -> R) -> EncoreTabWith<Self, R> { EncoreTabWith(base: self, change: change) }
    nonisolated public func badge(_ count: Int) -> some EncoreSwiftUIMissing::TabContent<TabValue> { with { $0.badge(count) } }
    nonisolated public func badge(_ label: Text?) -> some EncoreSwiftUIMissing::TabContent<TabValue> { with { $0.badge(label) } }
    nonisolated public func badge(_ key: LocalizedStringKey) -> some EncoreSwiftUIMissing::TabContent<TabValue> { with { $0.badge(key) } }
    nonisolated public func badge<S: StringProtocol>(_ label: S) -> some EncoreSwiftUIMissing::TabContent<TabValue> { with { $0.badge(label) } }
    nonisolated public func hidden(_ hidden: Bool = true) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { view in Group { if !hidden { view } } }
    }
    nonisolated public func disabled(_ disabled: Bool) -> some EncoreSwiftUIMissing::TabContent<TabValue> { with { $0.disabled(disabled) } }
    nonisolated public func customizationID(_ id: String) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { $0.modifier(EncoreTabVisibility17(id: id)) }
    }
    nonisolated public func accessibilityIdentifier(_ identifier: String, isEnabled: Bool = true) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { view in Group { if isEnabled { view.accessibilityIdentifier(identifier) } else { view } } }
    }
    nonisolated public func accessibilityLabel(_ label: Text, isEnabled: Bool = true) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { view in Group { if isEnabled { view.accessibilityLabel(label) } else { view } } }
    }
    nonisolated public func accessibilityLabel(_ label: LocalizedStringKey, isEnabled: Bool = true) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { view in Group { if isEnabled { view.accessibilityLabel(Text(label)) } else { view } } }
    }
    nonisolated public func accessibilityHint(_ hint: Text, isEnabled: Bool = true) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { view in Group { if isEnabled { view.accessibilityHint(hint) } else { view } } }
    }
    nonisolated public func accessibilityValue(_ value: Text, isEnabled: Bool = true) -> some EncoreSwiftUIMissing::TabContent<TabValue> {
        with { view in Group { if isEnabled { view.accessibilityValue(value) } else { view } } }
    }
}
@available(iOS 17.0, *)
extension TabView {
    public init<C: EncoreSwiftUIMissing::TabContent>(selection: Binding<SelectionValue>,
                                                     @EncoreSwiftUIMissing::TabContentBuilder<SelectionValue> content: () -> C)
        where Content == EncoreSwiftUIMissing::TabContentBuilder<SelectionValue>.Content<C> {
        let tabs = content()
        self.init(selection: selection) { EncoreSwiftUIMissing::TabContentBuilder<SelectionValue>.Content<C>(content: tabs) }
    }
    public init<C: EncoreSwiftUIMissing::TabContent>(@EncoreSwiftUIMissing::TabContentBuilder<Never> content: () -> C)
        where SelectionValue == Never, Content == EncoreSwiftUIMissing::TabContentBuilder<Never>.Content<C> {
        let tabs = content()
        self.init(selection: nil) { EncoreSwiftUIMissing::TabContentBuilder<Never>.Content<C>(content: tabs) }
    }
}

// Styles for iPad's sidebar and floating bar: an iPhone shows the ordinary bar.
@available(iOS 17.0, *)
public struct SidebarAdaptableTabViewStyle: TabViewStyle {
    public init() {}
    public static func _makeView<S: Hashable>(value: _GraphValue<_TabViewValue<Self, S>>, inputs: _ViewInputs) -> _ViewOutputs {
        DefaultTabViewStyle._makeView(value: value[\.encoreDefault], inputs: inputs)
    }
    public static func _makeViewList<S: Hashable>(value: _GraphValue<_TabViewValue<Self, S>>, inputs: _ViewListInputs) -> _ViewListOutputs {
        DefaultTabViewStyle._makeViewList(value: value[\.encoreDefault], inputs: inputs)
    }
}
@available(iOS 17.0, *)
public struct TabBarOnlyTabViewStyle: TabViewStyle {
    public init() {}
    public static func _makeView<S: Hashable>(value: _GraphValue<_TabViewValue<Self, S>>, inputs: _ViewInputs) -> _ViewOutputs {
        DefaultTabViewStyle._makeView(value: value[\.encoreDefault], inputs: inputs)
    }
    public static func _makeViewList<S: Hashable>(value: _GraphValue<_TabViewValue<Self, S>>, inputs: _ViewListInputs) -> _ViewListOutputs {
        DefaultTabViewStyle._makeViewList(value: value[\.encoreDefault], inputs: inputs)
    }
}
extension _TabViewValue {
    // The style is an empty value and comes first: the rest is the same for every empty style.
    var encoreDefault: _TabViewValue<DefaultTabViewStyle, SelectionValue> {
        withUnsafePointer(to: self) { UnsafeRawPointer($0).assumingMemoryBound(to: _TabViewValue<DefaultTabViewStyle, SelectionValue>.self).pointee }
    }
}
