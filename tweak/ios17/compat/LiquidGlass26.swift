// iOS 26 SwiftUI compatibility on iOS 17. The surface is drawn behind
// its content, preserving the specified shape, intrinsic size and hit area.
import SwiftUI
import UIKit

// Clients that omit "in:" still import this type and its Shape conformance.
public struct DefaultGlassEffectShape: Shape, Sendable {
    nonisolated public init() {}
    nonisolated public func path(in rect: CGRect) -> Path { Capsule().path(in: rect) }
    nonisolated public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { Capsule().sizeThatFits(proposal) }
}

public struct Glass: Equatable, Sendable {
    fileprivate var kind: UInt8
    fileprivate var color: Color? = nil
    fileprivate var interactiveFlag: Bool

    private init(_ kind: UInt8, interactive: Bool = false) {
        self.kind = kind
        self.interactiveFlag = interactive
    }

    public static var regular: Glass { Glass(0) }
    public static var clear: Glass { Glass(1) }
    public static var identity: Glass { Glass(2) }

    public func tint(_ color: Color?) -> Glass {
        var copy = self
        copy.color = color
        return copy
    }
    public func interactive(_ isEnabled: Bool = true) -> Glass {
        var copy = self
        copy.interactiveFlag = isEnabled
        return copy
    }
}

public struct GlassEffectTransition: Sendable {
    fileprivate var kind: UInt8
    fileprivate var properties: MatchedGeometryProperties = .frame
    fileprivate var anchor: UnitPoint = .center
    private init(_ kind: UInt8) { self.kind = kind }

    public static var matchedGeometry: GlassEffectTransition { GlassEffectTransition(0) }
    public static var materialize: GlassEffectTransition { GlassEffectTransition(1) }
    public static var identity: GlassEffectTransition { GlassEffectTransition(2) }

    public static func matchedGeometry(
        properties: MatchedGeometryProperties = .frame,
        anchor: UnitPoint = .center
    ) -> GlassEffectTransition {
        var transition = GlassEffectTransition(0)
        transition.properties = properties
        transition.anchor = anchor
        return transition
    }
}

private struct EncoreGlassID: Hashable {
    let value: AnyHashable
    let namespace: Namespace.ID
}

private enum GlassIDKey: EnvironmentKey { static let defaultValue: EncoreGlassID? = nil }
private enum GlassUnionKey: EnvironmentKey { static let defaultValue: EncoreGlassID? = nil }
private enum GlassTransitionKey: EnvironmentKey { static let defaultValue: GlassEffectTransition = .matchedGeometry }
private enum GlassContainerKey: EnvironmentKey { static let defaultValue = false }

private extension EnvironmentValues {
    var encoreGlassID: EncoreGlassID? {
        get { self[GlassIDKey.self] }
        set { self[GlassIDKey.self] = newValue }
    }
    var encoreGlassUnion: EncoreGlassID? {
        get { self[GlassUnionKey.self] }
        set { self[GlassUnionKey.self] = newValue }
    }
    var encoreGlassTransition: GlassEffectTransition {
        get { self[GlassTransitionKey.self] }
        set { self[GlassTransitionKey.self] = newValue }
    }
    var encoreGlassContainer: Bool {
        get { self[GlassContainerKey.self] }
        set { self[GlassContainerKey.self] = newValue }
    }
}

private struct EncoreGlassModifier<S: Shape>: ViewModifier {
    let shape: S
    let glass: Glass
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.encoreGlassID) private var id
    @Environment(\.encoreGlassUnion) private var union
    @Environment(\.encoreGlassTransition) private var transition
    @Environment(\.encoreGlassContainer) private var inContainer
    @GestureState private var pressing = false

    nonisolated init(shape: S, glass: Glass) {
        self.shape = shape
        self.glass = glass
    }

    // Only match the backdrop. Moving the label or the hit target would
    // interfere with the app's own layout and matched geometry effects.
    @ViewBuilder private var surface: some View {
        let plate = EncoreGlassSurface(shape: shape, clear: glass.kind == 1, tint: glass.color,
                                       pressed: pressing && enabled && glass.interactiveFlag)
        if reduceMotion || transition.kind == 2 || encoreUsesGlass17() == 0 {
            plate.transition(.identity)
        } else if transition.kind == 1 {
            plate.transition(.scale(scale: 0.84).combined(with: .opacity))
        } else if let id {
            plate.matchedGeometryEffect(id: id, in: id.namespace,
                                        properties: transition.properties, anchor: transition.anchor)
        } else {
            plate
        }
    }

    func body(content: Content) -> some View {
        let interactive = enabled && glass.interactiveFlag && glass.kind != 2 && encoreUsesGlass17() != 0
        content
            .environment(\.encoreGlassID, nil)
            .background {
            if glass.kind != 2 {
                if inContainer && (union != nil || (id == nil && transition.kind == 0)) {
                    // Measure each actual member. A row of distant buttons can
                    // span the entire window without being a page cover.
                    EncoreGlassBase(shape: shape)
                        .anchorPreference(key: EncoreGlassMembers.self, value: .bounds) { bounds in
                            [EncoreGlassMember(id: union, bounds: bounds, shape: AnyShape(shape),
                                               glass: glass, pressed: interactive && pressing)]
                        }
                        .preference(key: EncoreHasGlassChildren.self, value: true)
                } else {
                    ZStack {
                        surface
                        // Keep the solid page protection above every moving
                        // rim and sheen, and below the application's content.
                        EncoreGlassBase(shape: shape)
                    }
                    .preference(key: EncoreHasGlassChildren.self, value: true)
                }
            }
        }
        // Observe a press without taking over the control's tap or scroll.
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 60, maximumDistance: 16)
                .updating($pressing) { down, state, _ in state = down },
            including: interactive ? .all : .subviews)
    }
}

