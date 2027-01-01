// ScrollPosition, ScrollTarget and custom ScrollTargetBehavior conformances on iOS 16.
// Programmatic scrolling drives the backing UIScrollView. Where the user scrolls to is followed by ../../subviews/ScrollTargets.swift,
// which also asks a custom behaviour where a drag should end.
import SwiftUI
import UIKit

@available(iOS 17.0, *)
public struct ScrollPosition: Equatable, @unchecked Sendable {
    var edgeValue: Edge?
    var pointValue: CGPoint?
    var xValue: CGFloat?
    var yValue: CGFloat?
    var identifier: (any Hashable & Sendable)?      // reached through a ScrollViewReader
    var idAnchor: UnitPoint?
    var request: UInt
    var idType: (any Hashable.Type)?
    var byUser = false

    public init<ID: Hashable & Sendable>(idType: ID.Type = Never.self, edge: Edge) {
        edgeValue = edge
        pointValue = nil
        request = 0
        self.idType = idType
    }

    public init<ID: Hashable & Sendable>(idType: ID.Type = Never.self) { request = 0; self.idType = idType }

    public var viewID: (any Hashable & Sendable)? { identifier }
    public func viewID<T: Hashable & Sendable>(type: T.Type) -> T? { identifier as? T }
    public mutating func scrollTo<ID: Hashable & Sendable>(id: ID, anchor: UnitPoint? = nil) {
        self = Self(request: request &+ 1, idType: ID.self)
        identifier = id
        idAnchor = anchor
    }
    public init<ID: Hashable & Sendable>(idType: ID.Type = Never.self, x: CGFloat, y: CGFloat) { request = 0; pointValue = CGPoint(x: x, y: y); self.idType = idType }
    public init<ID: Hashable & Sendable>(idType: ID.Type = Never.self, point: CGPoint) { request = 0; pointValue = point; self.idType = idType }
    public init<ID: Hashable & Sendable>(idType: ID.Type = Never.self, x: CGFloat) { request = 0; xValue = x; self.idType = idType }
    public init<ID: Hashable & Sendable>(idType: ID.Type = Never.self, y: CGFloat) { request = 0; yValue = y; self.idType = idType }
    public init<ID: Hashable & Sendable>(id: ID, anchor: UnitPoint? = nil) { request = 0; identifier = id; idAnchor = anchor; idType = ID.self }
    public mutating func scrollTo(x: CGFloat, y: CGFloat) { scrollTo(point: CGPoint(x: x, y: y)) }
    public mutating func scrollTo(x: CGFloat) {
        self = Self(request: request &+ 1, idType: idType)
        xValue = x
    }
    public var x: CGFloat? { xValue ?? pointValue?.x }
    public var y: CGFloat? { yValue ?? pointValue?.y }
    public var isPositionedByUser: Bool { get { byUser } set { byUser = newValue } }
    mutating func beganDragging() {
        (edgeValue, pointValue, xValue, yValue, idAnchor) = (nil, nil, nil, nil, nil)
        byUser = true
    }
    /// The user has scrolled to a target: no longer where the app asked for, and nothing to scroll to.
    mutating func followed(_ id: AnyHashable) {
        guard let base = id.base as? any Hashable else { return }
        identifier = unsafeBitCast(base, to: (any Hashable & Sendable).self)        // Sendable leaves nothing at run time
        beganDragging()
    }
    public mutating func scrollTo(point: CGPoint) {
        self = Self(request: request &+ 1, idType: idType)
        pointValue = point
    }
    public mutating func scrollTo(y: CGFloat) {
        self = Self(request: request &+ 1, idType: idType)
        yValue = y
    }
    private init(request: UInt, idType: (any Hashable.Type)?) { self.request = request; self.idType = idType }

    public var edge: Edge? { edgeValue }
    public var point: CGPoint? { pointValue }

    public mutating func scrollTo(edge: Edge) {
        self = Self(request: request &+ 1, idType: idType)
        edgeValue = edge
    }

