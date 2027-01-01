// SwiftUI in cells and pictures, sharing, and more small parts of iOS 16 for iOS 15.
import Combine
import CoreTransferable
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Cells

public struct _UIHostingConfigurationBackgroundView<S: ShapeStyle>: View {
    let style: S
    public var body: some View { Rectangle().fill(style).ignoresSafeArea() }
}
public struct UIHostingConfiguration<Content: View, Background: View>: UIContentConfiguration {
    var content: Content
    var backgroundView: Background
    var insets: EdgeInsets?
    var least: (CGFloat?, CGFloat?) = (nil, nil)

    public func background<B: View>(@ViewBuilder content: () -> B) -> EncoreSwiftUI16::UIHostingConfiguration<Content, B> { .init(content: self.content, backgroundView: content(), insets: insets, least: least) }
    public func background<S: ShapeStyle>(_ style: S) -> EncoreSwiftUI16::UIHostingConfiguration<Content, EncoreSwiftUI16::_UIHostingConfigurationBackgroundView<S>> {
        .init(content: content, backgroundView: _UIHostingConfigurationBackgroundView(style: style), insets: insets, least: least)
    }
    public func margins(_ edges: Edge.Set = .all, _ length: CGFloat) -> Self { margins(edges, EdgeInsets(top: length, leading: length, bottom: length, trailing: length)) }
    public func margins(_ edges: Edge.Set = .all, _ insets: EdgeInsets) -> Self {
        var copy = self, now = self.insets ?? EdgeInsets(top: 11, leading: 16, bottom: 11, trailing: 16)
        if edges.contains(.top) { now.top = insets.top }
        if edges.contains(.leading) { now.leading = insets.leading }
        if edges.contains(.bottom) { now.bottom = insets.bottom }
        if edges.contains(.trailing) { now.trailing = insets.trailing }
        copy.insets = now
        return copy
    }
    public func minSize(width: CGFloat? = nil, height: CGFloat? = nil) -> Self { var copy = self; copy.least = (width, height); return copy }
    @MainActor public func makeContentView() -> any UIView & UIContentView { EncoreHostingCell(self) }
    public func updated(for state: any UIConfigurationState) -> Self { self }

    @MainActor var whole: AnyView {
        AnyView(content.padding(insets ?? EdgeInsets(top: 11, leading: 16, bottom: 11, trailing: 16))
            .frame(minWidth: least.0, maxWidth: .infinity, minHeight: least.1 ?? 44, alignment: .leading).background(backgroundView))
    }
}
extension UIHostingConfiguration where Background == EmptyView {
    public init(@ViewBuilder content: () -> Content) { (self.content, backgroundView) = (content(), EmptyView()) }
}
@MainActor final class EncoreHostingCell<Content: View, Background: View>: UIView, UIContentView {
    typealias Shown = EncoreSwiftUI16::UIHostingConfiguration<Content, Background>
    private let host: UIHostingController<AnyView>
    var configuration: any UIContentConfiguration {
        didSet {
            guard let shown = configuration as? Shown else { return }
            host.rootView = shown.whole
            host.view.invalidateIntrinsicContentSize()
            invalidateIntrinsicContentSize()
        }
    }
    init(_ shown: Shown) {
        configuration = shown
        host = UIHostingController(rootView: shown.whole)
        super.init(frame: .zero)
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host.view)
        NSLayoutConstraint.activate([host.view.topAnchor.constraint(equalTo: topAnchor), host.view.bottomAnchor.constraint(equalTo: bottomAnchor),
                                     host.view.leadingAnchor.constraint(equalTo: leadingAnchor), host.view.trailingAnchor.constraint(equalTo: trailingAnchor)])
        host._disableSafeArea = true            // a cell stands anywhere on the screen: the safe area is not its business
    }
    required init?(coder: NSCoder) { fatalError() }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        var responder: UIResponder? = next
        while let current = responder, !(current is UIViewController) { responder = current.next }
        if window == nil { host.willMove(toParent: nil); host.removeFromParent() }
        // In a bar the nearest one is the navigation controller, and for that a child is the next page: Perplexity's home was gone, with the title in its place.
        // The controller then goes without a parent, which UIKit allows.
        else if let parent = responder as? UIViewController, host.parent !== parent, !(parent is UINavigationController), !(parent is UITabBarController),
                !(parent is UISplitViewController), !(parent is UIPageViewController) { parent.addChild(host); host.didMove(toParent: parent) }
    }
    // The size the content wants by itself, or for a width. What takes any height (a color, a spacer) has the height it wants by itself.
    private func wanted(_ width: CGFloat?) -> CGSize {
        var ideal = host.view.intrinsicContentSize
        if !ideal.width.isFinite || ideal.width < 0 { ideal.width = 0 }
        if !ideal.height.isFinite || ideal.height < 0 { ideal.height = 0 }
        guard let width else { return ideal }
        let height = host.sizeThatFits(in: CGSize(width: width, height: .infinity)).height
        return CGSize(width: width, height: height.isFinite ? height : ideal.height)
    }
    override var intrinsicContentSize: CGSize { bounds.width > 0 ? CGSize(width: wanted(nil).width, height: wanted(bounds.width).height) : wanted(nil) }
    override func sizeThatFits(_ size: CGSize) -> CGSize { wanted(size.width > 0 && size.width < 10000 ? size.width : nil) }
    override func systemLayoutSizeFitting(_ targetSize: CGSize) -> CGSize { systemLayoutSizeFitting(targetSize, withHorizontalFittingPriority: .fittingSizeLevel, verticalFittingPriority: .fittingSizeLevel) }
    override func systemLayoutSizeFitting(_ targetSize: CGSize, withHorizontalFittingPriority horizontal: UILayoutPriority, verticalFittingPriority vertical: UILayoutPriority) -> CGSize {
        var size = wanted(horizontal == .required && targetSize.width > 0 && targetSize.width < 10000 ? targetSize.width : nil)
        if vertical == .required && targetSize.height > 0 && targetSize.height < 10000 { size.height = targetSize.height }
        return size
    }
}

