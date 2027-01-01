import SwiftUI
import Combine

public protocol TipOption: Sendable {}

extension Tips {
    public struct MaxDisplayCount: TipOption {
        let count: Int
        public init(_ count: Int) { self.count = count }
    }
    struct OptionList: TipOption {
        let items: [any TipOption]
        init(_ items: [(any TipOption)?]) { self.items = items.flatMap { $0.map { ($0 as? OptionList)?.items ?? [$0] } ?? [] } }
    }
    @resultBuilder public struct OptionsBuilder: Sendable {
        public static func buildExpression<T: TipOption>(_ option: T) -> some TipOption { option }
        @_disfavoredOverload public static func buildExpression(_ option: (any TipOption)?) -> some TipOption { OptionList([option]) }
        public static func buildExpression<T: TipOption>(_ options: [T]) -> some TipOption { OptionList(options) }
        @_disfavoredOverload public static func buildExpression(_ options: [(any TipOption)?]) -> some TipOption { OptionList(options) }
        public static func buildEither<T: TipOption>(first: T) -> some TipOption { first }
        public static func buildEither<T: TipOption>(second: T) -> some TipOption { second }
        public static func buildOptional(_ option: (any TipOption)?) -> some TipOption { OptionList([option]) }
        public static func buildOptional(_ options: [(any TipOption)?]) -> some TipOption { OptionList(options) }
        public static func buildBlock() -> [any TipOption] { [] }
        public static func buildBlock() -> some TipOption { OptionList([]) }
        public static func buildPartialBlock<T: TipOption>(first: T) -> some TipOption { first }
        public static func buildPartialBlock<A: TipOption, B: TipOption>(accumulated: A, next: B) -> some TipOption { OptionList([accumulated, next]) }
        public static func buildFinalResult<T: TipOption>(_ value: T) -> [any TipOption] { (value as? OptionList)?.items ?? [value] }
    }
    public struct Action: Identifiable, @unchecked Sendable {
        public let id: String
        public private(set) var index: Int?
        public private(set) var handler: () -> Void
        public let label: @Sendable () -> Text
        public init(id: String? = nil, perform handler: @escaping () -> Void = {}, _ label: @escaping @Sendable () -> Text) {
            self.id = id ?? ""
            self.handler = handler
            self.label = label
        }
        public init<S: StringProtocol>(id: String? = nil, title: S, perform: @escaping () -> Void = {}) {
            let title = String(title)
            self.id = id ?? title
            label = { Text(title) }
            handler = perform
        }
        public func with(index: Int) -> Action { with(index: index, viewHandler: nil) }
        public func with(index: Int, viewHandler: ((Action) -> Void)? = nil) -> Action {
            var copy = self
            copy.index = index
            if let viewHandler { copy.handler = { [copy] in copy.handler(); viewHandler(copy) } }
            return copy
        }
    }
    @resultBuilder public struct ActionBuilder: Sendable {
        public static func buildExpression(_ element: Action) -> [Action] { [element] }
        public static func buildExpression(_ component: [Action]) -> [Action] { component }
        public static func buildPartialBlock(first: [Action]) -> [Action] { first }
        public static func buildPartialBlock(accumulated: [Action], next: [Action]) -> [Action] { accumulated + next }
        public static func buildArray(_ components: [[Action]]) -> [Action] { components.flatMap { $0 } }
        public static func buildEither(first component: [Action]) -> [Action] { component }
        public static func buildEither(second component: [Action]) -> [Action] { component }
        public static func buildLimitedAvailability(_ component: [Action]) -> [Action] { component }
        public static func buildOptional(_ component: [Action]?) -> [Action] { component ?? [] }
        public static func buildFinalResult(_ component: [Action]) -> [Action] { component.enumerated().map { $1.with(index: $0) } }
    }
}

public protocol Tip: Identifiable, Sendable {
    var id: String { get }
    var title: Text { get }
    var message: Text? { get }
    var image: Image? { get }
    var actions: [Tips.Action] { get }
    var rules: [Tips.Rule] { get }
    var options: [any TipOption] { get }
}