    public static func == (lhs: ScrollPosition, rhs: ScrollPosition) -> Bool {
        lhs.edgeValue == rhs.edgeValue && lhs.pointValue == rhs.pointValue
            && lhs.xValue == rhs.xValue && lhs.yValue == rhs.yValue
            && lhs.idAnchor == rhs.idAnchor
            && lhs.request == rhs.request && lhs.byUser == rhs.byUser
            && lhs.identifier.map { AnyHashable($0) } == rhs.identifier.map { AnyHashable($0) }
    }
}

@available(iOS 17.0, *)
public struct ScrollTarget {
    public var rect: CGRect
    public var anchor: UnitPoint?
}

@available(iOS 17.0, *)
@dynamicMemberLookup
public struct ScrollTargetBehaviorContext {
    public subscript<T>(dynamicMember keyPath: KeyPath<EnvironmentValues, T>) -> T { EnvironmentValues()[keyPath: keyPath] }
    public var originalTarget: ScrollTarget
    public var velocity: CGVector
    public var contentSize: CGSize
    public var containerSize: CGSize
    public var axes: Axis.Set
}

@available(iOS 17.0, *)
public struct _ScrollTargetBehaviorEnvironmentContext {}

@available(iOS 17.0, *)
public protocol ScrollTargetBehavior {
    func updateTarget(_ target: inout ScrollTarget, context: ScrollTargetBehaviorContext)
    @available(iOS 18.4, *) func properties(context: PropertiesContext) -> Properties
    typealias TargetContext = ScrollTargetBehaviorContext
    @available(iOS 18.4, *) typealias Properties = ScrollTargetBehaviorProperties
    @available(iOS 18.4, *) typealias PropertiesContext = ScrollTargetBehaviorPropertiesContext
    static func _makeInputs(_ behavior: _GraphValue<Self>, inputs: inout _ViewInputs)
    func _updateEnvironment(_ env: inout EnvironmentValues, context: _ScrollTargetBehaviorEnvironmentContext)
}

@available(iOS 18.4, *)
public struct ScrollTargetBehaviorProperties: Equatable, Sendable {
    public var limitsScrolls = true
    public init() {}
}
@available(iOS 18.4, *)
public struct ScrollTargetBehaviorPropertiesContext {
    public var environment: EnvironmentValues
    public var axes: Axis.Set
}
@available(iOS 18.4, *)
extension ScrollTargetBehavior { public func properties(context: PropertiesContext) -> Properties { Properties() } }

@available(iOS 17.0, *)
public struct PagingScrollTargetBehavior: ScrollTargetBehavior {
    public init() {}
    public func updateTarget(_ target: inout ScrollTarget, context: ScrollTargetBehaviorContext) {
        let page = context.containerSize
        if context.axes.contains(.horizontal), page.width > 0 { target.rect.origin.x = (target.rect.minX / page.width).rounded() * page.width }
        if context.axes.contains(.vertical), page.height > 0 { target.rect.origin.y = (target.rect.minY / page.height).rounded() * page.height }
    }
}
@available(iOS 17.0, *)
public struct ViewAlignedScrollTargetBehavior: ScrollTargetBehavior {
    public struct LimitBehavior {
        let snap: Int       // encore_scroll_behavior
        public static var automatic: Self { Self(snap: 0) }
        public static var always: Self { Self(snap: 0) }
        public static var alwaysByFew: Self { Self(snap: 0) }
        public static var alwaysByOne: Self { Self(snap: 1) }
        public static var never: Self { Self(snap: 2) }
    }
    let limit: LimitBehavior
    public init(limitBehavior: LimitBehavior = .automatic) { limit = limitBehavior }
    /// Where the views are is known to the scroll view only.
    public func updateTarget(_ target: inout ScrollTarget, context: ScrollTargetBehaviorContext) {}
}
@_silgen_name("encore_scroll_behavior")
@MainActor private func scrollBehavior(_ content: AnyView, _ paging: Bool, _ snap: Int, _ custom: Any?) -> AnyView
@available(iOS 17.0, *)
extension View {
    @MainActor public func scrollTargetBehavior(_ behavior: some EncoreSwiftUIMissing::ScrollTargetBehavior) -> some View {
        let base: any EncoreSwiftUIMissing::ScrollTargetBehavior = (behavior as? EncoreSwiftUIMissing::AnyScrollTargetBehavior)?.base ?? behavior
        let aligned = base as? EncoreSwiftUIMissing::ViewAlignedScrollTargetBehavior, pages = base is EncoreSwiftUIMissing::PagingScrollTargetBehavior
        return scrollBehavior(AnyView(self), pages, aligned?.limit.snap ?? -1, aligned == nil && !pages ? base : nil)
    }
}