private enum EncoreHasGlassChildren: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

private struct EncoreGlassMember {
    let id: EncoreGlassID?
    let bounds: Anchor<CGRect>
    let shape: AnyShape
    let glass: Glass
    let pressed: Bool
}

private struct EncoreGlassMembers: PreferenceKey {
    static let defaultValue: [EncoreGlassMember] = []
    static func reduce(value: inout [EncoreGlassMember], nextValue: () -> [EncoreGlassMember]) {
        value.append(contentsOf: nextValue())
    }
}

// Explicit unions retain the app's namespace. Plain glass joins only
// nearby matching materials. Matched geometry stays on its original view.
private struct EncoreGlassGroup: Identifiable {
    enum Key: Hashable { case explicit(EncoreGlassID), automatic(Int) }
    let id: Key
    let frame: CGRect
    let path: Path
    let clear: Bool
    let tint: Color?
    let pressed: Bool

    static func resolve(_ members: [EncoreGlassMember], in proxy: GeometryProxy,
                        spacing: CGFloat) -> [Self] {
        let frames = members.map { proxy[$0.bounds] }
        let clusters = EncoreGlassJoin.clusters(frames, spacing: spacing) { i, j in
            let a = members[i], b = members[j]
            return a.id == nil && b.id == nil && a.glass.kind == b.glass.kind &&
                a.glass.color == b.glass.color
        }
        var order = [Key]()
        var groups = [Key: [Int]]()
        for indices in clusters {
            guard let index = indices.first else { continue }
            let key = members[index].id.map(Key.explicit) ?? .automatic(index)
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(contentsOf: indices)
        }
        return order.compactMap { id in
            guard let indices = groups[id] else { return nil }
            let group = indices.map { members[$0] }
            guard let first = group.first else { return nil }
            let rects = indices.map { frames[$0] }
            let frame = rects.reduce(CGRect.null) { $0.union($1) }
            guard !frame.isEmpty else { return nil }
            var path = Path()
            var previous = [CGRect]()
            for (member, rect) in zip(group, rects) where !rect.isEmpty {
                let local = rect.offsetBy(dx: -frame.minX, dy: -frame.minY)
                let element = member.shape.path(in: CGRect(origin: .zero, size: local.size))
                    .offsetBy(dx: local.minX, dy: local.minY)
                path = path.isEmpty ? element : path.union(element)
                for other in previous {
                    if let bridge = EncoreGlassJoin.bridge(local, other, spacing: spacing) {
                        path = path.union(bridge)
                    }
                }
                previous.append(local)
            }
            return Self(id: id, frame: frame, path: path, clear: first.glass.kind == 1,
                        tint: first.glass.color, pressed: group.contains { $0.pressed })
        }
    }
}

public struct GlassEffectContainer<Content: View>: View {
    private let content: Content
    private let spacing: CGFloat

    public init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.spacing = max(0, spacing ?? 8)
        self.content = content()
    }

    public var body: some View {
        _VariadicView.Tree(EncoreBarItems()) { content }
            .environment(\.encoreGlassContainer, true)
            .backgroundPreferenceValue(EncoreGlassMembers.self) { members in
                if !members.isEmpty {
                    GeometryReader { proxy in
                        ForEach(EncoreGlassGroup.resolve(members, in: proxy, spacing: spacing)) { group in
                            EncoreGlassSurface(shape: group.path, clear: group.clear, tint: group.tint,
                                               pressed: group.pressed)
                                .frame(width: group.frame.width, height: group.frame.height)
                                .position(x: group.frame.midX, y: group.frame.midY)
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .backgroundPreferenceValue(EncoreHasGlassChildren.self) { hasChildren in
                if !hasChildren {
                    EncoreGlassBase(shape: RoundedRectangle(cornerRadius: 20, style: .continuous), container: true)
                }
            }
            .transformPreference(EncoreGlassMembers.self) { $0.removeAll() }
            // A nested container has painted its own backdrop. Its parent
            // must not add a second opaque slab underneath.
            .transformPreference(EncoreHasGlassChildren.self) { $0 = true }
    }
}

public struct GlassButtonStyle: PrimitiveButtonStyle {
    private let glass: Glass
    nonisolated public init() { glass = .regular }
    nonisolated public init(_ glass: Glass) { self.glass = glass }
    public func makeBody(configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(EncoreGlassButton(glass: glass, prominent: false))
    }
}

public struct GlassProminentButtonStyle: PrimitiveButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(EncoreGlassButton(glass: .regular, prominent: true))
    }
}

private struct EncoreGlassButton: ButtonStyle {
    let glass: Glass
    let prominent: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlSize) private var size
    @Environment(\.encoreButtonSizing) private var sizing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let compact = size == .small || size == .mini
        let large = size == .large || size == .extraLarge
        let destructive = configuration.role == .destructive
        let foreground: AnyShapeStyle = prominent
            ? AnyShapeStyle(.white)
            : (destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
        let resolvedTint: Color? = destructive ? (glass.color ?? .red) : glass.color
        configuration.label
            .padding(.horizontal, compact ? 10 : (large ? 20 : 14))
            .padding(.vertical, compact ? 4 : (large ? 12 : 7))
            .frame(maxWidth: sizing == .flexible ? .infinity : nil)
            .foregroundStyle(foreground)
            .contentShape(Capsule())
            .background {
                if glass.kind != 2 {
                    EncoreGlassSurface(shape: Capsule(), clear: glass.kind == 1, tint: resolvedTint,
                                       pressed: enabled && configuration.isPressed && encoreUsesGlass17() != 0, prominent: prominent)
                        .preference(key: EncoreHasGlassChildren.self, value: true)
                }
            }
            .opacity(enabled ? (configuration.isPressed ? 0.90 : 1) : 0.48)
            .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.70), value: configuration.isPressed)
    }
}