extension Tip {
    public var id: String { String(reflecting: Self.self) }
    public var message: Text? { nil }
    public var image: Image? { nil }
    public var actions: [Tips.Action] { [] }
    public var rules: [Tips.Rule] { [] }
    public var options: [any TipOption] { [] }

    public func invalidate(reason: Tips.InvalidationReason) {
        Store.update("reason." + id, default: "") { $0 = "\(reason)" }
        Store.update("invalid." + id, default: false) { $0 = true }
    }
    private var reason: Tips.InvalidationReason {
        switch Store.read("reason." + id, default: "") {
        case "actionPerformed": .actionPerformed
        case "displayCountExceeded": .displayCountExceeded
        case "displayDurationExceeded": .displayDurationExceeded
        default: .tipClosed
        }
    }
    private var forced: Bool? { Store.forced(type(of: (self as? AnyTip)?.base ?? self)) }

    var valid: Bool {
        forced ?? (!Store.read("invalid." + id, default: false)
            && rules.allSatisfy { $0.isSatisfied })
    }

    public var shouldDisplay: Bool {
        if let forced { return forced }
        guard valid else { return false }
        let count = Store.read("count." + id, default: 0)
        if options.compactMap({ $0 as? Tips.MaxDisplayCount }).contains(where: { $0.count <= count }) { return false }
        if options.contains(where: { ($0 as? Tips.IgnoresDisplayFrequency)?.ignores == true }) { return true }
        let last = Store.read("last", default: Date.distantPast)
        return Date().timeIntervalSince(last) >= Store.locked { Store.interval }
    }

    fileprivate var currentStatus: Tips.Status {
        if let forced { return forced ? .available : .pending }
        if Store.read("invalid." + id, default: false) { return .invalidated(reason) }
        let count = Store.read("count." + id, default: 0)
        if options.compactMap({ $0 as? Tips.MaxDisplayCount }).contains(where: { $0.count <= count }) { return .invalidated(.displayCountExceeded) }
        return shouldDisplay ? .available : .pending
    }
    /// The status now and whenever it changes. A tip on screen stays available until it is invalidated or its rules fail:
    /// being displayed counts against its own frequency and count.
    public var statusUpdates: AsyncStream<Tips.Status> {
        AsyncStream { continuation in
            var last: Tips.Status?
            let update = {
                let now = last == .available && valid ? .available : status
                guard now != last else { return }
                last = now
                continuation.yield(now)
            }
            let token = NotificationCenter.default.addObserver(forName: Store.changed, object: nil, queue: .main) { _ in update() }
            continuation.onTermination = { _ in NotificationCenter.default.removeObserver(token) }
            DispatchQueue.main.async(execute: update)
        }
    }
    public var shouldDisplayUpdates: AsyncMapSequence<AsyncStream<Tips.Status>, Bool> { statusUpdates.map { $0 == .available } }

    func displayed() {
        Store.update("count." + id, default: 0) { $0 += 1 }
        Store.update("last", default: Date.distantPast) { $0 = Date() }
        if let limit = options.lazy.compactMap({ $0 as? Tips.MaxDisplayDuration }).first {
            DispatchQueue.main.asyncAfter(deadline: .now() + limit.seconds) { invalidate(reason: .displayDurationExceeded) }
        }
    }
}

extension Tip {
    public var status: Tips.Status { currentStatus }
}

