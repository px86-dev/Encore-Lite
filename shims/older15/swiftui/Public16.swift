// The public API of iOS 16's SwiftUI that was still missing on iOS 15: windows for a value, lists that can be edited, search with tokens, renaming.
import BackgroundTasks
import Combine
import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Windows

/// What a window shows for a value. An iPhone has the one window, which is opened without a value.
nonisolated public struct PresentedWindowContent<Data: Decodable & Encodable & Hashable, Content: View>: View {
    private var value: State<Data?>
    private let content: (Binding<Data?>) -> Content
    init(_ content: @escaping (Binding<Data?>) -> Content) { value = State(initialValue: nil); self.content = content }
    init(_ content: @escaping (Binding<Data>) -> Content, _ make: @escaping () -> Data) {
        value = State(initialValue: nil)
        self.content = { kept in content(Binding { kept.wrappedValue ?? make() } set: { kept.wrappedValue = $0 }) }
    }
    nonisolated public var body: some View { content(value.projectedValue).onAppear { } }
}
extension WindowGroup {
    nonisolated public init<D: Decodable & Encodable & Hashable, C: View>(id: String, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C) where Content == EncoreSwiftUI16::PresentedWindowContent<D, C> { self.init(id: id) { EncoreSwiftUI16::PresentedWindowContent(content) } }
    @_disfavoredOverload nonisolated public init<D: Decodable & Encodable & Hashable, C: View>(_ title: Text, id: String, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C) where Content == EncoreSwiftUI16::PresentedWindowContent<D, C> { self.init(title, id: id) { EncoreSwiftUI16::PresentedWindowContent(content) } }
    nonisolated public init<D: Decodable & Encodable & Hashable, C: View>(_ titleKey: LocalizedStringKey, id: String, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C) where Content == EncoreSwiftUI16::PresentedWindowContent<D, C> { self.init(titleKey, id: id) { EncoreSwiftUI16::PresentedWindowContent(content) } }
    @_disfavoredOverload nonisolated public init<S: StringProtocol, D: Decodable & Encodable & Hashable, C: View>(_ title: S, id: String, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C) where Content == EncoreSwiftUI16::PresentedWindowContent<D, C> { self.init(title, id: id) { EncoreSwiftUI16::PresentedWindowContent(content) } }
    nonisolated public init<D: Decodable & Encodable & Hashable, C: View>(for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C) where Content == EncoreSwiftUI16::PresentedWindowContent<D, C> { self.init { EncoreSwiftUI16::PresentedWindowContent(content) } }
    @_disfavoredOverload nonisolated public init<D: Decodable & Encodable & Hashable, C: View>(_ title: Text, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C) where Content == EncoreSwiftUI16::PresentedWindowContent<D, C> { self.init(title) { EncoreSwiftUI16::PresentedWindowContent(content) } }
    nonisolated public init<D: Decodable & Encodable & Hashable, C: View>(_ titleKey: LocalizedStringKey, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C) where Content == EncoreSwiftUI16::PresentedWindowContent<D, C> { self.init(titleKey) { EncoreSwiftUI16::PresentedWindowContent(content) } }
    @_disfavoredOverload nonisolated public init<S: StringProtocol, D: Decodable & Encodable & Hashable, C: View>(_ title: S, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C) where Content == EncoreSwiftUI16::PresentedWindowContent<D, C> { self.init(title) { EncoreSwiftUI16::PresentedWindowContent(content) } }

