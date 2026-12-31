// iOS 13 SwiftUI layout, media, toolbar and view-modifier backports.
// Swift 5, module EncoreUI13 with module-abi-name SwiftUI (-enable-library-evolution).
import Foundation
import SwiftUI
import UIKit

// MARK: - AsyncImage

public enum AsyncImagePhase: @unchecked Sendable {
    case empty
    case success(Image)
    case failure(Error)

    public var image: Image? {
        if case .success(let image) = self { return image }
        return nil
    }

    public var error: Error? {
        if case .failure(let error) = self { return error }
        return nil
    }
}

public struct AsyncImage<Content>: View where Content: View {
    private let url: URL?
    private let scale: CGFloat
    private let content: (AsyncImagePhase) -> Content

    @State private var phase: AsyncImagePhase = .empty

    public init(
        url: URL?,
        scale: CGFloat = 1,
        transaction: Transaction = Transaction(),
        @ViewBuilder content: @escaping (AsyncImagePhase) -> Content
    ) {
        self.url = url
        self.scale = scale
        self.content = content
    }

    public init(url: URL?, scale: CGFloat = 1) where Content == Image {
        self.init(url: url, scale: scale) { phase in
            phase.image ?? Image(uiImage: UIImage())
        }
    }

    public var body: some View {
        content(phase)
            .onAppear { load() }
            .onChange(of: url) { _ in
                phase = .empty
                load()
            }
    }

    private func load() {
        guard let url = url else { return }
        URLSession.shared.dataTask(with: url) { data, _, error in
            DispatchQueue.main.async {
                if let error = error {
                    phase = .failure(error)
                    return
                }
                guard let data = data, let image = UIImage(data: data, scale: scale) else {
                    phase = .failure(URLError(.cannotDecodeContentData))
                    return
                }
                phase = .success(Image(uiImage: image))
            }
        }.resume()
    }
}

// MARK: - Lazy grids

public struct GridItem: Sendable {
    public enum Size: Sendable {
        case fixed(CGFloat)
        case flexible(minimum: CGFloat = 10, maximum: CGFloat = .infinity)
        case adaptive(minimum: CGFloat, maximum: CGFloat = .infinity)
    }

    public var size: Size
    public var spacing: CGFloat?
    public var alignment: Alignment?

    public init(
        _ size: Size = .flexible(),
        spacing: CGFloat? = nil,
        alignment: Alignment? = nil
    ) {
        self.size = size
        self.spacing = spacing
        self.alignment = alignment
    }
}

public struct LazyVGrid<Content>: View where Content: View {
    private let columns: [GridItem]
    private let alignment: HorizontalAlignment
    private let spacing: CGFloat?
    private let pinnedViews: PinnedScrollableViews
    private let content: Content

    public init(
        columns: [GridItem],
        alignment: HorizontalAlignment = .center,
        spacing: CGFloat? = nil,
        pinnedViews: PinnedScrollableViews = .init(),
        @ViewBuilder content: () -> Content
    ) {
        self.columns = columns
        self.alignment = alignment
        self.spacing = spacing
        self.pinnedViews = pinnedViews
        self.content = content()
    }

    public var body: some View {
        // Lazy rows and pinned headers need iOS 14; keep the content scrollable and visible.
        ScrollView {
            VStack(alignment: alignment, spacing: spacing) {
                content
            }
        }
    }
}

public struct LazyHGrid<Content>: View where Content: View {
    private let rows: [GridItem]
    private let alignment: VerticalAlignment
    private let spacing: CGFloat?
    private let pinnedViews: PinnedScrollableViews
    private let content: Content

    public init(
        rows: [GridItem],
        alignment: VerticalAlignment = .center,
        spacing: CGFloat? = nil,
        pinnedViews: PinnedScrollableViews = .init(),
        @ViewBuilder content: () -> Content
    ) {
        self.rows = rows
        self.alignment = alignment
        self.spacing = spacing
        self.pinnedViews = pinnedViews
        self.content = content()
    }

