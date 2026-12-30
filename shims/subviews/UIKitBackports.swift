import UIKit

// UIKit-only backports (no SwiftUI), shared by the iOS 16 and EncoreModern compat builds.

extension UIView {
    @_silgen_name("$sSo6UIViewC5UIKitE7animate14springDuration6bounce21initialSpringVelocity5delay7options10animations10completionySd_12CoreGraphics7CGFloatVANSdSo0A16AnimationOptionsVyyXEySbcSgtFZ")
    public class func encoreAnimate(springDuration: Double, bounce: CGFloat, initialSpringVelocity: CGFloat,
                                    delay: Double, options: UIView.AnimationOptions,
                                    animations: () -> Void, completion: ((Bool) -> Void)?) {
        withoutActuallyEscaping(animations) { animations in
        UIView.animate(withDuration: springDuration, delay: delay,
                       usingSpringWithDamping: min(1, max(0.01, 1 - bounce)),
                       initialSpringVelocity: initialSpringVelocity, options: options,
                       animations: animations, completion: completion)
        }
    }
}

@MainActor @_cdecl("encore_scroll_animating")
public func scrollAnimating(_ scroll: UIScrollView, _ command: Selector) -> Bool {
    if scroll.isDragging { return false }
    if scroll.isDecelerating { return true }
    guard let layer = scroll.layer.presentation() else { return false }
    return layer.bounds.origin != scroll.bounds.origin
}

@MainActor @_cdecl("encore_zoom_animating")
public func zoomAnimating(_ scroll: UIScrollView, _ command: Selector) -> Bool {
    scroll.isZoomBouncing || scroll.isZooming
}

@MainActor @_cdecl("encore_stop_scrolling")
public func stopScrolling(_ scroll: UIScrollView, _ command: Selector) {
    let origin = scroll.layer.presentation()?.bounds.origin ?? scroll.contentOffset
    scroll.setContentOffset(origin, animated: false)
    if scroll.isZooming { scroll.setZoomScale(scroll.zoomScale, animated: false) }
}

// UITextView on iOS 16 owns its selection UI. Native interactions in its
// array must always fail a cast to iOS 17's separate display interaction.
// Apps that build their own text view (Termius's GhosttyTerminalView) create one
// and set its cursor view; there is nothing to display here, but it must stay alive.
@objc(UITextSelectionDisplayInteraction)
public final class EncoreSelectionDisplayInteraction: NSObject, UIInteraction {
    public private(set) weak var view: UIView?
    @objc public private(set) weak var textInput: AnyObject?
    @objc public private(set) weak var delegate: AnyObject?
    // UIKit's getter is isActivated, its setter setActivated: (Swift would name the setter setIsActivated:).
    private var activatedStorage = false
    @objc public var activated: Bool {
        get { activatedStorage }
        set { activatedStorage = newValue }
    }
    @objc public var isActivated: Bool {
        get { activatedStorage }
        set { activatedStorage = newValue }
    }
    @objc public var cursorView: UIView?
    @objc public var highlightView: UIView?
    @objc public var handleViews: [UIView]?
    @objc public init(textInput: AnyObject?, delegate: AnyObject?) {
        self.textInput = textInput
        self.delegate = delegate
        super.init()
    }
    public override init() { super.init() }
    public func willMove(to view: UIView?) {}
    public func didMove(to view: UIView?) { self.view = view }
    @objc public func layoutManagedSubviews() {}
    @objc public func setNeedsSelectionUpdate() {}
}

#if !ENCORE_MODERN  // the EncoreModern UIKit seam defines frame(in:)
extension UIPopoverPresentationControllerSourceItem {
    @MainActor
    @_silgen_name("$sSo41UIPopoverPresentationControllerSourceItemP5UIKitE5frame2inSo6CGRectVSgSo6UIViewC_tF")
    public func encoreFrame(in container: UIView) -> CGRect? {
        guard let source = (self as? UIView) ?? (self as? UIBarButtonItem)?.customView,
              source.window != nil else { return nil }
        #if TRACE_LAYOUT
        traceType(type(of: source), "source=\(source.convert(source.bounds, to: nil)) \(type(of: container))")
        #endif
        return source.convert(source.bounds, to: container)
    }
}
#endif
