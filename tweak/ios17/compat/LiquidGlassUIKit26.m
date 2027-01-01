// UIKit 26 Liquid Glass & navigation/scroll edge effect fallbacks on iOS 17.0.
// Avoids importing <UIKit/UIKit.h> so our class implementations never collide with
// iPhoneOS 26 SDK header declarations while still inheriting from the real UIVisualEffect.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <stdatomic.h>

@interface UIVisualEffect : NSObject <NSCopying, NSSecureCoding>
@end

__attribute__((visibility("default")))
@interface UIGlassEffect : UIVisualEffect
@property (nonatomic, getter=isInteractive) BOOL interactive;
@property (nonatomic, copy, nullable) id tintColor;
@property (nonatomic) NSInteger style;
@property (nonatomic) BOOL encoreProminent;
@property (nonatomic, strong) id encoreTransition;
+ (instancetype)effectWithStyle:(NSInteger)style;
@end

@implementation UIGlassEffect
+ (instancetype)effectWithStyle:(NSInteger)style {
    UIGlassEffect *e = [[self alloc] init];
    e.style = style;
    return e;
}
- (id)copyWithZone:(NSZone *)zone {
    UIGlassEffect *copy = [[[self class] allocWithZone:zone] init];
    copy.interactive = self.interactive;
    copy.tintColor = self.tintColor;
    copy.style = self.style;
    copy.encoreProminent = self.encoreProminent;
    copy.encoreTransition = self.encoreTransition;
    return copy;
}
- (BOOL)isEqual:(id)other {
    if (self == other) return YES;
    if (![other isKindOfClass:UIGlassEffect.class]) return NO;
    UIGlassEffect *o = (UIGlassEffect *)other;
    BOOL tintEq = (self.tintColor == o.tintColor) || [self.tintColor isEqual:o.tintColor];
    return self.style == o.style && self.isInteractive == o.isInteractive &&
           self.encoreProminent == o.encoreProminent && self.encoreTransition == o.encoreTransition && tintEq;
}
- (NSUInteger)hash {
    return (NSUInteger)self.style ^ ((NSUInteger)self.isInteractive << 4) ^
           ((NSUInteger)self.encoreProminent << 5) ^ [self.tintColor hash];
}
@end

// The Swift configuration is a value. Copy its own effect instead of
// indexing a global table by an unstable address or sharing mutable state.
extern void encoreEnableSymbolTransition17(void);
void *encoreCopyTransitionEffect17(void *effect, void *transition) {
    UIGlassEffect *original = (__bridge UIGlassEffect *)effect;
    if (![original isKindOfClass:UIGlassEffect.class]) return NULL;
    UIGlassEffect *copy = [original copy];
    copy.encoreTransition = (__bridge id)transition;
    if (transition) encoreEnableSymbolTransition17();
    return (__bridge_retained void *)copy;
}

void *encoreCopyButtonTransition17(void *effect) {
    UIGlassEffect *glass = (__bridge UIGlassEffect *)effect;
    if (![glass isKindOfClass:UIGlassEffect.class]) return NULL;
    return (__bridge_retained void *)glass.encoreTransition;
}

void *encoreButtonGlassEffect17(BOOL clear, BOOL prominent) {
    UIGlassEffect *e = [UIGlassEffect effectWithStyle:clear ? 1 : 0];
    e.interactive = NO;
    e.encoreProminent = prominent;
    return (__bridge_retained void *)e;
}

__attribute__((visibility("default")))
@interface UIGlassContainerEffect : UIVisualEffect
@property (nonatomic) CGFloat spacing;
@end

@implementation UIGlassContainerEffect
- (id)copyWithZone:(NSZone *)zone {
    UIGlassContainerEffect *copy = [[[self class] allocWithZone:zone] init];
    copy.spacing = self.spacing;
    return copy;
}
@end

__attribute__((visibility("default")))
@interface UIScrollEdgeEffectStyle : NSObject <NSCopying>
@property (class, nonatomic, readonly) UIScrollEdgeEffectStyle *automaticStyle;
@property (class, nonatomic, readonly) UIScrollEdgeEffectStyle *hardStyle;
@property (class, nonatomic, readonly) UIScrollEdgeEffectStyle *softStyle;
@end