extension PrimitiveButtonStyle where Self == GlassButtonStyle {
    public static var glass: GlassButtonStyle { GlassButtonStyle() }
    nonisolated public static func glass(_ glass: Glass) -> Self { GlassButtonStyle(glass) }
}

extension PrimitiveButtonStyle where Self == GlassProminentButtonStyle {
    public static var glassProminent: GlassProminentButtonStyle { GlassProminentButtonStyle() }
}

// Additional iOS 26 entry points from px86-dev/Encore-Lite's Glass17.swift.
// Keep values scoped to their subtree, including placement only inside
// the accessory. The iOS 17 tab bar always remains expanded.
public enum TabViewBottomAccessoryPlacement: Hashable, Sendable { case inline, expanded }
public struct ButtonSizing: Hashable, Sendable {
    private let value: UInt8
    public static var automatic: Self { Self(value: 0) }
    public static var flexible: Self { Self(value: 1) }
    public static var fitted: Self { Self(value: 2) }
}
private enum AccessoryKey: EnvironmentKey {
    static let defaultValue: TabViewBottomAccessoryPlacement? = nil
}
private enum SizingKey: EnvironmentKey { static let defaultValue = ButtonSizing.automatic }
private enum IconWidthKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }
private enum IconSpacingKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }

extension EnvironmentValues {
    fileprivate var encorePlacement: TabViewBottomAccessoryPlacement? {
        get { self[AccessoryKey.self] }
        set { self[AccessoryKey.self] = newValue }
    }
    fileprivate var encoreButtonSizing: ButtonSizing {
        get { self[SizingKey.self] }
        set { self[SizingKey.self] = newValue }
    }
    fileprivate var encoreIconWidth: CGFloat? {
        get { self[IconWidthKey.self] }
        set { self[IconWidthKey.self] = newValue }
    }
    fileprivate var encoreIconSpacing: CGFloat? {
        get { self[IconSpacingKey.self] }
        set { self[IconSpacingKey.self] = newValue }
    }
    public var tabViewBottomAccessoryPlacement: TabViewBottomAccessoryPlacement? { encorePlacement }
    public var buttonSizing: ButtonSizing { encoreButtonSizing }
    public var labelReservedIconWidth: CGFloat? { encoreIconWidth }
    public var labelIconToTitleSpacing: CGFloat? { encoreIconSpacing }
}

@_silgen_name("encoreSetTabBarMinimize17")
private func encoreSetTabBarMinimize17(_ view: UnsafeRawPointer, _ behavior: Int)

private final class EncoreSliderThumbView: UIView {
    var hiddenThumb = false
    private static let emptyThumb: UIImage = {
        UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }
    }()

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { DispatchQueue.main.async { [weak self] in self?.apply() } }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if window != nil && !bounds.isEmpty { apply() }
    }

    func apply() {
        guard window != nil, !bounds.isEmpty else { return }
        let region = convert(bounds, to: nil)
        guard !region.isEmpty else { return }
        var root: UIView? = superview
        for _ in 0..<4 {
            guard let host = root else { break }
            var found = false
            var queue = host.subviews
            while !queue.isEmpty {
                let child = queue.removeFirst()
                if let slider = child as? UISlider {
                    let frame = slider.convert(slider.bounds, to: nil)
                    if !frame.isEmpty && region.intersects(frame) {
                        let thumb = hiddenThumb ? Self.emptyThumb : nil
                        slider.setThumbImage(thumb, for: .normal)
                        slider.setThumbImage(thumb, for: .highlighted)
                        found = true
                    }
                } else {
                    queue.append(contentsOf: child.subviews)
                }
            }
            if found { return }
            root = host.superview
        }
    }
}

private struct EncoreSliderThumbProbe: UIViewRepresentable {
    let hiddenThumb: Bool
    nonisolated init(hiddenThumb: Bool) { self.hiddenThumb = hiddenThumb }
    func makeUIView(context: Context) -> EncoreSliderThumbView {
        let view = EncoreSliderThumbView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }
    func updateUIView(_ view: EncoreSliderThumbView, context: Context) {
        view.hiddenThumb = hiddenThumb
        DispatchQueue.main.async { view.apply() }
    }
}