    public var body: some View {
        // Lazy columns and pinned headers need iOS 14; keep the content scrollable and visible.
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: alignment, spacing: spacing) {
                content
            }
        }
    }
}

// MARK: - List and tab styles

public struct InsetListStyle: ListStyle {
    public init() {}

    public static func _makeView<SelectionValue: Hashable>(
        value: _GraphValue<_ListValue<InsetListStyle, SelectionValue>>,
        inputs: _ViewInputs
    ) -> _ViewOutputs {
        PlainListStyle._makeView(
            value: unsafeBitCast(value, to: _GraphValue<_ListValue<PlainListStyle, SelectionValue>>.self),
            inputs: inputs
        )
    }

    public static func _makeViewList<SelectionValue: Hashable>(
        value: _GraphValue<_ListValue<InsetListStyle, SelectionValue>>,
        inputs: _ViewListInputs
    ) -> _ViewListOutputs {
        PlainListStyle._makeViewList(
            value: unsafeBitCast(value, to: _GraphValue<_ListValue<PlainListStyle, SelectionValue>>.self),
            inputs: inputs
        )
    }
}

@available(iOS 14.0, *)
public struct PageTabViewStyle: TabViewStyle {
    public struct IndexDisplayMode: Sendable {
        fileprivate enum Kind: UInt8, Sendable {
            case automatic
            case always
            case never
        }

        fileprivate let kind: Kind

        fileprivate init(_ kind: Kind) {
            self.kind = kind
        }

        public static let automatic = IndexDisplayMode(.automatic)
        public static let always = IndexDisplayMode(.always)
        public static let never = IndexDisplayMode(.never)
    }

    private let indexDisplayMode: IndexDisplayMode

    public init(indexDisplayMode: IndexDisplayMode = .automatic) {
        self.indexDisplayMode = indexDisplayMode
    }

    nonisolated public static func _makeView<SelectionValue>(
        value: _GraphValue<_TabViewValue<PageTabViewStyle, SelectionValue>>,
        inputs: _ViewInputs
    ) -> _ViewOutputs where SelectionValue: Hashable {
        // iOS 13 has no tab view styles; render no pages rather than trap.
        EmptyView._makeView(
            view: unsafeBitCast(value, to: _GraphValue<EmptyView>.self),
            inputs: inputs
        )
    }

    nonisolated public static func _makeViewList<SelectionValue>(
        value: _GraphValue<_TabViewValue<PageTabViewStyle, SelectionValue>>,
        inputs: _ViewListInputs
    ) -> _ViewListOutputs where SelectionValue: Hashable {
        EmptyView._makeViewList(
            view: unsafeBitCast(value, to: _GraphValue<EmptyView>.self),
            inputs: inputs
        )
    }
}

// MARK: - Submit triggers

public struct SubmitTriggers: OptionSet, Sendable {
    public typealias RawValue = Int
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let text = SubmitTriggers(rawValue: 1 << 0)
    public static let search = SubmitTriggers(rawValue: 1 << 1)
}

// MARK: - Matched geometry and namespaces

@frozen
public struct MatchedGeometryProperties: Equatable, Hashable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let position = MatchedGeometryProperties(rawValue: 1 << 0)
    public static let size = MatchedGeometryProperties(rawValue: 1 << 1)
    public static let frame = MatchedGeometryProperties(rawValue: (1 << 0) | (1 << 1))
}

@propertyWrapper
@frozen
public struct Namespace: DynamicProperty, Sendable {
    @usableFromInline
    internal var id: Int = 0

    public init() {}

    public var wrappedValue: Namespace.ID {
        Namespace.ID(id: id)
    }

    @frozen
    public struct ID: Hashable {
        @usableFromInline
        internal var id: Int

        public static func == (a: Namespace.ID, b: Namespace.ID) -> Bool {
            a.id == b.id
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(id)
        }

