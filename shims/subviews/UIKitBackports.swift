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