private final class EncoreListIndexView: UIView {
    var hiddenIndex = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { DispatchQueue.main.async { [weak self] in self?.apply() } }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if window != nil && !bounds.isEmpty { apply() }
    }

    func apply() {
        guard window != nil, !bounds.isEmpty else { return }
        let region = convert(bounds, to: nil)
        guard !region.isEmpty else { return }
        var root: UIView? = superview
        for _ in 0..<5 {
            guard let host = root else { break }
            var found = false
            var queue = host.subviews
            while !queue.isEmpty {
                let child = queue.removeFirst()
                if let table = child as? UITableView {
                    let frame = table.convert(table.bounds, to: nil)
                    if !frame.isEmpty && region.intersects(frame) {
                        let target = hiddenIndex ? Int.max : 0
                        if table.sectionIndexMinimumDisplayRowCount != target {
                            table.sectionIndexMinimumDisplayRowCount = target
                            table.reloadSectionIndexTitles()
                        }
                        found = true
                    }
                } else if let collection = child as? UICollectionView {
                    let frame = collection.convert(collection.bounds, to: nil)
                    if !frame.isEmpty && region.intersects(frame) {
                        for sub in collection.subviews {
                            let cls = NSStringFromClass(type(of: sub))
                            if cls.contains("IndexBar") || cls.contains("TableViewIndex") {
                                sub.alpha = hiddenIndex ? 0 : 1
                                sub.isUserInteractionEnabled = !hiddenIndex
                                found = true
                            }
                        }
                    }
                }
                queue.append(contentsOf: child.subviews)
            }
            if found { return }
            root = host.superview
        }
    }
}

private struct EncoreListIndexProbe: UIViewRepresentable {
    let hiddenIndex: Bool
    nonisolated init(hiddenIndex: Bool) { self.hiddenIndex = hiddenIndex }
    func makeUIView(context: Context) -> EncoreListIndexView {
        let view = EncoreListIndexView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }
    func updateUIView(_ view: EncoreListIndexView, context: Context) {
        view.hiddenIndex = hiddenIndex
        DispatchQueue.main.async { view.apply() }
    }
}

private final class EncoreTabMinimizeView: UIView {
    var behaviorKind: Int = 0
    private func scheduleSync() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window != nil else { return }
            encoreSetTabBarMinimize17(Unmanaged.passUnretained(self).toOpaque(), self.behaviorKind)
        }
    }
    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        if superview != nil { scheduleSync() }
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { scheduleSync() }
    }
}

private struct EncoreTabMinimizeProbe: UIViewRepresentable {
    let behaviorKind: Int
    nonisolated init(behaviorKind: Int) { self.behaviorKind = behaviorKind }
    func makeUIView(context: Context) -> EncoreTabMinimizeView {
        let view = EncoreTabMinimizeView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }
    func updateUIView(_ view: EncoreTabMinimizeView, context: Context) {
        view.behaviorKind = behaviorKind
        DispatchQueue.main.async {
            guard view.window != nil else { return }
            encoreSetTabBarMinimize17(Unmanaged.passUnretained(view).toOpaque(), view.behaviorKind)
        }
    }
}

private struct EncoreSpacedLabel17: LabelStyle {
    @Environment(\.encoreIconWidth) private var width
    @Environment(\.encoreIconSpacing) private var spacing
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: spacing) {
            configuration.icon.frame(width: width).accessibilityHidden(true)
            configuration.title
        }
    }
}

extension View {
    nonisolated public func buttonSizing(_ sizing: ButtonSizing) -> some View {
        environment(\.encoreButtonSizing, sizing)
            .frame(maxWidth: sizing == .flexible ? .infinity : nil)
    }
    nonisolated public func labelReservedIconWidth(_ value: CGFloat) -> some View {
        labelStyle(EncoreSpacedLabel17()).environment(\.encoreIconWidth, value.isFinite ? max(0, value) : nil)
    }
    nonisolated public func labelIconToTitleSpacing(_ value: CGFloat) -> some View {
        labelStyle(EncoreSpacedLabel17()).environment(\.encoreIconSpacing, value.isFinite ? value : nil)
    }
    nonisolated public func listSectionIndexVisibility(_ visibility: Visibility) -> some View {
        background(EncoreListIndexProbe(hiddenIndex: visibility == .hidden).allowsHitTesting(false))
    }
    nonisolated public func sliderThumbVisibility(_ visibility: Visibility) -> some View {
        background(EncoreSliderThumbProbe(hiddenThumb: visibility == .hidden).allowsHitTesting(false))
    }
}

public struct TabBarMinimizeBehavior: Hashable, Sendable {
    fileprivate var kind: UInt8
    private init(_ kind: UInt8) { self.kind = kind }

    public static var automatic: TabBarMinimizeBehavior { TabBarMinimizeBehavior(0) }
    public static var never: TabBarMinimizeBehavior { TabBarMinimizeBehavior(1) }
    public static var onScrollDown: TabBarMinimizeBehavior { TabBarMinimizeBehavior(2) }
    public static var onScrollUp: TabBarMinimizeBehavior { TabBarMinimizeBehavior(3) }
}

public struct ScrollEdgeEffectStyle: Hashable, Sendable {
    fileprivate var kind: UInt8
    private init(_ kind: UInt8) { self.kind = kind }

