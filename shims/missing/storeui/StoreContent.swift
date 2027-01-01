// The builder iOS 18 added to SubscriptionStoreView: groups and sections of plans (module _StoreKit_SwiftUI).
#if ENCORE_STOREUI17
import _StoreKit_SwiftUI
#endif
import StoreKit
import SwiftUI

/// What the builder's pieces come down to.
public struct StoreNode {
    struct Section { var isIncluded: (Product) -> Bool; var header: AnyView?; var footer: AnyView? }
    struct Group { var isIncluded: (Product) -> Bool; var label: AnyView; var marketing: AnyView?; var sections: [Section] }
    var sections: [Section] = []
    var makeGroups: ([Product]) -> [Group] = { _ in [] }
    func groups(_ products: [Product]) -> [Group] { makeGroups(products) }
    #if ENCORE_STOREUI17
    var groupStyle: SubscriptionOptionGroupStyleOutput?
    #endif
}

@MainActor @preconcurrency public protocol StoreContent {
    associatedtype Body: StoreContent
    @StoreContentBuilder var body: Body { get }
    associatedtype _IdentifiedView: View
    var _identifiedContent: IdentifiedStoreContent<_IdentifiedView> { get }
    var _encoreNodes: [StoreNode] { get }
}
public struct IdentifiedStoreContent<IdentifiedView: View> { let view: IdentifiedView }
extension StoreContent {
    #if ENCORE_STOREUI17
    public var _identifiedContent: IdentifiedStoreContent<some View> {
        IdentifiedStoreContent(view: StoreDescriptions17(nodes: _encoreNodes, products: []))
    }
    #else
    public var _identifiedContent: IdentifiedStoreContent<some View> { IdentifiedStoreContent(view: EmptyView()) }
    #endif
    public var _encoreNodes: [StoreNode] { Body.self == Never.self ? [] : body._encoreNodes }
}
extension Never: StoreContent { public typealias Body = Never }
extension Optional: StoreContent where Wrapped: StoreContent {
    public var body: Never { return fatalError() }
    #if ENCORE_STOREUI17
    public var _identifiedContent: IdentifiedStoreContent<some View> {
        IdentifiedStoreContent(view: StoreDescriptions17(nodes: _encoreNodes, products: []))
    }
    #else
    public var _identifiedContent: IdentifiedStoreContent<some View> { IdentifiedStoreContent(view: EmptyView()) }
    #endif
    public var _encoreNodes: [StoreNode] { self?._encoreNodes ?? [] }
}
extension _ConditionalContent: StoreContent where TrueContent: StoreContent, FalseContent: StoreContent {
    public var body: Never { return fatalError() }
    #if ENCORE_STOREUI17
    public var _identifiedContent: IdentifiedStoreContent<some View> {
        IdentifiedStoreContent(view: StoreDescriptions17(nodes: _encoreNodes, products: []))
    }
    #else
    public var _identifiedContent: IdentifiedStoreContent<some View> { IdentifiedStoreContent(view: EmptyView()) }
    #endif
    public var _encoreNodes: [StoreNode] {
        for child in Mirror(reflecting: self).children.flatMap({ [$0.value] + Mirror(reflecting: $0.value).children.map(\.value) }) { if let content = child as? any StoreContent { return content._encoreNodes } }
        return []
    }
}
public struct TupleStoreContent<each Content: StoreContent>: StoreContent, Sendable {
    nonisolated(unsafe) let content: (repeat each Content)
    public var body: Never { return fatalError() }
    public var _identifiedContent: IdentifiedStoreContent<TupleView<(repeat (each Content)._IdentifiedView)>> {
        IdentifiedStoreContent(view: TupleView((repeat (each content)._identifiedContent.view)))
    }
    public typealias _IdentifiedView = TupleView<(repeat (each Content)._IdentifiedView)>
    public var _encoreNodes: [StoreNode] {
        var nodes: [StoreNode] = []
        repeat nodes += (each content)._encoreNodes
        return nodes
    }
}
struct AnyStoreContent: StoreContent {
    let nodes: [StoreNode]
    var body: Never { return fatalError() }
    var _encoreNodes: [StoreNode] { nodes }
}
@MainActor @resultBuilder public struct StoreContentBuilder {
    nonisolated public static func buildBlock<each Content: StoreContent>(_ content: repeat each Content) -> TupleStoreContent<repeat each Content> { TupleStoreContent(content: (repeat each content)) }
    nonisolated public static func buildExpression<Content: StoreContent>(_ content: Content) -> some StoreContent { content }
    nonisolated public static func buildIf<Content: StoreContent>(_ section: Content?) -> Content? { section }
    nonisolated public static func buildEither<TrueContent: StoreContent, FalseContent: StoreContent>(first: TrueContent) -> _ConditionalContent<TrueContent, FalseContent> { Choice.first(first) }
    nonisolated public static func buildEither<TrueContent: StoreContent, FalseContent: StoreContent>(second: FalseContent) -> _ConditionalContent<TrueContent, FalseContent> { Choice.second(second) }
    nonisolated public static func buildLimitedAvailability(_ content: any StoreContent) -> some StoreContent { MainActor.assumeIsolated { AnyStoreContent(nodes: content._encoreNodes) } }
}
/// ViewBuilder makes `_ConditionalContent` of views only; its layout is an enum of the two.
private enum Choice<First, Second> {
    case one(First), other(Second)
    static func first(_ value: First) -> _ConditionalContent<First, Second> { unsafeBitCast(Choice.one(value), to: _ConditionalContent<First, Second>.self) }
    static func second(_ value: Second) -> _ConditionalContent<First, Second> { unsafeBitCast(Choice.other(value), to: _ConditionalContent<First, Second>.self) }
}

