import UIKit

// iOS 16 has no phase-specific UIKit update links. For ordinary actions the
// run loop's beforeWaiting observer runs before Core Animation commits.
// A display link supplies frames only when continuous updates are requested.
@objc(UIUpdateActionPhase) public final class EncoreUpdatePhase: NSObject {
    fileprivate let order: Int
    private init(_ order: Int) { self.order = order }
    @objc public static let afterUpdateScheduled = EncoreUpdatePhase(0)
    @objc public static let beforeEventDispatch = EncoreUpdatePhase(1)
    @objc public static let afterEventDispatch = EncoreUpdatePhase(2)
    @objc public static let beforeCADisplayLinkDispatch = EncoreUpdatePhase(3)
    @objc public static let afterCADisplayLinkDispatch = EncoreUpdatePhase(4)
    @objc public static let beforeCATransactionCommit = EncoreUpdatePhase(5)
    @objc public static let afterCATransactionCommit = EncoreUpdatePhase(6)
    @objc public static let beforeLowLatencyEventDispatch = EncoreUpdatePhase(7)
    @objc public static let afterLowLatencyEventDispatch = EncoreUpdatePhase(8)
    @objc public static let beforeLowLatencyCATransactionCommit = EncoreUpdatePhase(9)
    @objc public static let afterLowLatencyCATransactionCommit = EncoreUpdatePhase(10)
    @objc public static let afterUpdateComplete = EncoreUpdatePhase(11)
}

@objc(UIUpdateInfo) public final class EncoreUpdateInfo: NSObject {
    @objc public let modelTime = CACurrentMediaTime()
    @objc public var estimatedPresentationTime: Double { modelTime + 1.0 / 60 }
    @objc public var completionDeadlineTime: Double { estimatedPresentationTime }
    @objc public var isImmediatePresentationExpected: Bool { false }
    @objc public var isLowLatencyEventDispatchConfirmed: Bool { false }
    @objc public var isPerformingLowLatencyPhases: Bool { false }
    @objc(currentUpdateInfoForView:) public static func current(for view: UIView) -> EncoreUpdateInfo? {
        view.window != nil ? EncoreUpdateInfo() : nil
    }
    @objc(currentUpdateInfoForWindowScene:) public static func current(for scene: UIWindowScene) -> EncoreUpdateInfo? {
        EncoreUpdateInfo()
    }
}

private final class FrameTarget: NSObject {
    weak var owner: EncoreUpdateLink?
    @objc func tick(_ sender: CADisplayLink) { owner?.fire() }
}

@objc(UIUpdateLink) public final class EncoreUpdateLink: NSObject {
    public typealias Handler = @convention(block) (EncoreUpdateLink, EncoreUpdateInfo) -> Void
    private weak var view: UIView?
    private weak var scene: UIWindowScene?
    private var observer: CFRunLoopObserver?
    private var link: CADisplayLink?
    private var completionObserver: CFRunLoopObserver?
    private var handlers: [(EncoreUpdatePhase, Handler)] = []
    private var completions: [Handler] = []
    @objc public var preferredFrameRateRange: CAFrameRateRange = .default {
        didSet { link?.preferredFrameRateRange = preferredFrameRateRange }
    }
    @objc public private(set) var currentUpdateInfo: EncoreUpdateInfo?
    @objc public var isEnabled: Bool = false { didSet { if oldValue != isEnabled { schedule() } } }
    @objc(setEnabled:) public func enable(_ value: Bool) { isEnabled = value }
    @objc public var requiresContinuousUpdates = false { didSet { if oldValue != requiresContinuousUpdates { schedule() } } }
    @objc public var wantsLowLatencyEventDispatch = false
    @objc public var wantsImmediatePresentation = false

    @objc(updateLinkForView:) public static func make(view: UIView) -> EncoreUpdateLink {
        let result = EncoreUpdateLink()
        result.view = view
        return result
    }
    @objc(updateLinkForWindowScene:) public static func make(scene: UIWindowScene) -> EncoreUpdateLink {
        let result = EncoreUpdateLink()
        result.scene = scene
        return result
    }
    @objc(addActionToPhase:handler:) public func add(phase: EncoreUpdatePhase, handler: @escaping Handler) {
        // Preserve registration order within a phase. iOS 16 has no
        // low-latency Pencil pass, so requests for that group stay dormant.
        let index = handlers.firstIndex { $0.0.order > phase.order } ?? handlers.endIndex
        handlers.insert((phase, handler), at: index)
    }
    @objc(addActionWithHandler:) public func add(handler: @escaping Handler) {
        add(phase: .beforeCADisplayLinkDispatch, handler: handler)
    }

