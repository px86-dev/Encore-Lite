#import <UIKit/UIKit.h>
#import "GlassPolicy17.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <stdatomic.h>
#include <unistd.h>

#import "GlassBackground17.inc"

int32_t encoreUsesGlass17(void) {
    static dispatch_once_t once;
    static int32_t enabled;
    dispatch_once(&once, ^{
        @autoreleasepool {
            enabled = encoreWantsGlass17(NSBundle.mainBundle.infoDictionary);
        }
    });
    return enabled;
}

extern void encoreGlassAccessories17(UIVisualEffectView *host, BOOL enabled);
extern void encoreMarkTabShelf17(UIView *shelf);
extern void encoreReapplyCornerConfiguration17(UIView *view);
extern void encoreRefreshBarBadge17(UIBarButtonItem *item);
extern void encoreSetVisualEffectRaw17(id host, id effect);

// A toolbar search placement getter must yield a stable, actionable item.
// A weak owner keeps the item's UIAction from retaining the navigation item.
UIBarButtonItem *encoreSearchPlacement17(UINavigationItem *owner) {
    static char key;
    UIBarButtonItem *item = objc_getAssociatedObject(owner, &key);
    if (item) return item;
    __weak UINavigationItem *weakOwner = owner;
    UIAction *action = [UIAction actionWithHandler:^(__kindof UIAction *sender) {
        UISearchController *controller = weakOwner.searchController;
        if (!controller) return;
        controller.active = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (controller.isActive && controller.searchBar.window) {
                [controller.searchBar.searchTextField becomeFirstResponder];
            }
        });
    }];
    item = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemSearch
                                                primaryAction:action menu:nil];
    objc_setAssociatedObject(owner, &key, item, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return item;
}

void encoreSetBarImage17(UIBarButtonItem *item, UIImage *image, id transition) {
    UIView *view = item.customView;
    if (!view && [item respondsToSelector:sel_registerName("view")]) {
        id v = ((id(*)(id, SEL))objc_msgSend)(item, sel_registerName("view"));
        if ([v isKindOfClass:UIView.class]) view = v;
    }
    if (view.window && transition && !UIAccessibilityIsReduceMotionEnabled() && item.image != image) {
        CATransition *fade = [CATransition animation];
        fade.type = kCATransitionFade;
        fade.duration = 0.18;
        [view.layer addAnimation:fade forKey:@"encore.symbol"];
    }
    item.image = image;
}

static _Atomic(uintptr_t) origButtonConfig17;

static void encoreSetButtonConfig17(UIButton *button, SEL cmd, UIButtonConfiguration *config) {
    void (*apply)(id, SEL, id) = (void (*)(id, SEL, id))atomic_load_explicit(&origButtonConfig17, memory_order_acquire);
    if (config.image && button.window && button.currentImage && ![button.currentImage isEqual:config.image] &&
        !UIAccessibilityIsReduceMotionEnabled() && UIView.areAnimationsEnabled) {
        SEL getter = sel_registerName("symbolContentTransition");
        id transition = [config respondsToSelector:getter] ? ((id (*)(id, SEL))objc_msgSend)(config, getter) : nil;
        UIImageView *image = transition ? button.imageView : nil;
        if (image && !image.hidden) {
            // Animate the image layer alone. Do not replace the image view,
            // reassign its image, or disturb the button's configuration handler.
            CATransition *fade = [CATransition animation];
            fade.type = kCATransitionFade;
            fade.duration = 0.20;
            [image.layer addAnimation:fade forKey:@"encore.button.symbol"];
        }
    }
    apply(button, cmd, config);
}

void encoreEnableSymbolTransition17(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SEL selector = @selector(setConfiguration:);
        Method method = class_getInstanceMethod(UIButton.class, selector);
        if (!method) return;
        atomic_store_explicit(&origButtonConfig17, (uintptr_t)method_getImplementation(method), memory_order_release);
        class_replaceMethod(UIButton.class, selector, (IMP)encoreSetButtonConfig17, method_getTypeEncoding(method));
    });
}

// Only observe the layer whose bounds drive a dynamic corner. The token
// belongs to its view and is released when a fixed corner replaces it.
static char encoreDynamicCornerKey;
@interface EncoreBounds17 : NSObject
@property(nonatomic, weak) UIView *view;
@property(nonatomic, strong) CALayer *observed;
@end
@implementation EncoreBounds17
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)ctx {
    if (ctx != &encoreDynamicCornerKey) {
        [super observeValueForKeyPath:key ofObject:object change:change context:ctx];
        return;
    }
    if (CGSizeEqualToSize([change[NSKeyValueChangeOldKey] CGRectValue].size,
                          [change[NSKeyValueChangeNewKey] CGRectValue].size)) return;
    UIView *view = self.view;
    if (view) encoreReapplyCornerConfiguration17(view);
}
- (void)dealloc {
    [_observed removeObserver:self forKeyPath:@"bounds" context:&encoreDynamicCornerKey];
}
@end
void encoreTrackCornerView17(void *viewPtr, BOOL dynamic) {
    if (!viewPtr) return;
    UIView *view = (__bridge UIView *)viewPtr;
    EncoreBounds17 *observer = objc_getAssociatedObject(view,&encoreDynamicCornerKey);
    if (dynamic == (observer != nil)) return;
    if (dynamic) {
        observer = [EncoreBounds17 new];
        observer.view = view;
        observer.observed = view.layer;
        [view.layer addObserver:observer forKeyPath:@"bounds" options:NSKeyValueObservingOptionOld |
            NSKeyValueObservingOptionNew context:&encoreDynamicCornerKey];
    }
    objc_setAssociatedObject(view,&encoreDynamicCornerKey,dynamic ? observer : nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static _Atomic(uintptr_t) origBarItemSetCustomViewPtr;
static void encoreBarItemSetCustomView17(id self, SEL _cmd, UIView *view) {
    void (*orig)(id, SEL, UIView *) = (void (*)(id, SEL, UIView *))atomic_load_explicit(&origBarItemSetCustomViewPtr, memory_order_acquire);
    orig(self, _cmd, view);
    encoreRefreshBarBadge17((UIBarButtonItem *)self);
}

void encoreEnableBarBadge17(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Method m = class_getInstanceMethod(UIBarButtonItem.class, @selector(setCustomView:));
        if (m) {
            atomic_store_explicit(&origBarItemSetCustomViewPtr, (uintptr_t)method_getImplementation(m), memory_order_release);
            method_setImplementation(m, (IMP)encoreBarItemSetCustomView17);
        }
    });
}

UIVisualEffect *encoreGlassBlur(BOOL clear) {
    return [UIBlurEffect effectWithStyle:clear ? UIBlurEffectStyleSystemUltraThinMaterial : UIBlurEffectStyleSystemThinMaterial];
}

// Only the decorative layer belongs to us. Never clip, transform, recolor
// or change the hit testing of the host or any of its application views.
static char encoreGlassRimKey;

@interface EncoreGlassRim17 : UIView
@property (nonatomic, strong) UIColor *wash;
@property (nonatomic) BOOL clearGlass;
@property (nonatomic) BOOL prominentGlass;
@property (nonatomic) BOOL isContainer;
@property (nonatomic) CGFloat containerSpacing;
@property (nonatomic) BOOL suppressedContainerBlur;
@property (nonatomic) BOOL appliedDefaultCorner;
@property (nonatomic) CGFloat appliedCornerRadius;
@property (nonatomic) CACornerMask originalCorners, appliedCorners;
@property (nonatomic, copy) CALayerCornerCurve originalCurve, appliedCurve;
@property (nonatomic) BOOL ownsClip, externalStroke;
@property (nonatomic, weak) UIVisualEffectView *host;
@property (nonatomic, strong) CAGradientLayer *edge;
@property (nonatomic, strong) CALayer *outline;
@property (nonatomic, strong) CAGradientLayer *highlight;
@property (nonatomic, strong) CAGradientLayer *reflection;
@property (nonatomic, strong) CAShapeLayer *bridges;
@property (nonatomic) BOOL retriedCorner;
@property (nonatomic) BOOL accessoriesPending;
@property (nonatomic, strong) UIGestureRecognizer *observer;
@end

// Stay in Possible until the touch ends. Recognizing a gesture here could
// cancel another recognizer or delay an application button's action.
@interface EncoreGlassPress17 : UIGestureRecognizer
@property (nonatomic, weak) EncoreGlassRim17 *rim;
@end

@implementation EncoreGlassPress17
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (void)moveLight:(UITouch *)touch {
    EncoreGlassRim17 *rim = self.rim;
    if (!rim || CGRectIsEmpty(rim.bounds) || UIAccessibilityIsReduceMotionEnabled()) return;
    CGPoint p = [touch locationInView:rim];
    CGFloat x = p.x / rim.bounds.size.width, y = p.y / rim.bounds.size.height;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    rim.highlight.startPoint = CGPointMake(x, y);
    rim.highlight.endPoint = CGPointMake(x + 0.62, y + 1.25);
    [CATransaction commit];
}
- (void)showHighlight:(BOOL)down {
    [CATransaction begin];
    [CATransaction setDisableActions:UIAccessibilityIsReduceMotionEnabled()];
    [CATransaction setAnimationDuration:down ? 0.08 : 0.2];
    self.rim.highlight.opacity = down ? 0.2 : 0;
    [CATransaction commit];
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self moveLight:touches.anyObject];
    [self showHighlight:YES];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self moveLight:touches.anyObject];
    [self showHighlight:CGRectContainsPoint(self.view.bounds, [touches.anyObject locationInView:self.view])];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self showHighlight:NO];
    self.state = UIGestureRecognizerStateFailed;
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self showHighlight:NO];
    self.state = UIGestureRecognizerStateFailed;
}
- (void)reset {
    [super reset];
    [self showHighlight:NO];
}
@end

static void encoreGlassRects(UIView *container, UIView *root, NSMutableArray<NSValue *> *rects) {
    NSMutableArray<UIView *> *pending = [container.subviews mutableCopy];
    while (pending.count) {
        UIView *sub = pending.lastObject;
        [pending removeLastObject];
        if (sub.hidden || sub.alpha <= 0 || [sub isKindOfClass:EncoreGlassRim17.class]) continue;
        if ([sub isKindOfClass:UIVisualEffectView.class] && objc_getAssociatedObject(sub, &encoreGlassRimKey)) {
            CGRect rect = [sub convertRect:sub.bounds toView:root];
            if (!CGRectIsEmpty(rect) && CGRectIntersectsRect(rect, root.bounds))
                [rects addObject:[NSValue valueWithCGRect:rect]];
        } else if (![sub isKindOfClass:UIScrollView.class]) {
            [pending addObjectsFromArray:sub.subviews];
        }
    }
}

// The spacing specifies a merge distance. Keep the actual controls and
// hit targets stationary. Draw a narrow, curved waist in the gap only.
static UIBezierPath *encoreGlassBridges(NSArray<NSValue *> *rects, CGFloat spacing) {
    UIBezierPath *path = [UIBezierPath bezierPath];
    if (!(spacing > 0) || !isfinite(spacing)) return path;
    rects = [rects sortedArrayUsingComparator:^NSComparisonResult(NSValue *v, NSValue *w) {
        CGFloat x = CGRectGetMinX(v.CGRectValue), y = CGRectGetMinX(w.CGRectValue);
        return x < y ? NSOrderedAscending : x > y ? NSOrderedDescending : NSOrderedSame;
    }];
    CGAffineTransform transpose = CGAffineTransformMake(0, 1, 1, 0, 0, 0);
    for (NSUInteger i = 0; i < rects.count; ++i) {
        for (NSUInteger j = i + 1; j < rects.count; ++j) {
            CGRect a = rects[i].CGRectValue, b = rects[j].CGRectValue;
            if (CGRectGetMinX(b) - CGRectGetMaxX(a) >= spacing) break;
            if (CGRectIntersectsRect(a, b)) continue;
            BOOL vertical = CGRectGetMaxY(a) <= CGRectGetMinY(b) || CGRectGetMaxY(b) <= CGRectGetMinY(a);
            if (vertical) {
                a = CGRectApplyAffineTransform(a, transpose);
                b = CGRectApplyAffineTransform(b, transpose);
            }
            if (CGRectGetMidX(a) > CGRectGetMidX(b)) { CGRect t = a; a = b; b = t; }
            CGFloat gap = CGRectGetMinX(b) - CGRectGetMaxX(a);
            CGFloat top = MAX(CGRectGetMinY(a), CGRectGetMinY(b));
            CGFloat bottom = MIN(CGRectGetMaxY(a), CGRectGetMaxY(b));
            if (gap < 0 || gap >= spacing || bottom <= top) continue;
            CGFloat r = MIN((bottom-top)*0.37, MIN(a.size.width,b.size.width)*0.5) * sqrt(1.0 - gap / spacing);
            CGFloat y = (top+bottom) / 2;
            CGFloat l = CGRectGetMaxX(a)-r*0.55, u = CGRectGetMinX(b)+r*0.55;
            UIBezierPath *bridge = [UIBezierPath bezierPath];
            [bridge moveToPoint:CGPointMake(l, y-r)];
            [bridge addQuadCurveToPoint:CGPointMake(u,y-r) controlPoint:CGPointMake((l+u)/2,y)];
            [bridge addLineToPoint:CGPointMake(u,y+r)];
            [bridge addQuadCurveToPoint:CGPointMake(l,y+r) controlPoint:CGPointMake((l+u)/2,y)];
            [bridge closePath];
            if (vertical) [bridge applyTransform:transpose];
            [path appendPath:bridge];
        }
    }
    return path;
}