// MARK: - Pictures of views

@MainActor public final class ImageRenderer<Content: View>: ObservableObject {
    nonisolated public let objectWillChange = PassthroughSubject<Void, Never>()
    public var content: Content { didSet { objectWillChange.send() } }
    public var proposedSize = ProposedViewSize.unspecified { didSet { objectWillChange.send() } }
    public var scale: CGFloat = 1 { didSet { objectWillChange.send() } }
    public var isOpaque = false { didSet { objectWillChange.send() } }
    public var colorMode = ColorRenderingMode.nonLinear { didSet { objectWillChange.send() } }
    public init(content view: Content) { content = view }

    private func draw<R>(_ body: (CGSize, UIView) -> R) -> R? {
        let host = UIHostingController(rootView: content.ignoresSafeArea())
        let ideal = host.view.intrinsicContentSize
        var size = proposedSize.width == nil && proposedSize.height == nil ? ideal
            : host.sizeThatFits(in: CGSize(width: proposedSize.width ?? .infinity, height: proposedSize.height ?? .infinity))
        if !size.width.isFinite || size.width > 20000 { size.width = ideal.width }
        if !size.height.isFinite || size.height > 20000 { size.height = ideal.height }
        guard size.width > 0, size.height > 0, size.width < 20000, size.height < 20000 else { return nil }
        // It is only drawn in a window; this one is outside of the screen.
        let window = UIWindow(frame: CGRect(origin: CGPoint(x: -30000, y: 0), size: size))
        window.rootViewController = host
        window.isHidden = false
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.backgroundColor = isOpaque ? .black : .clear
        host.view.layoutIfNeeded()
        defer { window.isHidden = true; window.rootViewController = nil }
        return body(size, host.view)
    }
    private func hasFilters(_ layer: CALayer) -> Bool {
        layer.filters?.isEmpty == false || layer.backgroundFilters?.isEmpty == false || layer.compositingFilter != nil || layer.sublayers?.contains(where: hasFilters) == true
    }
    private func isUpdating() -> Bool {
        Thread.callStackReturnAddresses.contains {
            var image = Dl_info()
            return dladdr(UnsafeRawPointer(bitPattern: $0.uintValue), &image) != 0 && strstr(image.dli_fname, "/AttributeGraph") != nil
        }
    }
    public var uiImage: UIImage? {
        draw { size, view in
            let format = UIGraphicsImageRendererFormat()
            (format.scale, format.opaque) = (scale, isOpaque)
            return UIGraphicsImageRenderer(size: size, format: format).image { context in
                // drawHierarchy has everything on the screen laid out first. Asked for while a view is being updated, that updates it inside its own
                // update, and Swift ends the app (ChatGPT after signing in, issue 260). The layers alone lack nothing but filters such as a blur.
                if hasFilters(view.layer), !isUpdating(), view.drawHierarchy(in: view.bounds, afterScreenUpdates: true) { return }
                view.layer.render(in: context.cgContext)
            }
        }
    }
    public var cgImage: CGImage? { uiImage?.cgImage }
    public func render(rasterizationScale: CGFloat = 1, renderer: (CGSize, (CGContext) -> Void) -> Void) {
        _ = draw { size, view in
            renderer(size) { context in
                context.saveGState()
                context.translateBy(x: 0, y: size.height)
                context.scaleBy(x: 1, y: -1)
                view.layer.render(in: context)
                context.restoreGState()
            }
        }
    }
}