public struct SubscriptionStoreContentView<Content: StoreContent>: View, Sendable {
    nonisolated(unsafe) let content: Content
    #if ENCORE_STOREUI17
    nonisolated(unsafe) var products: [Product] = []
    nonisolated(unsafe) var productIDs: [Product.ID] = []
    @State var loaded: [Product] = []

    // Only supply descriptive content. The enclosing iOS 17
    // SubscriptionStoreView owns its product controls and price display.
    public var body: some View {
        let available = products.isEmpty ? loaded.filter { productIDs.contains($0.id) } : products
        return StoreDescriptions17(nodes: content._encoreNodes, products: available)
            .task(id: productIDs) {
                guard !productIDs.isEmpty else { return }
                do {
                    let fetched = try await Product.products(for: productIDs)
                    try Task.checkCancellation()
                    loaded = productIDs.compactMap { key in fetched.first { $0.id == key } }
                } catch {
                    if !Task.isCancelled { loaded = [] }
                }
            }
    }
    #else
    public var body: some View { AutomaticSubscriptionStoreMarketingContent() }
    #endif
}
#if ENCORE_STOREUI17
extension View {
    @usableFromInline nonisolated func _productDescription(_ visibility: Visibility) -> some View {
        productDescriptionHidden(visibility == .hidden)
    }
}

private struct StoreGroupKey17: EnvironmentKey {
    static let defaultValue = SubscriptionOptionGroupStyleOutput()
}
private extension EnvironmentValues {
    var encoreStoreGroupStyle17: SubscriptionOptionGroupStyleOutput {
        get { self[StoreGroupKey17.self] }
        set { self[StoreGroupKey17.self] = newValue }
    }
}

private struct StoreSections17: View {
    let sections: [StoreNode.Section]
    let products: [Product]

    var body: some View {
        ForEach(sections.indices, id: \.self) { index in
            let section = sections[index]
            if products.isEmpty || products.contains(where: section.isIncluded) {
                section.header
                section.footer
            }
        }
    }
}

// The native 17.0 subscription view controls the purchase options. Switch
// only the explanatory content and show the matching products by name.
@_silgen_name("encoreWriteTag17")
@MainActor private func storeTag17<Content: View, Value: Hashable>(
    _ content: Content, _ value: Value, _ includeOptional: Bool
) -> AnyView

private struct StoreGroups17: View {
    let groups: [StoreNode.Group]
    let products: [Product]
    let layout: SubscriptionOptionGroupStyleOutput.Layout
    @State private var selected = 0
    private struct Details: Identifiable { let id: Int }
    @State private var details: Details?
    @Environment(\.dynamicTypeSize) private var typeSize

