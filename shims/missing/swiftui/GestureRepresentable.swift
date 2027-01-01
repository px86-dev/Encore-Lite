// UIGestureRecognizerRepresentable (iOS 18): an app's own UIGestureRecognizer as a SwiftUI gesture. The local baseline had
// the declarations only, and `.gesture(_:)` returned the view as it was, so such gestures were dead: no row of Claude's
// "+" menu could be chosen.
//
// An invisible view behind the content knows its place on the screen. The recognizer goes on the hosting view around it,
// where it sees every touch without covering the content, and is offered only the touches within that place.
import SwiftUI
import UIKit

@MainActor @preconcurrency public protocol UIGestureRecognizerRepresentable {
    associatedtype UIGestureRecognizerType: UIGestureRecognizer
    associatedtype Coordinator = Void
    typealias Context = UIGestureRecognizerRepresentableContext<Self>
    typealias CoordinateSpaceConverter = UIGestureRecognizerRepresentableCoordinateSpaceConverter
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator
    func makeUIGestureRecognizer(context: Context) -> UIGestureRecognizerType
    func updateUIGestureRecognizer(_ recognizer: UIGestureRecognizerType, context: Context)
    func handleUIGestureRecognizerAction(_ recognizer: UIGestureRecognizerType, context: Context)
}
extension UIGestureRecognizerRepresentable {
    public func updateUIGestureRecognizer(_ recognizer: UIGestureRecognizerType, context: Context) {}
    public func handleUIGestureRecognizerAction(_ recognizer: UIGestureRecognizerType, context: Context) {}
}
extension UIGestureRecognizerRepresentable where Coordinator == Void {
    public func makeCoordinator(converter: CoordinateSpaceConverter) {}
}

public struct UIGestureRecognizerRepresentableContext<Representable: UIGestureRecognizerRepresentable> {
    public let coordinator: Representable.Coordinator
    public let converter: UIGestureRecognizerRepresentableCoordinateSpaceConverter
}

@MainActor private final class GesturePlace {
    weak var recognizer: UIGestureRecognizer?
    weak var view: UIView?
    var proxy: GeometryProxy?

    // A point of the view, in another coordinate space. The view can be shown scaled there.
    @available(iOS 17.0, *)
    func convert<C: CoordinateSpaceProtocol>(_ point: CGPoint, to space: C) -> CGPoint {
        guard let frame = proxy?.frame(in: space), let size = view?.bounds.size, size.width > 0, size.height > 0 else { return point }
        return CGPoint(x: frame.minX + point.x * frame.width / size.width, y: frame.minY + point.y * frame.height / size.height)
    }
    @available(iOS 17.0, *)
    func distance<C: CoordinateSpaceProtocol>(_ point: CGPoint, in space: C) -> CGPoint {
        let zero = convert(.zero, to: space), end = convert(point, to: space)
        return CGPoint(x: end.x - zero.x, y: end.y - zero.y)
    }
}

public struct UIGestureRecognizerRepresentableCoordinateSpaceConverter {
    fileprivate let place: GesturePlace

    @MainActor private func location() -> CGPoint { place.recognizer?.location(in: place.view) ?? .zero }

    public var localLocation: CGPoint { MainActor.assumeIsolated { location() } }
    @available(iOS 17.0, *)
    public func location(in coordinateSpace: some CoordinateSpaceProtocol) -> CGPoint {
        MainActor.assumeIsolated { place.convert(location(), to: coordinateSpace) }
    }
    @available(iOS 17.0, *)
    public func convert(globalPoint: CGPoint, to coordinateSpace: some CoordinateSpaceProtocol) -> CGPoint {
        MainActor.assumeIsolated {
            guard let view = place.view, let frame = place.proxy?.frame(in: CoordinateSpace.global), frame.width > 0, frame.height > 0 else { return globalPoint }
            let local = CGPoint(x: (globalPoint.x - frame.minX) * view.bounds.width / frame.width,
                                y: (globalPoint.y - frame.minY) * view.bounds.height / frame.height)
            return place.convert(local, to: coordinateSpace)
        }
    }
    @available(iOS 17.0, *)
    public var localTranslation: CGPoint? { translation(in: LocalCoordinateSpace()) }
    @available(iOS 17.0, *)
    public func translation(in coordinateSpace: some CoordinateSpaceProtocol) -> CGPoint? {
        MainActor.assumeIsolated {
            (place.recognizer as? UIPanGestureRecognizer).map { place.distance($0.translation(in: place.view), in: coordinateSpace) }
        }
    }
    @available(iOS 17.0, *)
    public var localVelocity: CGPoint? { velocity(in: LocalCoordinateSpace()) }
    @available(iOS 17.0, *)
    public func velocity(in coordinateSpace: some CoordinateSpaceProtocol) -> CGPoint? {
        MainActor.assumeIsolated {
            (place.recognizer as? UIPanGestureRecognizer).map { place.distance($0.velocity(in: place.view), in: coordinateSpace) }
        }
    }
}

// The app's type is erased here: iOS 16's runtime cannot always find its conformance again from a view's type name.
@MainActor private class GestureSource {
    func make(_ place: GesturePlace) -> (UIGestureRecognizer, Any) { fatalError() }
    func update(_ recognizer: UIGestureRecognizer, _ coordinator: Any, _ place: GesturePlace) {}
    func handle(_ recognizer: UIGestureRecognizer, _ coordinator: Any, _ place: GesturePlace) {}
}
private final class TypedGestureSource<Representable: UIGestureRecognizerRepresentable>: GestureSource {
    let representable: Representable
    init(_ representable: Representable) { self.representable = representable }