    nonisolated public init<D: Decodable & Encodable & Hashable, C: View>(id: String, for type: D.Type = D.self, @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D) where Content == EncoreSwiftUI16::PresentedWindowContent<D, C> { self.init(id: id) { EncoreSwiftUI16::PresentedWindowContent(content, defaultValue) } }
    @_disfavoredOverload nonisolated public init<D: Decodable & Encodable & Hashable, C: View>(_ title: Text, id: String, for type: D.Type = D.self, @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D) where Content == EncoreSwiftUI16::PresentedWindowContent<D, C> { self.init(title, id: id) { EncoreSwiftUI16::PresentedWindowContent(content, defaultValue) } }
    nonisolated public init<D: Decodable & Encodable & Hashable, C: View>(_ titleKey: LocalizedStringKey, id: String, for type: D.Type = D.self, @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D) where Content == EncoreSwiftUI16::PresentedWindowContent<D, C> { self.init(titleKey, id: id) { EncoreSwiftUI16::PresentedWindowContent(content, defaultValue) } }
    @_disfavoredOverload nonisolated public init<S: StringProtocol, D: Decodable & Encodable & Hashable, C: View>(_ title: S, id: String, for type: D.Type = D.self, @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D) where Content == EncoreSwiftUI16::PresentedWindowContent<D, C> { self.init(title, id: id) { EncoreSwiftUI16::PresentedWindowContent(content, defaultValue) } }
    nonisolated public init<D: Decodable & Encodable & Hashable, C: View>(for type: D.Type = D.self, @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D) where Content == EncoreSwiftUI16::PresentedWindowContent<D, C> { self.init { EncoreSwiftUI16::PresentedWindowContent(content, defaultValue) } }
    @_disfavoredOverload nonisolated public init<D: Decodable & Encodable & Hashable, C: View>(_ title: Text, for type: D.Type = D.self, @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D) where Content == EncoreSwiftUI16::PresentedWindowContent<D, C> { self.init(title) { EncoreSwiftUI16::PresentedWindowContent(content, defaultValue) } }
    nonisolated public init<D: Decodable & Encodable & Hashable, C: View>(_ titleKey: LocalizedStringKey, for type: D.Type = D.self, @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D) where Content == EncoreSwiftUI16::PresentedWindowContent<D, C> { self.init(titleKey) { EncoreSwiftUI16::PresentedWindowContent(content, defaultValue) } }
    @_disfavoredOverload nonisolated public init<S: StringProtocol, D: Decodable & Encodable & Hashable, C: View>(_ title: S, for type: D.Type = D.self, @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D) where Content == EncoreSwiftUI16::PresentedWindowContent<D, C> { self.init(title) { EncoreSwiftUI16::PresentedWindowContent(content, defaultValue) } }
}
public struct WindowResizability: Sendable {
    let kind: UInt8
    public static var automatic: Self { Self(kind: 0) }
    public static var contentSize: Self { Self(kind: 1) }
    public static var contentMinSize: Self { Self(kind: 2) }
}
extension Scene {
    nonisolated public func commandsRemoved() -> some Scene { self }
    nonisolated public func commandsReplaced<Content: Commands>(@CommandsBuilder content: () -> Content) -> some Scene { self }
    nonisolated public func defaultSize(_ size: CGSize) -> some Scene { self }
    nonisolated public func defaultSize(width: CGFloat, height: CGFloat) -> some Scene { self }
    nonisolated public func windowResizability(_ resizability: EncoreSwiftUI16::WindowResizability) -> some Scene { self }
    nonisolated public func backgroundTask<D: Sendable, R: Sendable>(_ task: EncoreSwiftUI16::BackgroundTask<D, R>, action: @escaping @Sendable (D) async -> R) -> some Scene {
        if let name = task.name, let nothing = () as? D { EncoreBackground.add(name) { _ = await action(nothing) } }
        return self
    }
}
extension WidgetConfiguration {
    nonisolated public func backgroundTask<D: Sendable, R: Sendable>(_ task: EncoreSwiftUI16::BackgroundTask<D, R>, action: @escaping @Sendable (D) async -> R) -> some WidgetConfiguration { self }
}
public struct BackgroundTask<Request, Response>: Sendable {
    let name: String?       // the app refresh or processing task to register; nil: one iOS does not start here
}
extension EncoreSwiftUI16::BackgroundTask {
    public static var urlSession: EncoreSwiftUI16::BackgroundTask<String, Void> { .init(name: nil) }
    public static func urlSession(_ identifier: String) -> EncoreSwiftUI16::BackgroundTask<Void, Void> { .init(name: nil) }
    public static func urlSession(matching: @escaping @Sendable (String) -> Bool) -> EncoreSwiftUI16::BackgroundTask<String, Void> { .init(name: nil) }
    public static var appRefresh: EncoreSwiftUI16::BackgroundTask<String?, Void> { .init(name: nil) }
    public static func appRefresh(_ identifier: String) -> EncoreSwiftUI16::BackgroundTask<Void, Void> { .init(name: identifier) }
}
/// Tasks have to be known to iOS before the app has started, once each; the app's scenes are made before that, and again later.
private enum EncoreBackground {
    nonisolated(unsafe) static var actions: [String: @Sendable () async -> Void] = [:]
    static let lock = NSLock()
    static func add(_ name: String, _ action: @escaping @Sendable () async -> Void) {
        lock.lock(); let known = actions.updateValue(action, forKey: name) != nil; lock.unlock()
        let allowed = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
        guard !known, allowed.contains(name) else { return }
        _ = BGTaskScheduler.shared.register(forTaskWithIdentifier: name, using: nil) { task in
            lock.lock(); let action = actions[name]; lock.unlock()
            let work = Task { await action?(); task.setTaskCompleted(success: !Task.isCancelled) }
            task.expirationHandler = { work.cancel() }
        }
    }
}

// MARK: - Lists that can be edited

public struct EditActions<Data>: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    static var encoreDelete: Self { Self(rawValue: 1) }
    static var encoreMove: Self { Self(rawValue: 2) }
}
extension EncoreSwiftUI16::EditActions where Data: RangeReplaceableCollection {
    public static var delete: Self { encoreDelete }
    public static var all: Self { encoreDelete }
}
extension EncoreSwiftUI16::EditActions where Data: MutableCollection {
    public static var move: Self { encoreMove }
    public static var all: Self { encoreMove }
}
extension EncoreSwiftUI16::EditActions where Data: MutableCollection, Data: RangeReplaceableCollection { public static var all: Self { Self(rawValue: 3) } }