// MARK: - Sharing

public struct SharePreview<Image: Transferable, Icon: Transferable> {
    let title: Text
    init(_ title: Text) { self.title = title }
}
extension SharePreview {
    public init(_ titleKey: LocalizedStringKey, image: Image, icon: Icon) { self.init(Text(titleKey)) }
    @_disfavoredOverload public init<S: StringProtocol>(_ title: S, image: Image, icon: Icon) { self.init(Text(title)) }
    public init(_ title: Text, image: Image, icon: Icon) { self.init(title) }
}
extension SharePreview where Icon == Never {
    public init(_ titleKey: LocalizedStringKey, image: Image) { self.init(Text(titleKey)) }
    @_disfavoredOverload public init<S: StringProtocol>(_ title: S, image: Image) { self.init(Text(title)) }
    public init(_ title: Text, image: Image) { self.init(title) }
}
extension SharePreview where Image == Never {
    public init(_ titleKey: LocalizedStringKey, icon: Icon) { self.init(Text(titleKey)) }
    @_disfavoredOverload public init<S: StringProtocol>(_ title: S, icon: Icon) { self.init(Text(title)) }
    public init(_ title: Text, icon: Icon) { self.init(title) }
}
extension SharePreview where Image == Never, Icon == Never {
    public init(_ titleKey: LocalizedStringKey) { self.init(Text(titleKey) as Text) }
    @_disfavoredOverload public init<S: StringProtocol>(_ title: S) { self.init(Text(title) as Text) }
}