public struct AnyTip: Tip {
    let base: any Tip
    public init(_ tip: some Tip) { base = (tip as? AnyTip)?.base ?? tip }
    public init(erasing tip: some Tip) { self.init(tip) }
    init?(optional tip: (any Tip)?) {
        guard let tip else { return nil }
        base = (tip as? AnyTip)?.base ?? tip
    }
    public var id: String { base.id }
    public var title: Text { base.title }
    public var message: Text? { base.message }
    public var image: Image? { base.image }
    public var actions: [Tips.Action] { base.actions }
    public var rules: [Tips.Rule] { base.rules }
    public var options: [any TipOption] { base.options }
}
extension Tips {
    public struct IgnoresDisplayFrequency: TipOption {
        let ignores: Bool
        public init(_ ignoresDisplayFrequency: Bool) { ignores = ignoresDisplayFrequency }
    }
    public struct MaxDisplayDuration: TipOption {
        let seconds: TimeInterval
        public init(_ maxDisplayDuration: TimeInterval) { seconds = maxDisplayDuration }
    }
}

// MARK: - The look of a tip

@MainActor @preconcurrency public protocol TipViewStyle {
    typealias Configuration = TipViewStyleConfiguration
    associatedtype Body: View
    @ViewBuilder func makeBody(configuration: TipViewStyleConfiguration) -> Body
}
public struct TipViewStyleConfiguration: @unchecked Sendable {
    public let tip: any Tip
    @MainActor public var image: Image? { tip.image }
    @MainActor public var title: Text? { tip.title }
    @MainActor public var message: Text? { tip.message }
    @MainActor public var actions: [Tips.Action] { tip.actions }
}
/// One line, for places with little room.
public struct MiniTipViewStyle: TipViewStyle, Sendable {
    public func makeBody(configuration: TipViewStyleConfiguration) -> some View {
        HStack(spacing: 8) {
            configuration.image?.foregroundStyle(.tint)
            configuration.title?.font(.subheadline.weight(.semibold))
            Spacer(minLength: 0)
            ForEach(configuration.actions) { action in Button(action: action.handler) { action.label().font(.subheadline) } }
            Button { configuration.tip.invalidate(reason: .tipClosed) } label: { Image(systemName: "xmark").font(.footnote.weight(.semibold)) }
                .foregroundColor(.secondary).accessibilityLabel("Dismiss tip")
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}
extension TipViewStyle where Self == MiniTipViewStyle { public static var miniTip: MiniTipViewStyle { MiniTipViewStyle() } }

struct TipLook {
    var background: AnyShapeStyle?
    var radius: CGFloat = 13
    var imageSize: CGSize?
    var imageStyle: AnyShapeStyle?
    var style: (any TipViewStyle)?
}
private struct TipLookKey: EnvironmentKey { static var defaultValue: TipLook { TipLook() } }
extension EnvironmentValues {
    var tipLook: TipLook {
        get { self[TipLookKey.self] }
        set { self[TipLookKey.self] = newValue }
    }
}
extension View {
    public func tipBackground<S: ShapeStyle>(_ style: S) -> some View { transformEnvironment(\.tipLook) { $0.background = AnyShapeStyle(style) } }
    public func tipCornerRadius(_ cornerRadius: CGFloat, antialiased: Bool = true) -> some View { transformEnvironment(\.tipLook) { $0.radius = cornerRadius } }
    public func tipImageSize(_ size: CGSize) -> some View { transformEnvironment(\.tipLook) { $0.imageSize = size } }
    public func tipImageStyle<S: ShapeStyle>(_ style: S) -> some View { transformEnvironment(\.tipLook) { $0.imageStyle = AnyShapeStyle(style) } }
    public func tipImageStyle<S1: ShapeStyle, S2: ShapeStyle>(_ primary: S1, _ secondary: S2) -> some View { tipImageStyle(primary) }
    public func tipImageStyle<S1: ShapeStyle, S2: ShapeStyle, S3: ShapeStyle>(_ primary: S1, _ secondary: S2, _ tertiary: S3) -> some View { tipImageStyle(primary) }
    public func tipViewStyle<S: TipViewStyle>(_ style: S) -> some View { transformEnvironment(\.tipLook) { $0.style = style } }
}

public struct TipView<Content: Tip>: View {
    let tip: Content?
    private var look = Environment(\.tipLook)
    let action: (Tips.Action) -> Void
    var imageSize: CGSize?
    private var shownState = SwiftUI.State<String?>(initialValue: nil)
    /// The tip on screen, by its id: a group replaces one with the next.
    private var shown: String? {
        get { shownState.wrappedValue }
        nonmutating set { shownState.wrappedValue = newValue }
    }
    public init(_ tip: Content, arrowEdge: Edge? = nil, action: @escaping (Tips.Action) -> Void = { _ in }) {
        self.tip = tip
        self.action = action
    }
    public init(_ tip: (any Tip)?, arrowEdge: Edge? = nil, action: @escaping (Tips.Action) -> Void = { _ in }) where Content == AnyTip {
        self.tip = AnyTip(optional: tip)
        self.action = action
    }
    public init(_ tip: (any Tip)?, isPresented: Binding<Bool>? = nil, arrowEdge: Edge? = nil,
                action: @escaping (Tips.Action) -> Void = { _ in }) where Content == AnyTip {
        self.init(tip, arrowEdge: arrowEdge, action: action)
    }
    var framed = true
    var isChosen = false        // to be shown is settled: a popover's
    @ViewBuilder private func styled(_ tip: Content, _ look: TipLook) -> some View {
        if let style = look.style { AnyView(erased(style, TipViewStyleConfiguration(tip: tip))) } else { standard(tip, look) }
    }
    private func erased<S: TipViewStyle>(_ style: S, _ configuration: TipViewStyleConfiguration) -> any View { style.makeBody(configuration: configuration) }
    private func standard(_ tip: Content, _ look: TipLook) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if let image = tip.image {
                let size = imageSize ?? look.imageSize ?? CGSize(width: 32, height: 32)
                image.resizable().scaledToFit().frame(width: size.width, height: size.height).foregroundStyle(look.imageStyle ?? AnyShapeStyle(.tint))
            }
            VStack(alignment: .leading, spacing: 4) {
                tip.title.font(.headline)
                tip.message?.font(.subheadline).foregroundColor(.secondary)
                ForEach(tip.actions) { item in
                    Divider()
                    Button { item.handler(); action(item) } label: { item.label() }
                }
            }
            Spacer(minLength: 0)
            Button { tip.invalidate(reason: .tipClosed) } label: { Image(systemName: "xmark").font(.footnote.weight(.semibold)) }
                .foregroundColor(.secondary).accessibilityLabel("Dismiss tip")
        }
        .multilineTextAlignment(.leading)
        .padding(framed ? 14 : 0)
        .background(framed ? look.background ?? AnyShapeStyle(Color(uiColor: .secondarySystemBackground)) : AnyShapeStyle(.clear),
                    in: RoundedRectangle(cornerRadius: look.radius, style: .continuous))
    }
    public var body: some View {
        VStack(alignment: .leading) { if let tip, isChosen || shown == tip.id { styled(tip, look.wrappedValue) } }
        .onAppear { update() }
        .onDisappear { if shown == tip?.id { shown = nil } }
        .id(tip?.id)            // appears anew with another tip; onChange would still see the one before
        .onReceive(NotificationCenter.default.publisher(for: Store.changed)) { _ in update() }
    }
    private func update() {
        if isChosen { return }
        guard let tip else { shown = nil; return }
        if shown == tip.id { if !tip.valid { shown = nil } }
        else if tip.shouldDisplay {
            shown = tip.id
            tip.displayed()
        } else if shown != nil { shown = nil }
    }
}