public struct IndexedIdentifierCollection<Base: Collection, ID: Hashable>: Collection {
    public struct Element { let id: ID, index: Base.Index }
    public typealias Index = Base.Index
    let base: Base, id: KeyPath<Base.Element, ID>
    public var startIndex: Index { base.startIndex }
    public var endIndex: Index { base.endIndex }
    public subscript(position: Index) -> Element { Element(id: base[position][keyPath: id], index: position) }
    public func index(after i: Index) -> Index { base.index(after: i) }
}
extension EncoreSwiftUI16::IndexedIdentifierCollection: BidirectionalCollection where Base: BidirectionalCollection {
    public func index(before i: Index) -> Index { base.index(before: i) }
}
extension EncoreSwiftUI16::IndexedIdentifierCollection: RandomAccessCollection where Base: RandomAccessCollection {
    public func index(_ i: Index, offsetBy distance: Int) -> Index { base.index(i, offsetBy: distance) }
    public func distance(from start: Index, to end: Index) -> Int { base.distance(from: start, to: end) }
}
public struct EditableCollectionContent<Content, Data> { let content: Content, edits: EncoreEdits }
extension EncoreSwiftUI16::EditableCollectionContent: View where Content: View {
    public var body: some View { edits.on(content) }
}
/// What ForEach.onDelete and onMove put on their content, which is the same for each row and can be put there one by one.
struct EncoreEdits {
    var modifiers: [any ViewModifier] = []
    init(delete: ((IndexSet) -> Void)?, move: ((IndexSet, Int) -> Void)?) {
        let nothing = ForEach(0..<0) { _ in EmptyView() }
        if let delete { add(nothing.onDelete(perform: delete)) }
        if let move { add(nothing.onMove(perform: move)) }
    }
    private mutating func add(_ changed: some View) {
        if let found = Mirror(reflecting: changed).children.first(where: { $0.label == "modifier" })?.value as? any ViewModifier { modifiers.append(found) }
    }
    @ViewBuilder func on(_ content: some View) -> some View {
        if modifiers.isEmpty { content } else { modifiers.reduce(AnyView(content)) { Self.put($1, on: $0) } }
    }
    private static func put<M: ViewModifier>(_ modifier: M, on view: AnyView) -> AnyView { AnyView(view.modifier(modifier)) }
}
extension Binding where Value: RandomAccessCollection & MutableCollection {
    fileprivate func encoreElement(_ index: Value.Index) -> Binding<Value.Element> {
        let last = wrappedValue[index]          // a row that goes away can still be asked for its value
        return Binding<Value.Element> { let all = wrappedValue; return all.indices.contains(index) ? all[index] : last } set: { if wrappedValue.indices.contains(index) { wrappedValue[index] = $0 } }
    }
    fileprivate func encoreEdits(_ actions: EncoreSwiftUI16::EditActions<Value>) -> EncoreEdits {
        EncoreEdits(delete: actions.contains(.encoreDelete) ? { [self] gone in
            guard var all = wrappedValue as? any RangeReplaceableCollection else { return }
            func remove<C: RangeReplaceableCollection>(_ list: inout C) { for at in gone.reversed() { list.remove(at: list.index(list.startIndex, offsetBy: at)) } }
            remove(&all)
            if let new = all as? Value { wrappedValue = new }
        } : nil, move: actions.contains(.encoreMove) ? { [self] from, to in wrappedValue.move(fromOffsets: from, toOffset: to) } : nil)
    }
}
extension ForEach {
    public init<C: MutableCollection & RandomAccessCollection, R: View>(_ data: Binding<C>, editActions: EncoreSwiftUI16::EditActions<C>, @ViewBuilder content: @escaping (Binding<C.Element>) -> R)
        where Data == EncoreSwiftUI16::IndexedIdentifierCollection<C, ID>, ID == C.Element.ID, Content == EncoreSwiftUI16::EditableCollectionContent<R, C>, C.Element: Identifiable, C.Index: Hashable {
        self.init(data, id: \.id, editActions: editActions, content: content)
    }
    public init<C: MutableCollection & RandomAccessCollection, R: View>(_ data: Binding<C>, id: KeyPath<C.Element, ID>, editActions: EncoreSwiftUI16::EditActions<C>, @ViewBuilder content: @escaping (Binding<C.Element>) -> R)
        where Data == EncoreSwiftUI16::IndexedIdentifierCollection<C, ID>, Content == EncoreSwiftUI16::EditableCollectionContent<R, C>, C.Index: Hashable {
        let edits = data.encoreEdits(editActions)
        self.init(EncoreSwiftUI16::IndexedIdentifierCollection(base: data.wrappedValue, id: id), id: \.id) { row in
            EncoreSwiftUI16::EditableCollectionContent<R, C>(content: content(data.encoreElement(row.index)), edits: edits)
        }
    }
}
extension List {
    nonisolated public init<Data: MutableCollection & RandomAccessCollection, RowContent: View>(_ data: Binding<Data>, editActions: EncoreSwiftUI16::EditActions<Data>, selection: Binding<Set<SelectionValue>>?, @ViewBuilder rowContent: @escaping (Binding<Data.Element>) -> RowContent)
        where Content == ForEach<EncoreSwiftUI16::IndexedIdentifierCollection<Data, Data.Element.ID>, Data.Element.ID, EncoreSwiftUI16::EditableCollectionContent<RowContent, Data>>, Data.Element: Identifiable, Data.Index: Hashable {
        self.init(selection: selection) { ForEach(data, editActions: editActions, content: rowContent) }
    }
    nonisolated public init<Data: MutableCollection & RandomAccessCollection, ID: Hashable, RowContent: View>(_ data: Binding<Data>, id: KeyPath<Data.Element, ID>, editActions: EncoreSwiftUI16::EditActions<Data>, selection: Binding<Set<SelectionValue>>?, @ViewBuilder rowContent: @escaping (Binding<Data.Element>) -> RowContent)
        where Content == ForEach<EncoreSwiftUI16::IndexedIdentifierCollection<Data, ID>, ID, EncoreSwiftUI16::EditableCollectionContent<RowContent, Data>>, Data.Index: Hashable {
        self.init(selection: selection) { ForEach(data, id: id, editActions: editActions, content: rowContent) }
    }
    nonisolated public init<Data: MutableCollection & RandomAccessCollection, RowContent: View>(_ data: Binding<Data>, editActions: EncoreSwiftUI16::EditActions<Data>, selection: Binding<SelectionValue?>?, @ViewBuilder rowContent: @escaping (Binding<Data.Element>) -> RowContent)
        where Content == ForEach<EncoreSwiftUI16::IndexedIdentifierCollection<Data, Data.Element.ID>, Data.Element.ID, EncoreSwiftUI16::EditableCollectionContent<RowContent, Data>>, Data.Element: Identifiable, Data.Index: Hashable {
        self.init(selection: selection) { ForEach(data, editActions: editActions, content: rowContent) }
    }
    nonisolated public init<Data: MutableCollection & RandomAccessCollection, ID: Hashable, RowContent: View>(_ data: Binding<Data>, id: KeyPath<Data.Element, ID>, editActions: EncoreSwiftUI16::EditActions<Data>, selection: Binding<SelectionValue?>?, @ViewBuilder rowContent: @escaping (Binding<Data.Element>) -> RowContent)
        where Content == ForEach<EncoreSwiftUI16::IndexedIdentifierCollection<Data, ID>, ID, EncoreSwiftUI16::EditableCollectionContent<RowContent, Data>>, Data.Index: Hashable {
        self.init(selection: selection) { ForEach(data, id: id, editActions: editActions, content: rowContent) }
    }
}
extension List where SelectionValue == Never {
    nonisolated public init<Data: MutableCollection & RandomAccessCollection, RowContent: View>(_ data: Binding<Data>, editActions: EncoreSwiftUI16::EditActions<Data>, @ViewBuilder rowContent: @escaping (Binding<Data.Element>) -> RowContent)
        where Content == ForEach<EncoreSwiftUI16::IndexedIdentifierCollection<Data, Data.Element.ID>, Data.Element.ID, EncoreSwiftUI16::EditableCollectionContent<RowContent, Data>>, Data.Element: Identifiable, Data.Index: Hashable {
        self.init { ForEach(data, editActions: editActions, content: rowContent) }
    }
    nonisolated public init<Data: MutableCollection & RandomAccessCollection, ID: Hashable, RowContent: View>(_ data: Binding<Data>, id: KeyPath<Data.Element, ID>, editActions: EncoreSwiftUI16::EditActions<Data>, @ViewBuilder rowContent: @escaping (Binding<Data.Element>) -> RowContent)
        where Content == ForEach<EncoreSwiftUI16::IndexedIdentifierCollection<Data, ID>, ID, EncoreSwiftUI16::EditableCollectionContent<RowContent, Data>>, Data.Index: Hashable {
        self.init { ForEach(data, id: id, editActions: editActions, content: rowContent) }
    }
}
extension View {
    // Which rows are chosen is not known outside of iOS 15's list.
    nonisolated public func contextMenu<I: Hashable, M: View>(forSelectionType itemType: I.Type = I.self, @ViewBuilder menu: @escaping (Set<I>) -> M, primaryAction: ((Set<I>) -> Void)? = nil) -> some View { self }
}

