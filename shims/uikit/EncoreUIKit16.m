// Only add absent public selectors. Do not replace existing implementations,
// read app data, override the OS version or alter the app's loading policy.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <mach-o/dyld.h>
#include "Eligibility.h"
#include "Controls.h"
#include "../common/RequiredVersion.h"
#include "../mobile/KernelGuards.h"

_Bool encore_scroll_animating(id object, SEL selector) {
    UIScrollView *view = object;
    if (view.dragging || view.decelerating) return false;
    CALayer *presented = view.layer.presentationLayer;
    return presented && !CGPointEqualToPoint(presented.bounds.origin, view.contentOffset);
}

_Bool encore_zoom_animating(id object, SEL selector) {
    UIScrollView *view = object;
    return view.zoomBouncing || (view.zooming && view.pinchGestureRecognizer.state == UIGestureRecognizerStatePossible);
}

static CGFloat stoppingOffset(CGFloat position, CGFloat size, CGFloat viewport,
                              CGFloat leading, CGFloat trailing, BOOL paging) {
    if (paging && viewport > 0) position = round((position + leading) / viewport) * viewport - leading;
    return MAX(-leading, MIN(position, size - viewport + trailing));
}

void encore_stop_scrolling(id object, SEL selector) {
    UIScrollView *view = object;
    CALayer *layer = view.layer.presentationLayer;
    CGPoint origin = layer ? layer.bounds.origin : view.contentOffset;
    if (view.zooming || view.zoomBouncing) [view setZoomScale:view.zoomScale animated:NO];
    UIEdgeInsets insets = view.adjustedContentInset;
    CGSize size = view.contentSize, viewport = view.bounds.size;
    origin.x = stoppingOffset(origin.x, size.width, viewport.width, insets.left, insets.right, view.pagingEnabled);
    origin.y = stoppingOffset(origin.y, size.height, viewport.height, insets.top, insets.bottom, view.pagingEnabled);
    [view setContentOffset:origin animated:NO];
}

static void spring(id cls, SEL selector, double duration, CGFloat bounce, CGFloat velocity,
                   double delay, UIViewAnimationOptions options, void (^animations)(void),
                   void (^completion)(BOOL)) {
    [cls animateWithDuration:duration delay:delay usingSpringWithDamping:MAX(.01, MIN(1., 1. - bounce))
       initialSpringVelocity:velocity options:options animations:animations completion:completion];
}

static const char *stringValue(id value) {
    return [value isKindOfClass:NSString.class] ? [value UTF8String] : NULL;
}

__attribute__((constructor))
static void activate(void) {
    char path[4096];
    uint32_t size = sizeof path;
    if (_NSGetExecutablePath(path, &size) || !encore_application_path(path)) return;
    @autoreleasepool {
        NSBundle *bundle = NSBundle.mainBundle;
        const uint32_t host = ELHostVersion();
        const char *identifier = bundle.bundleIdentifier.UTF8String;
        const char *type = stringValue(bundle.infoDictionary[@"CFBundlePackageType"]);
        const char *minimum = stringValue(encoreRequiredVersion(bundle.infoDictionary));
        if (!encore_eligible(host, identifier, type, minimum)) return;
        encore_allow_kernel_mistakes();           // here before the app's own libraries start: Netflix's makes such a mistake as it loads
        install_ui_traits();
        install_controls();
        add_missing(objc_getMetaClass("UIView"),
                    "animateWithSpringDuration:bounce:initialSpringVelocity:delay:options:animations:completion:",
                    (IMP)spring, "v@:ddddQ@?@?");
    }
}
