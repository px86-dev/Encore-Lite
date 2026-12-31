// ScrollViewReader and ScrollViewProxy on iOS 13.1.
// Swift 5, module EncoreUI13 with module-abi-name SwiftUI (-enable-library-evolution).
//
// Targets are registered by the explicit View.encoreScrollTarget(id:) modifier
// through a reader-scoped registry. Ordinary SwiftUI view identities are opaque
// and unavailable, so .id() is not intercepted. As a scoped fallback, String
// IDs can match a unique accessibilityIdentifier on an existing UIKit view in
// this reader's scroll views.
import SwiftUI
import UIKit

@frozen
public struct ScrollViewReader<Content: View>: View {
    public var content: (ScrollViewProxy) -> Content

    public init(@ViewBuilder content: @escaping (ScrollViewProxy) -> Content) {
        self.content = content
    }

    public var body: some View {
        EncoreScrollReaderBody(content: content)
    }
}

public struct ScrollViewProxy {
    fileprivate let registry: EncoreScrollRegistry

    fileprivate init(registry: EncoreScrollRegistry) {
        self.registry = registry
    }

    public func scrollTo<ID: Hashable>(_ id: ID, anchor: UnitPoint? = nil) {
        let target = AnyHashable(id)
        let registry = self.registry
        if Thread.isMainThread {
            registry.scroll(to: target, anchor: anchor)
        } else {
            DispatchQueue.main.async {
                registry.scroll(to: target, anchor: anchor)
            }
        }
    }
}

fileprivate struct EncoreScrollReaderBody<Content: View>: View {
    let content: (ScrollViewProxy) -> Content
    @State private var registry = EncoreScrollRegistry()

    var body: some View {
        content(ScrollViewProxy(registry: registry))
            .environment(\.encoreScrollRegistry, registry)
            .background(
                EncoreScrollScopeAnchor(registry: registry)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                    .accessibility(hidden: true)
            )
    }
}

fileprivate struct EncoreScrollRegistryKey: EnvironmentKey {
    static var defaultValue: EncoreScrollRegistry? { nil }
}

extension EnvironmentValues {
    fileprivate var encoreScrollRegistry: EncoreScrollRegistry? {
        get { self[EncoreScrollRegistryKey.self] }
        set { self[EncoreScrollRegistryKey.self] = newValue }
    }
}

extension View {
    public func encoreScrollTarget<ID: Hashable>(id: ID) -> some View {
        modifier(EncoreScrollTargetModifier(id: AnyHashable(id)))
    }
}

fileprivate struct EncoreScrollTargetModifier: ViewModifier {
    let id: AnyHashable
    @Environment(\.encoreScrollRegistry) private var registry: EncoreScrollRegistry?

    func body(content: Content) -> some View {
        content.background(
            EncoreScrollTargetAnchor(id: id, registry: registry)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
                .accessibility(hidden: true)
        )
    }
}

fileprivate struct EncoreScrollTargetAnchor: UIViewRepresentable {
    let id: AnyHashable
    let registry: EncoreScrollRegistry?

    func makeUIView(context: Context) -> EncoreScrollTargetView {
        let view = EncoreScrollTargetView()
        view.configure(registry: registry, id: id)
        return view
    }

    func updateUIView(_ view: EncoreScrollTargetView, context: Context) {
        view.configure(registry: registry, id: id)
    }

    static func dismantleUIView(_ view: EncoreScrollTargetView, coordinator: ()) {
        view.configure(registry: nil, id: nil)
    }
}

fileprivate struct EncoreScrollScopeAnchor: UIViewRepresentable {
    let registry: EncoreScrollRegistry

    func makeUIView(context: Context) -> EncoreScrollScopeView {
        let view = EncoreScrollScopeView()
        view.configure(registry: registry)
        return view
    }

    func updateUIView(_ view: EncoreScrollScopeView, context: Context) {
        view.configure(registry: registry)
    }

    static func dismantleUIView(_ view: EncoreScrollScopeView, coordinator: ()) {
        view.detach()
    }
}