// MARK: - Search

public struct SearchSuggestionsPlacement: Equatable, Sendable {
    let kind: UInt8
    public static var automatic: Self { Self(kind: 0) }
    public static var menu: Self { Self(kind: 1) }
    public static var content: Self { Self(kind: 2) }
    public struct Set: OptionSet, Sendable {
        public var rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static var menu: Self { Self(rawValue: 1) }
        public static var content: Self { Self(rawValue: 2) }
    }
}
public struct SearchScopeActivation {
    let kind: UInt8
    public static var automatic: Self { Self(kind: 0) }
    public static var onTextEntry: Self { Self(kind: 1) }
    public static var onSearchPresentation: Self { Self(kind: 2) }
}
extension View {
    nonisolated public func searchSuggestions(_ visibility: Visibility, for placements: EncoreSwiftUI16::SearchSuggestionsPlacement.Set) -> some View { self }
    nonisolated public func searchSuggestions<S: View>(@ViewBuilder _ suggestions: () -> S) -> some View { self }
    nonisolated public func searchScopes<V: Hashable, S: View>(_ scope: Binding<V>, @ViewBuilder scopes: () -> S) -> some View { encoreScopes(scope, scopes()) }
    nonisolated public func searchScopes<V: Hashable, S: View>(_ scope: Binding<V>, activation: EncoreSwiftUI16::SearchScopeActivation, @ViewBuilder _ scopes: () -> S) -> some View { encoreScopes(scope, scopes()) }
    // iOS 15's search bar has no scopes: they are above the content, where they can be chosen all the time.
    nonisolated private func encoreScopes<V: Hashable, S: View>(_ scope: Binding<V>, _ scopes: S) -> some View {
        safeAreaInset(edge: .top, spacing: 0) { Picker(selection: scope) { scopes } label: { EmptyView() }.pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 6).background(.bar) }
    }

    nonisolated public func searchable<C: RandomAccessCollection & RangeReplaceableCollection, T: View>(text: Binding<String>, tokens: Binding<C>, placement: SearchFieldPlacement = .automatic, prompt: Text? = nil, @ViewBuilder token: @escaping (C.Element) -> T) -> some View where C.Element: Identifiable { searchable(text: text, placement: placement, prompt: prompt) }
    nonisolated public func searchable<C: RandomAccessCollection & RangeReplaceableCollection, T: View>(text: Binding<String>, tokens: Binding<C>, placement: SearchFieldPlacement = .automatic, prompt: LocalizedStringKey, @ViewBuilder token: @escaping (C.Element) -> T) -> some View where C.Element: Identifiable { searchable(text: text, placement: placement, prompt: prompt) }
    @_disfavoredOverload nonisolated public func searchable<C: RandomAccessCollection & RangeReplaceableCollection, T: View, S: StringProtocol>(text: Binding<String>, tokens: Binding<C>, placement: SearchFieldPlacement = .automatic, prompt: S, @ViewBuilder token: @escaping (C.Element) -> T) -> some View where C.Element: Identifiable { searchable(text: text, placement: placement, prompt: prompt) }
    nonisolated public func searchable<C: MutableCollection & RandomAccessCollection & RangeReplaceableCollection, T: View>(text: Binding<String>, tokens: Binding<C>, suggestedTokens: Binding<C>, placement: SearchFieldPlacement = .automatic, prompt: Text? = nil, @ViewBuilder token: @escaping (C.Element) -> T) -> some View where C.Element: Identifiable { searchable(text: text, placement: placement, prompt: prompt) }
    nonisolated public func searchable<C: MutableCollection & RandomAccessCollection & RangeReplaceableCollection, T: View>(text: Binding<String>, tokens: Binding<C>, suggestedTokens: Binding<C>, placement: SearchFieldPlacement = .automatic, prompt: LocalizedStringKey, @ViewBuilder token: @escaping (C.Element) -> T) -> some View where C.Element: Identifiable { searchable(text: text, placement: placement, prompt: prompt) }
    @_disfavoredOverload nonisolated public func searchable<C: MutableCollection & RandomAccessCollection & RangeReplaceableCollection, T: View, S: StringProtocol>(text: Binding<String>, tokens: Binding<C>, suggestedTokens: Binding<C>, placement: SearchFieldPlacement = .automatic, prompt: S, @ViewBuilder token: @escaping (C.Element) -> T) -> some View where C.Element: Identifiable { searchable(text: text, placement: placement, prompt: prompt) }

    nonisolated public func findNavigator(isPresented: Binding<Bool>) -> some View { self }
    nonisolated public func findDisabled(_ isDisabled: Bool = true) -> some View { self }
    nonisolated public func replaceDisabled(_ isDisabled: Bool = true) -> some View { self }
}