        public var hashValue: Int { id }
    }
}

public struct _MatchedGeometryEffect<ID>: ViewModifier where ID: Hashable {
    public var id: ID
    public var namespace: EncoreUI13::Namespace.ID
    public var args: (properties: EncoreUI13::MatchedGeometryProperties, anchor: UnitPoint, isSource: Bool)

    public init(
        id: ID,
        namespace: EncoreUI13::Namespace.ID,
        properties: EncoreUI13::MatchedGeometryProperties,
        anchor: UnitPoint,
        isSource: Bool
    ) {
        self.id = id
        self.namespace = namespace
        self.args = (properties: properties, anchor: anchor, isSource: isSource)
    }

    public func body(content: Content) -> some View {
        // Matched geometry has no iOS 13 equivalent; keep the view in place.
        content
    }
}

// MARK: - Toolbar

extension ToolbarItemPlacement {
    public static var principal: ToolbarItemPlacement { .navigationBarLeading }
    public static var confirmationAction: ToolbarItemPlacement { .navigationBarTrailing }
    public static var automatic: ToolbarItemPlacement { .navigationBarTrailing }
}

@resultBuilder
@available(iOS 14.0, *)
public struct ToolbarContentBuilder {
    public static func buildBlock<Content>(_ content: Content) -> some ToolbarContent where Content: ToolbarContent {
        return content
    }
}

@available(iOS 14.0, *)
public struct TupleToolbarContent<T>: ToolbarContent {
    private let value: T

    public init(_ value: T) {
        self.value = value
    }

    public typealias Body = Never
    public var body: Never { fatalError() }
}

@available(iOS 14.0, *)
public struct ToolbarItem<ID, Content>: ToolbarContent where Content: View {
    private let placement: EncoreUI13::ToolbarItemPlacement
    private let content: Content

    fileprivate init(placement: EncoreUI13::ToolbarItemPlacement, content: Content) {
        self.placement = placement
        self.content = content
    }

    public typealias Body = Never
    public var body: Never { fatalError() }
}

@available(iOS 14.0, *)
extension ToolbarItem where ID == () {
    public init(
        placement: EncoreUI13::ToolbarItemPlacement = .automatic,
        @ViewBuilder content: () -> Content
    ) {
        self.init(placement: placement, content: content())
    }
}

// MARK: - Modifier storage types

public struct _BackgroundStyleModifier<Style>: ViewModifier where Style: ShapeStyle {
    public var style: Style
    public var ignoresSafeAreaEdges: Edge.Set

    public init(style: Style, ignoresSafeAreaEdges: Edge.Set) {
        self.style = style
        self.ignoresSafeAreaEdges = ignoresSafeAreaEdges
    }

    public func body(content: Content) -> some View {
        // ShapeStyle progress/background styles have no iOS 13 generic renderer.
        content
    }
}

public struct _BackgroundShapeModifier<Style, Bounds>: ViewModifier where Style: ShapeStyle, Bounds: Shape {
    public var style: Style
    public var shape: Bounds
    public var fillStyle: FillStyle

    public init(style: Style, shape: Bounds, fillStyle: FillStyle) {
        self.style = style
        self.shape = shape
        self.fillStyle = fillStyle
    }

    public func body(content: Content) -> some View {
        content
    }
}

public struct _InsettableBackgroundShapeModifier<Style, Bounds>: ViewModifier where Style: ShapeStyle, Bounds: InsettableShape {
    public var style: Style
    public var shape: Bounds
    public var fillStyle: FillStyle

    public init(style: Style, shape: Bounds, fillStyle: FillStyle) {
        self.style = style
        self.shape = shape
        self.fillStyle = fillStyle
    }

    public func body(content: Content) -> some View {
        content
    }
}

public struct _ForegroundStyleModifier<Style>: ViewModifier where Style: ShapeStyle {
    public var style: Style