@implementation UIScrollEdgeEffectStyle
+ (UIScrollEdgeEffectStyle *)automaticStyle { static UIScrollEdgeEffectStyle *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [self new]; }); return s; }
+ (UIScrollEdgeEffectStyle *)hardStyle { static UIScrollEdgeEffectStyle *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [self new]; }); return s; }
+ (UIScrollEdgeEffectStyle *)softStyle { static UIScrollEdgeEffectStyle *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [self new]; }); return s; }
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

extern void encoreUpdateScrollEdge17(id scrollView, NSInteger edge, BOOL hidden, NSInteger styleKind);

static NSInteger encoreScrollStyleKind(id style) {
    if (style == UIScrollEdgeEffectStyle.hardStyle) return 1;
    if (style == UIScrollEdgeEffectStyle.softStyle) return 2;
    return 0;
}

__attribute__((visibility("default")))
@interface UIScrollEdgeEffect : NSObject
@property (nonatomic, getter=isHidden) BOOL hidden;
@property (nonatomic, strong) UIScrollEdgeEffectStyle *style;
@property (nonatomic, weak) id encoreOwner;
@property (nonatomic) NSInteger encoreEdge;
@end

@implementation UIScrollEdgeEffect
- (instancetype)init {
    if ((self = [super init])) _style = UIScrollEdgeEffectStyle.automaticStyle;
    return self;
}
- (void)setHidden:(BOOL)hidden {
    if (_hidden == hidden) return;
    _hidden = hidden;
    if (_encoreOwner) encoreUpdateScrollEdge17(_encoreOwner, _encoreEdge, _hidden, encoreScrollStyleKind(_style));
}
- (void)setStyle:(UIScrollEdgeEffectStyle *)style {
    UIScrollEdgeEffectStyle *next = style ?: UIScrollEdgeEffectStyle.automaticStyle;
    if (_style == next) return;
    _style = next;
    if (_encoreOwner) encoreUpdateScrollEdge17(_encoreOwner, _encoreEdge, _hidden, encoreScrollStyleKind(_style));
}
@end

extern void encoreRegisterScrollEdge17(id scroll, NSInteger edge, id container, BOOL add, BOOL hidden, NSInteger styleKind);
@protocol UIInteraction <NSObject>
@property (nonatomic, weak, readonly) id view;
- (void)willMoveToView:(id)view;
- (void)didMoveToView:(id)view;
@end
__attribute__((visibility("default")))
@interface UIScrollEdgeElementContainerInteraction : NSObject <UIInteraction>
@property (nonatomic, weak, nullable) id scrollView;
@property (nonatomic) NSUInteger edge;
@property (nonatomic, weak, readonly, nullable) id view;
@end

@implementation UIScrollEdgeElementContainerInteraction
- (void)bindEdges:(BOOL)add {
    id scroll = _scrollView;
    if (!scroll || !_view) return;
    // UIRectEdge is a bit mask. Internal edge indices are top, bottom, left, right.
    static const NSUInteger masks[] = {1, 4, 2, 8};
    static const char *names[] = {"topEdgeEffect", "bottomEdgeEffect", "leftEdgeEffect", "rightEdgeEffect"};
    for (NSInteger i = 0; i < 4; i++) {
        if (!(_edge & masks[i])) continue;
        UIScrollEdgeEffect *effect = objc_getAssociatedObject(scroll, sel_registerName(names[i]));
        encoreRegisterScrollEdge17(scroll, i, _view, add, effect.isHidden, encoreScrollStyleKind(effect.style));
    }
}
- (void)setScrollView:(id)scroll {
    if (_scrollView == scroll) return;
    [self bindEdges:NO];
    _scrollView = scroll;
    [self bindEdges:YES];
}
- (void)setEdge:(NSUInteger)edge {
    if (_edge == edge) return;
    [self bindEdges:NO];
    _edge = edge;
    [self bindEdges:YES];
}
- (void)willMoveToView:(id)view { [self bindEdges:NO]; }
- (void)didMoveToView:(id)view { _view = view; [self bindEdges:YES]; }
@end

__attribute__((visibility("default")))
@interface UITabAccessory : NSObject
@property (nonatomic, strong, readonly) id contentView;
- (instancetype)initWithContentView:(id)contentView;
@end

@implementation UITabAccessory
- (instancetype)initWithContentView:(id)contentView {
    if ((self = [super init])) _contentView = contentView;
    return self;
}
@end

// ---- UIVisualEffectView graceful fallback for UIGlassEffect / UIGlassContainerEffect ------------