// MARK: - Titles, renaming

public struct RenameAction {
    let action: () -> Void
    public func callAsFunction() { action() }
}
private struct RenameKey: EnvironmentKey { static var defaultValue: EncoreSwiftUI16::RenameAction? { nil } }
private struct ScrollKeyboardKey: EnvironmentKey { static var defaultValue: EncoreSwiftUI16::ScrollDismissesKeyboardMode { .automatic } }
private struct HorizontalIndicatorsKey: EnvironmentKey { static var defaultValue: EncoreSwiftUI16::ScrollIndicatorVisibility { .automatic } }
private struct VerticalIndicatorsKey: EnvironmentKey { static var defaultValue: EncoreSwiftUI16::ScrollIndicatorVisibility { .automatic } }
private struct SidebarRowSizeKey: EnvironmentKey { static var defaultValue: EncoreSwiftUI16::SidebarRowSize { .medium } }
public enum SidebarRowSize: Sendable, Hashable { case small, medium, large }
extension EnvironmentValues {
    public var rename: EncoreSwiftUI16::RenameAction? { get { self[RenameKey.self] } set { self[RenameKey.self] = newValue } }
    public var supportsMultipleWindows: Bool { false }
    public var scrollDismissesKeyboardMode: EncoreSwiftUI16::ScrollDismissesKeyboardMode { get { self[ScrollKeyboardKey.self] } set { self[ScrollKeyboardKey.self] = newValue } }
    public var horizontalScrollIndicatorVisibility: EncoreSwiftUI16::ScrollIndicatorVisibility { get { self[HorizontalIndicatorsKey.self] } set { self[HorizontalIndicatorsKey.self] = newValue } }
    public var verticalScrollIndicatorVisibility: EncoreSwiftUI16::ScrollIndicatorVisibility { get { self[VerticalIndicatorsKey.self] } set { self[VerticalIndicatorsKey.self] = newValue } }
    public var sidebarRowSize: EncoreSwiftUI16::SidebarRowSize { get { self[SidebarRowSizeKey.self] } set { self[SidebarRowSizeKey.self] = newValue } }
}
nonisolated public struct RenameButton<Label: View>: View {
    @Environment(\EnvironmentValues.EncoreSwiftUI16::rename) private var rename
    private let label: Label
    nonisolated public init() where Label == SwiftUI.Label<Text, Image> { label = SwiftUI.Label("Rename", systemImage: "pencil") }
    nonisolated public var body: some View { Button { rename?() } label: { label }.disabled(rename == nil) }
}
extension View {
    nonisolated public func renameAction(_ action: @escaping () -> Void) -> some View { environment(\.EncoreSwiftUI16::rename, EncoreSwiftUI16::RenameAction(action: action)) }
    nonisolated public func renameAction(_ isFocused: FocusState<Bool>.Binding) -> some View { environment(\.EncoreSwiftUI16::rename, EncoreSwiftUI16::RenameAction { isFocused.wrappedValue = true }) }
    nonisolated public func navigationTitle(_ title: Binding<String>) -> some View { navigationTitle(title.wrappedValue) }
    nonisolated public func navigationDocument(_ url: URL) -> some View { self }
    nonisolated public func navigationDocument<D: Transferable>(_ document: D) -> some View { self }
    nonisolated public func navigationDocument<D: Transferable>(_ document: D, preview: EncoreSwiftUI16::SharePreview<Never, Never>) -> some View { self }
    nonisolated public func navigationDocument<D: Transferable, I: Transferable>(_ document: D, preview: EncoreSwiftUI16::SharePreview<Never, I>) -> some View { self }
    nonisolated public func navigationDocument<D: Transferable, I: Transferable>(_ document: D, preview: EncoreSwiftUI16::SharePreview<I, Never>) -> some View { self }
    nonisolated public func navigationDocument<D: Transferable, I1: Transferable, I2: Transferable>(_ document: D, preview: EncoreSwiftUI16::SharePreview<I1, I2>) -> some View { self }
    nonisolated public func scenePadding(_ padding: EncoreSwiftUI16::ScenePadding, edges: Edge.Set = .all) -> some View { scenePadding(edges) }
}
public struct ScenePadding: Equatable, Sendable {
    let kind: UInt8
    public static let minimum = Self(kind: 0), navigationBar = Self(kind: 1)
}