    @ViewBuilder private func descriptions(_ group: StoreNode.Group) -> some View {
        let plans = products.filter(group.isIncluded)
        group.marketing
        if groups.count > 1 {
            ForEach(plans, id: \.id) { product in
                Text(verbatim: product.displayName).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        StoreSections17(sections: group.sections, products: plans)
    }

    private var picker: some View {
        Picker(selection: $selected, content: {
            ForEach(groups.indices, id: \.self) { i in storeTag17(groups[i].label, i, false) }
        }, label: { groups[selectedIndex].label })
    }
    private var selectedIndex: Int { groups.indices.contains(selected) ? selected : 0 }

    @ViewBuilder var body: some View {
        if let first = groups.first {
            if groups.count == 1 {
                first.label.font(.headline)
                descriptions(first)
            } else if layout == .links {
                first.label.font(.headline)
                descriptions(first)
                ForEach(groups.indices.dropFirst(), id: \.self) { i in
                    Button { details = Details(id: i) } label: {
                        HStack {
                            groups[i].label
                            Spacer()
                            Image(systemName: "chevron.forward").accessibilityHidden(true)
                        }.contentShape(Rectangle())
                    }
                }
                .sheet(item: $details) { item in
                    if groups.indices.contains(item.id) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                groups[item.id].label.font(.headline)
                                descriptions(groups[item.id])
                            }.frame(maxWidth: .infinity, alignment: .leading).padding()
                        }.presentationDragIndicator(.visible)
                    }
                }
            } else {
                if typeSize.isAccessibilitySize {
                    picker.pickerStyle(.menu)
                } else {
                    ViewThatFits(in: .horizontal) {
                        picker.pickerStyle(.segmented).fixedSize(horizontal: true, vertical: false)
                        picker.pickerStyle(.menu)
                    }
                }
                descriptions(groups[selectedIndex])
                    .id(selectedIndex)
            }
        }
    }
}

private struct StoreDescriptions17: View {
    let nodes: [StoreNode]
    let products: [Product]
    @Environment(\.encoreStoreGroupStyle17) private var style

    private struct Block {
        var sections: [StoreNode.Section]
        var groups: [StoreNode.Group]
        var layout: SubscriptionOptionGroupStyleOutput.Layout
    }
    // Tuple builders create one node per sibling. Adjacent groups of the
    // same style belong to a single switcher. Sections keep their order.
    private var blocks: [Block] {
        var result = [Block]()
        for node in nodes {
            let layout = (node.groupStyle ?? style).layout
            let groups = node.groups(products).filter { group in
                products.isEmpty || products.contains(where: group.isIncluded)
            }
            if node.sections.isEmpty, let last = result.indices.last,
               !result[last].groups.isEmpty, result[last].layout == layout {
                result[last].groups.append(contentsOf: groups)
            } else if !groups.isEmpty || !node.sections.isEmpty {
                result.append(Block(sections: node.sections, groups: groups, layout: layout))
            }
        }
        return result
    }

    var body: some View {
        let content = blocks
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(content.indices, id: \.self) { index in
                let block = content[index]
                StoreSections17(sections: block.sections, products: products)
                StoreGroups17(groups: block.groups, products: products, layout: block.layout)
            }
        }
    }
}
extension SubscriptionStoreView {
    nonisolated public init<C: StoreContent>(groupID: String, visibleRelationships: Product.SubscriptionRelationship = .all, @StoreContentBuilder content: () -> C) where Content == SubscriptionStoreContentView<C> {
        let built = content()
        self.init(groupID: groupID, visibleRelationships: visibleRelationships, marketingContent: { SubscriptionStoreContentView(content: built) })
    }
    nonisolated public init<C: StoreContent>(subscriptions: some Collection<Product>, @StoreContentBuilder content: () -> C) where Content == SubscriptionStoreContentView<C> {
        let built = content()
        let plans = Array(subscriptions)
        self.init(subscriptions: plans, marketingContent: { SubscriptionStoreContentView(content: built, products: plans) })
    }
    nonisolated public init<C: StoreContent>(productIDs: some Collection<Product.ID>, @StoreContentBuilder content: () -> C) where Content == SubscriptionStoreContentView<C> {
        let built = content()
        let ids = Array(productIDs)
        self.init(productIDs: ids, marketingContent: { SubscriptionStoreContentView(content: built, productIDs: ids) })
    }
}
#else
extension SubscriptionStoreView {
    nonisolated private init<C: StoreContent>(_ plans: Plans, _ content: C) where Content == SubscriptionStoreContentView<C> {
        self.plans = plans
        marketing = SubscriptionStoreContentView(content: content)
        nodes = MainActor.assumeIsolated { content._encoreNodes }
    }
    nonisolated public init<C: StoreContent>(groupID: String, visibleRelationships: Product.SubscriptionRelationship = .all, @StoreContentBuilder content: () -> C) where Content == SubscriptionStoreContentView<C> {
        self.init(.group(groupID, visibleRelationships), content())
    }
    nonisolated public init<C: StoreContent>(subscriptions: some Collection<Product>, @StoreContentBuilder content: () -> C) where Content == SubscriptionStoreContentView<C> { self.init(.given(Array(subscriptions)), content()) }
    nonisolated public init<C: StoreContent>(productIDs: some Collection<Product.ID>, @StoreContentBuilder content: () -> C) where Content == SubscriptionStoreContentView<C> { self.init(.ids(Array(productIDs)), content()) }
}
#endif