    private func context(_ coordinator: Any, _ place: GesturePlace) -> Representable.Context {
        .init(coordinator: coordinator as! Representable.Coordinator, converter: .init(place: place))
    }
    override func make(_ place: GesturePlace) -> (UIGestureRecognizer, Any) {
        let coordinator = representable.makeCoordinator(converter: .init(place: place))
        return (representable.makeUIGestureRecognizer(context: context(coordinator, place)), coordinator)
    }
    override func update(_ recognizer: UIGestureRecognizer, _ coordinator: Any, _ place: GesturePlace) {
        representable.updateUIGestureRecognizer(recognizer as! Representable.UIGestureRecognizerType, context: context(coordinator, place))
    }
    override func handle(_ recognizer: UIGestureRecognizer, _ coordinator: Any, _ place: GesturePlace) {
        representable.handleUIGestureRecognizerAction(recognizer as! Representable.UIGestureRecognizerType, context: context(coordinator, place))
    }
}

private final class GesturePlaceView: UIView {
    var moved: (() -> Void)?
    override func didMoveToWindow() { super.didMoveToWindow(); moved?() }

    // Within the view, and within every ancestor that cuts off what lies outside it.
    func shows(_ touch: UITouch) -> Bool {
        guard window != nil else { return false }
        var view: UIView? = self
        while let current = view {
            if current.isHidden || (current === self || current.clipsToBounds) && !current.bounds.contains(touch.location(in: current)) { return false }
            view = current.superview
        }
        return true
    }
}

// Owns the recognizer. Stands in front of the delegate that the app gave it.
private final class GestureOwner: NSObject, UIGestureRecognizerDelegate {
    var source: GestureSource?
    var isEnabled = true
    let place = GesturePlace()
    private var recognizer: UIGestureRecognizer?
    private var coordinator: Any = ()
    private weak var delegate: (any UIGestureRecognizerDelegate)?

    func update() {
        guard let source else { return }
        if recognizer == nil {
            let (made, coordinator) = source.make(place)
            self.coordinator = coordinator
            recognizer = made
            place.recognizer = made
            made.addTarget(self, action: #selector(act(_:)))
        }
        guard let recognizer else { return }
        source.update(recognizer, coordinator, place)
        if isScrollViews { return }
        if recognizer.delegate !== self {
            delegate = recognizer.delegate
            recognizer.delegate = self
        }
        attach()
    }

    // A scroll view's own recognizer stays with it, and UIKit throws when it gets another delegate: Claude gives its list's (issue 227).
    private var isScrollViews: Bool { recognizer.map { NSStringFromClass(type(of: $0)).hasPrefix("UIScrollView") } ?? false }

    func attach() {
        guard let recognizer, !isScrollViews else { return }
        var host = place.view?.window == nil ? nil : place.view?.superview
        while let view = host, NSStringFromClass(type(of: view)).range(of: "HostingView") == nil { host = view.superview }
        guard recognizer.view !== host else { return }
        recognizer.view?.removeGestureRecognizer(recognizer)
        host?.addGestureRecognizer(recognizer)
    }

    func detach() {
        if let recognizer, !isScrollViews { recognizer.view?.removeGestureRecognizer(recognizer) }
        recognizer?.removeTarget(self, action: #selector(act(_:)))
        recognizer = nil
        source = nil
    }

    @objc private func act(_ recognizer: UIGestureRecognizer) { source?.handle(recognizer, coordinator, place) }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard isEnabled, let view = place.view as? GesturePlaceView, view.shows(touch) else { return false }
        return delegate?.gestureRecognizer?(recognizer, shouldReceive: touch) ?? true
    }
    override func responds(to selector: Selector!) -> Bool { super.responds(to: selector) || delegate?.responds(to: selector) == true }
    override func forwardingTarget(for selector: Selector!) -> Any? { delegate }
}

private struct GestureProbe: UIViewRepresentable {
    let source: GestureSource
    let proxy: GeometryProxy
    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> GestureOwner { GestureOwner() }
    func makeUIView(context: Context) -> GesturePlaceView {
        let view = GesturePlaceView(), owner = context.coordinator
        view.isUserInteractionEnabled = false
        view.moved = { [weak owner] in owner?.attach() }
        owner.place.view = view
        return view
    }
    func updateUIView(_ view: GesturePlaceView, context: Context) {
        let owner = context.coordinator
        owner.source = source
        owner.place.proxy = proxy
        owner.isEnabled = isEnabled
        owner.update()
    }
    static func dismantleUIView(_ view: GesturePlaceView, coordinator: GestureOwner) { coordinator.detach() }
}

private struct RepresentedGesture: ViewModifier {
    let source: GestureSource
    func body(content: Content) -> some View { content.background(GeometryReader { GestureProbe(source: source, proxy: $0) }) }
}

extension View {
    @MainActor @preconcurrency public func gesture<Representable: UIGestureRecognizerRepresentable>(_ representable: Representable) -> some View {
        modifier(RepresentedGesture(source: TypedGestureSource(representable)))
    }
}