nonisolated public struct DefaultShareLinkLabel: View {
    let title: Text
    nonisolated public var body: some View { SwiftUI.Label { title } icon: { SwiftUI.Image(systemName: "square.and.arrow.up") } }
}
private func shareItems<T: Transferable>(_ value: T) -> Any {
    if let url = value as? URL { return url }
    if let text = value as? String { return text }
    let provider = NSItemProvider()
    provider.register(value)
    provider.suggestedName = value.suggestedFilename
    return provider
}
@MainActor private func presentShare(_ items: [Any]) {
    let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.filter { $0.activationState == .foregroundActive }.flatMap(\.windows)
    guard var top = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController else { return }
    while let presented = top.presentedViewController, !presented.isBeingDismissed { top = presented }
    let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = top.view
    sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
    top.present(sheet, animated: true)
}
nonisolated public struct ShareLink<Data: RandomAccessCollection, PreviewImage: Transferable, PreviewIcon: Transferable, Label: View>: View where Data.Element: Transferable {
    let items: Data
    let message: Text?
    let label: Label
    init(encore items: Data, _ message: Text?, _ label: Label) { (self.items, self.message, self.label) = (items, message, label) }
    nonisolated public init(items: Data, subject: Text? = nil, message: Text? = nil, preview: @escaping (Data.Element) -> EncoreSwiftUI16::SharePreview<PreviewImage, PreviewIcon>, @ViewBuilder label: () -> Label) {
        self.init(encore: items, message, label())
    }
    nonisolated public var body: some View { Button { presentShare(items.map(shareItems)) } label: { label } }
}
private let shareTitle = Text("Share…", bundle: Bundle(for: UIView.self))
extension ShareLink {
    nonisolated public init<I: Transferable>(item: I, subject: Text? = nil, message: Text? = nil, preview: EncoreSwiftUI16::SharePreview<PreviewImage, PreviewIcon>, @ViewBuilder label: () -> Label) where Data == CollectionOfOne<I> {
        self.init(encore: CollectionOfOne(item), message, label())
    }
}
extension ShareLink where PreviewImage == Never, PreviewIcon == Never, Data.Element == URL {
    nonisolated public init(items: Data, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: () -> Label) { self.init(encore: items, message, label()) }
}
extension ShareLink where PreviewImage == Never, PreviewIcon == Never, Data.Element == String {
    nonisolated public init(items: Data, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: () -> Label) { self.init(encore: items, message, label()) }
}
extension ShareLink where PreviewImage == Never, PreviewIcon == Never {
    nonisolated public init(item: URL, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: () -> Label) where Data == CollectionOfOne<URL> { self.init(encore: CollectionOfOne(item), message, label()) }
    nonisolated public init(item: String, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: () -> Label) where Data == CollectionOfOne<String> { self.init(encore: CollectionOfOne(item), message, label()) }
}
extension ShareLink where Label == EncoreSwiftUI16::DefaultShareLinkLabel {
    nonisolated public init(items: Data, subject: Text? = nil, message: Text? = nil, preview: @escaping (Data.Element) -> EncoreSwiftUI16::SharePreview<PreviewImage, PreviewIcon>) { self.init(encore: items, message, DefaultShareLinkLabel(title: shareTitle)) }
    nonisolated public init(_ titleKey: LocalizedStringKey, items: Data, subject: Text? = nil, message: Text? = nil, preview: @escaping (Data.Element) -> EncoreSwiftUI16::SharePreview<PreviewImage, PreviewIcon>) { self.init(encore: items, message, DefaultShareLinkLabel(title: Text(titleKey))) }
    nonisolated public init(_ title: Text, items: Data, subject: Text? = nil, message: Text? = nil, preview: @escaping (Data.Element) -> EncoreSwiftUI16::SharePreview<PreviewImage, PreviewIcon>) { self.init(encore: items, message, DefaultShareLinkLabel(title: title)) }
    @_disfavoredOverload nonisolated public init<S: StringProtocol>(_ title: S, items: Data, subject: Text? = nil, message: Text? = nil, preview: @escaping (Data.Element) -> EncoreSwiftUI16::SharePreview<PreviewImage, PreviewIcon>) { self.init(encore: items, message, DefaultShareLinkLabel(title: Text(title))) }
    nonisolated public init<I: Transferable>(item: I, subject: Text? = nil, message: Text? = nil, preview: EncoreSwiftUI16::SharePreview<PreviewImage, PreviewIcon>) where Data == CollectionOfOne<I> { self.init(encore: CollectionOfOne(item), message, DefaultShareLinkLabel(title: shareTitle)) }
    nonisolated public init<I: Transferable>(_ titleKey: LocalizedStringKey, item: I, subject: Text? = nil, message: Text? = nil, preview: EncoreSwiftUI16::SharePreview<PreviewImage, PreviewIcon>) where Data == CollectionOfOne<I> { self.init(encore: CollectionOfOne(item), message, DefaultShareLinkLabel(title: Text(titleKey))) }
    nonisolated public init<I: Transferable>(_ title: Text, item: I, subject: Text? = nil, message: Text? = nil, preview: EncoreSwiftUI16::SharePreview<PreviewImage, PreviewIcon>) where Data == CollectionOfOne<I> { self.init(encore: CollectionOfOne(item), message, DefaultShareLinkLabel(title: title)) }
    @_disfavoredOverload nonisolated public init<S: StringProtocol, I: Transferable>(_ title: S, item: I, subject: Text? = nil, message: Text? = nil, preview: EncoreSwiftUI16::SharePreview<PreviewImage, PreviewIcon>) where Data == CollectionOfOne<I> { self.init(encore: CollectionOfOne(item), message, DefaultShareLinkLabel(title: Text(title))) }
}
extension ShareLink where PreviewImage == Never, PreviewIcon == Never, Label == EncoreSwiftUI16::DefaultShareLinkLabel, Data.Element == URL {
    nonisolated public init(items: Data, subject: Text? = nil, message: Text? = nil) { self.init(encore: items, message, DefaultShareLinkLabel(title: shareTitle)) }
    nonisolated public init(_ titleKey: LocalizedStringKey, items: Data, subject: Text? = nil, message: Text? = nil) { self.init(encore: items, message, DefaultShareLinkLabel(title: Text(titleKey))) }
    nonisolated public init(_ title: Text, items: Data, subject: Text? = nil, message: Text? = nil) { self.init(encore: items, message, DefaultShareLinkLabel(title: title)) }
    @_disfavoredOverload nonisolated public init<S: StringProtocol>(_ title: S, items: Data, subject: Text? = nil, message: Text? = nil) { self.init(encore: items, message, DefaultShareLinkLabel(title: Text(title))) }
}
extension ShareLink where PreviewImage == Never, PreviewIcon == Never, Label == EncoreSwiftUI16::DefaultShareLinkLabel, Data.Element == String {
    nonisolated public init(items: Data, subject: Text? = nil, message: Text? = nil) { self.init(encore: items, message, DefaultShareLinkLabel(title: shareTitle)) }
    nonisolated public init(_ titleKey: LocalizedStringKey, items: Data, subject: Text? = nil, message: Text? = nil) { self.init(encore: items, message, DefaultShareLinkLabel(title: Text(titleKey))) }
    nonisolated public init(_ title: Text, items: Data, subject: Text? = nil, message: Text? = nil) { self.init(encore: items, message, DefaultShareLinkLabel(title: title)) }
    @_disfavoredOverload nonisolated public init<S: StringProtocol>(_ title: S, items: Data, subject: Text? = nil, message: Text? = nil) { self.init(encore: items, message, DefaultShareLinkLabel(title: Text(title))) }
}
extension ShareLink where PreviewImage == Never, PreviewIcon == Never, Label == EncoreSwiftUI16::DefaultShareLinkLabel {
    nonisolated public init(item: URL, subject: Text? = nil, message: Text? = nil) where Data == CollectionOfOne<URL> { self.init(encore: CollectionOfOne(item), message, DefaultShareLinkLabel(title: shareTitle)) }
    nonisolated public init(item: String, subject: Text? = nil, message: Text? = nil) where Data == CollectionOfOne<String> { self.init(encore: CollectionOfOne(item), message, DefaultShareLinkLabel(title: shareTitle)) }
    nonisolated public init(_ titleKey: LocalizedStringKey, item: URL, subject: Text? = nil, message: Text? = nil) where Data == CollectionOfOne<URL> { self.init(encore: CollectionOfOne(item), message, DefaultShareLinkLabel(title: Text(titleKey))) }
    nonisolated public init(_ title: Text, item: URL, subject: Text? = nil, message: Text? = nil) where Data == CollectionOfOne<URL> { self.init(encore: CollectionOfOne(item), message, DefaultShareLinkLabel(title: title)) }
    nonisolated public init(_ titleKey: LocalizedStringKey, item: String, subject: Text? = nil, message: Text? = nil) where Data == CollectionOfOne<String> { self.init(encore: CollectionOfOne(item), message, DefaultShareLinkLabel(title: Text(titleKey))) }
    nonisolated public init(_ title: Text, item: String, subject: Text? = nil, message: Text? = nil) where Data == CollectionOfOne<String> { self.init(encore: CollectionOfOne(item), message, DefaultShareLinkLabel(title: title)) }
    @_disfavoredOverload nonisolated public init<S: StringProtocol>(_ title: S, item: URL, subject: Text? = nil, message: Text? = nil) where Data == CollectionOfOne<URL> { self.init(encore: CollectionOfOne(item), message, DefaultShareLinkLabel(title: Text(title))) }
    @_disfavoredOverload nonisolated public init<S: StringProtocol>(_ title: S, item: String, subject: Text? = nil, message: Text? = nil) where Data == CollectionOfOne<String> { self.init(encore: CollectionOfOne(item), message, DefaultShareLinkLabel(title: Text(title))) }
}