    public init(style: Style) {
        self.style = style
    }

    public func body(content: Content) -> some View {
        // The old foregroundColor path needs a Color; keep content otherwise.
        content
    }
}

public struct _OverlayStyleModifier<Style>: ViewModifier where Style: ShapeStyle {
    public var style: Style
    public var ignoresSafeAreaEdges: Edge.Set

    public init(style: Style, ignoresSafeAreaEdges: Edge.Set) {
        self.style = style
        self.ignoresSafeAreaEdges = ignoresSafeAreaEdges
    }

    public func body(content: Content) -> some View {
        content
    }
}

public struct _ContentShapeKindModifier<ContentShape>: ViewModifier where ContentShape: Shape {
    public var shape: ContentShape
    public var eoFill: Bool
    public var kind: EncoreUI13::ContentShapeKinds

    public init(shape: ContentShape, eoFill: Bool = false, kind: EncoreUI13::ContentShapeKinds) {
        self.shape = shape
        self.eoFill = eoFill
        self.kind = kind
    }

    public func body(content: Content) -> some View {
        content
    }
}

public struct _MaskAlignmentEffect<Mask>: ViewModifier where Mask: View {
    public var alignment: Alignment
    public var mask: Mask

    public init(alignment: Alignment, mask: Mask) {
        self.alignment = alignment
        self.mask = mask
    }

    public func body(content: Content) -> some View {
        content.mask(mask)
    }
}

public struct _InsetViewModifier<Inner>: ViewModifier where Inner: View {
    fileprivate let inner: Inner
    fileprivate let edge: EncoreUI13::VerticalEdge
    fileprivate let alignment: HorizontalAlignment
    fileprivate let spacing: CGFloat?

    fileprivate init(inner: Inner, edge: EncoreUI13::VerticalEdge, alignment: HorizontalAlignment, spacing: CGFloat?) {
        self.inner = inner
        self.edge = edge
        self.alignment = alignment
        self.spacing = spacing
    }

    public func body(content: Content) -> some View {
        content
    }
}

public struct _SafeAreaRegionsIgnoringLayout: ViewModifier {
    public var regions: EncoreUI13::SafeAreaRegions
    public var edges: Edge.Set

    public init(regions: EncoreUI13::SafeAreaRegions, edges: Edge.Set) {
        self.regions = regions
        self.edges = edges
    }

    public func body(content: Content) -> some View {
        content.edgesIgnoringSafeArea(edges)
    }
}

extension ContentShapeKinds {
    public static let contextMenuPreview = EncoreUI13::ContentShapeKinds(rawValue: 1 << 4)
}

// MARK: - Reused accessibility modifiers

extension ModifiedContent where Modifier == AccessibilityAttachmentModifier {
    nonisolated public func accessibilityAction<S>(named name: S, _ handler: @escaping () -> Void) -> ModifiedContent<Content, Modifier> where S: StringProtocol {
        accessibilityAction(named: Text(verbatim: String(name)), handler)
    }

    nonisolated public func accessibilitySortPriority(_ sortPriority: Double) -> ModifiedContent<Content, Modifier> {
        accessibility(sortPriority: sortPriority)
    }
}

// MARK: - View protocol extensions

extension View {
    @available(iOS 14.0, *)
    nonisolated public static func _viewListCount(inputs: _ViewListCountInputs) -> Int? {
        nil
    }

    nonisolated public func background<S>(_ style: S, ignoresSafeAreaEdges edges: Edge.Set = .all) -> some View where S: ShapeStyle {
        modifier(EncoreUI13::_BackgroundStyleModifier(style: style, ignoresSafeAreaEdges: edges))
    }

    nonisolated public func foregroundStyle<S>(_ style: S) -> some View where S: ShapeStyle {
        modifier(EncoreUI13::_ForegroundStyleModifier(style: style))
    }

    nonisolated public func overlay<V>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View where V: View {
        overlay(content(), alignment: alignment)
    }