    public static var automatic: ScrollEdgeEffectStyle { ScrollEdgeEffectStyle(0) }
    public static var hard: ScrollEdgeEffectStyle { ScrollEdgeEffectStyle(1) }
    public static var soft: ScrollEdgeEffectStyle { ScrollEdgeEffectStyle(2) }
}

// Render a single live SwiftUI tree. Mirroring via the local UIKit
// extension keeps controls, accessibility elements and .task modifiers
// unique. A second SwiftUI copy per side would also duplicate side effects.
private final class BackgroundHost17: UIViewController {
    let source = UIHostingController(rootView: AnyView(EmptyView()))
    let mirror = UIBackgroundExtensionView(frame: .zero)
    var enabled = true

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.clipsToBounds = false
        mirror.automaticallyPlacesContentView = false
        view.addSubview(mirror)
        addChild(source)
        source.safeAreaRegions = []
        source.view.backgroundColor = .clear
        mirror.contentView = source.view
        source.didMove(toParent: self)
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        view.setNeedsLayout()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = view.bounds
        var extended = bounds
        if enabled, let window = view.window {
            // Never sample or draw siblings. Only expand edges that actually
            // meet this window's safe area, including when rotated.
            let safe = view.convert(window.safeAreaLayoutGuide.layoutFrame, from: window)
            let page = view.convert(window.bounds, from: window)
            extended = EncoreGlassBacking.extended(bounds, safe: safe, page: page,
                                                  pixel: 1 / max(1, window.screen.scale))
        }
        if mirror.frame != extended { mirror.frame = extended }
        let placement = bounds.offsetBy(dx: -extended.minX, dy: -extended.minY)
        if source.view.frame != placement {
            source.view.frame = placement
            mirror.setNeedsLayout()
        }
    }
}

private struct BackgroundExtension17<Content: View>: UIViewControllerRepresentable {
    let content: Content
    let enabled: Bool
    nonisolated init(_ content: Content, enabled: Bool) {
        self.content = content
        self.enabled = enabled
    }

    func makeUIViewController(context: Context) -> BackgroundHost17 { BackgroundHost17() }
    func updateUIViewController(_ host: BackgroundHost17, context: Context) {
        host.enabled = enabled
        host.source.rootView = AnyView(content.environment(\.self, context.environment))
        host.view.setNeedsLayout()
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiViewController host: BackgroundHost17,
                      context: Context) -> CGSize? {
        // SwiftUI probes flexible children with infinity. UIKit layout
        // engines require finite fitting constraints.
        let fallback = UIView.layoutFittingExpandedSize
        var size = proposal.replacingUnspecifiedDimensions(by: fallback)
        if !size.width.isFinite { size.width = fallback.width }
        if !size.height.isFinite { size.height = fallback.height }
        let fitting = host.source.sizeThatFits(in: size)
        guard fitting.width.isFinite, fitting.height.isFinite else { return nil }
        return fitting
    }
}

