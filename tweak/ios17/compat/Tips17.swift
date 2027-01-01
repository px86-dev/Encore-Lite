// TipGroup (iOS 18) over iOS 17's TipKit, after shims/tipkit/Group.swift, which has a TipKit of its own to ask.
// Module TipKit (module-abi-name).
import TipKit
import SwiftUI
import Observation

/// Tips of which one is shown at a time (iOS 18).
public final class TipGroup: Observation.Observable, @unchecked Sendable {
    public enum Priority: Hashable, Sendable { case firstAvailable, ordered }
    private let priority: Priority, tips: [any Tip]
    private let registrar = Observation.ObservationRegistrar()
    private let lock = NSLock()
    private var current: (any Tip)?, isKnown = false
    private var watching: [Task<Void, Never>] = []
    private let listeners = Listeners()

    public init(_ priority: Priority = .firstAvailable, @Tips.EncoreTips::GroupBuilder _ builder: () -> [any Tip]) {
        self.priority = priority
        tips = builder()
        watching = tips.map { tip in Task { @MainActor [weak self] in await follow(tip) { self?.look() } } }
    }
    deinit {
        watching.forEach { $0.cancel() }
        listeners.finishAll()
    }

    /// The tip on screen stays until it is invalidated: to have been shown counts against its own limits.
    private func next() -> (any Tip)? {
        if let active = lock.withLock({ current }), !isOver(active) { return active }
        switch priority {
        case .firstAvailable: return tips.first { $0.shouldDisplay }
        case .ordered: return tips.first { if case .invalidated = $0.status { false } else { true } }.flatMap { $0.shouldDisplay ? $0 : nil }
        }
    }
    private func look() {
        let found = next(), old = lock.withLock { current }
        guard found?.id != old?.id || !lock.withLock({ isKnown }) else { return }
        // No key path: `any Tip` is not Hashable, and the registrar asks for the object's own property only.
        registrar.withMutation(of: self, keyPath: \.version) { lock.withLock { current = found; isKnown = true; changes += 1 } }
        listeners.tell()
    }
    private var changes = 0
    private var version: Int { lock.withLock { changes } }

    @MainActor public var currentTip: (any Tip)? {
        registrar.access(self, keyPath: \.version)
        if !lock.withLock({ isKnown }) {
            let found = next()
            lock.withLock { current = found; isKnown = true }
        }
        return lock.withLock { current }
    }
    public var currentTipUpdates: some AsyncSequence<any Tip, Never> {
        AsyncStream<any Tip> { continuation in
            var last: String?
            let report = { [weak self] in
                guard let self else { return continuation.finish() }
                self.look()
                let now = self.lock.withLock { self.current }
                guard let now, now.id != last else { last = now?.id; return }
                last = now.id
                continuation.yield(now)
            }
            let number = listeners.add(report, finish: { continuation.finish() })
            continuation.onTermination = { [listeners] _ in listeners.remove(number) }
            DispatchQueue.main.async(execute: report)
        }
    }
}
extension Tips {
    @resultBuilder public struct GroupBuilder: Sendable {
        public static func buildBlock() -> [any Tip] { [] }
        public static func buildBlock(_ components: any Tip...) -> [any Tip] { components }
        public static func buildPartialBlock(first: any Tip) -> [any Tip] { [first] }
        public static func buildPartialBlock(first: [any Tip]) -> [any Tip] { first }
        public static func buildPartialBlock(accumulated: [any Tip], next: any Tip) -> [any Tip] { accumulated + [next] }
        public static func buildPartialBlock(accumulated: [any Tip], next: [any Tip]) -> [any Tip] { accumulated + next }
        public static func buildPartialBlock(first: Void) -> [any Tip] { [] }
        public static func buildPartialBlock(first: Never) -> [any Tip] {}
        public static func buildIf(_ element: [any Tip]?) -> [any Tip] { element ?? [] }
        public static func buildEither(first: [any Tip]) -> [any Tip] { first }
        public static func buildEither(second: [any Tip]) -> [any Tip] { second }
        public static func buildArray(_ components: [[any Tip]]) -> [any Tip] { components.flatMap { $0 } }
    }
}

private func isOver(_ tip: any Tip) -> Bool { if case .invalidated = tip.status { true } else { false } }
private func follow(_ tip: some Tip, _ changed: () -> Void) async { for await _ in tip.shouldDisplayUpdates { changed() } }

