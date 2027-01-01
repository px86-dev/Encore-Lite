import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

// Signed offset change in points/second. A finger moving up moves the
// viewport down the content. For programmatic motion use presentation
// offsets, which change even if the model layer jumps to the destination.
struct ScrollMotion17 {
    private var last: (offset: CGPoint, time: TimeInterval)?
    private var previous: (speed: CGPoint, time: TimeInterval)?

    mutating func sample(_ offset: CGPoint, at time: TimeInterval, finger: CGPoint?, idle: Bool) -> CGPoint? {
        if idle {
            last = nil
            previous = nil
            return nil
        }
        guard offset.x.isFinite, offset.y.isFinite, time.isFinite else { return nil }
        defer { last = (offset, time) }
        if let finger, finger.x.isFinite, finger.y.isFinite, (finger.x != 0 || finger.y != 0) {
            let speed = CGPoint(x: -finger.x, y: -finger.y)
            previous = (speed, time)
            return speed
        }
        // Layout and gesture KVO may arrive together in one frame. Avoid
        // deriving an enormous speed from two nearly simultaneous samples.
        if let last, time - last.time >= 0.001, time - last.time < 0.25, (offset.x != last.offset.x || offset.y != last.offset.y) {
            let dt = CGFloat(time - last.time)
            let speed = CGPoint(x: (offset.x - last.offset.x) / dt, y: (offset.y - last.offset.y) / dt)
            if speed.x.isFinite && speed.y.isFinite { previous = (speed, time) }
        }
        guard let previous, time >= previous.time, time - previous.time < 0.25 else { return nil }
        return previous.speed
    }
}

#if !ENCORE_SCROLL_MATH_TEST
import SwiftUI
import UIKit

// SwiftUI 18 exposes the scroll view's geometry as a value. Non-frozen
// layout lets the client obtain the size and alignment from this module.
public struct ScrollGeometry: Equatable, CustomDebugStringConvertible {
    public var contentOffset: CGPoint
    public var contentSize: CGSize
    private var insets: EdgeInsets
    public var containerSize: CGSize
    public var contentInsets: EdgeInsets {
        @_silgen_name("$s7SwiftUI14ScrollGeometryV13contentInsetsAA04EdgeF0Vvg")
        get { insets }
        set { insets = newValue }
    }
    public var visibleRect: CGRect {
        CGRect(origin: contentOffset, size: containerSize).intersection(CGRect(origin: .zero, size: contentSize))
    }
    public var bounds: CGRect { CGRect(origin: contentOffset, size: containerSize) }
    public init(contentOffset: CGPoint, contentSize: CGSize, contentInsets: EdgeInsets, containerSize: CGSize) {
        (self.contentOffset, self.contentSize, insets, self.containerSize) = (contentOffset, contentSize, contentInsets, containerSize)
    }
    public var debugDescription: String { "ScrollGeometry(contentOffset: \(contentOffset), contentSize: \(contentSize), contentInsets: \(insets), containerSize: \(containerSize))" }
    @MainActor init(_ scroll: UIScrollView) {
        let inset = scroll.adjustedContentInset
        contentOffset = scroll.contentOffset
        containerSize = scroll.bounds.size
        contentSize = scroll.contentSize
        let rtl = scroll.effectiveUserInterfaceLayoutDirection == .rightToLeft
        insets = EdgeInsets(top: inset.top, leading: rtl ? inset.right : inset.left,
                            bottom: inset.bottom, trailing: rtl ? inset.left : inset.right)
    }
}

@frozen public enum ScrollPhase: Equatable, CustomDebugStringConvertible {
    public var debugDescription: String {
        switch self {
        case .idle: return "ScrollPhase.idle"
        case .tracking: return "ScrollPhase.tracking"
        case .interacting: return "ScrollPhase.interacting"
        case .decelerating: return "ScrollPhase.decelerating"
        case .animating: return "ScrollPhase.animating"
        }
    }
    case idle, tracking, interacting, decelerating, animating
    public var isScrolling: Bool {
        @_silgen_name("$s7SwiftUI11ScrollPhaseO11isScrollingSbvg")
        get { self != .idle }
    }
    public static func ==(lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle), (.tracking, .tracking), (.interacting, .interacting),
             (.decelerating, .decelerating), (.animating, .animating): return true
        default: return false
        }
    }
}
public struct ScrollPhaseChangeContext {
    public let geometry: ScrollGeometry
    public var velocity: CGVector? = nil
}