    @objc(addActionToPhase:target:selector:)
    public func add(phase: EncoreUpdatePhase, target: NSObject, selector: Selector) {
        add(phase: phase) { [weak target] sender, info in
            _ = target?.perform(selector, with: sender, with: info)
        }
    }
    @objc(addActionWithTarget:selector:)
    public func add(target: NSObject, selector: Selector) {
        add(phase: .beforeCADisplayLinkDispatch, target: target, selector: selector)
    }
    @objc(updateLinkForView:actionHandler:)
    public static func make(view: UIView, handler: @escaping Handler) -> EncoreUpdateLink {
        let result = make(view: view)
        result.add(handler: handler)
        return result
    }
    @objc(updateLinkForWindowScene:actionHandler:)
    public static func make(scene: UIWindowScene, handler: @escaping Handler) -> EncoreUpdateLink {
        let result = make(scene: scene)
        result.add(handler: handler)
        return result
    }
    @objc(updateLinkForView:actionTarget:selector:)
    public static func make(view: UIView, target: NSObject, selector: Selector) -> EncoreUpdateLink {
        let result = make(view: view)
        result.add(target: target, selector: selector)
        return result
    }
    @objc(updateLinkForWindowScene:actionTarget:selector:)
    public static func make(scene: UIWindowScene, target: NSObject, selector: Selector) -> EncoreUpdateLink {
        let result = make(scene: scene)
        result.add(target: target, selector: selector)
        return result
    }

    private var delivering = false
    fileprivate func fire() {
        guard !delivering, isEnabled, currentUpdateInfo == nil, view?.window != nil || scene != nil else { return }
        delivering = true
        defer { delivering = false }
        let info = EncoreUpdateInfo()
        currentUpdateInfo = info
        let snapshot = handlers
        completions = snapshot.compactMap { phase, handler in
            phase === EncoreUpdatePhase.afterCATransactionCommit || phase === EncoreUpdatePhase.afterUpdateComplete ? handler : nil
        }
        for (phase, handler) in snapshot {
            guard currentUpdateInfo === info else { return }
            if phase.order > EncoreUpdatePhase.beforeCATransactionCommit.order { break }
            handler(self, info)
        }
        if completions.isEmpty { currentUpdateInfo = nil }
    }

    // Approximate the end of UIKit's update using a late beforeWaiting
    // observer. Never flush a transaction belonging to the application.
    private func finish() {
        guard !delivering, let info = currentUpdateInfo else { return }
        delivering = true
        defer { delivering = false }
        let batch = completions
        completions = []
        for handler in batch {
            guard currentUpdateInfo === info else { return }
            handler(self, info)
        }
        if currentUpdateInfo === info { currentUpdateInfo = nil }
    }
    private func stop() {
        currentUpdateInfo = nil
        completions = []
        if let completionObserver { CFRunLoopObserverInvalidate(completionObserver) }
        completionObserver = nil
        if let observer { CFRunLoopObserverInvalidate(observer) }
        observer = nil
        link?.invalidate()
        link = nil
    }
    deinit { stop() }
    private func schedule() {
        stop()
        guard isEnabled else { return }
        completionObserver = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.beforeWaiting.rawValue, true, Int.max - 1
        ) { [weak self] _, _ in self?.finish() }
        CFRunLoopAddObserver(CFRunLoopGetMain(), completionObserver, .commonModes)
        if requiresContinuousUpdates {
            let target = FrameTarget()
            target.owner = self
            let display = CADisplayLink(target: target, selector: #selector(FrameTarget.tick(_:)))
            display.preferredFrameRateRange = preferredFrameRateRange
            link = display
            display.add(to: .main, forMode: .common)
        } else {
            observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 0) { [weak self] _,_ in
                self?.fire()
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        }
    }
}