private struct TipPresentation<T: Tip>: ViewModifier {
    let tip: T?
    let edge: Edge
    let action: (Tips.Action) -> Void
    let told: Binding<Bool>?                // who wants to know whether it is shown (iOS 26), and can close it
    private var presentedState = SwiftUI.State(initialValue: false)
    init(tip: T?, edge: Edge, told: Binding<Bool>? = nil, action: @escaping (Tips.Action) -> Void) {
        (self.tip, self.edge, self.told, self.action) = (tip, edge, told, action)
    }
    private var presented: Bool {
        get { presentedState.wrappedValue }
        nonmutating set {
            presentedState.wrappedValue = newValue
            if let told, told.wrappedValue != newValue { told.wrappedValue = newValue }
        }
    }
    func body(content: Content) -> some View {
        content.onChange(of: told?.wrappedValue) { if $0 == false, presented { presented = false } }
            .background(Color.clear.onAppear { presented = tip?.shouldDisplay ?? false }.id(tip?.id))
            .background(TipAnchor(tip: presented ? tip : nil, action: action) { presented = false })
            .onReceive(NotificationCenter.default.publisher(for: Store.changed)) { _ in
                presented = tip.map { presented ? $0.valid : $0.shouldDisplay } ?? false
            }
    }
}
/// A popover on the iPhone too: SwiftUI's own is a sheet there before iOS 16.4.
private struct TipAnchor: UIViewRepresentable {
    let tip: (any Tip)?, action: (Tips.Action) -> Void, closed: () -> Void
    final class Coordinator {
        weak var popover: TipUIPopoverViewController?
        var wanted: String?
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {
        let state = context.coordinator, look = context.environment.tipLook
        guard let tip else {
            state.wanted = nil
            state.popover?.presentingViewController?.dismiss(animated: true)
            return
        }
        guard state.wanted != tip.id else { return }
        state.wanted = tip.id
        // Once the view is in place, and after a sheet or another tip has gone.
        func present(_ tries: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + (tries == 0 ? 0.35 : 0.5)) {
                guard state.wanted == tip.id, state.popover == nil, tries < 12 else { return }
                guard let window = view.window, view.bounds.width > 0, var top = window.rootViewController else { return present(tries + 1) }
                while let next = top.presentedViewController { top = next }
                guard !(top is TipUIPopoverViewController), !top.isBeingDismissed, !top.isBeingPresented, view.isDescendant(of: top.view) || top.presentingViewController == nil
                else { return present(tries + 1) }
                let popover = TipUIPopoverViewController(tip, look: look, sourceItem: view, actionHandler: action)
                popover.closed = { [weak state] in state?.wanted = nil; closed() }
                state.popover = popover
                tip.displayed()
                top.present(popover, animated: true)
            }
        }
        present(0)
    }
    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
        coordinator.wanted = nil
        coordinator.popover?.presentingViewController?.dismiss(animated: false)
    }
}
extension View {
    public func popoverTip(_ tip: (any Tip)?, arrowEdge: Edge = .top, action: @escaping (Tips.Action) -> Void = { _ in }) -> some View {
        modifier(TipPresentation(tip: AnyTip(optional: tip), edge: arrowEdge, action: action))
    }
    public func popoverTip(_ tip: (any Tip)?, arrowEdge: Edge? = nil, action: @escaping (Tips.Action) -> Void = { _ in }) -> some View {
        modifier(TipPresentation(tip: AnyTip(optional: tip), edge: arrowEdge ?? .top, action: action))
    }
    public func popoverTip(_ tip: (any Tip)?, isPresented: Binding<Bool>? = nil, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds), arrowEdge: Edge? = nil,
                           action: @escaping (Tips.Action) -> Void = { _ in }) -> some View {
        modifier(TipPresentation(tip: AnyTip(optional: tip), edge: arrowEdge ?? .top, told: isPresented, action: action))
    }
    public func popoverTip(_ tip: (any Tip)?, isPresented: Binding<Bool>? = nil, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds), arrowEdges: Edge.Set,
                           action: @escaping (Tips.Action) -> Void = { _ in }) -> some View {
        modifier(TipPresentation(tip: AnyTip(optional: tip), edge: .top, told: isPresented, action: action))
    }
    public func popoverTip<T: Tip>(_ tip: T, arrowEdge: Edge = .top,
                                  action: @escaping (Tips.Action) -> Void = { _ in }) -> some View {
        modifier(TipPresentation(tip: tip, edge: arrowEdge, action: action))
    }
}