    nonisolated public func mask<Mask>(alignment: Alignment = .center, @ViewBuilder _ mask: () -> Mask) -> some View where Mask: View {
        modifier(EncoreUI13::_MaskAlignmentEffect(alignment: alignment, mask: mask()))
    }

    nonisolated public func matchedGeometryEffect<ID>(
        id: ID,
        in namespace: EncoreUI13::Namespace.ID,
        properties: EncoreUI13::MatchedGeometryProperties = .frame,
        anchor: UnitPoint = .center,
        isSource: Bool = true
    ) -> some View where ID: Hashable {
        modifier(EncoreUI13::_MatchedGeometryEffect(
            id: id,
            namespace: namespace,
            properties: properties,
            anchor: anchor,
            isSource: isSource
        ))
    }

    nonisolated public func safeAreaInset<V>(
        edge: EncoreUI13::VerticalEdge,
        alignment: HorizontalAlignment = .center,
        spacing: CGFloat? = nil,
        @ViewBuilder content: () -> V
    ) -> some View where V: View {
        modifier(EncoreUI13::_InsetViewModifier(
            inner: content(),
            edge: edge,
            alignment: alignment,
            spacing: spacing
        ))
    }

    nonisolated public func accessibilityAction<S>(named name: S, _ handler: @escaping () -> Void) -> ModifiedContent<Self, AccessibilityAttachmentModifier> where S: StringProtocol {
        accessibilityAction(named: Text(verbatim: String(name)), handler)
    }

    nonisolated public func accessibilitySortPriority(_ sortPriority: Double) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        accessibility(sortPriority: sortPriority)
    }

    nonisolated public func privacySensitive(_ sensitive: Bool = true) -> some View {
        self
    }

    nonisolated public func confirmationDialog<Actions>(
        _ titleKey: LocalizedStringKey,
        isPresented: Binding<Bool>,
        titleVisibility: EncoreUI13::Visibility = .automatic,
        @ViewBuilder actions: () -> Actions
    ) -> some View where Actions: View {
        self
    }

    nonisolated public func interactiveDismissDisabled(_ isDisabled: Bool = true) -> some View {
        self
    }

    nonisolated public func accessibilityRepresentation<V>(@ViewBuilder representation: () -> V) -> some View where V: View {
        self
    }

    nonisolated public func accessibilityShowsLargeContentViewer() -> some View {
        self
    }

    nonisolated public func refreshable(action: @escaping @Sendable () async -> Void) -> some View {
        self
    }

    nonisolated public func onSubmit(of triggers: EncoreUI13::SubmitTriggers = .text, _ action: @escaping () -> Void) -> some View {
        self
    }

    nonisolated public func fullScreenCover<Item, Content>(
        item: Binding<Item?>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View where Item: Identifiable, Content: View {
        sheet(item: item, onDismiss: onDismiss, content: content)
    }

    nonisolated public func navigationTitle(_ title: Text) -> some View {
        navigationBarTitle(title)
    }

    nonisolated public func navigationTitle(_ titleKey: LocalizedStringKey) -> some View {
        navigationBarTitle(titleKey)
    }

    @_disfavoredOverload
    nonisolated public func navigationTitle<S>(_ title: S) -> some View where S: StringProtocol {
        navigationBarTitle(title)
    }

    nonisolated public func overlay<S>(_ style: S, ignoresSafeAreaEdges edges: Edge.Set = .all) -> some View where S: ShapeStyle {
        modifier(EncoreUI13::_OverlayStyleModifier(style: style, ignoresSafeAreaEdges: edges))
    }

    nonisolated public func alert<A, B, C, D>(
        _ title: A,
        isPresented: Binding<Bool>,
        presenting data: D?,
        @ViewBuilder actions: (D) -> B,
        @ViewBuilder message: (D) -> C
    ) -> some View where A: StringProtocol, B: View, C: View {
        self
    }

    nonisolated public func progressViewStyle<S>(_ style: S) -> some View where S: ProgressViewStyle {
        self
    }

    @available(iOS 14.0, *)
    nonisolated public func tabViewStyle<S>(_ style: S) -> some View where S: TabViewStyle {
        self
    }

    @available(iOS 14.0, *)
    nonisolated public func toolbar<Content>(@ToolbarContentBuilder content: () -> Content) -> some View where Content: ToolbarContent {
        self
    }

    @available(iOS 14.0, *)
    @_disfavoredOverload
    nonisolated public func toolbar<Content>(@ViewBuilder content: () -> Content) -> some View where Content: View {
        self
    }

    nonisolated public func submitLabel(_ submitLabel: SubmitLabel) -> some View {
        self
    }

    @available(iOS 15.0, *)
    nonisolated public func swipeActions<T>(
        edge: SwiftUI.HorizontalEdge = .trailing,
        allowsFullSwipe: Bool = true,
        @ViewBuilder content: () -> T
    ) -> some View where T: View {
        self
    }

    nonisolated public func dynamicTypeSize(_ size: DynamicTypeSize) -> some View {
        self
    }

    nonisolated public func dynamicTypeSize<T>(_ range: T) -> some View where T: RangeExpression, T.Bound == DynamicTypeSize {
        self
    }

    nonisolated public func listRowSeparator(_ visibility: EncoreUI13::Visibility, edges: EncoreUI13::VerticalEdge.Set = .all) -> some View {
        self
    }

    nonisolated public func accessibilityFocused(_ binding: AccessibilityFocusState<Bool>.Binding) -> some View {
        self
    }

    nonisolated public func textInputAutocapitalization(_ autocapitalization: TextInputAutocapitalization?) -> some View {
        self
    }
}