extension View {
    nonisolated public func glassEffect(_ glass: Glass = .regular, in shape: some Shape = DefaultGlassEffectShape()) -> some View {
        modifier(EncoreGlassModifier(shape: shape, glass: glass))
    }
    nonisolated public func glassEffect(_ glass: Glass = .regular, in shape: some Shape = DefaultGlassEffectShape(), isEnabled: Bool) -> some View {
        modifier(EncoreGlassModifier(shape: shape, glass: isEnabled ? glass : .identity))
    }
    nonisolated public func glassEffectID(_ id: (some Hashable & Sendable)?, in namespace: Namespace.ID) -> some View {
        environment(\.encoreGlassID, id.map { EncoreGlassID(value: AnyHashable($0), namespace: namespace) })
    }
    // The SDK's preconcurrency entry point mangles only the Hashable constraint.
    nonisolated public func glassEffectUnion(id: (some Hashable)?, namespace: Namespace.ID) -> some View {
        environment(\.encoreGlassUnion, id.map { EncoreGlassID(value: AnyHashable($0), namespace: namespace) })
    }
    nonisolated public func glassEffectTransition(_ transition: GlassEffectTransition) -> some View {
        environment(\.encoreGlassTransition, transition)
    }
    nonisolated public func tabBarMinimizeBehavior(_ behavior: TabBarMinimizeBehavior) -> some View {
        background(EncoreTabMinimizeProbe(behaviorKind: Int(behavior.kind)).allowsHitTesting(false))
    }
    // Present the accessory in a floating glass capsule above the tab bar.
    nonisolated public func tabViewBottomAccessory<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        self.safeAreaInset(edge: .bottom, spacing: 6) {
            _VariadicView.Tree(EncoreBarItems()) { content() }
                .environment(\.encorePlacement, .expanded)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 12)
                .background { EncoreGlassSurface(shape: Capsule(), clear: false, tint: nil) }
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
        }
    }
    nonisolated public func tabViewBottomAccessory<Content: View>(
        isEnabled: Bool, @ViewBuilder content: () -> Content
    ) -> some View {
        self.safeAreaInset(edge: .bottom, spacing: 6) {
            if isEnabled {
                _VariadicView.Tree(EncoreBarItems()) { content() }
                    .environment(\.encorePlacement, .expanded)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.horizontal, 12)
                    .background { EncoreGlassSurface(shape: Capsule(), clear: false, tint: nil) }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
            }
        }
    }
    nonisolated public func scrollEdgeEffectStyle(_ style: ScrollEdgeEffectStyle?, for edges: Edge.Set) -> some View {
        modifier(EncoreScrollEdgeStyleModifier(kind: style?.kind ?? 0, edges: edges))
    }
    nonisolated public func scrollEdgeEffectHidden(_ hidden: Bool = true, for edges: Edge.Set = .all) -> some View {
        modifier(EncoreScrollEdgeHideModifier(hidden: hidden, edges: edges))
    }
    nonisolated public func backgroundExtensionEffect() -> some View {
        BackgroundExtension17(self, enabled: true)
    }
    nonisolated public func backgroundExtensionEffect(isEnabled: Bool) -> some View {
        BackgroundExtension17(self, enabled: isEnabled)
    }
    nonisolated public func safeAreaBar<Content: View>(
        edge: VerticalEdge,
        alignment: HorizontalAlignment = .center,
        spacing: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        self.safeAreaInset(edge: edge, alignment: alignment, spacing: spacing) {
            _VariadicView.Tree(EncoreBarItems()) { content() }.background(.bar)
        }
    }
    nonisolated public func safeAreaBar<Content: View>(
        edge: HorizontalEdge,
        alignment: VerticalAlignment = .center,
        spacing: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        self.safeAreaInset(edge: edge, alignment: alignment, spacing: spacing) {
            _VariadicView.Tree(EncoreBarItems(vertical: true)) { content() }
                .environment(\.encoreVerticalBarEdge, edge)
                .background(.bar)
        }
    }
    nonisolated public func navigationSubtitle(_ subtitle: Text) -> some View {
        background(EncoreNavSubtitleProbe(subtitle: subtitle).allowsHitTesting(false))
    }
    nonisolated public func navigationSubtitle(_ subtitleKey: LocalizedStringKey) -> some View {
        background(EncoreNavSubtitleProbe(subtitle: Text(subtitleKey)).allowsHitTesting(false))
    }
    nonisolated public func navigationSubtitle(_ subtitle: LocalizedStringResource) -> some View {
        background(EncoreNavSubtitleProbe(subtitle: Text(subtitle)).allowsHitTesting(false))
    }
    nonisolated public func navigationSubtitle<S: StringProtocol>(_ subtitle: S) -> some View {
        background(EncoreNavSubtitleProbe(subtitle: Text(verbatim: String(subtitle))).allowsHitTesting(false))
    }
}

// Keep styled and interpolated Text intact, including app localization.
// The stack owns the title label, the probe owns its subtitle renderer.
@_silgen_name("encoreNavCaption17")
private func encoreNavCaption17(_ item: UnsafeMutableRawPointer, _ view: UnsafeMutableRawPointer, _ attach: Bool)

private final class EncoreNavSubtitleView: UIView {
    var host: UIHostingController<AnyView>?
    private weak var appliedItem: UINavigationItem?

    private func send(_ attach: Bool, to item: UINavigationItem) {
        guard let caption = host?.view else { return }
        encoreNavCaption17(Unmanaged.passUnretained(item).toOpaque(),
                           Unmanaged.passUnretained(caption).toOpaque(),attach)
    }

    func detach() {
        if let item = appliedItem { send(false,to:item) }
        appliedItem = nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            DispatchQueue.main.async { [weak self] in self?.apply() }
        } else { detach() }
    }

    func apply() {
        guard window != nil else { return }
        var responder: UIResponder? = next
        var fallback: UINavigationItem?
        while let current = responder {
            if let vc = current as? UIViewController {
                if fallback == nil { fallback = vc.navigationItem }
                if let nav = vc.navigationController, nav.viewControllers.contains(vc) {
                    fallback = vc.navigationItem
                    break
                }
            }
            responder = current.next
        }
        if appliedItem !== fallback { detach() }
        if let item = fallback {
            send(true,to:item)
            appliedItem = item
        }
    }
}

private struct EncoreNavSubtitleProbe: UIViewRepresentable {
    let subtitle: Text
    nonisolated init(subtitle: Text) { self.subtitle = subtitle }
    func makeUIView(context: Context) -> EncoreNavSubtitleView {
        let view = EncoreNavSubtitleView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }
    func updateUIView(_ view: EncoreNavSubtitleView, context: Context) {
        let content = AnyView(subtitle.font(.caption).foregroundStyle(.secondary)
            .lineLimit(1).environment(\.locale,context.environment.locale)
            .environment(\.dynamicTypeSize,context.environment.dynamicTypeSize))
        if let host = view.host { host.rootView = content }
        else {
            let host = UIHostingController(rootView: content)
            host.sizingOptions = .intrinsicContentSize
            host.view.backgroundColor = .clear
            host.view.isUserInteractionEnabled = false
            view.host = host
        }
        DispatchQueue.main.async { [weak view] in view?.apply() }
    }
    static func dismantleUIView(_ view: EncoreNavSubtitleView, coordinator: ()) { view.detach() }
}

public struct SpacerSizing: Equatable, Hashable, Sendable {
    private var kind: UInt8
    private init(_ kind: UInt8) { self.kind = kind }

    public static var fixed: SpacerSizing { SpacerSizing(0) }
    public static var flexible: SpacerSizing { SpacerSizing(1) }
}