fileprivate final class EncoreScrollTargetView: UIView {
    private weak var registry: EncoreScrollRegistry?
    private var id: AnyHashable?
    private var isRegistered = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        isOpaque = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        isOpaque = false
        backgroundColor = .clear
    }

    func configure(registry: EncoreScrollRegistry?, id: AnyHashable?) {
        if self.registry !== registry || self.id != id {
            unregister()
            self.registry = registry
            self.id = id
        }
        updateRegistration()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateRegistration()
    }

    private func updateRegistration() {
        guard window != nil else {
            unregister()
            return
        }
        guard !isRegistered, let registry = registry, let id = id else { return }
        registry.add(self, id: id)
        isRegistered = true
    }

    private func unregister() {
        guard isRegistered else { return }
        if let registry = registry, let id = id {
            registry.remove(self, id: id)
        }
        isRegistered = false
    }
}

fileprivate final class EncoreScrollScopeView: UIView {
    private weak var registry: EncoreScrollRegistry?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        isOpaque = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        isOpaque = false
        backgroundColor = .clear
    }

    func configure(registry: EncoreScrollRegistry) {
        if self.registry !== registry {
            self.registry?.clearScope(self)
            self.registry = registry
        }
        updateScope()
    }

    func detach() {
        registry?.clearScope(self)
        registry = nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateScope()
    }

    private func updateScope() {
        guard let registry = registry else { return }
        if window == nil {
            registry.clearScope(self)
        } else {
            registry.setScope(self)
        }
    }
}