private final class Listeners: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [Int: (notify: () -> Void, finish: () -> Void)] = [:], last = 0
    func add(_ listener: @escaping () -> Void, finish: @escaping () -> Void) -> Int {
        lock.withLock { last += 1; all[last] = (listener, finish); return last }
    }
    func remove(_ number: Int) { lock.withLock { all[number] = nil } }
    func tell() { for entry in lock.withLock({ Array(all.values) }) { DispatchQueue.main.async(execute: entry.notify) } }
    func finishAll() {
        let entries = lock.withLock { let copy = Array(all.values); all.removeAll(); return copy }
        for entry in entries { entry.finish() }
    }
}

// Only the generic popoverTip<T: Tip> exists on 17.0. Open the existential
// before calling it, then erase the result so T cannot escape the helper.
private func nativePopover<V: View, T: Tip>(_ view: V, _ tip: T, edge: Edge,
                                           action: @escaping (Tips.Action) -> Void) -> AnyView {
    AnyView(view.popoverTip(tip, arrowEdge: edge, action: action))
}

private func watchTipDisplay(_ tip: some Tip, onChange: @escaping @MainActor (Bool) -> Void) async {
    for await shown in tip.shouldDisplayUpdates {
        await onChange(shown)
    }
}

private struct EncoreTipAnchorView: View {
    let tip: any Tip
    let anchor: PopoverAttachmentAnchor
    let arrowEdge: Edge
    let action: (Tips.Action) -> Void

    var body: some View {
        switch anchor {
        case .point(let unit):
            GeometryReader { proxy in
                nativePopover(Color.clear.allowsHitTesting(false), tip, edge: arrowEdge, action: action)
                    .frame(width: 1, height: 1)
                    .position(x: proxy.size.width * unit.x, y: proxy.size.height * unit.y)
            }
            .allowsHitTesting(false)
        case .rect:
            nativePopover(Color.clear.allowsHitTesting(false), tip, edge: arrowEdge, action: action)
        }
    }
}

private struct EncoreBoundTipHost: View {
    let tip: any Tip
    @Binding var isPresented: Bool
    let anchor: PopoverAttachmentAnchor
    let arrowEdge: Edge
    let action: (Tips.Action) -> Void

    var body: some View {
        if isPresented {
            EncoreTipAnchorView(tip: tip, anchor: anchor, arrowEdge: arrowEdge, action: action)
                .task(id: tip.id) {
                    var wasShown = tip.shouldDisplay
                    await watchTipDisplay(tip) { shown in
                        if shown {
                            wasShown = true
                        } else if (wasShown || isOver(tip)) && isPresented {
                            isPresented = false
                        }
                    }
                }
        }
    }
}

private struct EncoreTipPopoverModifier: ViewModifier {
    let tip: (any Tip)?
    let isPresented: Binding<Bool>?
    let anchor: PopoverAttachmentAnchor
    let arrowEdge: Edge
    let action: (Tips.Action) -> Void

    nonisolated init(tip: (any Tip)?, isPresented: Binding<Bool>?, anchor: PopoverAttachmentAnchor,
                     arrowEdge: Edge, action: @escaping (Tips.Action) -> Void) {
        self.tip = tip
        self.isPresented = isPresented
        self.anchor = anchor
        self.arrowEdge = arrowEdge
        self.action = action
    }

    func body(content: Content) -> some View {
        content.background {
            if let tip {
                if let binding = isPresented {
                    EncoreBoundTipHost(tip: tip, isPresented: binding, anchor: anchor, arrowEdge: arrowEdge, action: action)
                } else {
                    EncoreTipAnchorView(tip: tip, anchor: anchor, arrowEdge: arrowEdge, action: action)
                }
            }
        }
    }
}

extension View {
    nonisolated public func popoverTip(
        _ tip: (any Tip)?,
        isPresented: Binding<Bool>?,
        attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
        arrowEdge: Edge? = nil,
        action: @escaping (Tips.Action) -> Void = { _ in }
    ) -> some View {
        // Keep the underlying view's identity stable when a tip becomes nil
        // or isPresented toggles, and sync dismissal back to isPresented.
        modifier(EncoreTipPopoverModifier(
            tip: tip, isPresented: isPresented, anchor: attachmentAnchor,
            arrowEdge: arrowEdge ?? .top, action: action
        ))
    }
}