public struct ToolbarSpacer: ToolbarContent, CustomizableToolbarContent {
    private var sizing: SpacerSizing
    private var placement: ToolbarItemPlacement

    nonisolated public init(_ sizing: SpacerSizing = .flexible, placement: ToolbarItemPlacement = .automatic) {
        self.sizing = sizing
        self.placement = placement
    }

    @ToolbarContentBuilder public var body: some CustomizableToolbarContent {
        ToolbarItem(id: "encore.spacer.\(placement).\(sizing == .fixed ? "fixed" : "flexible")", placement: placement) {
            EncoreToolbarGap(fixed: sizing == .fixed)
        }
    }
}

// SwiftUI 17 has no public modifier for the shared background. Unwrap only
// direct items with a known placement and one content view. Keep opaque
// items, custom identifiers and menu configurations intact when uncertain.
// Mark only this item's hosting subtree. A reused UIBarButtonItem must not
// inherit a previous SwiftUI row's visibility setting.
@objc(EncoreExplicitBarSurface17)
private final class ExplicitBarSurface17: UIView {
    var lastScheme: ColorScheme?
    var lastSize: DynamicTypeSize?
    override func willMove(toSuperview newSuperview: UIView?) {
        invalidateBar()
        super.willMove(toSuperview: newSuperview)
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        invalidateBar()
    }
    fileprivate func invalidateBar() {
        var parent = superview
        while let view = parent {
            if view is UINavigationBar || view is UIToolbar { view.setNeedsLayout(); return }
            parent = view.superview
        }
    }
}

private struct ExplicitBarProbe17: UIViewRepresentable {
    func makeUIView(context: Context) -> ExplicitBarSurface17 {
        let marker = ExplicitBarSurface17()
        marker.isUserInteractionEnabled = false
        marker.accessibilityElementsHidden = true
        return marker
    }
    func updateUIView(_ view: ExplicitBarSurface17, context: Context) {
        // A toolbar item may be reused without moving to another window.
        let scheme = context.environment.colorScheme
        let size = context.environment.dynamicTypeSize
        if view.lastScheme != scheme || view.lastSize != size {
            view.lastScheme = scheme
            view.lastSize = size
            view.invalidateBar()
        }
    }
}

// px86 0.6.12 toolbar values. Keep all the cases and hash witnesses even
// when a 17.0 navigation bar cannot move individual items to an inspector.
public struct ToolbarItemAxisBehavior: Hashable, Sendable {
    fileprivate let value: UInt8
    public static var automatic: Self { Self(value: 0) }
    public static var horizontalOnly: Self { Self(value: 1) }
    public static var verticalPreferred: Self { Self(value: 2) }
}

public struct ToolbarItemVisibilityPriority: Hashable, Sendable {
    fileprivate let value: UInt8
    public static var `default`: Self { Self(value: 0) }
    public static var high: Self { Self(value: 1) }
    public static var low: Self { Self(value: 2) }
    fileprivate var layout: Double { value == 1 ? 1 : (value == 2 ? -1 : 0) }
}

private enum VerticalBarEdge17: EnvironmentKey {
    static let defaultValue: HorizontalEdge? = nil
}
extension EnvironmentValues {
    fileprivate var encoreVerticalBarEdge: HorizontalEdge? {
        get { self[VerticalBarEdge17.self] }
        set { self[VerticalBarEdge17.self] = newValue }
    }
    public var toolbarVerticalEdge: HorizontalEdge? { encoreVerticalBarEdge }
}

// Flatten only our own modifiers. Applying sharedBackgroundVisibility,
// axisBehavior and visibilityPriority in any order must not lose the item.
private struct BarHints17 {
    var visibility: Visibility?
    var axis: ToolbarItemAxisBehavior?
    var priority: ToolbarItemVisibilityPriority?
}
@MainActor private protocol BarWrapper17 {
    var wrappedItem: Any { get }
    var hints: BarHints17 { get }
}

private struct BarRow17<Content: View>: View {
    let content: Content
    let hints: BarHints17
    @Environment(\.encoreVerticalBarEdge) private var edge

    init(_ content: Content, hints: BarHints17) { self.content = content; self.hints = hints }

    @ViewBuilder private var row: some View {
        let horizontal = _VariadicView.Tree(EncoreBarItems()) { content }
        let vertical = _VariadicView.Tree(EncoreBarItems(vertical: true)) { content }
        if hints.axis == .horizontalOnly {
            horizontal
        } else if hints.axis == .verticalPreferred {
            // On a compact horizontal bar, prefer the row to clipping actions.
            ViewThatFits(in: .vertical) {
                vertical.fixedSize(horizontal: false, vertical: true)
                horizontal
            }
        } else if edge != nil {
            vertical
        } else {
            horizontal
        }
    }

    var body: some View {
        Group {
            if hints.visibility == .visible {
                row.padding(.horizontal, 10).frame(minHeight: 36)
                    .background { EncoreGlassSurface(shape: Capsule(), clear: false, tint: nil) }
            } else {
                row
            }
        }
        .background {
            if let visibility = hints.visibility, visibility != .automatic {
                ExplicitBarProbe17().allowsHitTesting(false)
            }
        }
        .layoutPriority(hints.priority?.layout ?? 0)
    }
}