// A passive background probe observes only scroll geometry. It never replaces
// the scroll view's delegate or takes part in hit testing.
final class ScrollProbe: UIView {
    var watchesPhase = false
    weak var scroll: UIScrollView? {
        didSet {
            guard watchesPhase, oldValue !== scroll else { return }
            oldValue?.panGestureRecognizer.removeTarget(self, action: #selector(panChanged))
            scroll?.panGestureRecognizer.addTarget(self, action: #selector(panChanged))
        }
    }
    @objc private func panChanged() { requestSample() }
    var handle: ((UIScrollView) -> Void)?
    private var observations: [NSKeyValueObservation] = []
    private var pending = false
    private var retry: DispatchWorkItem?
    private var attempts = 0
    private var provisional = false
    private var visibilityChanged = false
    /// For what is set on a scroll view from outside: the one this is behind, never the one it is in.
    var isSetting = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            retry?.cancel()
            retry = nil
            attempts = 0
            observations.removeAll()
            scroll = nil
        } else { requestSample() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        requestSample()
    }

    func requestSample() {
        guard !pending, window != nil else { return }
        pending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pending = false
            guard self.window != nil else { return }
            if self.scroll == nil || self.scroll?.window !== self.window {
                self.observations.removeAll()
                self.scroll = nil
                self.attach()
            } else if self.visibilityChanged {
                self.attach()
            }
            self.visibilityChanged = false
            if let scroll = self.scroll {
                self.handle?(scroll)
            }
            if self.scroll == nil || self.provisional {
                self.retryAttachment()
            } else {
                self.retry?.cancel()
                self.retry = nil
                self.attempts = 0
            }
        }
    }

    // UIKit may install the backing scroll view after SwiftUI has
    // finished laying out the probe. No geometry observation exists yet
    // to wake us up. Back off for slow content instead of giving up after
    // two seconds. All retries end as soon as the view is detached.
    private func retryAttachment() {
        guard retry == nil else { return }
        let delay = 32 << attempts
        attempts = min(attempts + 1, 6)
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.window != nil else { return }
            self.retry = nil
            // A faded sibling can stay attached while the foreground
            // list is installed. Recheck on this bounded timer only.
            if self.provisional { self.visibilityChanged = true }
            self.requestSample()
        }
        retry = item
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay), execute: item)
    }

    private func attach() {
        var parent = superview
        var best: UIScrollView?
        var bestArea: CGFloat = 0
        var bestVisible = false
        var host: UIView?
        let region = convert(bounds, to: nil)
        // A full-window background can be larger than the foreground
        // list, even while a parent has faded it out. Keep transparent
        // sources eligible when they are the only match: initial geometry
        // can itself be what allows the content to become visible.
        func consider(_ view: UIView, visible: Bool) {
            guard !view.isHidden, view !== self else { return }
            let drawn = visible && view.alpha > 0
            if let candidate = view as? UIScrollView, !(candidate is UITextView) {
                let intersection = region.intersection(candidate.convert(candidate.bounds, to: nil))
                let area = intersection.width * intersection.height
                if area > 0 && (drawn == bestVisible ? area > bestArea : drawn) {
                    bestArea = area
                    bestVisible = drawn
                    best = candidate
                }
                return
            }
            for child in view.subviews { consider(child, visible: drawn) }
        }
        while let view = parent {
            if let owner = view as? UIScrollView {
                // Put on a scroll view that is itself in the content of another, this lies behind it and is as large.
                for child in view.subviews { consider(child, visible: true) }
                if let inner = best, isSetting || Self.same(region, inner.convert(inner.bounds, to: nil)) { host = view; break }
                (best, bestArea) = isSetting ? (nil, 0) : (owner, 0)
                bestVisible = !isSetting
                break
            }
            if String(describing: type(of: view)).hasPrefix("_UIHostingView") {
                host = view
                for child in view.subviews { consider(child, visible: true) }
                break
            }
            parent = view.superview
        }
        provisional = best != nil && !bestVisible
        guard let best else {
            observations.removeAll()
            scroll = nil
            return
        }
        guard best !== scroll else { return }
        scroll = best
        observations = [
            best.observe(\.contentOffset) { [weak self] _,_ in DispatchQueue.main.async { self?.requestSample() } },
            best.observe(\.contentSize) { [weak self] _,_ in DispatchQueue.main.async { self?.requestSample() } },
            best.observe(\.bounds) { [weak self] _,_ in DispatchQueue.main.async { self?.requestSample() } },
            best.observe(\.contentInset) { [weak self] _,_ in DispatchQueue.main.async { self?.requestSample() } }
        ]
        // During a cross-fade the old list can stay in the window without
        // sending another layout or offset change. Observe only the path
        // that won the sibling search. An enclosing scroll always owns its
        // probe, regardless of its ancestors' opacity.
        guard let host else { return }
        var current: UIView? = best
        while let node = current, node !== host {
            observations.append(node.observe(\.alpha) { [weak self] _, _ in
                self?.recheckVisibility()
            })
            observations.append(node.observe(\.isHidden) { [weak self] _, _ in
                self?.recheckVisibility()
            })
            current = node.superview
        }
    }

    private static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        let common = a.intersection(b), area = common.width * common.height
        return area > 0 && area >= 0.85 * a.width * a.height && area >= 0.85 * b.width * b.height
    }

    private nonisolated func recheckVisibility() {
        DispatchQueue.main.async { [weak self] in
            self?.visibilityChanged = true
            self?.requestSample()
        }
    }
}