fileprivate final class EncoreScrollRegistry {
    private struct WeakView {
        weak var view: UIView?
    }

    private var anchors: [AnyHashable: [WeakView]] = [:]
    private weak var scope: UIView?

    func setScope(_ view: UIView) {
        scope = view
    }

    func clearScope(_ view: UIView) {
        if scope === view { scope = nil }
    }

    func add(_ view: UIView, id: AnyHashable) {
        var views = liveViews(for: id)
        if !views.contains(where: { $0 === view }) {
            views.append(view)
        }
        store(views, for: id)
    }

    func remove(_ view: UIView, id: AnyHashable) {
        let views = liveViews(for: id).filter { $0 !== view }
        store(views, for: id)
    }

    private func liveViews(for id: AnyHashable) -> [UIView] {
        guard let entries = anchors[id] else { return [] }
        return entries.compactMap { $0.view }
    }

    private func store(_ views: [UIView], for id: AnyHashable) {
        if views.isEmpty {
            anchors.removeValue(forKey: id)
        } else {
            anchors[id] = views.map { WeakView(view: $0) }
        }
    }

    func scroll(to id: AnyHashable, anchor: UnitPoint?) {
        guard let target = targetView(for: id) else { return }
        guard let scrollView = nearestScrollView(from: target) else { return }
        scroll(target, in: scrollView, anchor: anchor)
    }

    private func targetView(for id: AnyHashable) -> UIView? {
        let registered = liveViews(for: id)
        if registered.isEmpty {
            anchors.removeValue(forKey: id)
        } else {
            store(registered, for: id)
        }

        let windowed = registered.filter { $0.window != nil }
        let candidates = windowed.isEmpty ? registered : windowed
        if candidates.count == 1 {
            return candidates[0]
        }
        if candidates.count > 1 {
            return nil
        }

        guard let identifier = id.base as? String, !identifier.isEmpty else { return nil }
        return fallbackTarget(identifier: identifier)
    }

    private func fallbackTarget(identifier: String) -> UIView? {
        guard let scope = scope, let window = scope.window else { return nil }
        let readerFrame = scope.convert(scope.bounds, to: window)
        guard readerFrame.width > 0, readerFrame.height > 0 else { return nil }

        let roots = readerScrollViews(from: scope, in: window, readerFrame: readerFrame)
        guard !roots.isEmpty else { return nil }

        var matches: [UIView] = []
        for root in roots {
            collect(identifier: identifier, in: root, window: window, readerFrame: readerFrame, into: &matches)
        }
        return matches.count == 1 ? matches[0] : nil
    }

    private func readerScrollViews(from scope: UIView, in window: UIWindow, readerFrame: CGRect) -> [UIScrollView] {
        var child: UIView = scope
        for _ in 0..<16 {
            guard let parent = child.superview, parent !== window, !(parent is UIWindow) else { return [] }
            if let scroll = parent as? UIScrollView {
                return [scroll]
            }
            var found: [UIScrollView] = []
            for sibling in parent.subviews where sibling !== child {
                collectScrollViews(in: sibling, into: &found)
            }
            let overlapping = found.filter { scroll in
                scroll.convert(scroll.bounds, to: window).intersects(readerFrame)
            }
            if !overlapping.isEmpty {
                return overlapping
            }
            child = parent
        }
        return []
    }

    private func collectScrollViews(in view: UIView, into found: inout [UIScrollView]) {
        if let scroll = view as? UIScrollView {
            found.append(scroll)
            return
        }
        for subview in view.subviews {
            collectScrollViews(in: subview, into: &found)
        }
    }

    private func collect(identifier: String, in view: UIView, window: UIWindow, readerFrame: CGRect, into matches: inout [UIView]) {
        if view.accessibilityIdentifier == identifier, view.window === window {
            let frame = view.convert(view.bounds, to: window)
            if frame.intersects(readerFrame.insetBy(dx: -1, dy: -1)),
               !isHidden(view, in: window),
               !matches.contains(where: { $0 === view }) {
                matches.append(view)
            }
        }
        for subview in view.subviews {
            collect(identifier: identifier, in: subview, window: window, readerFrame: readerFrame, into: &matches)
        }
    }

    private func isHidden(_ view: UIView, in window: UIWindow) -> Bool {
        var current: UIView? = view
        while let candidate = current, candidate !== window {
            if candidate.isHidden || candidate.alpha <= 0.01 { return true }
            current = candidate.superview
        }
        return current !== window
    }

    private func nearestScrollView(from view: UIView) -> UIScrollView? {
        var current = view.superview
        while let candidate = current {
            if let scroll = candidate as? UIScrollView { return scroll }
            current = candidate.superview
        }
        return nil
    }

    private func scroll(_ target: UIView, in scrollView: UIScrollView, anchor: UnitPoint?) {
        let rect = target.convert(target.bounds, to: scrollView)
        guard !rect.isNull,
              rect.minX.isFinite, rect.minY.isFinite,
              rect.maxX.isFinite, rect.maxY.isFinite else { return }

        let insets = scrollView.adjustedContentInset
        let bounds = scrollView.bounds
        let visibleWidth = max(0, bounds.width - insets.left - insets.right)
        let visibleHeight = max(0, bounds.height - insets.top - insets.bottom)
        let offset = scrollView.contentOffset

        var x: CGFloat
        var y: CGFloat
        if let anchor = anchor {
            x = rect.minX + rect.width * anchor.x - insets.left - visibleWidth * anchor.x
            y = rect.minY + rect.height * anchor.y - insets.top - visibleHeight * anchor.y
        } else {
            let visibleMinX = offset.x + insets.left
            let visibleMaxX = visibleMinX + visibleWidth
            let visibleMinY = offset.y + insets.top
            let visibleMaxY = visibleMinY + visibleHeight
            var dx: CGFloat = 0
            var dy: CGFloat = 0
            if rect.minX < visibleMinX {
                dx = rect.minX - visibleMinX
            } else if rect.maxX > visibleMaxX {
                dx = rect.maxX - visibleMaxX
            }
            if rect.minY < visibleMinY {
                dy = rect.minY - visibleMinY
            } else if rect.maxY > visibleMaxY {
                dy = rect.maxY - visibleMaxY
            }
            x = offset.x + dx
            y = offset.y + dy
        }

        let minimumX = -insets.left
        let maximumX = max(minimumX, scrollView.contentSize.width - bounds.width + insets.right)
        let minimumY = -insets.top
        let maximumY = max(minimumY, scrollView.contentSize.height - bounds.height + insets.bottom)
        let targetOffset = CGPoint(
            x: min(max(x, minimumX), maximumX),
            y: min(max(y, minimumY), maximumY)
        )
        guard targetOffset.x.isFinite, targetOffset.y.isFinite, targetOffset != offset else { return }
        scrollView.setContentOffset(targetOffset, animated: false)
    }
}