private struct EncoreBarItem {
    let placement: ToolbarItemPlacement
    let id: String?
    let view: AnyView

    @MainActor private static func row<V: View>(_ content: V, hints: BarHints17) -> AnyView {
        AnyView(BarRow17(content, hints: hints))
    }

    @MainActor init?(_ wrapper: any BarWrapper17) {
        var hints = wrapper.hints
        var source = wrapper.wrappedItem
        while let next = source as? any BarWrapper17 {
            hints.visibility = hints.visibility ?? next.hints.visibility
            hints.axis = hints.axis ?? next.hints.axis
            hints.priority = hints.priority ?? next.hints.priority
            source = next.wrappedItem
        }
        let name = String(describing: type(of: source))
        guard name.hasPrefix("ToolbarItem<") || name.hasPrefix("ToolbarItemGroup<") else { return nil }
        let fields = Array(Mirror(reflecting: source).children)
        let views = fields.compactMap { $0.value as? any View }
        guard views.count == 1, let content = views.first,
              let p = fields.compactMap({ $0.value as? ToolbarItemPlacement }).first else { return nil }
        placement = p
        id = fields.compactMap { $0.value as? String }.first
        view = Self.row(content, hints: hints)
    }
}

private struct EncoreBarContent<Base: ToolbarContent>: ToolbarContent, BarWrapper17 {
    let base: Base
    let hints: BarHints17
    var wrappedItem: Any { base }
    nonisolated init(_ base: Base, _ hints: BarHints17) { self.base = base; self.hints = hints }
    @ToolbarContentBuilder var body: some ToolbarContent {
        let item = EncoreBarItem(self)
        if let item { ToolbarItem(placement: item.placement) { item.view } }
        if item == nil { base }
    }
}
private struct EncoreCustomBarContent<Base: CustomizableToolbarContent>: CustomizableToolbarContent, BarWrapper17 {
    let base: Base
    let hints: BarHints17
    var wrappedItem: Any { base }
    nonisolated init(_ base: Base, _ hints: BarHints17) { self.base = base; self.hints = hints }
    @ToolbarContentBuilder var body: some CustomizableToolbarContent {
        let item = EncoreBarItem(self)
        if let item, let id = item.id { ToolbarItem(id: id, placement: item.placement) { item.view } }
        if item?.id == nil { base }
    }
}

extension ToolbarContent {
    nonisolated public func sharedBackgroundVisibility(_ visibility: Visibility) -> some ToolbarContent {
        EncoreBarContent(self, BarHints17(visibility: visibility))
    }
    nonisolated public func axisBehavior(_ behavior: ToolbarItemAxisBehavior) -> some ToolbarContent {
        EncoreBarContent(self, BarHints17(axis: behavior))
    }
    nonisolated public func visibilityPriority(_ priority: ToolbarItemVisibilityPriority) -> some ToolbarContent {
        EncoreBarContent(self, BarHints17(priority: priority))
    }
}

extension CustomizableToolbarContent {
    nonisolated public func sharedBackgroundVisibility(_ visibility: Visibility) -> some CustomizableToolbarContent {
        EncoreCustomBarContent(self, BarHints17(visibility: visibility))
    }
    nonisolated public func axisBehavior(_ behavior: ToolbarItemAxisBehavior) -> some CustomizableToolbarContent {
        EncoreCustomBarContent(self, BarHints17(axis: behavior))
    }
    nonisolated public func visibilityPriority(_ priority: ToolbarItemVisibilityPriority) -> some CustomizableToolbarContent {
        EncoreCustomBarContent(self, BarHints17(priority: priority))
    }
}

extension ButtonRole {
    // Upstream's two markers distinguish new roles on the iOS 17 one-byte
    // layout. Keep the actual cancel and destructive values reserved.
    fileprivate static func encoreRole(_ marker: UInt8) -> ButtonRole {
        guard MemoryLayout<ButtonRole>.size == 1 else { return .cancel }
        return unsafeBitCast(marker, to: ButtonRole.self)
    }
    public static var close: ButtonRole { encoreRole(102) }
    public static var confirm: ButtonRole { encoreRole(101) }
}

public struct DefaultButtonLabel: View {
    private var role: ButtonRole
    fileprivate init(role: ButtonRole) { self.role = role }

    @Environment(\.encoreIconWidth) private var width
    @Environment(\.encoreIconSpacing) private var spacing

    public var body: some View {
        let words: (String, String) = role == .destructive ? ("Delete", "trash")
            : role == .cancel ? ("Cancel", "xmark")
            : role == ButtonRole.encoreRole(101) ? ("Done", "checkmark") : ("Close", "xmark")
        let title = Bundle(for: UIView.self).localizedString(forKey: words.0, value: words.0, table: nil)
        if width != nil || spacing != nil {
            HStack(spacing: spacing) {
                Image(systemName: words.1).frame(width: width.map { max(0, $0) }).accessibilityHidden(true)
                Text(title)
            }
        } else {
            Label(title, systemImage: words.1)
        }
    }
}

extension Button where Label == DefaultButtonLabel {
    public init(role: ButtonRole, action: @escaping () -> Void) {
        let native = role == .destructive || role == .cancel ? role : nil
        self.init(role: native, action: action, label: { DefaultButtonLabel(role: role) })
    }
}