/// The menu under a title: iOS 15's title is only a title, so the bar has a button for it.
nonisolated public struct ToolbarTitleMenu<Content: View>: ToolbarContent, CustomizableToolbarContent {
    private let content: Content
    nonisolated public init() where Content == EmptyView { content = EmptyView() }
    nonisolated public init(@ViewBuilder content: () -> Content) { self.content = content() }
    @ToolbarContentBuilder nonisolated public var body: some CustomizableToolbarContent {
        ToolbarItem(id: "encore.title-menu", placement: .navigationBarTrailing, showsByDefault: true) { if Content.self != EmptyView.self { Menu { content } label: { Image(systemName: "chevron.down.circle") } } }
    }
}
nonisolated public struct LabeledToolbarItemGroupContent<Content: View, Label: View>: View {
    let content: Content, label: Label
    nonisolated public var body: some View { Menu { content } label: { label } }
}
extension ToolbarItemGroup {
    nonisolated public init<C: View, L: View>(placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> C, @ViewBuilder label: () -> L) where Content == EncoreSwiftUI16::LabeledToolbarItemGroupContent<C, L> {
        let whole = EncoreSwiftUI16::LabeledToolbarItemGroupContent(content: content(), label: label())
        self.init(placement: placement) { whole }
    }
}

// MARK: - Focus

@frozen @propertyWrapper @preconcurrency @MainActor public struct FocusedObject<ObjectType: ObservableObject>: DynamicProperty {
    @preconcurrency @MainActor @dynamicMemberLookup @frozen public struct Wrapper {
        let root: ObjectType
        public subscript<T>(dynamicMember keyPath: ReferenceWritableKeyPath<ObjectType, T>) -> Binding<T> { let root = root; return Binding { root[keyPath: keyPath] } set: { root[keyPath: keyPath] = $0 } }
    }
    public var _store: ObjectType?
    public var _seed: Int = 0
    @inlinable public var wrappedValue: ObjectType? { _store }
    public var projectedValue: EncoreSwiftUI16::FocusedObject<ObjectType>.Wrapper? { _store.map { Wrapper(root: $0) } }
    public init() {}
}
private struct EncoreFocusedObjectKey<O>: FocusedValueKey { typealias Value = O }
extension FocusedValues {
    fileprivate subscript<O>(encoreObject _: ObjectIdentifier, _: Hold<O>) -> O? { get { self[EncoreFocusedObjectKey<O>.self] } set { self[EncoreFocusedObjectKey<O>.self] = newValue } }
}
private struct Hold<O>: Hashable {}
extension ObservableObject {
    public static var focusedValueKey: WritableKeyPath<FocusedValues, Self?> { \FocusedValues.[encoreObject: ObjectIdentifier(Self.self), Hold<Self>()] }
}
extension View { nonisolated public func focusedValue<Value>(_ keyPath: WritableKeyPath<FocusedValues, Value?>, _ value: Value?) -> some View { encoreNothing(value) } }
extension View { nonisolated private func encoreNothing<T>(_: T) -> some View { self } }

// MARK: - Controls