extern id encoreGlassBlur(BOOL clear);
extern void encoreUpdateGlassRim(id host, BOOL enabled, id color, BOOL clear, BOOL interactive, BOOL container, CGFloat spacing, BOOL prominent);
extern void encoreRefreshTabMinimize17(id controller);
extern int32_t encoreUsesGlass17(void);
extern void encoreDecorateSheet17(id presentationController);
extern id encoreSearchPlacement17(id item);
extern void encoreSetBarImage17(id item, id image, id transition);

static id encoreSanitizeEffect(id effect) {
    if ([effect isKindOfClass:UIGlassEffect.class]) {
        return encoreGlassBlur(((UIGlassEffect *)effect).style == 1);
    }
    if ([effect isKindOfClass:[UIGlassContainerEffect class]]) {
        return encoreGlassBlur(NO);
    }
    return effect;
}

static void encoreApplyGlass(id host, id effect) {
    if ([effect isKindOfClass:UIGlassEffect.class]) {
        UIGlassEffect *glass = (UIGlassEffect *)effect;
        encoreUpdateGlassRim(host, YES, glass.tintColor, glass.style == 1, glass.isInteractive, NO, 0, glass.encoreProminent);
    } else if ([effect isKindOfClass:UIGlassContainerEffect.class]) {
        UIGlassContainerEffect *container = (UIGlassContainerEffect *)effect;
        encoreUpdateGlassRim(host, YES, nil, NO, NO, YES, container.spacing, NO);
    } else {
        encoreUpdateGlassRim(host, NO, nil, NO, NO, NO, 0, NO);
    }
}

static _Atomic(uintptr_t) origSheetLayoutPtr;
static void encoreSheetLayout17(id self, SEL _cmd) {
    void (*orig)(id, SEL) = (void (*)(id, SEL))atomic_load_explicit(&origSheetLayoutPtr, memory_order_acquire);
    orig(self, _cmd);
    encoreDecorateSheet17(self);
}

static _Atomic(uintptr_t) origPopoverLayoutPtr;
static void encorePopoverLayout17(id self, SEL _cmd) {
    void (*orig)(id, SEL) = (void (*)(id, SEL))atomic_load_explicit(&origPopoverLayoutPtr, memory_order_acquire);
    orig(self, _cmd);
    encoreDecorateSheet17(self);
}

static _Atomic(uintptr_t) origVisualInitPtr;
static id encoreVisualInit(id self, SEL _cmd, id effect) {
    id (*orig)(id, SEL, id) = (id (*)(id, SEL, id))atomic_load_explicit(&origVisualInitPtr, memory_order_acquire);
    id host = orig(self, _cmd, encoreSanitizeEffect(effect));
    encoreApplyGlass(host, effect);
    return host;
}

static _Atomic(uintptr_t) origVisualSetEffectPtr;
static void encoreVisualSetEffect(id self, SEL _cmd, id effect) {
    void (*orig)(id, SEL, id) = (void (*)(id, SEL, id))atomic_load_explicit(&origVisualSetEffectPtr, memory_order_acquire);
    orig(self, _cmd, encoreSanitizeEffect(effect));
    encoreApplyGlass(self, effect);
}

void encoreSetVisualEffectRaw17(id host, id effect) {
    void (*orig)(id, SEL, id) = (void (*)(id, SEL, id))atomic_load_explicit(&origVisualSetEffectPtr, memory_order_acquire);
    if (orig) orig(host, sel_registerName("setEffect:"), effect);
}