nonisolated public struct PasteButton: View {
    let paste: () -> Void
    nonisolated public init(supportedContentTypes: [UTType], payloadAction: @escaping ([NSItemProvider]) -> Void) {
        paste = { payloadAction(UIPasteboard.general.itemProviders.filter { provider in supportedContentTypes.contains { provider.hasItemConformingToTypeIdentifier($0.identifier) } }) }
    }
    nonisolated public init<T: Transferable>(payloadType: T.Type, onPaste: @escaping ([T]) -> Void) {
        paste = {
            for provider in UIPasteboard.general.itemProviders {
                _ = provider.loadTransferable(type: payloadType) { result in if case .success(let value) = result { DispatchQueue.main.async { onPaste([value]) } } }
            }
        }
    }
    nonisolated public var body: some View { Button(action: paste) { SwiftUI.Label("Paste", systemImage: "doc.on.clipboard") } }
}
extension View {
    nonisolated public func draggable<T: Transferable>(_ payload: @autoclosure @escaping () -> T) -> some View {
        onDrag { let provider = NSItemProvider(); provider.register(payload()); return provider }
    }
    nonisolated public func draggable<V: View, T: Transferable>(_ payload: @autoclosure @escaping () -> T, @ViewBuilder preview: () -> V) -> some View {
        onDrag { let provider = NSItemProvider(); provider.register(payload()); return provider }
    }
    @_disfavoredOverload nonisolated public func dropDestination<T: Transferable>(for payloadType: T.Type = T.self, action: @escaping (_ items: [T], _ location: CGPoint) -> Bool, isTargeted: @escaping (Bool) -> Void = { _ in }) -> some View {
        onDrop(of: T.importedContentTypes(), isTargeted: Binding(get: { false }, set: { isTargeted($0) })) { providers, location in
            for provider in providers { _ = provider.loadTransferable(type: payloadType) { result in if case .success(let value) = result { DispatchQueue.main.async { _ = action([value], location) } } } }
            return !providers.isEmpty
        }
    }
}