private func shared<C: RandomAccessCollection, V: Hashable>(_ sources: C, _ path: KeyPath<C.Element, Binding<V>>, _ none: V?) -> Binding<V> {
    let all = sources.map { $0[keyPath: path] }
    return Binding { all.first?.wrappedValue ?? none! } set: { new in all.forEach { $0.wrappedValue = new } }
}
extension Toggle {
    nonisolated public init<C: RandomAccessCollection>(sources: C, isOn: KeyPath<C.Element, Binding<Bool>>, @ViewBuilder label: () -> Label) {
        let all = sources.map { $0[keyPath: isOn] }
        self.init(isOn: Binding { !all.isEmpty && all.allSatisfy(\.wrappedValue) } set: { new in all.forEach { $0.wrappedValue = new } }, label: label)
    }
}
extension Toggle where Label == Text {
    nonisolated public init<C: RandomAccessCollection>(_ titleKey: LocalizedStringKey, sources: C, isOn: KeyPath<C.Element, Binding<Bool>>) { self.init(sources: sources, isOn: isOn) { Text(titleKey) } }
    @_disfavoredOverload nonisolated public init<S: StringProtocol, C: RandomAccessCollection>(_ title: S, sources: C, isOn: KeyPath<C.Element, Binding<Bool>>) { self.init(sources: sources, isOn: isOn) { Text(title) } }
}
extension Picker {
    nonisolated public init<C: RandomAccessCollection>(sources: C, selection: KeyPath<C.Element, Binding<SelectionValue>>, @ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self.init(selection: shared(sources, selection, nil), content: content, label: label)
    }
}
extension Picker where Label == Text {
    nonisolated public init<C: RandomAccessCollection>(_ titleKey: LocalizedStringKey, sources: C, selection: KeyPath<C.Element, Binding<SelectionValue>>, @ViewBuilder content: () -> Content) { self.init(sources: sources, selection: selection, content: content) { Text(titleKey) } }
    @_disfavoredOverload nonisolated public init<C: RandomAccessCollection, S: StringProtocol>(_ title: S, sources: C, selection: KeyPath<C.Element, Binding<SelectionValue>>, @ViewBuilder content: () -> Content) { self.init(sources: sources, selection: selection, content: content) { Text(title) } }
}
extension Stepper {
    nonisolated public init<F: ParseableFormatStyle>(value: Binding<F.FormatInput>, step: F.FormatInput.Stride = 1, format: F, @ViewBuilder label: () -> Label, onEditingChanged: @escaping (Bool) -> Void = { _ in }) where F.FormatInput: BinaryFloatingPoint, F.FormatOutput == String { self.init(value: value, step: step, label: label, onEditingChanged: onEditingChanged) }
    nonisolated public init<F: ParseableFormatStyle>(value: Binding<F.FormatInput>, in bounds: ClosedRange<F.FormatInput>, step: F.FormatInput.Stride = 1, format: F, @ViewBuilder label: () -> Label, onEditingChanged: @escaping (Bool) -> Void = { _ in }) where F.FormatInput: BinaryFloatingPoint, F.FormatOutput == String { self.init(value: value, in: bounds, step: step, label: label, onEditingChanged: onEditingChanged) }
}
extension Stepper where Label == Text {
    nonisolated public init<F: ParseableFormatStyle>(_ titleKey: LocalizedStringKey, value: Binding<F.FormatInput>, step: F.FormatInput.Stride = 1, format: F, onEditingChanged: @escaping (Bool) -> Void = { _ in }) where F.FormatInput: BinaryFloatingPoint, F.FormatOutput == String { self.init(titleKey, value: value, step: step, onEditingChanged: onEditingChanged) }
    @_disfavoredOverload nonisolated public init<S: StringProtocol, F: ParseableFormatStyle>(_ title: S, value: Binding<F.FormatInput>, step: F.FormatInput.Stride = 1, format: F, onEditingChanged: @escaping (Bool) -> Void = { _ in }) where F.FormatInput: BinaryFloatingPoint, F.FormatOutput == String { self.init(title, value: value, step: step, onEditingChanged: onEditingChanged) }
    nonisolated public init<F: ParseableFormatStyle>(_ titleKey: LocalizedStringKey, value: Binding<F.FormatInput>, in bounds: ClosedRange<F.FormatInput>, step: F.FormatInput.Stride = 1, format: F, onEditingChanged: @escaping (Bool) -> Void = { _ in }) where F.FormatInput: BinaryFloatingPoint, F.FormatOutput == String { self.init(titleKey, value: value, in: bounds, step: step, onEditingChanged: onEditingChanged) }
    @_disfavoredOverload nonisolated public init<S: StringProtocol, F: ParseableFormatStyle>(_ title: S, value: Binding<F.FormatInput>, in bounds: ClosedRange<F.FormatInput>, step: F.FormatInput.Stride = 1, format: F, onEditingChanged: @escaping (Bool) -> Void = { _ in }) where F.FormatInput: BinaryFloatingPoint, F.FormatOutput == String { self.init(title, value: value, in: bounds, step: step, onEditingChanged: onEditingChanged) }
}
extension ToggleStyleConfiguration { public var isMixed: Bool { false } }
extension ControlGroupStyleConfiguration {
    public struct EncoreLabel: View { public var body: some View { EmptyView() } }
    public var label: EncoreLabel { EncoreLabel() }
}
extension MultiDatePicker where Label == Text {
    public init(_ titleKey: LocalizedStringKey, selection: Binding<Set<DateComponents>>, in bounds: PartialRangeUpTo<Date>) { self.init(label: Text(titleKey), selection: selection, range: .distantPast ..< bounds.upperBound) }
    public init<S: StringProtocol>(_ title: S, selection: Binding<Set<DateComponents>>, in bounds: PartialRangeUpTo<Date>) { self.init(label: Text(title), selection: selection, range: .distantPast ..< bounds.upperBound) }
}
extension ProgressView where Label == EmptyView, CurrentValueLabel == EncoreSwiftUI16::DefaultDateProgressLabel {
    public init(timerInterval: ClosedRange<Date>, countsDown: Bool = true) { self.init(timerInterval: timerInterval, countsDown: countsDown) { EmptyView() } }
}
extension EncoreSwiftUI16::SharePreview where Image == Never, Icon == Never {
    @_silgen_name("$s7SwiftUI12SharePreviewVAAs5NeverORszAERs_rlEyACyA2EGAA4TextVcfC") public init(encoreTitle title: Text) { self.init(title) }
}