public struct SubscriptionOptionSection<Header: View, Content: StoreContent, Footer: View>: StoreContent, Sendable {
    nonisolated(unsafe) let section: StoreNode.Section
    public var body: Never { return fatalError() }
    #if ENCORE_STOREUI17
    public var _identifiedContent: IdentifiedStoreContent<some View> {
        IdentifiedStoreContent(view: StoreDescriptions17(nodes: _encoreNodes, products: []))
    }
    #else
    public var _identifiedContent: IdentifiedStoreContent<some View> { IdentifiedStoreContent(view: EmptyView()) }
    #endif
    public var _encoreNodes: [StoreNode] { [StoreNode(sections: [section])] }
}
extension SubscriptionOptionSection where Content == Never {
    public init(isIncluded: @escaping (Product) -> Bool, @ViewBuilder header: () -> Header = { EmptyView() }, @ViewBuilder footer: () -> Footer = { EmptyView() }) {
        section = .init(isIncluded: isIncluded, header: Header.self == EmptyView.self ? nil : AnyView(header()), footer: Footer.self == EmptyView.self ? nil : AnyView(footer()))
    }
}
extension SubscriptionOptionSection where Header == Text, Content == Never {
    public init(_ title: LocalizedStringKey, isIncluded: @escaping (Product) -> Bool, @ViewBuilder footer: () -> Footer = { EmptyView() }) { self.init(isIncluded: isIncluded, header: { Text(title) }, footer: footer) }
    @_disfavoredOverload public init(_ title: some StringProtocol, isIncluded: @escaping (Product) -> Bool, @ViewBuilder footer: () -> Footer = { EmptyView() }) { self.init(isIncluded: isIncluded, header: { Text(title) }, footer: footer) }
}