@available(iOS 17.0, *)
extension ScrollTargetBehavior {
    public static func _makeInputs(_ behavior: _GraphValue<Self>, inputs: inout _ViewInputs) {}
    public func _updateEnvironment(_ env: inout EnvironmentValues, context: _ScrollTargetBehaviorEnvironmentContext) {}
}

@available(iOS 17.0, *)
private final class EncorePositionView: UIView {
    var position: ScrollPosition?
    private var waiting: NSKeyValueObservation?
    private var applied: ScrollPosition?
    var dragged: (() -> Void)?
    private weak var observed: UIScrollView? {
        didSet {
            guard oldValue !== observed else { return }
            oldValue?.panGestureRecognizer.removeTarget(self, action: #selector(didPan(_:)))
            observed?.panGestureRecognizer.addTarget(self, action: #selector(didPan(_:)))
            applied = nil
            waiting = nil
        }
    }
    @objc private func didPan(_ gesture: UIPanGestureRecognizer) {
        guard gesture.state == .began else { return }
        waiting = nil
        position?.beganDragging()
        dragged?()
    }

    func apply(_ next: ScrollPosition, animated: Bool) {
        if position != next { waiting = nil }
        position = next
        DispatchQueue.main.async { [weak self] in self?.scroll(animated: animated) }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        observed = nil
        waiting = nil
        if window != nil { DispatchQueue.main.async { [weak self] in self?.scroll(animated: false) } }
    }

    // The modifier sits behind the scroll view it describes: take the nearest one that overlaps.
    private func findScrollView() -> UIScrollView? {
        let region = convert(bounds, to: nil)
        var node: UIView? = superview
        while let view = node {
            if let scroll = view as? UIScrollView { return scroll }
            var queue = view.subviews
            var best: (UIScrollView, CGFloat)?
            while !queue.isEmpty {
                let child = queue.removeFirst()
                if let scroll = child as? UIScrollView, !(child is UITextView) {
                    let overlap = region.intersection(scroll.convert(scroll.bounds, to: nil))
                    let area = overlap.width * overlap.height
                    if area > (best?.1 ?? 0) { best = (scroll, area) }
                } else {
                    queue.append(contentsOf: child.subviews)
                }
            }
            if let best { return best.0 }
            node = view.superview
        }
        return nil
    }

    private func scroll(animated: Bool) {
        guard window != nil, let position else { return }
        if observed?.window !== window || position != applied { observed = findScrollView() }
        guard position != applied, !position.byUser, let scroll = observed else { return }
        if scroll.contentSize == .zero && position.identifier == nil {
            // Empty lists can remain empty indefinitely. Observe only while
            // a request is outstanding instead of polling the main queue.
            if waiting == nil {
                waiting = scroll.observe(\.contentSize, options: [.new]) { [weak self] _, change in
                    guard let size = change.newValue, size != .zero else { return }
                    DispatchQueue.main.async { self?.scroll(animated: animated) }
                }
            }
            return
        }
        waiting = nil
        let first = applied == nil
        applied = position
        let inset = scroll.adjustedContentInset
        var offset = scroll.contentOffset
        let low = CGPoint(x: -inset.left, y: -inset.top)
        let high = CGPoint(x: max(low.x, scroll.contentSize.width - scroll.bounds.width + inset.right),
                           y: max(low.y, scroll.contentSize.height - scroll.bounds.height + inset.bottom))
        let rtl = scroll.effectiveUserInterfaceLayoutDirection == .rightToLeft
        if let point = position.pointValue {
            offset = CGPoint(x: min(max(point.x, low.x), high.x), y: min(max(point.y, low.y), high.y))
        } else if position.identifier != nil {
            return
        } else if let y = position.yValue {
            offset.y = min(max(y, low.y), high.y)
        } else if let x = position.xValue {
            offset.x = min(max(x, low.x), high.x)
        } else if let edge = position.edgeValue {
            switch edge {
            case .top: offset.y = low.y
            case .bottom: offset.y = high.y
            case .leading: offset.x = rtl ? high.x : low.x
            case .trailing: offset.x = rtl ? low.x : high.x
            }
        }
        guard offset.x.isFinite, offset.y.isFinite, scroll.contentOffset != offset else { return }
        scroll.setContentOffset(offset, animated: animated && !first)
    }
}

@available(iOS 17.0, *)
private struct EncorePositionProbe: UIViewRepresentable {
    let position: ScrollPosition
    let dragged: () -> Void
    func makeUIView(context: Context) -> EncorePositionView {
        let view = EncorePositionView()
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: EncorePositionView, context: Context) {
        view.dragged = dragged
        view.apply(position, animated: context.transaction.animation != nil && !context.transaction.disablesAnimations && !UIAccessibility.isReduceMotionEnabled)
    }
}

// ../../subviews/ScrollTargets.swift
@_silgen_name("encore_follow_targets")
@MainActor private func followTargets(_ content: AnyView, _ type: any Hashable.Type, _ anchor: UnitPoint?, _ report: @escaping (AnyHashable, Bool) -> Void) -> AnyView
@_silgen_name("encore_watch_targets")
@MainActor private func watchTargets(_ content: AnyView, _ type: any Hashable.Type, _ threshold: Double, _ report: @escaping ([AnyHashable]) -> Void) -> AnyView

#if ENCORE_IOS17 || ENCORE_IOS26
@_silgen_name("encore_watch_layout_targets")
@MainActor private func watchLayoutTargets<Source: View, ID: Hashable>(_ source: Source, _ type: ID.Type, _ threshold: Double,
                                                                       _ report: @escaping ([AnyHashable]) -> Void) -> AnyView
#endif

private struct EncoreSeenTargets<Source: View, ID: Hashable>: View {
    let source: Source
    let threshold: Double, action: ([ID]) -> Void
    final class Last { var ids: [AnyHashable]? }
    let last = State(initialValue: Last())
    var body: some View {
        let last = last.wrappedValue
        let callback: ([AnyHashable]) -> Void = { ids in
            if last.ids != ids { last.ids = ids; action(ids.compactMap { $0.base as? ID }) }
        }
        #if ENCORE_IOS17 || ENCORE_IOS26
        return watchLayoutTargets(source, ID.self, threshold, callback)
        #else
        return watchTargets(AnyView(source), ID.self, threshold, callback)
        #endif
    }
}

/// Where a behaviour of the app's own wants a drag to end.
@available(iOS 17.0, *)
@_silgen_name("encore_custom_target")
public func encoreCustomTarget(_ behavior: Any, _ proposed: CGRect, _ original: CGRect, _ velocity: CGVector, _ contentSize: CGSize, _ containerSize: CGSize, _ axes: Axis.Set) -> CGRect {
    guard let behavior = behavior as? any EncoreSwiftUIMissing::ScrollTargetBehavior else { return proposed }
    var target = ScrollTarget(rect: proposed, anchor: nil)
    behavior.updateTarget(&target, context: ScrollTargetBehaviorContext(originalTarget: ScrollTarget(rect: original, anchor: nil), velocity: velocity, contentSize: contentSize,
                                                                         containerSize: containerSize, axes: axes))
    return target.rect
}

@available(iOS 17.0, *)
private struct EncorePositionModifier: ViewModifier {
    let source: Binding<ScrollPosition>     // a property, so that SwiftUI sees the app change it
    let anchor: UnitPoint?
    private var position: ScrollPosition { source.wrappedValue }
    init(source: Binding<ScrollPosition>, anchor: UnitPoint?) {
        self.source = source
        self.anchor = anchor
    }
    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            follow(AnyView(content.background(EncorePositionProbe(position: position) {
                if !position.byUser { source.wrappedValue.beganDragging() }
            })))
                .onAppear { go(proxy) }
                .onChange(of: position) { _ in go(proxy) }
        }
    }
    private func follow(_ content: AnyView) -> AnyView {
        guard let type = position.idType, type != Never.self else { return content }
        return followTargets(content, type, anchor) { id, byUser in
            // Native 17 also reports IDs while settling programmatic scrolls.
            // Only the passive UIKit pan observation transfers ownership.
            #if ENCORE_IOS17 || ENCORE_IOS26
            guard position.byUser else { return }
            #endif
            if byUser, position.identifier.map({ AnyHashable($0) }) != id { source.wrappedValue.followed(id) }
        }
    }
    private func go(_ proxy: ScrollViewProxy) {
        guard let id = position.identifier, !position.byUser else { return }
        func open<ID: Hashable>(_ id: ID) { proxy.scrollTo(id, anchor: position.idAnchor ?? anchor) }
        open(id)
    }
}