extern void encoreInvalidateBar17(id item);
static void installBoolProp(Class cls, const char *getterName, const char *setterName, BOOL defaultValue) {
    if (!cls) return;
    SEL g = sel_registerName(getterName), s = sel_registerName(setterName);
    class_replaceMethod(cls, g, imp_implementationWithBlock(^BOOL(id self) {
        NSNumber *v = objc_getAssociatedObject(self, g);
        return v ? [v boolValue] : defaultValue;
    }), "B@:");
    class_replaceMethod(cls, s, imp_implementationWithBlock(^(id self, BOOL v) {
        objc_setAssociatedObject(self, g, @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        encoreInvalidateBar17(self);
    }), "v@:B");
}

static void installLazyEdgeEffect(Class cls, const char *getterName, NSInteger edge) {
    if (!cls) return;
    SEL g = sel_registerName(getterName);
    class_replaceMethod(cls, g, imp_implementationWithBlock(^id(id self) {
        UIScrollEdgeEffect *e = objc_getAssociatedObject(self, g);
        if (!e) {
            e = [UIScrollEdgeEffect new];
            e.encoreOwner = self;
            e.encoreEdge = edge;
            objc_setAssociatedObject(self, g, e, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return e;
    }), "@@:");
}

extern void encoreDisplayTabAccessory(id controller, id content, BOOL animated);
extern NSInteger encoreTabEnvironment17(id traits);
extern void encoreRefreshCaptionTitle17(id item);
extern void encoreUpdateNavSubtitle17(id itemObj, NSString *subtitle, NSAttributedString *attributedSubtitle);

static _Atomic(uintptr_t) origNavSetTitlePtr;
static void encoreNavSetTitle17(id self, SEL _cmd, NSString *title) {
    void (*orig)(id, SEL, NSString *) = (void (*)(id, SEL, NSString *))atomic_load_explicit(&origNavSetTitlePtr, memory_order_acquire);
    orig(self, _cmd, title);
    NSString *sub = objc_getAssociatedObject(self, sel_registerName("subtitle"));
    NSAttributedString *attr = objc_getAssociatedObject(self, sel_registerName("attributedSubtitle"));
    if (sub.length || attr.length) encoreUpdateNavSubtitle17(self, sub, attr);
    else encoreRefreshCaptionTitle17(self);
}

static void setAccessory(id controller, UITabAccessory *item, BOOL animated) {
    SEL key = sel_registerName("bottomAccessory");
    objc_setAssociatedObject(controller, key, item, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    encoreDisplayTabAccessory(controller, item.contentView, animated);
}

__attribute__((constructor(200)))
static void installLiquidGlassUIKit26(void) {
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26) return;

    Class vev = objc_getClass("UIVisualEffectView");
    if (vev) {
        Method mInit = class_getInstanceMethod(vev, sel_registerName("initWithEffect:"));
        if (mInit) {
            atomic_store_explicit(&origVisualInitPtr, (uintptr_t)method_getImplementation(mInit), memory_order_release);
            method_setImplementation(mInit, (IMP)encoreVisualInit);
        }
        Method mSet = class_getInstanceMethod(vev, sel_registerName("setEffect:"));
        if (mSet) {
            atomic_store_explicit(&origVisualSetEffectPtr, (uintptr_t)method_getImplementation(mSet), memory_order_release);
            method_setImplementation(mSet, (IMP)encoreVisualSetEffect);
        }
    }

    Class sv = objc_getClass("UIScrollView");
    installLazyEdgeEffect(sv, "topEdgeEffect", 0);
    installLazyEdgeEffect(sv, "bottomEdgeEffect", 1);
    installLazyEdgeEffect(sv, "leftEdgeEffect", 2);
    installLazyEdgeEffect(sv, "rightEdgeEffect", 3);

    Class bbi = objc_getClass("UIBarButtonItem");
    installBoolProp(bbi, "hidesSharedBackground", "setHidesSharedBackground:", NO);
    installBoolProp(bbi, "sharesBackground", "setSharesBackground:", YES);
    if (bbi) {
        class_replaceMethod(bbi, sel_registerName("setSymbolImage:withContentTransition:"), imp_implementationWithBlock(^(id self, id image, id transition) {
            encoreSetBarImage17(self, image, transition);
        }), "v@:@@");
        class_replaceMethod(bbi, sel_registerName("setSymbolImage:withContentTransition:options:"), imp_implementationWithBlock(^(id self, id image, id transition, id options) {
            encoreSetBarImage17(self, image, transition);
        }), "v@:@@@");
    }

    Class sheetCls = encoreUsesGlass17() ? objc_getClass("UISheetPresentationController") : Nil;
    if (sheetCls) {
        Method mSheet = class_getInstanceMethod(sheetCls, sel_registerName("containerViewDidLayoutSubviews"));
        if (mSheet) {
            atomic_store_explicit(&origSheetLayoutPtr, (uintptr_t)method_getImplementation(mSheet), memory_order_release);
            class_replaceMethod(sheetCls, method_getName(mSheet), (IMP)encoreSheetLayout17, method_getTypeEncoding(mSheet));
        }
    }
    Class popCls = encoreUsesGlass17() ? objc_getClass("UIPopoverPresentationController") : Nil;
    if (popCls) {
        Method mPop = class_getInstanceMethod(popCls, sel_registerName("containerViewDidLayoutSubviews"));
        if (mPop) {
            atomic_store_explicit(&origPopoverLayoutPtr, (uintptr_t)method_getImplementation(mPop), memory_order_release);
            class_replaceMethod(popCls, method_getName(mPop), (IMP)encorePopoverLayout17, method_getTypeEncoding(mPop));
        }
    }

    Class navItem = objc_getClass("UINavigationItem");
    if (navItem) {
        class_replaceMethod(navItem, sel_registerName("searchBarPlacementBarButtonItem"),
            imp_implementationWithBlock(^id(id owner) { return encoreSearchPlacement17(owner); }), "@@:");
        Method mTitle = class_getInstanceMethod(navItem, sel_registerName("setTitle:"));
        if (mTitle) {
            atomic_store_explicit(&origNavSetTitlePtr, (uintptr_t)method_getImplementation(mTitle), memory_order_release);
            class_replaceMethod(navItem, sel_registerName("setTitle:"), (IMP)encoreNavSetTitle17, method_getTypeEncoding(mTitle));
        }
        SEL subGet = sel_registerName("subtitle");
        SEL subSet = sel_registerName("setSubtitle:");
        SEL attrGet = sel_registerName("attributedSubtitle");
        SEL attrSet = sel_registerName("setAttributedSubtitle:");
        class_replaceMethod(navItem, subGet, imp_implementationWithBlock(^id(id self) {
            return objc_getAssociatedObject(self, subGet);
        }), "@@:");
        class_replaceMethod(navItem, subSet, imp_implementationWithBlock(^(id self, NSString *v) {
            NSString *copy = [v copy];
            objc_setAssociatedObject(self, subGet, copy, OBJC_ASSOCIATION_COPY_NONATOMIC);
            objc_setAssociatedObject(self, attrGet, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
            encoreUpdateNavSubtitle17(self, copy, nil);
        }), "v@:@");
        class_replaceMethod(navItem, attrGet, imp_implementationWithBlock(^id(id self) {
            return objc_getAssociatedObject(self, attrGet);
        }), "@@:");
        class_replaceMethod(navItem, attrSet, imp_implementationWithBlock(^(id self, NSAttributedString *v) {
            NSAttributedString *copy = [v copy];
            objc_setAssociatedObject(self, attrGet, copy, OBJC_ASSOCIATION_COPY_NONATOMIC);
            objc_setAssociatedObject(self, subGet, copy.string, OBJC_ASSOCIATION_COPY_NONATOMIC);
            encoreUpdateNavSubtitle17(self, copy.string, copy);
        }), "v@:@");
    }

    Class traits = objc_getClass("UITraitCollection");
    SEL environment = sel_registerName("tabAccessoryEnvironment");
    if (traits) {
        class_replaceMethod(traits, environment, imp_implementationWithBlock(^NSInteger(id self) {
            return encoreTabEnvironment17(self);
        }), "q@:");
    }

    Class tbc = objc_getClass("UITabBarController");
    if (!tbc) return;
    SEL minGet = sel_registerName("tabBarMinimizeBehavior");
    SEL minSet = sel_registerName("setTabBarMinimizeBehavior:");
    class_replaceMethod(tbc, minGet, imp_implementationWithBlock(^NSInteger(id self) {
        return [objc_getAssociatedObject(self, minGet) integerValue];
    }), "q@:");
    class_replaceMethod(tbc, minSet, imp_implementationWithBlock(^(id self, NSInteger v) {
        objc_setAssociatedObject(self, minGet, @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        encoreRefreshTabMinimize17(self);
    }), "v@:q");

    SEL key = sel_registerName("bottomAccessory");
    SEL setter = sel_registerName("setBottomAccessory:");
    SEL setAnim = sel_registerName("setBottomAccessory:animated:");
    class_replaceMethod(tbc, key, imp_implementationWithBlock(^id(id self) {
        return objc_getAssociatedObject(self, key);
    }), "@@:");
    class_replaceMethod(tbc, setter, imp_implementationWithBlock(^(id self, id v) {
        setAccessory(self, v, NO);
    }), "v@:@");
    class_replaceMethod(tbc, setAnim, imp_implementationWithBlock(^(id self, id v, BOOL animated) {
        setAccessory(self, v, animated);
    }), "v@:@B");
}