@implementation EncoreGlassRim17
// A reused effect view may already be rounded or clipped by its owner.
// Only undo our own mutations, never reset the app's replacement values.
- (void)restoreHostGeometry {
    UIVisualEffectView *host = self.host;
    if (self.appliedDefaultCorner) {
        if (host.layer.cornerRadius == self.appliedCornerRadius) host.layer.cornerRadius = 0;
        if (host.layer.maskedCorners == self.appliedCorners) host.layer.maskedCorners = self.originalCorners;
        if ([host.layer.cornerCurve isEqual:self.appliedCurve]) host.layer.cornerCurve = self.originalCurve;
        self.appliedDefaultCorner = NO;
    }
    if (self.ownsClip && host.clipsToBounds) host.clipsToBounds = NO;
    self.ownsClip = NO;
}
+ (Class)layerClass { return CAGradientLayer.class; }
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.clipsToBounds = YES;
        self.opaque = NO;
        self.layer.backgroundColor = UIColor.systemBackgroundColor.CGColor;
        _edge = [CAGradientLayer layer];
        _outline = [CALayer layer];
        _outline.borderColor = UIColor.whiteColor.CGColor;
        _edge.mask = _outline;
        _reflection = [CAGradientLayer layer];
        _reflection.type = kCAGradientLayerRadial;
        _reflection.startPoint = CGPointMake(0.22, -0.14);
        _reflection.endPoint = CGPointMake(0.90, 0.61);
        [self.layer addSublayer:_reflection];
        _highlight = [CAGradientLayer layer];
        _highlight.type = kCAGradientLayerRadial;
        _highlight.startPoint = CGPointMake(0.5, 0.5);
        _highlight.endPoint = CGPointMake(1.12, 1.75);
        _highlight.colors = @[(id)UIColor.whiteColor.CGColor, (id)[UIColor.whiteColor colorWithAlphaComponent:0].CGColor];
        _highlight.opacity = 0;
        [self.layer addSublayer:_highlight];
        [self.layer addSublayer:_edge];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(transparencyChanged:)
             name:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    }
    return self;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (void)transparencyChanged:(NSNotification *)note { [self setNeedsLayout]; }
static void encoreMaybeDumpGlassTree17(UIView *anchor) {
#if defined(ENCORE_GLASS_DIAGNOSTICS)
    static dispatch_once_t once;
    static BOOL triggered;
    dispatch_once(&once, ^{
        NSString *trigger = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/encore-dump-glass"];
        triggered = access(trigger.fileSystemRepresentation,F_OK) == 0;
    });
    if (!triggered) return;
    static CFTimeInterval lastDump = 0;
    CFTimeInterval now = CFAbsoluteTimeGetCurrent();
    if (now - lastDump < 2.0) return;
    lastDump = now;
    UIWindow *win = anchor.window;
    if (!win) return;
    NSMutableString *out = [NSMutableString stringWithFormat:@"=== Encore Glass Tree (%.1f) win=%.0fx%.0f ===\n",
        now, win.bounds.size.width, win.bounds.size.height];
    __block void (^walk)(UIView *, int) = nil;
    __weak __block void (^weakWalk)(UIView *, int) = nil;
    walk = ^(UIView *v, int depth) {
        if (!v || depth > 16 || out.length > 64000) return;
        NSString *cls = NSStringFromClass(v.class);
        CGRect f = [v convertRect:v.bounds toView:win];
        NSMutableString *extra = [NSMutableString string];
        if ([v isKindOfClass:UILabel.class]) {
            [extra appendString:@" label"];
        } else if ([v isKindOfClass:UIImageView.class]) {
            UIImage *img = ((UIImageView *)v).image;
            if (img) [extra appendFormat:@" img=%.0fx%.0f", img.size.width, img.size.height];
        } else if ([v isKindOfClass:UIButton.class]) {
            UIButton *b = (UIButton *)v;
            if (b.currentTitle.length || b.configuration.title.length) [extra appendString:@" hasTitle=1"];
            if (b.currentImage || b.configuration.image) [extra appendString:@" hasImg=1"];
        } else if ([v isKindOfClass:UIVisualEffectView.class]) {
            EncoreGlassRim17 *r = objc_getAssociatedObject(v, &encoreGlassRimKey);
            if (r) [extra appendFormat:@" glass(cont=%d,clr=%d,prom=%d)", r.isContainer, r.clearGlass, r.prominentGlass];
        }
        BOOL interesting = extra.length > 0 || [v isKindOfClass:UIStackView.class] ||
            [cls containsString:@"Toolbar"] || [cls containsString:@"NavigationBar"] ||
            [cls containsString:@"Glass"] || [cls containsString:@"Hosting"] ||
            [cls containsString:@"FormatIcon"] || [cls hasSuffix:@".Fab"] ||
            [cls containsString:@"DropShadow"] || [cls containsString:@"Popover"] ||
            [cls containsString:@"Background"];
        if (interesting || depth <= 5) {
            [out appendFormat:@"%*s%@ f=(%.1f,%.1f,%.1f,%.1f) r=%.1f clip=%d hid=%d a=%.2f subs=%lu%@\n",
                depth * 2, "", cls, f.origin.x, f.origin.y, f.size.width, f.size.height,
                v.layer.cornerRadius, v.clipsToBounds, v.isHidden, v.alpha, (unsigned long)v.subviews.count, extra];
        }
        void (^strongWalk)(UIView *, int) = weakWalk;
        for (UIView *sub in v.subviews) {
            if (strongWalk) strongWalk(sub, depth + 1);
        }
    };
    weakWalk = walk;
    walk(win, 0);
    NSString *docOut = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/encore-glass-tree.txt"];
    [out writeToFile:docOut atomically:YES encoding:NSUTF8StringEncoding error:nil];
#endif
}

- (void)scheduleAccessories {
    if (self.accessoriesPending || !self.host || !encoreUsesGlass17()) return;
    self.accessoriesPending = YES;
    __weak EncoreGlassRim17 *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        EncoreGlassRim17 *rim = weakSelf;
        rim.accessoriesPending = NO;
        UIVisualEffectView *host = rim.host;
        if (host && objc_getAssociatedObject(host, &encoreGlassRimKey) == rim) {
            encoreGlassAccessories17(host, host.window != nil);
        }
    });
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self setNeedsLayout];
    [self scheduleAccessories];
}
- (void)safeAreaInsetsDidChange {
    [super safeAreaInsetsDidChange];
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    UIVisualEffectView *host = self.host;
    UIWindow *window = host.window;
    CGRect region = window.safeAreaLayoutGuide.layoutFrame;
    if (CGRectIsEmpty(region)) region = window.bounds;
    CGRect frame = window ? [host convertRect:host.bounds toView:window] : CGRectZero;
    CGFloat pixel = window ? 1.0 / window.screen.scale : 0;
    BOOL coversPage = !window || CGRectIsEmpty(region) ||
        encoreGlassPage17(frame,host.bounds.size,region,window.screen.scale);
    if (!encoreUsesGlass17()) {
        // Only an explicit glass request reaches this path. Preserve the
        // native material for controls on legacy clients and an opaque
        // full-page backing without installing any interaction or rim.
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        self.edge.hidden = self.highlight.hidden = self.reflection.hidden = YES;
        self.layer.backgroundColor = coversPage
            ? [UIColor.systemBackgroundColor resolvedColorWithTraitCollection:self.traitCollection].CGColor
            : UIColor.clearColor.CGColor;
        [CATransaction commit];
        return;
    }
    [self scheduleAccessories];
    self.bridges.hidden = YES;
    if (self.isContainer && host) {
        // A container only merges its children. Page-sized member effects
        // supply their own backing, while distant controls leave gaps clear.
        NSMutableArray<NSValue *> *children = [NSMutableArray array];
        encoreGlassRects(host.contentView, self, children);
        if (children.count) {
            if (!self.suppressedContainerBlur) {
                self.suppressedContainerBlur = YES;
                encoreSetVisualEffectRaw17(host, nil);
            }
            [self restoreHostGeometry];
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            CAGradientLayer *wash = (CAGradientLayer *)self.layer;
            wash.backgroundColor = UIColor.clearColor.CGColor;
            wash.colors = nil;
            self.edge.hidden = self.highlight.hidden = self.reflection.hidden = YES;
            if (children.count > 1 && self.containerSpacing > 0) {
                if (!self.bridges) {
                    self.bridges = [CAShapeLayer layer];
                    [self.layer addSublayer:self.bridges];
                }
                self.bridges.frame = self.bounds;
                self.bridges.path = encoreGlassBridges(children, self.containerSpacing).CGPath;
                self.bridges.fillColor = [UIColor.secondarySystemBackgroundColor colorWithAlphaComponent:
                    UIAccessibilityIsReduceTransparencyEnabled() ? 1 : 0.7].CGColor;
                self.bridges.hidden = NO;
            }
            [CATransaction commit];
            encoreMaybeDumpGlassTree17(self);
            return;
        }
    }
    if (self.suppressedContainerBlur) {
        self.suppressedContainerBlur = NO;
        encoreSetVisualEffectRaw17(host, encoreGlassBlur(self.clearGlass));
    }
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL high = self.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh;
    BOOL reduceTransparency = UIAccessibilityIsReduceTransparencyEnabled();
    BOOL cover = coversPage;
    // A material-only container is a panel even when it has just one row.
    BOOL panel = self.isContainer && !cover;
    BOOL solid = cover || panel || reduceTransparency;
    UIColor *ink = (dark || self.prominentGlass) ? UIColor.whiteColor : UIColor.blackColor;
    UIColor *base = [UIColor colorWithWhite:dark ? (panel ? 0.14 : 0.16) : 0.96 alpha:1];
    UIColor *tint = [self.wash resolvedColorWithTraitCollection:self.traitCollection];
    CGFloat amount = self.clearGlass ? 0.14 : 0.24;
    CAGradientLayer *wash = (CAGradientLayer *)self.layer;
    // Inside UIButton's _UISystemBackgroundView, UIKit owns the exact cornerStyle
    // (.capsule, .large, .medium). Never override host.layer.cornerRadius there.
    BOOL inSystemBg = host.superview && [NSStringFromClass(host.superview.class) containsString:@"Background"];
    if (cover || inSystemBg || host.layer.mask ||
        (self.appliedDefaultCorner && host.layer.cornerRadius != self.appliedCornerRadius)) {
        [self restoreHostGeometry];
    }
    CALayer *corners = nil;
    if (host.layer.cornerRadius > 0 && !self.appliedDefaultCorner) corners = host.layer;
    else if (host.superview.layer.cornerRadius > 0) corners = host.superview.layer;
    else if (host.superview.superview.layer.cornerRadius > 0 && inSystemBg) corners = host.superview.superview.layer;
    else corners = self.superview.layer;

    CGFloat radius = cover ? 0 : corners.cornerRadius;
    CACornerMask masked = corners.maskedCorners ?: (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner);
    CALayerCornerCurve curve = corners.cornerCurve ?: kCACornerCurveContinuous;
    if (inSystemBg && !cover) {
        if (radius <= 0 && !CGRectIsEmpty(self.bounds)) {
            radius = MIN(self.bounds.size.width, self.bounds.size.height) * 0.5;
            curve = kCACornerCurveContinuous;
            if (!self.retriedCorner) {
                self.retriedCorner = YES;
                __weak EncoreGlassRim17 *weakSelf = self;
                dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf setNeedsLayout]; });
            }
        }
    } else if (!cover && radius <= 0 && host && !host.layer.mask && !CGRectIsEmpty(self.bounds)) {
        CGFloat half = MIN(self.bounds.size.width, self.bounds.size.height) * 0.5;
        radius = panel ? MIN(24.0, half) : half;
        masked = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner;
        curve = kCACornerCurveContinuous;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (host && !inSystemBg && !cover && !host.layer.mask && radius > 0) {
        if (self.appliedDefaultCorner || host.layer.cornerRadius <= 0) {
            if (!self.appliedDefaultCorner) {
                self.originalCorners = host.layer.maskedCorners;
                self.originalCurve = host.layer.cornerCurve;
            }
            self.appliedDefaultCorner = YES;
            self.appliedCornerRadius = radius;
            self.appliedCorners = masked;
            self.appliedCurve = curve;
            host.layer.cornerRadius = radius;
            host.layer.maskedCorners = masked;
            host.layer.cornerCurve = curve;
        }
        if (!host.clipsToBounds) {
            self.ownsClip = YES;
            host.clipsToBounds = YES;
        }
    }
    wash.masksToBounds = YES;
    wash.cornerRadius = self.outline.cornerRadius = MAX(0, radius-pixel);
    wash.maskedCorners = self.outline.maskedCorners = masked;
    wash.cornerCurve = self.outline.cornerCurve = curve;
    // Keep the tint behind the content. The luminous stroke must stay
    // above opaque labels, gradients and any button background image.
    if (host && self.edge.superlayer != host.contentView.layer) {
        [self.edge removeFromSuperlayer];
        self.edge.zPosition = 1;
        [host.contentView.layer addSublayer:self.edge];
    }
    self.edge.frame = self.frame;
    self.outline.frame = self.edge.bounds;
    self.highlight.frame = self.bounds;
    self.outline.borderWidth = high ? 1.5 : 0.85;
    self.reflection.frame = self.bounds;
    self.reflection.hidden = cover || reduceTransparency;
    self.reflection.colors = @[(id)[UIColor.whiteColor colorWithAlphaComponent:self.clearGlass ? 0.12 : 0.19].CGColor,
        (id)[UIColor.whiteColor colorWithAlphaComponent:0.0].CGColor];
    wash.startPoint = CGPointMake(0.5, 0);
    wash.endPoint = CGPointMake(0.5, 1);
    self.edge.startPoint = CGPointZero;
    self.edge.endPoint = CGPointMake(1, 1);
    CGFloat baseAlpha = solid ? 1.0
        : ((self.prominentGlass || self.clearGlass) ? 0.035 : (high ? 0.42 : 0.14));
    wash.backgroundColor = [base colorWithAlphaComponent:baseAlpha].CGColor;
    CGFloat topSpec = self.prominentGlass ? 0.19 : (panel ? (dark ? 0.06 : 0.12) : (self.clearGlass ? 0.06 : 0.10));
    CGFloat botCaustic = self.prominentGlass ? 0.22 : (panel ? (dark ? 0.06 : 0.10) : (dark ? 0.10 : 0.16));
    wash.locations = @[@0, @0.23, @0.78, @1];
    wash.colors = (cover || reduceTransparency) ? nil : @[(id)[UIColor.whiteColor colorWithAlphaComponent:topSpec].CGColor,
                    (id)[tint ?: UIColor.whiteColor colorWithAlphaComponent:tint ? amount * CGColorGetAlpha(tint.CGColor) : 0.04].CGColor,
                    (id)[UIColor.blackColor colorWithAlphaComponent:dark ? 0.10 : 0.04].CGColor,
                    (id)[UIColor.whiteColor colorWithAlphaComponent:botCaustic].CGColor];
    id glint = (id)[UIColor.whiteColor colorWithAlphaComponent:self.prominentGlass ? 0.85 : (dark ? 0.64 : 0.88)].CGColor;
    id caustic = (id)[UIColor.whiteColor colorWithAlphaComponent:self.prominentGlass ? 0.45 : (dark ? 0.30 : 0.48)].CGColor;
    id shade = (id)[ink colorWithAlphaComponent:high ? 0.72 : (dark ? 0.24 : 0.20)].CGColor;
    self.edge.colors = @[glint, shade, (id)[ink colorWithAlphaComponent:0.05].CGColor, caustic, glint];
    self.edge.locations = @[@0, @0.23, @0.55, @0.87, @1];
    if (cover) {
        // Reusing a pressed control as a page cover must not interpolate
        // from the old translucent background, even inside an animation.
        [wash removeAnimationForKey:@"backgroundColor"];
        [wash removeAnimationForKey:@"colors"];
    }
    self.edge.hidden = cover || self.externalStroke;
    self.highlight.hidden = cover;
    [CATransaction commit];
    encoreMaybeDumpGlassTree17(self);
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self setNeedsLayout];
}
@end