// MARK: - Protocol defaults and Shape

extension ViewModifier {
    @available(iOS 14.0, *)
    nonisolated public static func _viewListCount(inputs: _ViewListCountInputs, body: (_ViewListCountInputs) -> Int?) -> Int? {
        nil
    }
}

extension ViewModifier where Self: Animatable {
    nonisolated public static func _makeView(
        modifier: _GraphValue<Self>,
        inputs: _ViewInputs,
        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs
    ) -> _ViewOutputs {
        EmptyModifier._makeView(
            modifier: unsafeBitCast(modifier, to: _GraphValue<EmptyModifier>.self),
            inputs: inputs,
            body: body
        )
    }

    nonisolated public static func _makeViewList(
        modifier: _GraphValue<Self>,
        inputs: _ViewListInputs,
        body: @escaping (_Graph, _ViewListInputs) -> _ViewListOutputs
    ) -> _ViewListOutputs {
        EmptyModifier._makeViewList(
            modifier: unsafeBitCast(modifier, to: _GraphValue<EmptyModifier>.self),
            inputs: inputs,
            body: body
        )
    }
}

extension View where Self: Animatable {
    nonisolated public static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs {
        Self.Body._makeView(view: view[\.body], inputs: inputs)
    }

    nonisolated public static func _makeViewList(view: _GraphValue<Self>, inputs: _ViewListInputs) -> _ViewListOutputs {
        Self.Body._makeViewList(view: view[\.body], inputs: inputs)
    }
}

extension UIViewRepresentable {
    public static func _modifyBridgedViewInputs(_ inputs: inout _ViewInputs) {}
}

extension Shape {
    @available(iOS 15.0, *)
    nonisolated public static var role: ShapeRole { .fill }

    nonisolated public static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs {
        _ShapeView<Self, ForegroundStyle>._makeView(view: view[\.body], inputs: inputs)
    }

    nonisolated public static func _makeViewList(view: _GraphValue<Self>, inputs: _ViewListInputs) -> _ViewListOutputs {
        _ShapeView<Self, ForegroundStyle>._makeViewList(view: view[\.body], inputs: inputs)
    }
}