// MARK: - The rest

extension ToolbarContentBuilder {
    public static func buildIf<Content: ToolbarContent>(_ content: Content?) -> Content? { content }
    public static func buildIf<Content: CustomizableToolbarContent>(_ content: Content?) -> Content? { content }
}
extension AnyTransition {
    public static func push(from edge: Edge) -> AnyTransition {
        let opposite: Edge = edge == .leading ? .trailing : edge == .trailing ? .leading : edge == .top ? .bottom : .top
        return .asymmetric(insertion: .move(edge: edge).combined(with: .opacity), removal: .move(edge: opposite).combined(with: .opacity))
    }
}
private struct EncoreLuminanceKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    public var isLuminanceReduced: Bool {
        get { self[EncoreLuminanceKey.self] }
        set { self[EncoreLuminanceKey.self] = newValue }
    }
}
private struct EncoreRing: View {
    let value: Double, open: Bool, content: AnyView
    var body: some View {
        ZStack {
            Circle().trim(from: 0, to: open ? 0.75 : 1).stroke(.tint.opacity(0.25), style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(open ? 135 : -90))
            Circle().trim(from: 0, to: value * (open ? 0.75 : 1)).stroke(.tint, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(open ? 135 : -90))
            content.font(.system(size: 15, weight: .semibold))
        }.frame(width: 52, height: 52).padding(3)
    }
}
@MainActor @preconcurrency public struct AccessoryCircularCapacityGaugeStyle: GaugeStyle {
    @MainActor @preconcurrency public init() {}
    public func makeBody(configuration: Configuration) -> some View { EncoreRing(value: configuration.value, open: false, content: AnyView(configuration.currentValueLabel)) }
}
@MainActor @preconcurrency public struct AccessoryCircularGaugeStyle: GaugeStyle {
    @MainActor @preconcurrency public init() {}
    public func makeBody(configuration: Configuration) -> some View { EncoreRing(value: configuration.value, open: true, content: AnyView(configuration.currentValueLabel)) }
}
private struct EncoreBar: View {
    let value: Double, label: AnyView, now: AnyView
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            label
            GeometryReader { space in Capsule().fill(.tint.opacity(0.25)).overlay(Capsule().fill(.tint).frame(width: space.size.width * value), alignment: .leading) }.frame(height: 6)
            now
        }.font(.caption)
    }
}
@MainActor @preconcurrency public struct AccessoryLinearCapacityGaugeStyle: GaugeStyle {
    @MainActor @preconcurrency public init() {}
    public func makeBody(configuration: Configuration) -> some View { EncoreBar(value: configuration.value, label: AnyView(configuration.label), now: AnyView(configuration.currentValueLabel)) }
}
@MainActor @preconcurrency public struct AccessoryLinearGaugeStyle: GaugeStyle {
    @MainActor @preconcurrency public init() {}
    public func makeBody(configuration: Configuration) -> some View { EncoreBar(value: configuration.value, label: AnyView(EmptyView()), now: AnyView(EmptyView())) }
}