void encoreNudgeGlassRim17(void *viewPtr) {
    if (!viewPtr) return;
    UIView *view = (__bridge UIView *)viewPtr;
    EncoreGlassRim17 *rim = objc_getAssociatedObject(view, &encoreGlassRimKey);
    if (rim) [rim setNeedsLayout];
}

void encoreUpdateGlassRim(UIVisualEffectView *host, BOOL enabled, UIColor *color, BOOL clear, BOOL interactive, BOOL container, CGFloat spacing, BOOL prominent) {
    if (!host) return;
    if (enabled && !encoreUsesGlass17()) interactive = NO;
    EncoreGlassRim17 *rim = objc_getAssociatedObject(host, &encoreGlassRimKey);
    if (rim.observer && (!enabled || !interactive)) {
        [host removeGestureRecognizer:rim.observer];
        rim.observer = nil;
        rim.highlight.opacity = 0;
    }
    if (!enabled) {
        if (rim) {
            [rim restoreHostGeometry];
            if (encoreUsesGlass17()) encoreGlassAccessories17(host, NO);
            [rim.edge removeFromSuperlayer];
            [rim removeFromSuperview];
            objc_setAssociatedObject(host, &encoreGlassRimKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!rim) {
        rim = [[EncoreGlassRim17 alloc] initWithFrame:host.contentView.bounds];
        rim.host = host;
        rim.layer.zPosition = -1;
        objc_setAssociatedObject(host, &encoreGlassRimKey, rim, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (rim.superview != host.contentView) {
        rim.frame = host.contentView.bounds;
        [host.contentView addSubview:rim];
    }
    if (interactive && !rim.observer) {
        EncoreGlassPress17 *press = [[EncoreGlassPress17 alloc] initWithTarget:nil action:NULL];
        press.cancelsTouchesInView = NO;
        press.delaysTouchesBegan = NO;
        press.delaysTouchesEnded = NO;
        press.rim = rim;
        [host addGestureRecognizer:press];
        rim.observer = press;
    }
    rim.wash = [color isKindOfClass:UIColor.class] ? color : nil;
    rim.clearGlass = clear;
    rim.prominentGlass = prominent;
    rim.isContainer = container;
    rim.containerSpacing = spacing;
    [rim setNeedsLayout];
}

// ---- Presented Sheet & Popover luminous glass frame --------------------------------------------

static char encoreSheetRimKey, encoreActiveSheet17;
static void encoreRefreshSheetBars17(UIView *content, UIView *host);

@interface EncoreSheetRim17 : UIView
@property (nonatomic, strong) CAGradientLayer *backing;
@property (nonatomic, weak) UIView *content;
@property (nonatomic) BOOL paintsBacking;
@property (nonatomic, strong) CAGradientLayer *edge;
@property (nonatomic, strong) CAGradientLayer *fade;
@property (nonatomic, strong) CALayer *outline;
@property (nonatomic) CGFloat sheetCornerRadius;
@property (nonatomic) BOOL isPopover;
@end

@implementation EncoreSheetRim17
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.backgroundColor = UIColor.clearColor;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.layer.zPosition = 960;
        _backing = [CAGradientLayer layer];
        _backing.startPoint = CGPointMake(0.5,0);
        _backing.endPoint = CGPointMake(0.5,1);
        _backing.locations = @[@0, @0.36, @1];
        _backing.zPosition = -1;
        _backing.cornerCurve = kCACornerCurveContinuous;
        _backing.masksToBounds = YES;
        _edge = [CAGradientLayer layer];
        _edge.startPoint = CGPointMake(0, 0.5);
        _edge.endPoint = CGPointMake(1, 0.5);
        _fade = [CAGradientLayer layer];
        _fade.startPoint = CGPointMake(0.5, 0);
        _fade.endPoint = CGPointMake(0.5, 1);
        self.layer.mask = _fade;
        _outline = [CALayer layer];
        _outline.borderColor = UIColor.whiteColor.CGColor;
        _edge.mask = _outline;
        [self.layer addSublayer:_edge];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(transparencyChanged:)
            name:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    }
    return self;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (void)willMoveToSuperview:(UIView *)parent {
    if (parent != self.superview) {
        [self.backing removeFromSuperlayer];
        if (self.superview) objc_setAssociatedObject(self.superview, &encoreActiveSheet17, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (parent) objc_setAssociatedObject(parent, &encoreActiveSheet17, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [super willMoveToSuperview:parent];
}
- (void)transparencyChanged:(NSNotification *)note { [self setNeedsLayout]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    UIView *host = self.superview;
    if (!host) return;
    UIWindow *window = host.window;
    self.hidden = !window || !encorePanelHasEdge17([host convertRect:host.bounds toView:window],
                                                   window.bounds, window.screen.scale);
    self.backing.hidden = self.hidden || !self.paintsBacking;
    if (self.hidden) return;
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL high = self.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh;
    CGFloat radius = self.sheetCornerRadius;
    if (radius <= 0) radius = host.layer.cornerRadius;
    if (radius <= 0) radius = self.isPopover ? 14.0 : 20.0;
    CACornerMask masked = host.layer.cornerRadius > 0 ? host.layer.maskedCorners : 0;
    if (!masked) {
        masked = self.isPopover
            ? (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner)
            : (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    EncoreSheetPalette17 paint = encoreSheetPalette17(dark,high,UIAccessibilityIsReduceTransparencyEnabled());
    // Under the presented surface's children, above the previous controller.
    // A layer avoids changing UIKit's subview indices, touches and accessibility.
    CAGradientLayer *back = self.backing;
    if (!self.paintsBacking) [back removeFromSuperlayer];
    else if (back.superlayer != host.layer) [host.layer insertSublayer:back atIndex:0];
    back.frame = host.bounds;
    back.cornerRadius = radius;
    back.maskedCorners = masked;
    back.cornerCurve = kCACornerCurveContinuous;
    back.colors = @[(id)[UIColor colorWithWhite:paint.top alpha:1].CGColor,
                    (id)[UIColor colorWithWhite:paint.center alpha:1].CGColor,
                    (id)[UIColor colorWithWhite:paint.bottom alpha:1].CGColor];
    self.edge.frame = self.bounds;
    self.outline.frame = self.edge.bounds;
    self.outline.cornerRadius = radius;
    self.outline.maskedCorners = masked;
    self.outline.cornerCurve = kCACornerCurveContinuous;
    EncoreSheetEdge17 edge = encoreSheetEdge17(CGRectGetHeight(self.bounds), radius,
        window.screen.scale, self.isPopover, high);
    self.outline.borderWidth = edge.width;
    // The separate opaque backing never participates in the edge mask.
    // Local highlights on the shoulders keep a tall sheet from looking framed.
    UIColor *ink = dark ? UIColor.whiteColor : UIColor.blackColor;
    id glint = (id)[ink colorWithAlphaComponent:paint.bright].CGColor;
    id shade = (id)[ink colorWithAlphaComponent:paint.shade].CGColor;
    id bounce = (id)[ink colorWithAlphaComponent:0.55*(paint.bright+paint.shade)].CGColor;
    CGFloat peak = MIN(0.22, radius / MAX(1, CGRectGetWidth(self.bounds)));
    self.edge.colors = @[bounce, glint, shade, shade, glint, bounce];
    self.edge.locations = @[@0, @(peak), @0.36, @0.64, @(1-peak), @1];
    self.fade.frame = self.bounds;
    id full = (id)UIColor.whiteColor.CGColor;
    id side = (id)[UIColor.whiteColor colorWithAlphaComponent:edge.sideAlpha].CGColor;
    id lower = (id)[UIColor.whiteColor colorWithAlphaComponent:edge.lowerAlpha].CGColor;
    self.fade.colors = @[full, full, side, side, lower, lower];
    self.fade.locations = @[@0, @(edge.shoulder), @(edge.end), @(1-edge.end), @(1-edge.shoulder), @1];
    [CATransaction commit];
    if (self.content) encoreRefreshSheetBars17(self.content,host);
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self setNeedsLayout];
}
@end

// The presentation's animated view can span the window while the visible
// surface lives further down the hierarchy. Find the actual clipped host.
void encoreDecorateSheet17(id controllerObj) {
    if (!encoreUsesGlass17() || ![controllerObj isKindOfClass:UIPresentationController.class]) return;
    UIPresentationController *pres = controllerObj;
    UIViewController *owner = pres.presentedViewController;
    EncoreSheetRim17 *rim = objc_getAssociatedObject(pres, &encoreSheetRimKey);
    UIWindow *window = owner.viewIfLoaded.window;
    if (!window || !owner.presentingViewController || owner == window.rootViewController ||
        pres.presentationStyle == UIModalPresentationFullScreen ||
        pres.presentationStyle == UIModalPresentationOverFullScreen) {
        [rim removeFromSuperview];
        return;
    }
    BOOL popover = [pres isKindOfClass:UIPopoverPresentationController.class];
    BOOL sheet = [pres isKindOfClass:UISheetPresentationController.class];
    UIModalPresentationStyle style = pres.presentationStyle;
    if (!sheet && !popover && style != UIModalPresentationPageSheet &&
        style != UIModalPresentationFormSheet && style != UIModalPresentationPopover &&
        style != UIModalPresentationCustom) {
        [rim removeFromSuperview];
        return;
    }
    UIView *container = pres.containerView;
    UIView *content = owner.viewIfLoaded;
    UIView *presented = pres.presentedView;
    UIView *host = content ?: presented;
    if (!host || !container || ![host isDescendantOfView:container] || CGRectIsEmpty(host.bounds)) {
        [rim removeFromSuperview];
        return;
    }
    CGFloat preferred = sheet ? [(UISheetPresentationController *)pres preferredCornerRadius] : 0;
    if (!isfinite(preferred) || preferred <= 0) preferred = 0;
    for (UIView *v = host; v && v != container; v = v.superview) {
        if (v.layer.cornerRadius > 0 && (v.clipsToBounds || v == presented)) {
            host = v;
            break;
        }
    }
    CGRect rect = [host convertRect:host.bounds toView:window];
    if (host == window || host == window.rootViewController.viewIfLoaded ||
        !encorePanelHasEdge17(rect, window.bounds, window.screen.scale)) {
        [rim removeFromSuperview];
        return;
    }
    BOOL rounded = host.layer.cornerRadius > 0;
    if (!rim) {
        rim = [[EncoreSheetRim17 alloc] initWithFrame:host.bounds];
        objc_setAssociatedObject(pres, &encoreSheetRimKey, rim, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // Floating form sheets have two exposed bottom corners as well.
    rim.isPopover = popover || style == UIModalPresentationPopover ||
        CGRectGetMaxY(rect) < CGRectGetMaxY(window.bounds) - 1.0 / window.screen.scale;
    rim.sheetCornerRadius = rounded ? host.layer.cornerRadius : preferred;
    rim.paintsBacking = encoreSheetNeedsBacking17(style == UIModalPresentationCustom,
        sheet || popover || style == UIModalPresentationPageSheet || style == UIModalPresentationFormSheet ||
        style == UIModalPresentationPopover, [host isKindOfClass:UIVisualEffectView.class]);
    rim.content = content;
    rim.hidden = NO;
    if (rim.superview != host) {
        [rim removeFromSuperview];
        [host addSubview:rim];
    }
    if (!CGRectEqualToRect(rim.frame, host.bounds)) rim.frame = host.bounds;
    [rim setNeedsLayout];
    // Install the opaque layer before the first visible frame, including
    // presentations whose navigation bar was laid out off-window.
    [rim layoutIfNeeded];
    encoreMaybeDumpGlassTree17(host);
}

// UIKit's private subclasses may implement their own presentation callbacks.
// Reapply from the presented controller when it appears and after detent changes.
static void encoreRefreshPresented17(UIViewController *vc) {
    if (!vc.viewIfLoaded.window) return;
    UIViewController *root = vc;
    while (root.parentViewController) root = root.parentViewController;
    if (root.presentingViewController && !root.isBeingDismissed) {
        encoreDecorateSheet17(root.presentationController);
    }
}

static char barPlatesKey, barBusyKey;
static UIView *encoreBarView17(UIBarButtonItem *item) {
    if (item.customView) return item.customView;
    SEL sel = sel_registerName("view");
    if (![item respondsToSelector:sel]) return nil;
    id result = ((id (*)(id, SEL))objc_msgSend)(item, sel);
    return [result isKindOfClass:UIView.class] ? result : nil;
}

void encoreInvalidateBar17(UIBarButtonItem *item) {
    for (UIView *v = encoreBarView17(item); v; v = v.superview) {
        if ([v isKindOfClass:UINavigationBar.class] || [v isKindOfClass:UIToolbar.class]) {
            [v setNeedsLayout];
            break;
        }
    }
}

// A glass icon inside a compound button only accounts for that icon.
// Suppress the shared plate only when one backing covers all visible ink.
static BOOL encoreBarHasGlass17(UIView *root, UIView *bar, CGRect ink) {
    static Class marker;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ marker = objc_getClass("EncoreExplicitBarSurface17"); });
    if (marker && [root isKindOfClass:marker]) return YES;
    EncoreGlassRim17 *rim = objc_getAssociatedObject(root, &encoreGlassRimKey);
    if (rim && !rim.suppressedContainerBlur && !rim.hidden) {
        CGRect backing = [root convertRect:root.bounds toView:bar];
        CGFloat pixel = 1.0 / MAX(1,bar.window.screen.scale);
        if (!CGRectIsEmpty(backing) && CGRectContainsRect(CGRectInset(backing,-pixel,-pixel),ink)) return YES;
    }
    for (UIView *v in root.subviews) {
        if (!v.hidden && v.alpha > 0 && encoreBarHasGlass17(v,bar,ink)) return YES;
    }
    return NO;
}

// UIKit may replace an item's backing view at the end of a navigation
// transition. Fall back to the live visual label, never a hard-coded title.
static UIView *encoreBarLabel17(UIView *root, NSString *title) {
    if (root.hidden || root.alpha <= 0 || [root isKindOfClass:UITextField.class] ||
        [root isKindOfClass:UISearchBar.class] || [root isKindOfClass:UIVisualEffectView.class]) return nil;
    if ([root isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)root;
        if (label.text.length && (!title.length || [label.text isEqualToString:title])) return label;
    }
    for (UIView *child in root.subviews) {
        UIView *match = encoreBarLabel17(child, title);
        if (match) return match;
    }
    return nil;
}

// Measure image and title independently. Text-only lookup misses multicolor
// symbol images and image-backed text such as subscription status badges.
static CGRect encoreBarInk17(UIView *view, UIView *bar) {
    if (view.hidden || view.alpha <= 0) return CGRectNull;
    if ([view isKindOfClass:UIVisualEffectView.class])
        return encoreBarInk17(((UIVisualEffectView *)view).contentView,bar);
    CGRect box = CGRectNull;
    if ([view isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)view;
        if (label.text.length) {
            box = [label textRectForBounds:label.bounds limitedToNumberOfLines:label.numberOfLines];
        }
    } else if ([view isKindOfClass:UIImageView.class]) {
        UIImageView *icon = (UIImageView *)view;
        UIImage *image = icon.highlighted ? (icon.highlightedImage ?: icon.image) : icon.image;
        if (image) {
            box = icon.bounds;
            CGSize size = image.size;
            if (size.width > 0 && size.height > 0 &&
                (icon.contentMode == UIViewContentModeScaleAspectFit || icon.contentMode == UIViewContentModeCenter)) {
                CGFloat scale = MIN(box.size.width/size.width,box.size.height/size.height);
                if (icon.contentMode == UIViewContentModeCenter) scale = MIN(1,scale);
                size.width *= scale;
                size.height *= scale;
                box = CGRectMake(CGRectGetMidX(box) - size.width/2, CGRectGetMidY(box) - size.height/2,
                                 size.width, size.height);
            }
        }
    }
    if (!CGRectIsNull(box) && !CGRectIsEmpty(box)) return [view convertRect:box toView:bar];
    CGRect result = CGRectNull;
    for (UIView *child in view.subviews) {
        CGRect part = encoreBarInk17(child,bar);
        if (!CGRectIsNull(part)) result = CGRectUnion(result,part);
    }
    return result;
}

static UIView *encoreBarHost17(UIView *bar, UIBarButtonItem *item, NSInteger side) {
    UIView *v = encoreBarView17(item);
    if (v && [v isDescendantOfView:bar] && !CGRectIsEmpty(v.bounds) && !v.hidden && v.alpha > 0) return v;
    NSString *title = item.title.length ? item.title : item.primaryAction.title;
    if (title.length) {
        UIView *label = encoreBarLabel17(bar, title);
        if (label) {
            for (UIView *p = label.superview; p && p != bar; p = p.superview)
                if ([p isKindOfClass:UIControl.class]) return p;
            CGRect ink = [label convertRect:label.bounds toView:bar];
            if (!CGRectContainsPoint(ink,CGPointMake(CGRectGetMidX(bar.bounds),CGRectGetMidY(ink))))
                return label;
        }
    }
    if (!side) return nil;
    BOOL leadingLeft = bar.effectiveUserInterfaceLayoutDirection != UIUserInterfaceLayoutDirectionRightToLeft;
    BOOL left = side < 0 ? leadingLeft : !leadingLeft;
    // A missing single edge item can be recovered from an unambiguous
    // control on that side. Do not treat a title, search field or back label
    // as an account button based on its text alone.
    UIView *candidate = nil;
    NSMutableArray<UIView *> *stack = [bar.subviews mutableCopy];
    while (stack.count) {
        UIView *node = stack.lastObject;
        [stack removeLastObject];
        if (node.hidden || node.alpha <= 0 || [node isKindOfClass:UIVisualEffectView.class] ||
            [node isKindOfClass:UISearchBar.class] || [node isKindOfClass:UITextField.class]) continue;
        if ([node isKindOfClass:UIControl.class] && !CGRectIsEmpty(node.bounds)) {
            CGRect r = [node convertRect:node.bounds toView:bar];
            if (left ? CGRectGetMaxX(r) <= CGRectGetMidX(bar.bounds) :
                       CGRectGetMinX(r) >= CGRectGetMidX(bar.bounds)) {
                if (candidate) return nil;
                candidate = node;
            }
        } else {
            [stack addObjectsFromArray:node.subviews];
        }
    }
    return candidate;
}

@interface EncoreBarPlate17 : UIVisualEffectView
@property(nonatomic, strong) CAGradientLayer *front;
@property(nonatomic, strong) CALayer *stroke;
@end

@implementation EncoreBarPlate17
- (instancetype)initWithEffect:(UIVisualEffect *)effect {
    if ((self = [super initWithEffect:effect])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.clipsToBounds = YES;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        _front = [CAGradientLayer layer];
        _front.startPoint = CGPointZero;
        _front.endPoint = CGPointMake(1,1);
        _front.zPosition = 1;
        _stroke = [CALayer layer];
        _stroke.cornerCurve = kCACornerCurveContinuous;
        _stroke.borderColor = UIColor.whiteColor.CGColor;
        _front.mask = _stroke;
    }
    return self;
}
- (void)willMoveToSuperview:(UIView *)parent {
    if (!parent) [self.front removeFromSuperlayer];
    [super willMoveToSuperview:parent];
}
- (void)refreshInBar:(UIView *)bar {
    BOOL dark = bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL high = bar.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh;
    CGFloat radius = MIN(self.bounds.size.height,self.bounds.size.width)*0.5;
    UIColor *light = [UIColor.whiteColor colorWithAlphaComponent:dark ? 0.72 : 0.90];
    UIColor *shade = [(dark ? UIColor.whiteColor : UIColor.blackColor) colorWithAlphaComponent:high ? 0.62 : 0.25];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.layer.cornerRadius = radius;
    if (self.front.superlayer != bar.layer) [bar.layer addSublayer:self.front];
    self.front.frame = self.frame;
    self.stroke.frame = self.front.bounds;
    self.stroke.cornerRadius = radius;
    self.stroke.borderWidth = high ? 1.5 : 1;
    self.front.colors = @[(id)light.CGColor, (id)shade.CGColor, (id)shade.CGColor, (id)light.CGColor];
    self.front.locations = @[@0, @0.34, @0.68, @1];
    [CATransaction commit];
}
@end

static void encoreBarGroups17(UIView *bar, NSArray<UIBarButtonItem *> *items, NSInteger side,
                              NSMutableArray<NSValue *> *frames, NSMutableArray<UIView *> *anchors) {
    BOOL merge = NO;
    for (UIBarButtonItem *item in items) {
        UIView *v = encoreBarHost17(bar, item, items.count == 1 ? side : 0);
        NSNumber *hide = objc_getAssociatedObject(item, sel_registerName("hidesSharedBackground"));
        NSNumber *share = objc_getAssociatedObject(item, sel_registerName("sharesBackground"));
        if (!v || hide.boolValue) { merge = NO; continue; }
        UIView *branch = v;
        while (branch.superview && branch.superview != bar && !branch.hidden && branch.alpha > 0)
            branch = branch.superview;
        if (branch.superview != bar || branch.hidden || branch.alpha <= 0) { merge = NO; continue; }
        CGRect control = [v convertRect:v.bounds toView:bar];
        CGRect ink = encoreBarInk17(v,bar);
        if (encoreBarHasGlass17(v,bar,CGRectIsEmpty(ink) ? control : ink)) { merge = NO; continue; }
        CGRect r = encoreBarContents17(control, ink, bar.bounds);
        if (CGRectIsNull(r)) { merge = NO; continue; }
        BOOL shared = !share || share.boolValue;
        if (merge && shared && branch == anchors.lastObject) {
            CGRect prev = frames.lastObject.CGRectValue;
            CGFloat gap = MAX(CGRectGetMinX(prev),CGRectGetMinX(r))-MIN(CGRectGetMaxX(prev),CGRectGetMaxX(r));
            if (gap <= MIN(prev.size.height,r.size.height)*0.5 &&
                CGRectGetMaxY(prev) > CGRectGetMinY(r) && CGRectGetMaxY(r) > CGRectGetMinY(prev)) {
                r = CGRectUnion(prev,r);
                [frames removeLastObject];
                [anchors removeLastObject];
            }
        }
        [frames addObject:[NSValue valueWithCGRect:r]];
        [anchors addObject:branch];
        merge = shared;
    }
}

// During a detent change UIKit can keep its visible controls while
// topItem still describes the outgoing bar. Fill only uncovered actions.
// Never infer an item from a title string, the button count or sheet height.
static void encoreSheetControls17(UIView *bar, NSArray<UIBarButtonItem *> *items,
                                  NSMutableArray<NSValue *> *frames, NSMutableArray<UIView *> *anchors) {
    NSMutableArray<UIView *> *pending = [bar.subviews mutableCopy];
    while (pending.count) {
        UIView *control = pending.lastObject;
        [pending removeLastObject];
        if (control.hidden || control.alpha <= 0 || [control isKindOfClass:UIVisualEffectView.class] ||
            [control isKindOfClass:UISearchBar.class] || [control isKindOfClass:UIScrollView.class] ||
            [control isKindOfClass:UITextField.class]) continue;
        if (![control isKindOfClass:UIControl.class]) {
            [pending addObjectsFromArray:control.subviews];
            continue;
        }
        if (![control isKindOfClass:UIButton.class] && !((UIControl *)control).allControlEvents) continue;
        CGRect box = [control convertRect:control.bounds toView:bar];
        if (CGRectIsEmpty(box) || !CGRectIntersectsRect(box,bar.bounds)) continue;
        BOOL skip = NO;
        for (UIBarButtonItem *item in items) {
            NSNumber *hidden = objc_getAssociatedObject(item, sel_registerName("hidesSharedBackground"));
            if (!hidden.boolValue) continue;
            UIView *host = encoreBarView17(item);
            if (host && ([control isDescendantOfView:host] || [host isDescendantOfView:control])) { skip = YES; break; }
        }
        if (skip) continue;
        CGRect ink = encoreBarInk17(control,bar);
        if (CGRectIsEmpty(ink) || encoreBarHasGlass17(control,bar,ink)) continue;
        CGRect plate = encoreBarContents17(box,ink,bar.bounds);
        if (CGRectIsEmpty(plate)) continue;
        for (NSValue *existing in frames) {
            if (CGRectContainsPoint(existing.CGRectValue,CGPointMake(CGRectGetMidX(ink),CGRectGetMidY(ink)))) {
                skip = YES;
                break;
            }
        }
        if (skip) continue;
        UIView *branch = control;
        while (branch.superview && branch.superview != bar) branch = branch.superview;
        if (branch.superview != bar) continue;
        [frames addObject:[NSValue valueWithCGRect:plate]];
        [anchors addObject:branch];
    }
}

static BOOL encoreIsSheetBar17(UIView *bar) {
    for (UIView *ancestor = bar; ancestor && ![ancestor isKindOfClass:UIWindow.class]; ancestor = ancestor.superview)
        if (objc_getAssociatedObject(ancestor,&encoreActiveSheet17)) return YES;
    return NO;
}

static void encoreLayoutBar17(UIView *bar) {
    if (!encoreUsesGlass17() || !bar.window || objc_getAssociatedObject(bar, &barBusyKey)) return;
    objc_setAssociatedObject(bar, &barBusyKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSMutableArray<NSValue *> *frames = [NSMutableArray array];
    NSMutableArray<UIView *> *anchors = [NSMutableArray array];
    if ([bar isKindOfClass:UINavigationBar.class]) {
        UINavigationItem *item = ((UINavigationBar *)bar).topItem;
        NSArray *leading = item.leftBarButtonItems;
        NSArray *trailing = item.rightBarButtonItems;
        if (!leading.count && item.leftBarButtonItem) leading = @[item.leftBarButtonItem];
        if (!trailing.count && item.rightBarButtonItem) trailing = @[item.rightBarButtonItem];
        encoreBarGroups17(bar, leading, -1, frames, anchors);
        encoreBarGroups17(bar, trailing, 1, frames, anchors);
        if (encoreIsSheetBar17(bar)) encoreSheetControls17(bar,
            [(leading ?: @[]) arrayByAddingObjectsFromArray:trailing ?: @[]],frames,anchors);
    } else {
        NSArray *items = ((UIToolbar *)bar).items;
        encoreBarGroups17(bar, items, 0, frames, anchors);
        if (encoreIsSheetBar17(bar)) encoreSheetControls17(bar,items,frames,anchors);
    }
    NSMutableArray<EncoreBarPlate17 *> *plates = objc_getAssociatedObject(bar, &barPlatesKey);
    if (!plates && frames.count) {
        plates = [NSMutableArray array];
        objc_setAssociatedObject(bar, &barPlatesKey, plates, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    while (plates.count > frames.count) {
        [plates.lastObject removeFromSuperview];
        [plates removeLastObject];
    }
    for (NSUInteger i = 0; i < frames.count; ++i) {
        if (i == plates.count) {
            EncoreBarPlate17 *plate = [[EncoreBarPlate17 alloc] initWithEffect:encoreGlassBlur(NO)];
            [plates addObject:plate];
            encoreUpdateGlassRim(plate, YES, nil, NO, NO, NO, 0, NO);
            EncoreGlassRim17 *rim = objc_getAssociatedObject(plate, &encoreGlassRimKey);
            rim.externalStroke = YES;
        }
        EncoreBarPlate17 *plate = plates[i];
        CGRect frame = frames[i].CGRectValue;
        if (!CGRectEqualToRect(plate.frame, frame)) plate.frame = frame;
        UIView *branch = anchors[i];
        if (plate.superview != bar || [bar.subviews indexOfObjectIdenticalTo:plate] >
                                     [bar.subviews indexOfObjectIdenticalTo:branch]) {
            [bar insertSubview:plate belowSubview:branch];
        }
        [plate refreshInBar:bar];
    }
    objc_setAssociatedObject(bar, &barBusyKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
// Sheet movement can change the visible header without a layout pass on
// the bar itself. Follow the presentation callbacks, not a display timer.
static void encoreRefreshSheetBars17(UIView *content, UIView *host) {
    UIWindow *window = host.window;
    if (!window || content.window != window) return;
    CGRect sheet = [host convertRect:host.bounds toView:window];
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:content];
    while (stack.count) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        if (v.hidden || v.alpha <= 0 || [v isKindOfClass:UIScrollView.class] ||
            [v isKindOfClass:UIVisualEffectView.class] || [v isKindOfClass:EncoreSheetRim17.class]) continue;
        if ([v isKindOfClass:UINavigationBar.class] || [v isKindOfClass:UIToolbar.class]) {
            if (encorePanelBarVisible17([v convertRect:v.bounds toView:window],sheet,window.bounds))
                encoreLayoutBar17(v);
        } else {
            [stack addObjectsFromArray:v.subviews];
        }
    }
}

__attribute__((constructor))
static void encoreInstallPanelLayouts17(void) {
    if (!encoreUsesGlass17()) return;
    for (Class cls in @[UINavigationBar.class, UIToolbar.class]) {
        SEL layout = @selector(layoutSubviews);
        Method m = class_getInstanceMethod(cls, layout);
        void (*base)(id, SEL) = (void (*)(id,SEL))method_getImplementation(m);
        class_replaceMethod(cls, layout, imp_implementationWithBlock(^(UIView *bar) {
            base(bar, layout);
            encoreLayoutBar17(bar);
        }), method_getTypeEncoding(m));
        SEL move = @selector(didMoveToWindow);
        Method attached = class_getInstanceMethod(cls, move);
        void (*didMove)(id,SEL) = (void (*)(id,SEL))method_getImplementation(attached);
        class_replaceMethod(cls, move, imp_implementationWithBlock(^(UIView *bar) {
            didMove(bar,move);
            if (bar.window) [bar setNeedsLayout];
        }), method_getTypeEncoding(attached));
    }
    Class cls = UIViewController.class;
    SEL layout = @selector(viewDidLayoutSubviews);
    Method m = class_getInstanceMethod(cls, layout);
    void (*base)(id, SEL) = (void (*)(id,SEL))method_getImplementation(m);
    class_replaceMethod(cls, layout, imp_implementationWithBlock(^(UIViewController *vc) {
        base(vc, layout);
        encoreRefreshPresented17(vc);
    }), method_getTypeEncoding(m));
    SEL appear = @selector(viewDidAppear:);
    Method a = class_getInstanceMethod(cls, appear);
    void (*original)(id, SEL, BOOL) = (void (*)(id,SEL,BOOL))method_getImplementation(a);
    class_replaceMethod(cls, appear, imp_implementationWithBlock(^(UIViewController *vc, BOOL animated) {
        original(vc, appear, animated);
        encoreRefreshPresented17(vc);
        // Navigation items can be assigned while presentation is animating.
        UINavigationController *nav = [vc isKindOfClass:UINavigationController.class]
            ? (UINavigationController *)vc : vc.navigationController;
        if (nav.isViewLoaded && nav.navigationBar.window) [nav.navigationBar setNeedsLayout];
    }), method_getTypeEncoding(a));
}
static char edgeContainers[4], managedFooter;
extern void encoreRefreshFooter17(UIScrollView *scroll);
BOOL encoreManagesFooter17(UIScrollView *scroll) {
    return objc_getAssociatedObject(scroll, &managedFooter) != nil;
}

void encoreRegisterScrollEdge17(UIScrollView *scroll, NSInteger edge, UIView *container, BOOL add, BOOL hidden, NSInteger styleKind) {
    if (![scroll isKindOfClass:UIScrollView.class] || edge < 0 || edge > 3) return;
    NSHashTable *containers = objc_getAssociatedObject(scroll, &edgeContainers[edge]);
    if (!containers && add) {
        containers = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(scroll, &edgeContainers[edge], containers, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (add) [containers addObject:container];
    else [containers removeObject:container];
    extern void encoreUpdateScrollEdge17(id, NSInteger, BOOL, NSInteger);
    encoreUpdateScrollEdge17(scroll, edge, hidden, styleKind);
}

static CGFloat encoreEdgeDepth17(UIScrollView *scroll, NSInteger edge, CGFloat depth) {
    NSHashTable *containers = objc_getAssociatedObject(scroll, &edgeContainers[edge]);
    CGRect viewport = scroll.bounds;
    for (UIView *container in containers.allObjects) {
        if (!container.window || container.window != scroll.window || container.hidden || container.alpha <= 0) continue;
        NSMutableArray<UIView *> *stack = [container.subviews mutableCopy];
        while (stack.count) {
            UIView *v = stack.lastObject;
            [stack removeLastObject];
            if (v.hidden || v.alpha <= 0 || v == scroll || [v isKindOfClass:UIScrollView.class]) continue;
            if (![v isKindOfClass:UIControl.class] && ![v isKindOfClass:UILabel.class] &&
                ![v isKindOfClass:UIImageView.class] && ![v isKindOfClass:UIVisualEffectView.class]) {
                [stack addObjectsFromArray:v.subviews];
                continue;
            }
            CGRect r = CGRectIntersection(viewport, [v convertRect:v.bounds toView:scroll]);
            if (CGRectIsEmpty(r)) continue;
            CGFloat distances[] = {CGRectGetMaxY(r)-CGRectGetMinY(viewport), CGRectGetMaxY(viewport)-CGRectGetMinY(r),
                                  CGRectGetMaxX(r)-CGRectGetMinX(viewport), CGRectGetMaxX(viewport)-CGRectGetMinX(r)};
            depth = MAX(depth, distances[edge] + (edge < 2 ? r.size.height : r.size.width) * 0.5);
        }
    }
    return MIN(depth, edge < 2 ? viewport.size.height : viewport.size.width);
}

@interface EncoreScrollEdgeBar17 : UIView
@property (nonatomic) CGFloat baseDepth;
@property (nonatomic, strong) NSLayoutConstraint *thickness;
@property (nonatomic, strong) UIVisualEffectView *material;
@property (nonatomic, strong) CAGradientLayer *fade;
@property (nonatomic) NSInteger edge;       // 0=top, 1=bottom, 2=left, 3=right
@property (nonatomic) NSInteger styleKind;  // 1=hard, 2=soft
@property (nonatomic, strong) CALayer *hairline;
@end

@implementation EncoreScrollEdgeBar17
+ (Class)layerClass { return CAGradientLayer.class; }
- (instancetype)initWithEdge:(NSInteger)edge {
    if ((self = [super initWithFrame:CGRectZero])) {
        _edge = edge;
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.layer.zPosition = 900;
        _material = [[UIVisualEffectView alloc] initWithEffect:encoreGlassBlur(YES)];
        _material.userInteractionEnabled = NO;
        _fade = [CAGradientLayer layer];
        _fade.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
        _material.layer.mask = _fade;
        [self addSubview:_material];
        _hairline = [CALayer layer];
        [self.layer addSublayer:_hairline];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if ([self.superview isKindOfClass:UIScrollView.class] && self.thickness) {
        CGFloat depth = encoreEdgeDepth17((UIScrollView *)self.superview, self.edge, self.baseDepth);
        if (fabs(self.thickness.constant-depth) > 0.5) self.thickness.constant = depth;
    }
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL high = self.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh;
    BOOL reduceTransparency = UIAccessibilityIsReduceTransparencyEnabled();
    UIColor *base = [UIColor colorWithWhite:dark ? 0.08 : 0.98 alpha:1];
    UIColor *ink = dark ? UIColor.whiteColor : UIColor.blackColor;
    CAGradientLayer *grad = (CAGradientLayer *)self.layer;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (self.edge == 0) { grad.startPoint = CGPointMake(0.5, 0); grad.endPoint = CGPointMake(0.5, 1); }
    else if (self.edge == 1) { grad.startPoint = CGPointMake(0.5, 1); grad.endPoint = CGPointMake(0.5, 0); }
    else if (self.edge == 2) { grad.startPoint = CGPointMake(0, 0.5); grad.endPoint = CGPointMake(1, 0.5); }
    else { grad.startPoint = CGPointMake(1, 0.5); grad.endPoint = CGPointMake(0, 0.5); }

    self.material.hidden = self.styleKind != 2 || reduceTransparency;
    self.material.frame = self.bounds;
    self.fade.frame = self.material.bounds;
    self.fade.startPoint = grad.startPoint;
    self.fade.endPoint = grad.endPoint;
    if (self.styleKind == 2) {
        CGFloat topAlpha = reduceTransparency ? 0.88 : (dark ? 0.72 : 0.80);
        grad.colors = @[(id)[base colorWithAlphaComponent:topAlpha].CGColor,
                        (id)[base colorWithAlphaComponent:topAlpha * 0.42].CGColor,
                        (id)[base colorWithAlphaComponent:0.0].CGColor];
        grad.locations = @[@0.0, @0.48, @1.0];
        self.hairline.hidden = YES;
    } else {
        grad.colors = @[(id)[base colorWithAlphaComponent:reduceTransparency ? 0.72 : 0.45].CGColor,
                        (id)[base colorWithAlphaComponent:0.0].CGColor];
        grad.locations = @[@0.0, @1.0];
        CGFloat t = high ? 1.0 : 0.5;
        self.hairline.hidden = NO;
        self.hairline.backgroundColor = [ink colorWithAlphaComponent:high ? 0.45 : (dark ? 0.22 : 0.14)].CGColor;
        CGRect b = self.bounds;
        if (self.edge == 0) self.hairline.frame = CGRectMake(0, 0, b.size.width, t);
        else if (self.edge == 1) self.hairline.frame = CGRectMake(0, b.size.height - t, b.size.width, t);
        else if (self.edge == 2) self.hairline.frame = CGRectMake(0, 0, t, b.size.height);
        else self.hairline.frame = CGRectMake(b.size.width - t, 0, t, b.size.height);
    }
    [CATransaction commit];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self setNeedsLayout];
}
@end

void encoreUpdateScrollEdge17(id scrollObj, NSInteger edge, BOOL hidden, NSInteger styleKind) {
    if (![scrollObj isKindOfClass:UIScrollView.class] || edge < 0 || edge > 3) return;
    UIScrollView *scroll = (UIScrollView *)scrollObj;
    NSHashTable *containers = objc_getAssociatedObject(scroll, &edgeContainers[edge]);
    if (styleKind == 0 && containers.allObjects.count) styleKind = 2;
    if (edge == 1) {
        objc_setAssociatedObject(scroll, &managedFooter, (hidden || styleKind) ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        encoreRefreshFooter17(scroll);
    }
    static char edgeKeys[4];
    EncoreScrollEdgeBar17 *bar = objc_getAssociatedObject(scroll, &edgeKeys[edge]);
    if (hidden || (styleKind != 1 && styleKind != 2)) {
        if (bar) {
            [bar removeFromSuperview];
            objc_setAssociatedObject(scroll, &edgeKeys[edge], nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!bar) {
        bar = [[EncoreScrollEdgeBar17 alloc] initWithEdge:edge];
        objc_setAssociatedObject(scroll, &edgeKeys[edge], bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    bar.styleKind = styleKind;
    BOOL vertical = (edge == 0 || edge == 1);
    CGFloat thickness = (styleKind == 2) ? (vertical ? 24 : 16) : 5;
    if (bar.superview != scroll) {
        [scroll addSubview:bar];
        UILayoutGuide *frame = scroll.frameLayoutGuide;
        NSMutableArray<NSLayoutConstraint *> *c = [NSMutableArray array];
        if (edge == 0) {
            [c addObject:[bar.topAnchor constraintEqualToAnchor:frame.topAnchor]];
            [c addObject:[bar.leadingAnchor constraintEqualToAnchor:frame.leadingAnchor]];
            [c addObject:[bar.trailingAnchor constraintEqualToAnchor:frame.trailingAnchor]];
            [c addObject:[bar.heightAnchor constraintEqualToConstant:thickness]];
        } else if (edge == 1) {
            [c addObject:[bar.bottomAnchor constraintEqualToAnchor:frame.bottomAnchor]];
            [c addObject:[bar.leadingAnchor constraintEqualToAnchor:frame.leadingAnchor]];
            [c addObject:[bar.trailingAnchor constraintEqualToAnchor:frame.trailingAnchor]];
            [c addObject:[bar.heightAnchor constraintEqualToConstant:thickness]];
        } else if (edge == 2) {
            [c addObject:[bar.topAnchor constraintEqualToAnchor:frame.topAnchor]];
            [c addObject:[bar.bottomAnchor constraintEqualToAnchor:frame.bottomAnchor]];
            [c addObject:[bar.leadingAnchor constraintEqualToAnchor:frame.leadingAnchor]];
            [c addObject:[bar.widthAnchor constraintEqualToConstant:thickness]];
        } else {
            [c addObject:[bar.topAnchor constraintEqualToAnchor:frame.topAnchor]];
            [c addObject:[bar.bottomAnchor constraintEqualToAnchor:frame.bottomAnchor]];
            [c addObject:[bar.trailingAnchor constraintEqualToAnchor:frame.trailingAnchor]];
            [c addObject:[bar.widthAnchor constraintEqualToConstant:thickness]];
        }
        bar.thickness = c.lastObject;
        [NSLayoutConstraint activateConstraints:c];
    }
    bar.baseDepth = thickness;
    bar.thickness.constant = encoreEdgeDepth17(scroll, edge, thickness);
    [bar setNeedsLayout];
}

// ---- UITabBarController bottom accessory shelf --------------------------------------------------

static char encoreTabShelfKey;

@interface EncoreTabShelf17 : UIView <UIGestureRecognizerDelegate>
@property (nonatomic, weak) UITabBarController *tabs;
@property (nonatomic, strong) UIView *content;
@property (nonatomic, strong) UIPanGestureRecognizer *scrollPan;
@property (nonatomic) BOOL translates;
@property (nonatomic) BOOL minimized;
@property (nonatomic) BOOL pendingAnimated;
@property (nonatomic) BOOL installed;
// CGPoint stores (original bottom, bottom we applied). If the app replaces
// the value while visible, never subtract our old height from its new inset.
@property (nonatomic, strong) NSMapTable<UIViewController *, NSValue *> *insets;
- (void)installIfLoaded;
- (void)syncBarVisibility;
- (void)refreshMinimizeBehavior;
@end

static NSInteger encoreTabMinimizeMode(UITabBarController *tabs) {
    if (!tabs) return 0;
    SEL sel = sel_registerName("tabBarMinimizeBehavior");
    if (![tabs respondsToSelector:sel]) return 0;
    return ((NSInteger (*)(id, SEL))objc_msgSend)(tabs, sel);
}

static char encoreGuideKey;
@interface EncoreContentGuide17 : UILayoutGuide
@property(nonatomic, weak) NSLayoutConstraint *bottom;
@end
@implementation EncoreContentGuide17
@end

static CGFloat encoreTabDepth17(UITabBarController *tabs) {
    UIView *root = tabs.viewIfLoaded;
    UITabBar *bar = tabs.tabBar;
    if (!root || ![bar isDescendantOfView:root]) return 0;
    for (UIView *v = bar; v != root; v = v.superview)
        if (v.hidden || v.alpha <= 0) return 0;
    CGRect rect = CGRectIntersection(root.bounds, [bar convertRect:bar.bounds toView:root]);
    return CGRectIsEmpty(rect) ? 0 : CGRectGetMaxY(root.bounds)-CGRectGetMinY(rect);
}

static void encoreUpdateGuide17(UITabBarController *tabs) {
    EncoreContentGuide17 *guide = objc_getAssociatedObject(tabs.viewIfLoaded, &encoreGuideKey);
    if (!guide) return;
    CGFloat depth = encoreTabDepth17(tabs);
    EncoreTabShelf17 *shelf = objc_getAssociatedObject(tabs, &encoreTabShelfKey);
    if (depth > 0 && shelf.superview && !shelf.minimized && !shelf.hidden)
        depth = MIN(tabs.view.bounds.size.height, depth + shelf.bounds.size.height + 6);
    if (guide.bottom.constant != -depth) guide.bottom.constant = -depth;
}

static _Atomic(uintptr_t) origTabBarLayoutPtr;
static void encoreTabBarLayoutSubviews17(id self, SEL _cmd) {
    void (*orig)(id, SEL) = (void (*)(id, SEL))atomic_load_explicit(&origTabBarLayoutPtr, memory_order_acquire);
    orig(self, _cmd);
    EncoreTabShelf17 *shelf = objc_getAssociatedObject(self, &encoreTabShelfKey);
    if (shelf && !shelf.installed) [shelf installIfLoaded];
    else [shelf syncBarVisibility];
    encoreUpdateGuide17(self);
}

static void encoreEnableTabBarLayoutHook17(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Method m = class_getInstanceMethod(UITabBarController.class, @selector(viewDidLayoutSubviews));
        if (m) {
            atomic_store_explicit(&origTabBarLayoutPtr, (uintptr_t)method_getImplementation(m), memory_order_release);
            class_replaceMethod(UITabBarController.class, method_getName(m), (IMP)encoreTabBarLayoutSubviews17, method_getTypeEncoding(m));
        }
    });
}

@implementation EncoreTabShelf17
- (void)detachPan {
    if (self.scrollPan) {
        [self.scrollPan.view removeGestureRecognizer:self.scrollPan];
        self.scrollPan = nil;
    }
}
- (void)updatePanAttachment {
    NSInteger mode = encoreTabMinimizeMode(self.tabs);
    BOOL needPan = (mode == 2 || mode == 3) && self.installed && self.tabs.isViewLoaded;
    if (!needPan) {
        [self detachPan];
        if (self.minimized) [self setMinimizedState:NO animated:YES];
        return;
    }
    if (!self.scrollPan) {
        UIView *root = self.tabs.view;
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleScrollPan:)];
        pan.cancelsTouchesInView = NO;
        pan.delaysTouchesBegan = NO;
        pan.delaysTouchesEnded = NO;
        pan.delegate = self;
        [root addGestureRecognizer:pan];
        self.scrollPan = pan;
    }
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}
- (void)setMinimizedState:(BOOL)collapsed animated:(BOOL)animated {
    if (self.minimized == collapsed) return;
    self.minimized = collapsed;
    [self syncBarVisibility];
    encoreUpdateGuide17(self.tabs);
    self.userInteractionEnabled = !collapsed;
    self.accessibilityElementsHidden = collapsed;
    void (^apply)(void) = ^{
        self.alpha = collapsed ? 0.0 : 1.0;
        self.transform = collapsed ? CGAffineTransformMakeTranslation(0, 18) : CGAffineTransformIdentity;
    };
    if (animated && !UIAccessibilityIsReduceMotionEnabled()) {
        [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:apply completion:nil];
    } else {
        apply();
    }
}
- (void)refreshMinimizeBehavior {
    [self updatePanAttachment];
}
- (void)handleScrollPan:(UIPanGestureRecognizer *)pan {
    NSInteger mode = encoreTabMinimizeMode(self.tabs);
    if (mode != 2 && mode != 3) {
        if (self.minimized) [self setMinimizedState:NO animated:YES];
        return;
    }
    if (pan.state != UIGestureRecognizerStateChanged) return;
    CGPoint delta = [pan translationInView:pan.view];
    if (fabs(delta.y) < 28 || fabs(delta.y) < fabs(delta.x) * 1.5) return;
    // delta.y < 0 means dragging finger up (scrolling content down).
    BOOL scrollingDown = delta.y < 0;
    BOOL shouldMinimize = (mode == 2) ? scrollingDown : !scrollingDown;
    [self setMinimizedState:shouldMinimize animated:YES];
    [pan setTranslation:CGPointZero inView:pan.view];
}
- (void)dealloc {
    [self detachPan];
}
- (void)reserve:(CGFloat)height {
    NSArray *children = height > 0 ? self.tabs.viewControllers : nil;
    for (UIViewController *child in self.insets.keyEnumerator.allObjects) {
        if ([children containsObject:child]) continue;
        UIEdgeInsets value = child.additionalSafeAreaInsets;
        CGPoint saved = [self.insets objectForKey:child].CGPointValue;
        [self.insets removeObjectForKey:child];
        if (value.bottom != saved.y) continue;
        value.bottom = saved.x;
        child.additionalSafeAreaInsets = value;
    }
    for (UIViewController *child in children) {
        UIEdgeInsets value = child.additionalSafeAreaInsets;
        NSValue *previous = [self.insets objectForKey:child];
        CGFloat original = previous && previous.CGPointValue.y == value.bottom
                         ? previous.CGPointValue.x : value.bottom;
        if (value.bottom == original + height) continue;
        value.bottom = original + height;
        [self.insets setObject:[NSValue valueWithCGPoint:CGPointMake(original, value.bottom)] forKey:child];
        child.additionalSafeAreaInsets = value;
    }
}
- (void)syncBarVisibility {
    UITabBarController *controller = self.tabs;
    if (!controller || !controller.isViewLoaded || !self.superview) return;
    BOOL barHidden = encoreTabDepth17(controller) <= 0;
    if (self.hidden != barHidden) self.hidden = barHidden;
    [self reserve:(barHidden || self.minimized) ? 0 : CGRectGetHeight(self.bounds) + 12];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [self syncBarVisibility];
}
- (void)installIfLoaded {
    UITabBarController *controller = self.tabs;
    if (self.installed || !controller || !controller.isViewLoaded) return;
    if (objc_getAssociatedObject(controller, &encoreTabShelfKey) != self) return;
    UIView *root = controller.view;
    UITabBar *bar = controller.tabBar;
    UIView *content = self.content;
    if (![bar isDescendantOfView:root] || [root isDescendantOfView:content] || [bar isDescendantOfView:content]) return;
    self.installed = YES;
    UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:encoreGlassBlur(NO)];
    glass.clipsToBounds = YES;
    glass.layer.cornerCurve = kCACornerCurveContinuous;
    glass.layer.cornerRadius = 22;
    encoreUpdateGlassRim(glass, YES, nil, NO, NO, NO, 0, NO);
    self.translatesAutoresizingMaskIntoConstraints = NO;
    encoreMarkTabShelf17(self);
    [root addSubview:self];
    glass.frame = self.bounds;
    glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:glass];
    self.translates = content.translatesAutoresizingMaskIntoConstraints;
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [glass.contentView addSubview:content];
    NSLayoutConstraint *preferred = [self.heightAnchor constraintEqualToConstant:44];
    preferred.priority = UILayoutPriorityDefaultLow - 1;
    NSLayoutConstraint *minimum = [self.heightAnchor constraintGreaterThanOrEqualToConstant:44];
    minimum.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        [self.leadingAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.leadingAnchor constant:12],
        [self.trailingAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.trailingAnchor constant:-12],
        [self.bottomAnchor constraintEqualToAnchor:bar.topAnchor constant:-6],
        preferred, minimum,
        [content.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [content.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [content.heightAnchor constraintEqualToAnchor:self.heightAnchor],
    ]];
    NSLayoutConstraint *width = [content.widthAnchor constraintEqualToAnchor:self.widthAnchor constant:-24];
    width.priority = 999;
    width.active = YES;
    [self updatePanAttachment];
    [self syncBarVisibility];
    if (self.pendingAnimated && !UIAccessibilityIsReduceMotionEnabled() && !self.hidden) {
        self.transform = CGAffineTransformMakeTranslation(0, 8);
        [UIView animateWithDuration:0.22 animations:^{ self.transform = CGAffineTransformIdentity; }];
    }
}
- (void)detach {
    [self detachPan];
    self.installed = NO;
    [self removeFromSuperview];
    [self reserve:0];
    if ([self.content isDescendantOfView:self]) {
        [self.content removeFromSuperview];
        self.content.translatesAutoresizingMaskIntoConstraints = self.translates;
    }
}
@end

void encoreRefreshTabMinimize17(id controller) {
    if (!controller) return;
    EncoreTabShelf17 *shelf = objc_getAssociatedObject(controller, &encoreTabShelfKey);
    [shelf refreshMinimizeBehavior];
}

void encoreSetTabBarMinimize17(void *viewPtr, NSInteger behavior) {
    if (!viewPtr) return;
    UIResponder *r = (__bridge UIView *)viewPtr;
    UITabBarController *tabs = nil;
    while (r) {
        if ([r isKindOfClass:UITabBarController.class]) { tabs = (UITabBarController *)r; break; }
        if ([r isKindOfClass:UIViewController.class]) {
            UITabBarController *t = ((UIViewController *)r).tabBarController;
            if (t) { tabs = t; break; }
        }
        r = r.nextResponder;
    }
    if (!tabs) return;
    SEL setter = sel_registerName("setTabBarMinimizeBehavior:");
    if ([tabs respondsToSelector:setter]) {
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(tabs, setter, behavior);
    }
}

void encoreDisplayTabAccessory(UITabBarController *tabs, UIView *content, BOOL animated) {
    EncoreTabShelf17 *old = objc_getAssociatedObject(tabs, &encoreTabShelfKey);
    if (old.content == content && old.superview) return;
    [old detach];
    objc_setAssociatedObject(tabs, &encoreTabShelfKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (![content isKindOfClass:UIView.class]) return;
    encoreEnableTabBarLayoutHook17();
    EncoreTabShelf17 *shelf = [EncoreTabShelf17 new];
    shelf.tabs = tabs;
    shelf.insets = NSMapTable.weakToStrongObjectsMapTable;
    shelf.content = content;
    shelf.pendingAnimated = animated;
    objc_setAssociatedObject(tabs, &encoreTabShelfKey, shelf, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (tabs.isViewLoaded) [shelf installIfLoaded];
}

// ---- UINavigationItem two-line subtitle view ---------------------------------------------------

@interface EncoreNavTitleStack17 : UIStackView
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, weak) UIView *caption;
@end

@implementation EncoreNavTitleStack17
- (instancetype)init {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.axis = UILayoutConstraintAxisVertical;
        self.alignment = UIStackViewAlignmentCenter;
        self.distribution = UIStackViewDistributionFill;
        self.spacing = 0;

        _titleLabel = [UILabel new];
        UIFontDescriptor *desc = [[UIFontDescriptor preferredFontDescriptorWithTextStyle:UIFontTextStyleSubheadline]
            fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold];
        _titleLabel.font = desc ? [UIFont fontWithDescriptor:desc size:0] : [UIFont boldSystemFontOfSize:15];
        _titleLabel.adjustsFontForContentSizeCategory = YES;
        _titleLabel.textColor = UIColor.labelColor;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _titleLabel.textAlignment = NSTextAlignmentCenter;

        _subtitleLabel = [UILabel new];
        _subtitleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
        _subtitleLabel.adjustsFontForContentSizeCategory = YES;
        _subtitleLabel.textColor = UIColor.secondaryLabelColor;
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _subtitleLabel.textAlignment = NSTextAlignmentCenter;

        [self addArrangedSubview:_titleLabel];
        [self addArrangedSubview:_subtitleLabel];
    }
    return self;
}
@end

void encoreUpdateNavSubtitle17(id itemObj, NSString *subtitle, NSAttributedString *attributedSubtitle) {
    if (![itemObj isKindOfClass:UINavigationItem.class]) return;
    UINavigationItem *item = (UINavigationItem *)itemObj;
    BOOL hasSub = (attributedSubtitle.length > 0) || (subtitle.length > 0);
    UIView *existing = item.titleView;
    if (!hasSub) {
        if ([existing isKindOfClass:EncoreNavTitleStack17.class]) {
            EncoreNavTitleStack17 *previous = (EncoreNavTitleStack17 *)existing;
            previous.subtitleLabel.text = nil;
            if (!previous.caption) item.titleView = nil;
        }
        return;
    }
    if (existing && ![existing isKindOfClass:EncoreNavTitleStack17.class]) return;
    EncoreNavTitleStack17 *stack = [existing isKindOfClass:EncoreNavTitleStack17.class]
        ? (EncoreNavTitleStack17 *)existing
        : [EncoreNavTitleStack17 new];
    NSString *title = item.title ?: @"";
    stack.titleLabel.text = title;
    stack.titleLabel.hidden = (title.length == 0);
    if (attributedSubtitle.length > 0) {
        stack.subtitleLabel.attributedText = attributedSubtitle;
    } else {
        stack.subtitleLabel.attributedText = nil;
        stack.subtitleLabel.text = subtitle;
    }
    [stack sizeToFit];
    if (item.titleView != stack) item.titleView = stack;
}

// Apply a SwiftUI caption without replacing an app-provided title view.
// An old probe disappearing during navigation cannot remove its successor.
void encoreNavCaption17(void *itemPtr, void *viewPtr, BOOL attach) {
    UINavigationItem *item = (__bridge UINavigationItem *)itemPtr;
    UIView *caption = (__bridge UIView *)viewPtr;
    UIView *existing = item.titleView;
    if (!caption || (existing && ![existing isKindOfClass:EncoreNavTitleStack17.class])) return;
    EncoreNavTitleStack17 *stack = (EncoreNavTitleStack17 *)existing;
    if (!attach) {
        if (stack.caption != caption) return;
        [caption removeFromSuperview];
        stack.caption = nil;
        stack.subtitleLabel.hidden = NO;
        if (!stack.subtitleLabel.text.length) item.titleView = nil;
        return;
    }
    if (!stack) stack = [EncoreNavTitleStack17 new];
    stack.titleLabel.text = item.title;
    stack.titleLabel.hidden = !item.title.length;
    stack.subtitleLabel.hidden = YES;
    if (stack.caption != caption) {
        [stack.caption removeFromSuperview];
        stack.caption = caption;
        [stack addArrangedSubview:caption];
    }
    [stack invalidateIntrinsicContentSize];
    if (item.titleView != stack) item.titleView = stack;
}

void encoreRefreshCaptionTitle17(UINavigationItem *item) {
    if (![item.titleView isKindOfClass:EncoreNavTitleStack17.class]) return;
    EncoreNavTitleStack17 *stack = (EncoreNavTitleStack17 *)item.titleView;
    stack.titleLabel.text = item.title;
    stack.titleLabel.hidden = !item.title.length;
}

// These selectors are useful independently of automatic styling. Install only
// missing APIs. Do not install a global layout hook until a guide is requested.
static UILayoutGuide *encoreContentGuide17(UITabBarController *tabs, SEL cmd) {
    UIView *root = tabs.view;
    EncoreContentGuide17 *guide = objc_getAssociatedObject(root, &encoreGuideKey);
    if (!guide) {
        encoreEnableTabBarLayoutHook17();
        guide = [EncoreContentGuide17 new];
        [root addLayoutGuide:guide];
        NSLayoutConstraint *bottom = [guide.bottomAnchor constraintEqualToAnchor:root.bottomAnchor];
        guide.bottom = bottom;
        [NSLayoutConstraint activateConstraints:@[
            [guide.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
            [guide.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
            [guide.topAnchor constraintEqualToAnchor:root.topAnchor], bottom]];
        objc_setAssociatedObject(root, &encoreGuideKey, guide, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    encoreUpdateGuide17(tabs);
    return guide;
}

static BOOL encoreTabHidden17(UITabBarController *tabs, SEL cmd) {
    return tabs.tabBar.hidden;
}

static void encoreSetTabHidden17(UITabBarController *tabs, SEL cmd, BOOL hidden, BOOL animated) {
    UITabBar *bar = tabs.tabBar;
    if (hidden == bar.hidden) return;
    void (^change)(void) = ^{
        bar.hidden = hidden;
        EncoreTabShelf17 *shelf = objc_getAssociatedObject(tabs, &encoreTabShelfKey);
        [shelf syncBarVisibility];
        encoreUpdateGuide17(tabs);
        [tabs.viewIfLoaded setNeedsLayout];
    };
    if (animated && bar.window && !UIAccessibilityIsReduceMotionEnabled()) {
        [UIView transitionWithView:bar duration:0.22
            options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionBeginFromCurrentState |
                    UIViewAnimationOptionAllowUserInteraction animations:change completion:nil];
    } else change();
}

static void encoreSetTabHiddenNow17(UITabBarController *tabs, SEL cmd, BOOL hidden) {
    encoreSetTabHidden17(tabs, cmd, hidden, NO);
}

extern CGFloat encoreFooterInset17(UIScrollView *scroll);
static CGRect encoreEditorViewport17(UIView<UITextInput> *input, SEL cmd) {
    UIScrollView *scroll = [input isKindOfClass:UIScrollView.class] ? (UIScrollView *)input : nil;
    UIEdgeInsets insets = scroll ? scroll.adjustedContentInset : input.safeAreaInsets;
    CGFloat bottom = scroll ? encoreFooterInset17(scroll) : 0;
    if (scroll) {
        NSHashTable *containers = objc_getAssociatedObject(scroll, &edgeContainers[1]);
        for (UIView *item in containers.allObjects) {
            if (!item.window || item.window != input.window || item.hidden || item.alpha <= 0) continue;
            CGRect r = [item convertRect:item.bounds toView:input];
            if (CGRectIntersectsRect(input.bounds,r) && CGRectGetMinY(r) > CGRectGetMidY(input.bounds))
                bottom = MAX(bottom,CGRectGetMaxY(input.bounds)-CGRectGetMinY(r));
        }
    }
    CGRect rect = encoreViewport17(input.bounds,insets.top,insets.left,insets.bottom,insets.right,bottom);
    for (UIView *v = input.superview; v; v = v.superview) {
        if (v.clipsToBounds) rect = CGRectIntersection(rect,[v convertRect:v.bounds toView:input]);
    }
    // UIKit handles the keyboard. Coordinate space may be a child of UITextView.
    UIView *space = [input respondsToSelector:@selector(textInputView)] ? input.textInputView : nil;
    if (CGRectIsEmpty(rect)) return CGRectZero;
    return space && space != input ? [input convertRect:rect toView:space] : rect;
}

static BOOL encoreScrollMoving17(UIScrollView *scroll, SEL cmd) {
    if (scroll.dragging || scroll.tracking) return NO;
    CALayer *presentation = scroll.layer.presentationLayer;
    return scroll.decelerating || (presentation && !CGPointEqualToPoint(presentation.bounds.origin,scroll.bounds.origin));
}

static BOOL encoreZoomMoving17(UIScrollView *scroll, SEL cmd) {
    UIGestureRecognizerState state = scroll.pinchGestureRecognizer.state;
    if (state == UIGestureRecognizerStateBegan || state == UIGestureRecognizerStateChanged) return NO;
    return scroll.zoomBouncing || scroll.zooming;
}

static void encoreStopMovement17(UIScrollView *scroll, SEL cmd) {
    CALayer *visible = scroll.layer.presentationLayer;
    CGPoint offset = visible ? visible.bounds.origin : scroll.contentOffset;
    if (encoreZoomMoving17(scroll,cmd)) {
        id<UIScrollViewDelegate> delegate = scroll.delegate;
        UIView *zoom = [delegate respondsToSelector:@selector(viewForZoomingInScrollView:)]
                     ? [delegate viewForZoomingInScrollView:scroll] : nil;
        CALayer *layer = zoom.layer.presentationLayer;
        CGFloat scale = scroll.zoomScale;
        if (layer) {
            CGAffineTransform transform = layer.affineTransform;
            CGFloat current = hypot(transform.a, transform.b);
            if (isfinite(current) && current > 0) scale = current;
        }
        [scroll setZoomScale:MIN(scroll.maximumZoomScale,MAX(scroll.minimumZoomScale,scale)) animated:NO];
    }
    if (scroll.dragging) return;
    UIEdgeInsets inset = scroll.adjustedContentInset;
    CGSize size = scroll.contentSize, page = scroll.bounds.size;
    offset.x = encoreStopOffset17(offset.x,size.width,page.width,inset.left,inset.right,scroll.pagingEnabled);
    offset.y = encoreStopOffset17(offset.y,size.height,page.height,inset.top,inset.bottom,scroll.pagingEnabled);
    [scroll setContentOffset:offset animated:NO];
}

static char encoreNumberPadKey, encoreGeometryKey, encoreSpaceKey;
static BOOL encoreNumberPad17(id self, SEL cmd) {
    NSNumber *value = objc_getAssociatedObject(self, &encoreNumberPadKey);
    return !value || value.boolValue;
}
static void encoreSetNumberPad17(id self, SEL cmd, BOOL allowed) {
    objc_setAssociatedObject(self, &encoreNumberPadKey, @(allowed), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// UIKit 17 asks about one range at a time. Only add the old callback on
// delegate classes implementing the new one and lacking a native old one.
static BOOL encoreChange17(id self, SEL cmd, UITextView *view, NSRange range, NSString *text) {
    return ((BOOL (*)(id,SEL,id,id,id))objc_msgSend)(self,
        sel_registerName("textView:shouldChangeTextInRanges:replacementText:"), view, @[[NSValue valueWithRange:range]], text);
}
static UIMenu *encoreMenu17(id self, SEL cmd, UITextView *view, NSRange range, NSArray *actions) {
    return ((id (*)(id,SEL,id,id,id))objc_msgSend)(self,
        sel_registerName("textView:editMenuForTextInRanges:suggestedActions:"), view, @[[NSValue valueWithRange:range]], actions);
}
static void encoreAddCallback17(Class cls, const char *modern, const char *legacy, IMP imp, const char *encoding) {
    SEL old = sel_registerName(legacy);
    if (cls && class_getInstanceMethod(cls,sel_registerName(modern)) && !class_getInstanceMethod(cls,old))
        class_addMethod(cls,old,imp,encoding);
}
static id encoreSpace17(id geometry, SEL cmd) {
    id space = objc_getAssociatedObject(geometry,&encoreSpaceKey);
    if (space) return space;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:UIWindowScene.class] && ((UIWindowScene *)scene).effectiveGeometry == geometry)
            return ((UIWindowScene *)scene).coordinateSpace;
    }
    return nil;
}
static void encoreGeometryChanged17(id self, SEL cmd, UIWindowScene *scene, id space,
                                    UIInterfaceOrientation orientation, UITraitCollection *traits) {
    id previous = objc_getAssociatedObject(scene,&encoreGeometryKey);
    objc_setAssociatedObject(scene,&encoreGeometryKey,scene.effectiveGeometry,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!previous) return;
    objc_setAssociatedObject(previous,&encoreSpaceKey,space,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    ((void (*)(id,SEL,id,id))objc_msgSend)(self,sel_registerName("windowScene:didUpdateEffectiveGeometry:"),scene,previous);
}
static void encoreInputCallbacks17(void) {
    SEL setter = @selector(setDelegate:);
    Method method = class_getInstanceMethod(UITextView.class,setter);
    void (*original)(id,SEL,id) = (void (*)(id,SEL,id))method_getImplementation(method);
    class_replaceMethod(UITextView.class,setter,imp_implementationWithBlock(^(UITextView *view, id delegate) {
        Class cls = object_getClass(delegate);
        encoreAddCallback17(cls,"textView:shouldChangeTextInRanges:replacementText:",
            "textView:shouldChangeTextInRange:replacementText:",(IMP)encoreChange17,"B@:@{_NSRange=QQ}@");
        encoreAddCallback17(cls,"textView:editMenuForTextInRanges:suggestedActions:",
            "textView:editMenuForTextInRange:suggestedActions:",(IMP)encoreMenu17,"@@:@{_NSRange=QQ}@");
        original(view,setter,delegate);
    }),method_getTypeEncoding(method));
    [NSNotificationCenter.defaultCenter addObserverForName:UISceneWillConnectNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) {
            UIWindowScene *scene = note.object;
            if (![scene isKindOfClass:UIWindowScene.class]) return;
            Class cls = object_getClass(scene.delegate);
            encoreAddCallback17(cls,"windowScene:didUpdateEffectiveGeometry:",
                "windowScene:didUpdateCoordinateSpace:interfaceOrientation:traitCollection:",
                (IMP)encoreGeometryChanged17,"v@:@@q@");
            objc_setAssociatedObject(scene,&encoreGeometryKey,scene.effectiveGeometry,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }];
}

__attribute__((constructor))
static void encoreInstallLayoutAPIs17(void) {
    if (encoreUsesGlass17()) encoreInputCallbacks17();
    struct { Class cls; const char *name; IMP implementation; const char *types; } methods[] = {
        {UITabBarController.class, "contentLayoutGuide", (IMP)encoreContentGuide17, "@@:"},
        {UITabBarController.class, "isTabBarHidden", (IMP)encoreTabHidden17, "B@:"},
        {UITabBarController.class, "setTabBarHidden:", (IMP)encoreSetTabHiddenNow17, "v@:B"},
        {UITabBarController.class, "setTabBarHidden:animated:", (IMP)encoreSetTabHidden17, "v@:BB"},
        {UIWindowSceneGeometry.class, "coordinateSpace", (IMP)encoreSpace17, "@@:"},
        {UITextField.class, "allowsNumberPadPopover", (IMP)encoreNumberPad17, "B@:"},
        {UITextField.class, "setAllowsNumberPadPopover:", (IMP)encoreSetNumberPad17, "v@:B"},
        {UITextView.class, "allowsNumberPadPopover", (IMP)encoreNumberPad17, "B@:"},
        {UITextView.class, "setAllowsNumberPadPopover:", (IMP)encoreSetNumberPad17, "v@:B"},
        {UITextView.class, "unobscuredContentRect", (IMP)encoreEditorViewport17, "{CGRect={CGPoint=dd}{CGSize=dd}}@:"},
        {UITextField.class, "unobscuredContentRect", (IMP)encoreEditorViewport17, "{CGRect={CGPoint=dd}{CGSize=dd}}@:"},
        {UIScrollView.class, "isScrollAnimating", (IMP)encoreScrollMoving17, "B@:"},
        {UIScrollView.class, "isZoomAnimating", (IMP)encoreZoomMoving17, "B@:"},
        {UIScrollView.class, "stopScrollingAndZooming", (IMP)encoreStopMovement17, "v@:"}
    };
    for (size_t i = 0; i < sizeof(methods)/sizeof(*methods); ++i) {
        SEL selector = sel_registerName(methods[i].name);
        if (!class_getInstanceMethod(methods[i].cls,selector))
            class_addMethod(methods[i].cls,selector,methods[i].implementation,methods[i].types);
    }
}