// MARK: - The rest

extension LocalizedStringKey.StringInterpolation {
    @_semantics("swiftui.localized.appendInterpolation_@_specifier")
    public mutating func appendInterpolation(timerInterval: ClosedRange<Date>, pauseTime: Date? = nil, countsDown: Bool = true, showsHours: Bool = true) {
        appendInterpolation(Text(timerInterval: timerInterval, pauseTime: pauseTime, countsDown: countsDown, showsHours: showsHours))
    }
}
@frozen public enum HoverPhase: Equatable, Sendable { case active(CGPoint), ended }
extension TimelineView.Context { public func invalidateTimelineContent() {} }
extension View {
    @_disfavoredOverload nonisolated public func onContinuousHover(coordinateSpace: CoordinateSpace = .local, perform action: @escaping (EncoreSwiftUI16::HoverPhase) -> Void) -> some View { self }
}
extension DynamicViewContent {
    nonisolated public func dropDestination<T: Transferable>(for payloadType: T.Type = T.self, action: @escaping ([T], Int) -> Void) -> some DynamicViewContent {
        onInsert(of: [UTType.item]) { at, providers in
            for provider in providers { _ = provider.loadTransferable(type: payloadType) { result in if case .success(let value) = result { DispatchQueue.main.async { action([value], at) } } } }
        }
    }
}
extension Image { public init(_ name: String, variableValue: Double?, bundle: Bundle? = nil, label: Text) { self.init(name, bundle: bundle, label: label) } }
extension Binding { fileprivate var encoreOptional: Binding<Value?> { Binding<Value?> { wrappedValue } set: { if let new = $0 { wrappedValue = new } } } }
extension List {
    @_disfavoredOverload nonisolated public init(selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) { self.init(selection: selection.encoreOptional, content: content) }
    @_disfavoredOverload nonisolated public init<Data: RandomAccessCollection, RowContent: View>(_ data: Data, selection: Binding<SelectionValue>, @ViewBuilder rowContent: @escaping (Data.Element) -> RowContent)
        where Content == ForEach<Data, Data.Element.ID, RowContent>, Data.Element: Identifiable { self.init(selection: selection.encoreOptional) { ForEach(data, content: rowContent) } }
    @_disfavoredOverload nonisolated public init<Data: RandomAccessCollection, ID: Hashable, RowContent: View>(_ data: Data, id: KeyPath<Data.Element, ID>, selection: Binding<SelectionValue>, @ViewBuilder rowContent: @escaping (Data.Element) -> RowContent)
        where Content == ForEach<Data, ID, RowContent> { self.init(selection: selection.encoreOptional) { ForEach(data, id: id, content: rowContent) } }
    @_disfavoredOverload nonisolated public init<Data: MutableCollection & RandomAccessCollection, RowContent: View>(_ data: Binding<Data>, editActions: EncoreSwiftUI16::EditActions<Data>, selection: Binding<SelectionValue>, @ViewBuilder rowContent: @escaping (Binding<Data.Element>) -> RowContent)
        where Content == ForEach<EncoreSwiftUI16::IndexedIdentifierCollection<Data, Data.Element.ID>, Data.Element.ID, EncoreSwiftUI16::EditableCollectionContent<RowContent, Data>>, Data.Element: Identifiable, Data.Index: Hashable {
        self.init(selection: selection.encoreOptional) { ForEach(data, editActions: editActions, content: rowContent) }
    }
    @_disfavoredOverload nonisolated public init<Data: MutableCollection & RandomAccessCollection, ID: Hashable, RowContent: View>(_ data: Binding<Data>, id: KeyPath<Data.Element, ID>, editActions: EncoreSwiftUI16::EditActions<Data>, selection: Binding<SelectionValue>, @ViewBuilder rowContent: @escaping (Binding<Data.Element>) -> RowContent)
        where Content == ForEach<EncoreSwiftUI16::IndexedIdentifierCollection<Data, ID>, ID, EncoreSwiftUI16::EditableCollectionContent<RowContent, Data>>, Data.Index: Hashable {
        self.init(selection: selection.encoreOptional) { ForEach(data, id: id, editActions: editActions, content: rowContent) }
    }
}

extension LocalizedStringKey.StringInterpolation {
    @_semantics("swiftui.localized.appendInterpolation_@_specifier")
    public mutating func appendInterpolation(_ resource: LocalizedStringResource) { appendInterpolation(Text(resource)) }
}
extension Form where Content == EncoreSwiftUI16::FormStyleConfiguration.Content {
    nonisolated public init(_ configuration: EncoreSwiftUI16::FormStyleConfiguration) { self.init { configuration.content } }
}
/// Asked through a protocol that has no such function here: any shape takes what it is offered.
@_silgen_name("$s7SwiftUI5ShapeP12sizeThatFitsySo6CGSizeVAA16ProposedViewSizeVFTj")
public func encoreShapeSize(_ proposal: EncoreSwiftUI16::ProposedViewSize) -> CGSize { proposal.replacingUnspecifiedDimensions() }