public struct AutomaticSubscriptionOptionGroupLabel: View, Sendable {
    nonisolated(unsafe) var text = "Plans"
    public var body: some View { Text(text) }
}
public struct SubscriptionOptionGroup<Content: StoreContent, Label: View, MarketingContent: View>: StoreContent, Sendable {
    nonisolated(unsafe) private let isIncluded: ((Product) -> Bool)?, content: Content?, label: Label, marketing: MarketingContent?
    private init(isIncluded: ((Product) -> Bool)?, content: Content?, label: Label, marketing: MarketingContent?) {
        self.isIncluded = isIncluded; self.content = content; self.label = label; self.marketing = marketing
    }
    public init(isIncluded: @escaping (Product) -> Bool, @ViewBuilder label: () -> Label, @ViewBuilder marketingContent: () -> MarketingContent) where Content == Never {
        self.init(isIncluded: isIncluded, content: nil, label: label(), marketing: marketingContent())
    }
    public init(@StoreContentBuilder content: () -> Content, @ViewBuilder label: () -> Label, @ViewBuilder marketingContent: () -> MarketingContent) {
        self.init(isIncluded: nil, content: content(), label: label(), marketing: marketingContent())
    }
    public var body: Never { return fatalError() }
    #if ENCORE_STOREUI17
    public var _identifiedContent: IdentifiedStoreContent<some View> {
        IdentifiedStoreContent(view: StoreDescriptions17(nodes: _encoreNodes, products: []))
    }
    #else
    public var _identifiedContent: IdentifiedStoreContent<some View> { IdentifiedStoreContent(view: EmptyView()) }
    #endif
    public var _encoreNodes: [StoreNode] {
        let sections = content?._encoreNodes.flatMap(\.sections) ?? []
        let test = isIncluded ?? { product in sections.contains { $0.isIncluded(product) } }
        let renderedMarketing = MarketingContent.self == AutomaticSubscriptionStoreMarketingContent.self ? nil : marketing.map { AnyView($0) }
        let group = StoreNode.Group(isIncluded: test, label: AnyView(label), marketing: renderedMarketing, sections: sections)
        return [StoreNode(makeGroups: { _ in [group] })]
    }
}
extension SubscriptionOptionGroup where MarketingContent == AutomaticSubscriptionStoreMarketingContent {
    public init(isIncluded: @escaping (Product) -> Bool, @ViewBuilder label: () -> Label) where Content == Never { self.init(isIncluded: isIncluded, content: nil, label: label(), marketing: nil) }
    public init(@StoreContentBuilder content: () -> Content, @ViewBuilder label: () -> Label) { self.init(isIncluded: nil, content: content(), label: label(), marketing: nil) }
}
extension SubscriptionOptionGroup where Label == AutomaticSubscriptionOptionGroupLabel {
    public init(isIncluded: @escaping (Product) -> Bool, @ViewBuilder marketingContent: () -> MarketingContent) where Content == Never { self.init(isIncluded: isIncluded, label: { AutomaticSubscriptionOptionGroupLabel() }, marketingContent: marketingContent) }
    public init(@StoreContentBuilder content: () -> Content, @ViewBuilder marketingContent: () -> MarketingContent) { self.init(content: content, label: { AutomaticSubscriptionOptionGroupLabel() }, marketingContent: marketingContent) }
}
extension SubscriptionOptionGroup where Label == AutomaticSubscriptionOptionGroupLabel, MarketingContent == AutomaticSubscriptionStoreMarketingContent {
    public init(isIncluded: @escaping (Product) -> Bool) where Content == Never { self.init(isIncluded: isIncluded, content: nil, label: AutomaticSubscriptionOptionGroupLabel(), marketing: nil) }
    public init(@StoreContentBuilder content: () -> Content) { self.init(isIncluded: nil, content: content(), label: AutomaticSubscriptionOptionGroupLabel(), marketing: nil) }
}
extension SubscriptionOptionGroup where Label == Text {
    public init(_ label: LocalizedStringKey, isIncluded: @escaping (Product) -> Bool, @ViewBuilder marketingContent: () -> MarketingContent) where Content == Never { self.init(isIncluded: isIncluded, label: { Text(label) }, marketingContent: marketingContent) }
    @_disfavoredOverload public init(_ label: some StringProtocol, isIncluded: @escaping (Product) -> Bool, @ViewBuilder marketingContent: () -> MarketingContent) where Content == Never { self.init(isIncluded: isIncluded, label: { Text(label) }, marketingContent: marketingContent) }
    public init(_ label: LocalizedStringKey, @StoreContentBuilder content: () -> Content, @ViewBuilder marketingContent: () -> MarketingContent) { self.init(content: content, label: { Text(label) }, marketingContent: marketingContent) }
    @_disfavoredOverload public init(_ label: some StringProtocol, @StoreContentBuilder content: () -> Content, @ViewBuilder marketingContent: () -> MarketingContent) { self.init(content: content, label: { Text(label) }, marketingContent: marketingContent) }
}
extension SubscriptionOptionGroup where Label == Text, MarketingContent == AutomaticSubscriptionStoreMarketingContent {
    public init(_ label: LocalizedStringKey, isIncluded: @escaping (Product) -> Bool) where Content == Never { self.init(isIncluded: isIncluded, content: nil, label: Text(label), marketing: nil) }
    @_disfavoredOverload public init(_ label: some StringProtocol, isIncluded: @escaping (Product) -> Bool) where Content == Never { self.init(isIncluded: isIncluded, content: nil, label: Text(label), marketing: nil) }
    public init(_ label: LocalizedStringKey, @StoreContentBuilder content: () -> Content) { self.init(isIncluded: nil, content: content(), label: Text(label), marketing: nil) }
    @_disfavoredOverload public init(_ label: some StringProtocol, @StoreContentBuilder content: () -> Content) { self.init(isIncluded: nil, content: content(), label: Text(label), marketing: nil) }
}
public struct SubscriptionOptionGroupSet<GroupID: Hashable, Label: View, MarketingContent: View>: StoreContent, Sendable {
    nonisolated(unsafe) private let transform: (Product) -> GroupID, label: (GroupID) -> Label, marketing: ((GroupID) -> MarketingContent)?
    fileprivate init(groupedBy transform: @escaping (Product) -> GroupID, label: @escaping (GroupID) -> Label, optionalMarketing: ((GroupID) -> MarketingContent)?) {
        self.transform = transform; self.label = label; marketing = optionalMarketing
    }
    public init(idType: GroupID.Type = GroupID.self, groupedBy transform: @escaping (Product) -> GroupID, @ViewBuilder label: @escaping (GroupID) -> Label, @ViewBuilder marketingContent: @escaping (GroupID) -> MarketingContent) {
        self.init(groupedBy: transform, label: label, optionalMarketing: marketingContent)
    }
    public init(idType: GroupID.Type = GroupID.self, groupedBy transform: @escaping (Product) -> GroupID, @ViewBuilder label: @escaping (GroupID) -> Label) where MarketingContent == AutomaticSubscriptionStoreMarketingContent {
        self.init(groupedBy: transform, label: label, optionalMarketing: nil)
    }
    public var body: Never { return fatalError() }
    #if ENCORE_STOREUI17
    public var _identifiedContent: IdentifiedStoreContent<some View> {
        IdentifiedStoreContent(view: StoreDescriptions17(nodes: _encoreNodes, products: []))
    }
    #else
    public var _identifiedContent: IdentifiedStoreContent<some View> { IdentifiedStoreContent(view: EmptyView()) }
    #endif
    public var _encoreNodes: [StoreNode] {
        let (transform, label, marketing) = (transform, label, marketing)
        return [StoreNode(makeGroups: { products in
            var ids: [GroupID] = []
            for id in products.map(transform) where !ids.contains(id) { ids.append(id) }
            return ids.map { id in .init(isIncluded: { transform($0) == id }, label: AnyView(label(id)), marketing: MarketingContent.self == AutomaticSubscriptionStoreMarketingContent.self ? nil : marketing.map { AnyView($0(id)) }, sections: []) }
        })]
    }
}
public struct SubscriptionPeriodGroupSet<Label: View, MarketingContent: View>: StoreContent, Sendable {
    nonisolated(unsafe) private let label: (Product.SubscriptionPeriod?) -> Label, marketing: ((Product.SubscriptionPeriod?) -> MarketingContent)?
    public init(@ViewBuilder marketingContent: @escaping (Product.SubscriptionPeriod?) -> MarketingContent, @ViewBuilder label: @escaping (Product.SubscriptionPeriod?) -> Label) { self.label = label; marketing = marketingContent }
    public init(@ViewBuilder marketingContent: @escaping (Product.SubscriptionPeriod?) -> MarketingContent) where Label == AutomaticSubscriptionOptionGroupLabel { label = Self.automatic; marketing = marketingContent }
    public init() where Label == AutomaticSubscriptionOptionGroupLabel, MarketingContent == AutomaticSubscriptionStoreMarketingContent { label = Self.automatic; marketing = nil }
    private static func automatic(_ period: Product.SubscriptionPeriod?) -> AutomaticSubscriptionOptionGroupLabel {
        guard let period else { return AutomaticSubscriptionOptionGroupLabel() }
        #if ENCORE_STOREUI17
        var components = DateComponents()
        switch period.unit {
        case .day: components.day = period.value
        case .week: components.weekOfMonth = period.value
        case .month: components.month = period.value
        case .year: components.year = period.value
        @unknown default: break
        }
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.calendar = .autoupdatingCurrent
        if let result = formatter.string(from: components), !result.isEmpty {
            return AutomaticSubscriptionOptionGroupLabel(text: result)
        }
        #endif
        let words: String
        switch (period.unit, period.value) { case (.day, 7), (.week, 1): words = "Weekly"; case (.month, 1): words = "Monthly"; case (.year, 1), (.month, 12): words = "Yearly"; case (.month, let n): words = "\(n) Months"; case (_, let n): words = "\(n) \(period.unit)" }
        return AutomaticSubscriptionOptionGroupLabel(text: words)
    }
    public var body: some StoreContent {
        SubscriptionOptionGroupSet(groupedBy: { $0.subscription?.subscriptionPeriod }, label: label, optionalMarketing: marketing)
    }
}