extension View {
    @available(iOS 18.0, *)
    public func onScrollTargetVisibilityChange<ID: Hashable>(idType: ID.Type, threshold: Double = 0.5,
                                                             _ action: @escaping ([ID]) -> Void) -> some View {
        EncoreSeenTargets(source: self, threshold: threshold, action: action)
    }

    @available(iOS 17.0, *)
    public func scrollPosition(_ position: Binding<ScrollPosition>, anchor: UnitPoint? = nil) -> some View {
        modifier(EncorePositionModifier(source: position, anchor: anchor))
    }
}

@available(iOS 17.0, *)
@frozen public struct AnyScrollTargetBehavior: ScrollTargetBehavior {
    public var base: any ScrollTargetBehavior
    public init(_ base: some ScrollTargetBehavior) { self.base = base }
    public func updateTarget(_ target: inout ScrollTarget, context: ScrollTargetBehaviorContext) { base.updateTarget(&target, context: context) }
}

@available(iOS 17.0, *)
public struct ScrollContentOffsetAdjustmentBehavior {
    let isDisabled: Bool
    public static var automatic: Self { Self(isDisabled: false) }
    public static var disabled: Self { Self(isDisabled: true) }
}
@available(iOS 17.0, *)
extension Transaction {
    #if ENCORE_IOS17 || ENCORE_IOS26
    private enum PreserveVelocity17: SwiftUI.TransactionKey { static let defaultValue = false }
    private enum OffsetAdjustment17: SwiftUI.TransactionKey {
        static let defaultValue = EncoreSwiftUIMissing::ScrollContentOffsetAdjustmentBehavior.automatic
    }
    public var scrollPositionUpdatePreservesVelocity: Bool {
        get { self[PreserveVelocity17.self] }
        set { self[PreserveVelocity17.self] = newValue }
    }
    public var scrollContentOffsetAdjustmentBehavior: EncoreSwiftUIMissing::ScrollContentOffsetAdjustmentBehavior {
        get { self[OffsetAdjustment17.self] }
        set { self[OffsetAdjustment17.self] = newValue }
    }
    #else
    public var scrollTargetAnchor: UnitPoint? { get { nil } set {} }
    public var scrollPositionUpdatePreservesVelocity: Bool { get { false } set {} }
    public var scrollContentOffsetAdjustmentBehavior: EncoreSwiftUIMissing::ScrollContentOffsetAdjustmentBehavior {
        get { .automatic } set {}
    }
    #endif
}

// ScrollGeometry's public memberwise initializer. The type lives in shims/subviews/ScrollGeometry.swift and is
// resilient, so clients take it indirectly: this struct repeats its stored properties in order.
public struct EncoreScrollGeometryStorage {
    let contentOffset: CGPoint
    let contentSize: CGSize
    let insets: EdgeInsets
    let containerSize: CGSize
}

@_silgen_name("$s7SwiftUI14ScrollGeometryV13contentOffset0E4Size0E6Insets09containerG0ACSo7CGPointV_So6CGSizeVAA04EdgeH0VAKtcfC")
public func encoreScrollGeometryMake(_ contentOffset: CGPoint, _ contentSize: CGSize, _ contentInsets: EdgeInsets,
                                     _ containerSize: CGSize) -> EncoreScrollGeometryStorage {
    EncoreScrollGeometryStorage(contentOffset: contentOffset, contentSize: contentSize, insets: contentInsets,
                                containerSize: containerSize)
}
