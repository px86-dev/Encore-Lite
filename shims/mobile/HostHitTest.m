// SwiftUI wraps each UIViewRepresentable in a PlatformViewHost. If the represented view turns a touch down (its own
// hitTest: returns nil), iOS 16's wrapper takes the touch itself and whatever is below never sees it; newer versions let
// it through. Claude lays such a view over its send button, for the menu on a long press, so the button did nothing.
//
// Only two cases change: a represented view that declined the touch itself, or an invisible non-drawing probe
// (no subviews, gestures, visible background, custom layer, or drawRect:) with no gesture recognizers on its host.
// Visible non-interactive represented views keep iOS 16's behavior, which SwiftUI gestures attached to them rely on.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <string.h>

static BOOL isInvisibleProbe(UIView *view) {
    if (view.userInteractionEnabled && !view.hidden && view.alpha >= 0.01) return NO;
    if (view.subviews.count > 0 || view.gestureRecognizers.count > 0) return NO;
    if (view.backgroundColor && CGColorGetAlpha(view.backgroundColor.CGColor) >= 0.01) return NO;
    static Class baseLayer;
    if (!baseLayer) baseLayer = objc_getClass("CALayer");
    CALayer *layer = view.layer;
    if (baseLayer && layer.class != baseLayer) return NO;
    if (layer.sublayers.count > 0 || layer.contents != nil || layer.borderWidth > 0) return NO;
    if (layer.backgroundColor && CGColorGetAlpha(layer.backgroundColor) >= 0.01) return NO;
    if ([view methodForSelector:@selector(drawRect:)] != [UIView instanceMethodForSelector:@selector(drawRect:)]) return NO;
    return YES;
}

static UIView *EncoreHostHitTest(UIView *self, SEL command, CGPoint point, UIEvent *event) {
    struct objc_super parent = {self, class_getSuperclass(objc_getClass("_UIConstraintBasedLayoutHostingView"))};
    UIView *hit = ((UIView *(*)(struct objc_super *, SEL, CGPoint, UIEvent *))objc_msgSendSuper)(&parent, command, point, event);
    if (hit != self || !strstr(object_getClassName(self), "PlatformViewHost")) return hit;
    BOOL declined = NO;
    BOOL allInvisibleProbes = self.subviews.count > 0 && self.gestureRecognizers.count == 0;
    for (UIView *view in self.subviews) {
        if (!view.hidden && view.alpha >= 0.01 && view.userInteractionEnabled) {
            allInvisibleProbes = NO;
            if ([view pointInside:[self convertPoint:point toView:view] withEvent:event]) declined = YES;
        } else if (!isInvisibleProbe(view)) {
            allInvisibleProbes = NO;
        }
    }
    // Claude's CoordinateBridge only tells where things are. It lies over the X of "Voice chat ended" in a window of its own (issue 299, by oryanfang).
    // Otherwise the view was asked just now and returned nil, or `hit` would not be self.
    if (!declined && !allInvisibleProbes && !strstr(object_getClassName(self), "CoordinateBridge")) return hit;
    // SwiftUI then looks for the touched view in its own tree, where the wrapper counts as long as it is interactive.
    // It does so while this event is delivered.
    self.userInteractionEnabled = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ self.userInteractionEnabled = YES; });
    return nil;
}

__attribute__((constructor)) static void EncoreInstallHostHitTest(void) {
    Class host = objc_getClass("_UIConstraintBasedLayoutHostingView");
    SEL command = @selector(hitTest:withEvent:);
    Method inherited = host ? class_getInstanceMethod(host, command) : NULL;
    if (inherited) class_addMethod(host, command, (IMP)EncoreHostHitTest, method_getTypeEncoding(inherited));   // not if it has its own
}