struct GeometryProbe<Value: Equatable>: UIViewRepresentable {
    let transform: (UIScrollView) -> Value
    var action: ((Value, Value, UIScrollView) -> Void)? = nil
    var deliverInitial = false
    var contextAction: ((ScrollPhase, ScrollPhase, ScrollPhaseChangeContext) -> Void)? = nil
    final class Coordinator {
        weak var source: UIScrollView?
        var previous: Value?
        var endCheck: DispatchWorkItem?
        var motion = ScrollMotion17()
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> ScrollProbe {
        let view = ScrollProbe()
        view.isUserInteractionEnabled = false
        view.watchesPhase = Value.self == ScrollPhase.self
        return view
    }
    func updateUIView(_ view: ScrollProbe, context: Context) {
        let state = context.coordinator
        view.handle = { [weak view] scroll in
            let value = transform(scroll)
            let old = state.source === scroll ? state.previous : nil
            state.source = scroll
            state.previous = .some(value)
            if let contextAction, let next = value as? ScrollPhase {
                if old == nil { state.motion = ScrollMotion17() }
                let point = next == .animating ? (scroll.layer.presentation()?.bounds.origin ?? scroll.contentOffset) : scroll.contentOffset
                let finger = next == .interacting ? scroll.panGestureRecognizer.velocity(in: scroll) : nil
                let speed = state.motion.sample(point, at: CACurrentMediaTime(), finger: finger, idle: next == .idle)
                if let prior = old as? ScrollPhase, prior != next {
                    let velocity = speed.map { CGVector(dx: $0.x, dy: $0.y) }
                    contextAction(prior, next, ScrollPhaseChangeContext(geometry: ScrollGeometry(scroll), velocity: velocity))
                }
            } else if let old {
                if old != value { action?(old, value, scroll) }
            } else if deliverInitial {
                // The scroll view can already have its final size when
                // the background probe first enters the window.
                action?(value, value, scroll)
            }
            if Value.self == ScrollPhase.self {
                state.endCheck?.cancel()
                if scroll.isDragging || scroll.isDecelerating || scroll.isTracking || (value as? ScrollPhase) == .animating {
                    let item = DispatchWorkItem { [weak view] in view?.requestSample() }
                    state.endCheck = item
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: item)
                }
            }
        }
        view.requestSample()
    }
}

@MainActor func phase(_ scroll: UIScrollView) -> ScrollPhase {
    if scroll.isDragging || scroll.panGestureRecognizer.state == .began || scroll.panGestureRecognizer.state == .changed { return .interacting }
    if scroll.isTracking { return .tracking }
    if scroll.isDecelerating { return .decelerating }
    if let layer = scroll.layer.presentation(), layer.bounds.origin != scroll.bounds.origin { return .animating }
    return .idle
}
#endif