// MARK: Modifiers. They set the look for the whole paywall when put on the view; on a part of it iOS 16 draws the same for all.

public protocol SubscriptionOptionGroupStyle { func _transformStyle(_ style: inout SubscriptionOptionGroupStyleOutput) }
public struct SubscriptionOptionGroupStyleOutput {
    enum Layout { case automatic, tabs, links }
    var layout: Layout = .automatic
}
public struct AutomaticSubscriptionOptionGroupStyle: SubscriptionOptionGroupStyle {
    public init() {}
    public func _transformStyle(_ style: inout SubscriptionOptionGroupStyleOutput) { style.layout = .automatic }
}
public struct TabsSubscriptionOptionGroupStyle: SubscriptionOptionGroupStyle {
    public init() {}
    public func _transformStyle(_ style: inout SubscriptionOptionGroupStyleOutput) { style.layout = .tabs }
}
public struct LinksSubscriptionOptionGroupStyle: SubscriptionOptionGroupStyle {
    public init() {}
    public func _transformStyle(_ style: inout SubscriptionOptionGroupStyleOutput) { style.layout = .links }
}
extension SubscriptionOptionGroupStyle where Self == AutomaticSubscriptionOptionGroupStyle { public static var automatic: Self { Self() } }
extension SubscriptionOptionGroupStyle where Self == TabsSubscriptionOptionGroupStyle { public static var tabs: Self { Self() } }
extension SubscriptionOptionGroupStyle where Self == LinksSubscriptionOptionGroupStyle { public static var links: Self { Self() } }
extension View {
    nonisolated public func subscriptionStoreOptionGroupStyle(_ style: some SubscriptionOptionGroupStyle) -> some View {
        #if ENCORE_STOREUI17
        var output = SubscriptionOptionGroupStyleOutput()
        style._transformStyle(&output)
        return environment(\.encoreStoreGroupStyle17, output)
        #else
        self
        #endif
    }
}
extension StoreContent {
    nonisolated private func same() -> some StoreContent { self }
    public func subscriptionStoreOptionGroupStyle(_ style: some SubscriptionOptionGroupStyle) -> some StoreContent {
        #if ENCORE_STOREUI17
        var output = SubscriptionOptionGroupStyleOutput()
        style._transformStyle(&output)
        var nodes = _encoreNodes
        for index in nodes.indices { nodes[index].groupStyle = output }
        return AnyStoreContent(nodes: nodes)
        #else
        same()
        #endif
    }
    nonisolated public func storeButton(_ visibility: Visibility, for buttonKinds: StoreButtonKind...) -> some StoreContent { same() }
    #if !ENCORE_STOREUI17
    nonisolated public func subscriptionStoreControlStyle<S: SubscriptionStoreControlStyle>(_ style: S, placement: S.Placement = .automatic) -> some StoreContent { same() }
    #endif
    nonisolated public func subscriptionStoreControlBackground(_ backgroundStyle: some ShapeStyle) -> some StoreContent { same() }
    nonisolated public func subscriptionStoreControlBackground(_ backgroundStyle: SubscriptionStoreControlBackground) -> some StoreContent { same() }
    nonisolated public func subscriptionStorePickerItemBackground(_ backgroundStyle: some ShapeStyle) -> some StoreContent { same() }
    nonisolated public func subscriptionStorePickerItemBackground(_ backgroundStyle: some ShapeStyle, in shape: some Shape) -> some StoreContent { same() }
    nonisolated public func subscriptionStoreButtonLabel(_ label: SubscriptionStoreButtonLabel) -> some StoreContent { same() }
    public func productDescription(_ visibility: Visibility) -> some StoreContent { same() }
}
