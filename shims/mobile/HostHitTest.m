// SwiftUI wraps each UIViewRepresentable in a PlatformViewHost. If the represented view turns a touch down (its own
// hitTest: returns nil or pointInside:withEvent: returns NO), iOS 16/17's wrapper takes the touch itself and whatever
// is below never sees it; newer versions let it through.
//
// In addition, iOS 16/17's SwiftUI._UIGraphicsView inherits UIView's hitTest:withEvent:, so a fully transparent Color
// leaf (e.g. Color.clear or Color.opacity(0)) overlaid above a HostingScrollView intercepts touches and blocks scrolling
// even though it has no visible pixels, subviews, or UIKit gestures.
//
// Visible passive non-interactive represented views (no custom hit-testing override) keep iOS 16/17's behavior, which
// SwiftUI gestures attached to them rely on.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <string.h>

static BOOL layerHasVisibleDrawing(CALayer *layer, int depth) {
    if (!layer || layer.hidden || layer.opacity < 0.01f || depth > 8) return NO;
    static Class baseLayer;
    if (!baseLayer) baseLayer = objc_getClass("CALayer");
    if (baseLayer && layer.class != baseLayer) return YES;
    if (layer.contents != nil || layer.borderWidth > 0 || layer.shadowOpacity >= 0.01f) return YES;
    if (layer.backgroundColor && CGColorGetAlpha(layer.backgroundColor) >= 0.01) return YES;
    for (CALayer *sub in layer.sublayers) {
        if ([sub.delegate isKindOfClass:[UIView class]]) continue;
        if (layerHasVisibleDrawing(sub, depth + 1)) return YES;
    }
    return NO;
}

static BOOL isInvisibleSubtree(UIView *view, int depth) {
    if (!view || view.hidden || view.alpha < 0.01) return YES;
    if (depth > 8) return NO;
    if (view.backgroundColor && CGColorGetAlpha(view.backgroundColor.CGColor) >= 0.01) return NO;
    if (layerHasVisibleDrawing(view.layer, 0)) return NO;
    if ([view methodForSelector:@selector(drawRect:)] != [UIView instanceMethodForSelector:@selector(drawRect:)]) return NO;
    for (UIView *sub in view.subviews) {
        if (!isInvisibleSubtree(sub, depth + 1)) return NO;
    }
    return YES;
}

static BOOL isInvisibleNonInteractiveRoot(UIView *view) {
    if (view.userInteractionEnabled && !view.hidden && view.alpha >= 0.01) return NO;
    if (view.gestureRecognizers.count > 0) return NO;
    return isInvisibleSubtree(view, 0);
}

static BOOL overridesHitTesting(UIView *view) {
    static IMP basePointInside;
    static IMP baseHitTest;
    if (!basePointInside) {
        basePointInside = [UIView instanceMethodForSelector:@selector(pointInside:withEvent:)];
        baseHitTest = [UIView instanceMethodForSelector:@selector(hitTest:withEvent:)];
    }
    return [view methodForSelector:@selector(pointInside:withEvent:)] != basePointInside ||
           [view methodForSelector:@selector(hitTest:withEvent:)] != baseHitTest;
}

static UIView *EncoreHostHitTest(UIView *self, SEL command, CGPoint point, UIEvent *event) {
    struct objc_super parent = {self, class_getSuperclass(objc_getClass("_UIConstraintBasedLayoutHostingView"))};
    UIView *hit = ((UIView *(*)(struct objc_super *, SEL, CGPoint, UIEvent *))objc_msgSendSuper)(&parent, command, point, event);
    if (hit != self || !strstr(object_getClassName(self), "PlatformViewHost")) return hit;
    BOOL declined = NO;
    BOOL allPassThrough = self.subviews.count > 0 && self.gestureRecognizers.count == 0;
    for (UIView *view in self.subviews) {
        CGPoint local = [self convertPoint:point toView:view];
        if (!view.hidden && view.alpha >= 0.01 && view.userInteractionEnabled) {
            allPassThrough = NO;
            if (CGRectContainsPoint(view.bounds, local) &&
                ([view pointInside:local withEvent:event] || overridesHitTesting(view))) {
                declined = YES;
            }
        } else if (!overridesHitTesting(view) && !isInvisibleNonInteractiveRoot(view)) {
            allPassThrough = NO;
        }
    }
    // Claude's CoordinateBridge only tells where things are. It lies over the X of "Voice chat ended" in a window of its own (issue 299, by oryanfang).
    if (!declined && !allPassThrough && !strstr(object_getClassName(self), "CoordinateBridge")) return hit;
    // SwiftUI then looks for the touched view in its own tree, where the wrapper counts as long as it is interactive.
    // It does so while this event is delivered.
    self.userInteractionEnabled = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ self.userInteractionEnabled = YES; });
    return nil;
}

static Class gEncoreGraphicsViewClass;

static UIView *EncoreGraphicsHitTest(UIView *self, SEL command, CGPoint point, UIEvent *event) {
    struct objc_super parent = {self, class_getSuperclass(gEncoreGraphicsViewClass)};
    UIView *hit = ((UIView *(*)(struct objc_super *, SEL, CGPoint, UIEvent *))objc_msgSendSuper)(&parent, command, point, event);
    if (hit != self) return hit;
    if (self.subviews.count == 0 && self.gestureRecognizers.count == 0) {
        static Class baseLayer;
        if (!baseLayer) baseLayer = objc_getClass("CALayer");
        CALayer *layer = self.layer;
        if ((!baseLayer || layer.class == baseLayer) && layer.contents == nil &&
            layer.sublayers.count == 0 && layer.borderWidth == 0 && layer.shadowOpacity < 0.01f) {
            CGFloat bgA = self.backgroundColor ? CGColorGetAlpha(self.backgroundColor.CGColor) : 0.0;
            CGFloat lbgA = layer.backgroundColor ? CGColorGetAlpha(layer.backgroundColor) : 0.0;
            if (bgA < 0.01 && lbgA < 0.01) return nil;
        }
    }
    return hit;
}

static void installGraphicsHitTest(void) {
    if (gEncoreGraphicsViewClass) return;
    Class gfx = objc_getClass("SwiftUI._UIGraphicsView");
    if (!gfx) return;
    SEL command = @selector(hitTest:withEvent:);
    Method inherited = class_getInstanceMethod(gfx, command);
    if (!inherited) return;
    gEncoreGraphicsViewClass = gfx;
    if (!class_addMethod(gfx, command, (IMP)EncoreGraphicsHitTest, method_getTypeEncoding(inherited)))
        gEncoreGraphicsViewClass = Nil;   // not if it has its own
}

__attribute__((constructor)) static void EncoreInstallHostHitTest(void) {
    Class host = objc_getClass("_UIConstraintBasedLayoutHostingView");
    SEL command = @selector(hitTest:withEvent:);
    Method inherited = host ? class_getInstanceMethod(host, command) : NULL;
    if (inherited) class_addMethod(host, command, (IMP)EncoreHostHitTest, method_getTypeEncoding(inherited));   // not if it has its own
    installGraphicsHitTest();
    dispatch_async(dispatch_get_main_queue(), ^{ installGraphicsHitTest(); });
}
