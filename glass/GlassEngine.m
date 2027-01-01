// Liquid Glass for a patched app: the classes iOS 26 apps ask for, painted by the glass engine that is installed.
//
// An app for iOS 26 draws Liquid Glass with UIGlassEffect (a UIVisualEffect) inside a UIVisualEffectView, and asks for buttons with
// UIButton.Configuration.glass() and the like. iOS 16 has neither class, so an app on that path ends, or shows an empty panel. This file
// is a small tweak of its own (com.lgyz.encoreglass, EncoreGlass16.dylib), which the jailbreak's loader puts into every app: it registers
// both names and, when a panel asks for one of them, puts the engine's own glass view under it: LGGlassView (LiquidGlass,
// com.nya.liquidglass) or LGLiveBackdropView (LiquidAss).
//
// What it does is decided per app, from the app's own Info.plist:
//   EncoreGlassEngine   auto | liquidglass | liquidass | off     (written by encore-patch, chosen in the control app)
//   EncoreReportedVersion   e.g. 26.0                             the iOS the app is told it runs on
// With neither key nothing happens at all: an app that was patched without the choice behaves exactly as before.
//
// Two things here are the ones a jailbreak tweak would do, without a tweak's help:
//   * a sibling view: UIVisualEffectView may not be given subviews (it raises NSInternalInconsistencyException), so the engine's view is
//     put in its superview, right below it, and kept on the same frame and corner radius
//   * the version an app sees: -[NSProcessInfo operatingSystemVersion], -[NSProcessInfo isOperatingSystemAtLeastVersion:] and the dyld
//     function that #available compiles to are answered with EncoreReportedVersion
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

// The control app's choice, as encore-patch wrote it into this app (tweak/GlassChoice.h has the names).
static NSString *const kEngineKey = @"EncoreGlassEngine";
static NSString *const kVersionKey = @"EncoreReportedVersion";

typedef NS_ENUM(NSInteger, ELGlassEngine) { ELGlassEngineNone = 0, ELGlassEngineLiquidGlass, ELGlassEngineLiquidAss };
typedef NS_ENUM(NSInteger, ELGlassStyle) { ELGlassStyleRegular = 0, ELGlassStyleClear = 1 };

static ELGlassEngine gEngine = ELGlassEngineNone;
static BOOL gWanted = NO;                       // the app was patched with a choice, and it is not "off"
static NSString *gReported = nil;               // What the app is told, or nil
static uint32_t gReportedPacked = 0;
static NSInteger gGlassCount = 0;
static const NSInteger kMaxGlass = 40;          // lists of them would take the GPU down with them

#pragma mark - the choice

static NSString *ELInfoString(NSString *key) {
    id value = NSBundle.mainBundle.infoDictionary[key];
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

// LiquidGlass ships LGGlassView and LGGlassEffect. LiquidAss ships LGLiveBackdropView, and a compat layer of ours may put that name on
// top of LGGlassView as well, so LiquidGlass is asked for first: its own view is the one that refracts.
static ELGlassEngine ELPickEngine(NSString *choice) {
    Class liquidGlass = NSClassFromString(@"LGGlassView");
    Class liquidAss = NSClassFromString(@"LGLiveBackdropView");
    if ([choice isEqual:@"off"]) return ELGlassEngineNone;
    if ([choice isEqual:@"liquidglass"]) return liquidGlass ? ELGlassEngineLiquidGlass : ELGlassEngineNone;
    // LiquidAss's name may also be one a compat layer put on top of LGGlassView: it answers LiquidAss's own calls, so it is taken as it is.
    if ([choice isEqual:@"liquidass"]) return liquidAss ? ELGlassEngineLiquidAss : ELGlassEngineNone;
    if (liquidGlass) return ELGlassEngineLiquidGlass;
    if (liquidAss) return ELGlassEngineLiquidAss;
    return ELGlassEngineNone;
}

static uint32_t ELPackVersion(NSString *text) {
    NSArray<NSString *> *parts = [text componentsSeparatedByString:@"."];
    uint32_t packed = 0;
    for (NSUInteger i = 0; i < parts.count && i < 3; i++) packed |= (uint32_t)MAX(0, MIN(255, parts[i].intValue)) << (16 - 8 * i);
    return packed;
}

#pragma mark - the engine's view

static void ELCall(id object, NSString *name, id argument) {
    SEL selector = NSSelectorFromString(name);
    if (![object respondsToSelector:selector]) return;
    @try { ((void (*)(id, SEL, id))objc_msgSend)(object, selector, argument); } @catch (NSException *e) {}
}
static void ELCallFlag(id object, NSString *name, BOOL flag) {
    SEL selector = NSSelectorFromString(name);
    if (![object respondsToSelector:selector]) return;
    @try { ((void (*)(id, SEL, BOOL))objc_msgSend)(object, selector, flag); } @catch (NSException *e) {}
}
static void ELCallFloat(id object, NSString *name, CGFloat value) {
    SEL selector = NSSelectorFromString(name);
    if (![object respondsToSelector:selector]) return;
    @try { ((void (*)(id, SEL, CGFloat))objc_msgSend)(object, selector, value); } @catch (NSException *e) {}
}
static void ELCallVoid(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (![object respondsToSelector:selector]) return;
    @try { ((void (*)(id, SEL))objc_msgSend)(object, selector); } @catch (NSException *e) {}
}

static id ELLiquidGlassEffect(ELGlassStyle style) {
    Class effect = NSClassFromString(@"LGGlassEffect");
    if (!effect) return nil;
    NSArray<NSString *> *names = style == ELGlassStyleClear ? @[@"clear", @"regular"] : @[@"regular", @"clear"];
    for (NSString *name in names) {
        SEL selector = NSSelectorFromString(name);
        if (![effect respondsToSelector:selector]) continue;
        id made = ((id (*)(id, SEL))objc_msgSend)(effect, selector);
        if (made) return made;
    }
    if ([effect respondsToSelector:@selector(effectWithStyle:)])
        return ((id (*)(id, SEL, NSInteger))objc_msgSend)(effect, @selector(effectWithStyle:), style);
    return nil;
}

static UIView *ELMakeGlassView(ELGlassStyle style) {
    if (gEngine == ELGlassEngineLiquidGlass) {
        Class view = NSClassFromString(@"LGGlassView");
        id effect = ELLiquidGlassEffect(style), glass = nil;
        if (effect && [view instancesRespondToSelector:@selector(initWithEffect:)]) {
            @try { glass = ((id (*)(id, SEL, id))objc_msgSend)([view alloc], @selector(initWithEffect:), effect); } @catch (NSException *e) { glass = nil; }
        }
        if (!glass) { @try { glass = [[view alloc] initWithFrame:CGRectZero]; } @catch (NSException *e) { glass = nil; } }
        if (!glass) return nil;
        ELCallFlag(glass, @"setInteractive:", NO);
        ELCallFlag(glass, @"setRefractionEnabled:", YES);
        return glass;
    }
    if (gEngine == ELGlassEngineLiquidAss) {
        Class view = NSClassFromString(@"LGLiveBackdropView");
        NSString *filter = style == ELGlassStyleClear ? @"clear" : @"regular";
        UIView *glass = nil;
        if ([view instancesRespondToSelector:@selector(initWithFrame:groupName:filterType:)]) {
            @try {
                glass = ((id (*)(id, SEL, CGRect, id, id))objc_msgSend)([view alloc], @selector(initWithFrame:groupName:filterType:),
                                                                       CGRectZero, @"encore", filter);
            } @catch (NSException *e) { glass = nil; }
        }
        if (!glass && [view instancesRespondToSelector:@selector(initWithFrame:groupName:)]) {
            @try { glass = ((id (*)(id, SEL, CGRect, id))objc_msgSend)([view alloc], @selector(initWithFrame:groupName:), CGRectZero, @"encore"); }
            @catch (NSException *e) { glass = nil; }
        }
        if (!glass) @try { glass = [[view alloc] initWithFrame:CGRectZero]; } @catch (NSException *e) { glass = nil; }
        if (!glass) return nil;
        ELCall(glass, @"setLgFilterType:", filter);
        ELCallVoid(glass, @"applyFilters");
        return glass;
    }
    return nil;
}

#pragma mark - what an app's panel asks for

// The class an iOS 26 app allocates: UIGlassEffect. Ours, so that a panel can tell it apart from a system effect.
@interface ELGlassEffect : UIVisualEffect
@property (nonatomic) ELGlassStyle style;
@property (nonatomic, strong) UIColor *tintColor;
@property (nonatomic) BOOL isInteractive;
@end

@implementation ELGlassEffect
+ (instancetype)effectWithStyle:(ELGlassStyle)style {
    ELGlassEffect *effect = [[self alloc] init];
    effect.style = style;
    return effect;
}
- (id)copyWithZone:(NSZone *)zone {
    ELGlassEffect *copy = [[self.class allocWithZone:zone] init];
    copy.style = self.style; copy.tintColor = self.tintColor; copy.isInteractive = self.isInteractive;
    return copy;
}
@end

// One panel's glass, and what it was asked to look like.
@interface ELGlassBox : NSObject
@property (nonatomic, strong) UIView *glass;
@property (nonatomic, strong) UIView *tint;
@property (nonatomic, strong) UIVisualEffect *effect;
@end
@implementation ELGlassBox
@end

static void *kBoxKey = &kBoxKey;

static BOOL ELIsOurs(id effect) { return effect && [effect isKindOfClass:ELGlassEffect.class]; }

// A panel that asks for anything else goes back to the system's own blur: an empty effect stands in for the glass we took away.
static id ELNoGlass(void) {
    static id plain;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ @try { plain = [[UIVisualEffect alloc] init]; } @catch (NSException *e) { plain = nil; } });
    return plain;
}

static void ELUpdate(UIVisualEffectView *view);

// UIVisualEffectView may not be given subviews. The engine's view goes in its superview, right below it, on the same frame, and follows it.
static void ELHost(UIVisualEffectView *view) {
    ELGlassBox *box = objc_getAssociatedObject(view, kBoxKey);
    if (!box.effect) return;
    ELGlassEffect *asked = (ELGlassEffect *)box.effect;          // ours: an app's effect is never kept in a box
    UIView *superview = view.superview;
    if (!superview) return;
    if (!box.glass) {
        if (gGlassCount >= kMaxGlass) return;
        UIView *glass = ELMakeGlassView(asked.style);
        if (!glass) return;
        gGlassCount++;
        glass.userInteractionEnabled = NO;
        [superview insertSubview:glass belowSubview:view];
        UIView *tint = [UIView new];
        tint.userInteractionEnabled = NO;
        [superview insertSubview:tint aboveSubview:glass];
        box.glass = glass; box.tint = tint;
    } else if (box.glass.superview != superview || box.tint.superview != superview) {
        [box.glass removeFromSuperview]; [box.tint removeFromSuperview];
        [superview insertSubview:box.glass belowSubview:view];
        [superview insertSubview:box.tint aboveSubview:box.glass];
    }
    ELCallFlag(box.glass, @"setInteractive:", asked.isInteractive);
    ELCallFlag(box.glass, @"setRefractionEnabled:", YES);
    box.tint.backgroundColor = asked.tintColor ? [asked.tintColor colorWithAlphaComponent:(asked.style == ELGlassStyleClear ? 0.22 : 0.14)] : UIColor.clearColor;
    ELUpdate(view);
}

static void ELUpdate(UIVisualEffectView *view) {
    ELGlassBox *box = objc_getAssociatedObject(view, kBoxKey);
    if (!box.glass) return;
    box.glass.frame = view.frame; box.tint.frame = view.frame;
    box.glass.autoresizingMask = view.autoresizingMask; box.tint.autoresizingMask = view.autoresizingMask;
    CGFloat radius = view.layer.cornerRadius;
    ELCallFloat(box.glass, @"setCornerRadius:", radius);
    box.glass.layer.cornerRadius = radius; box.glass.layer.cornerCurve = kCACornerCurveContinuous; box.glass.layer.masksToBounds = YES;
    box.tint.layer.cornerRadius = radius; box.tint.layer.cornerCurve = kCACornerCurveContinuous; box.tint.layer.masksToBounds = YES;
    ELCallVoid(box.glass, @"updateCornerRadius:");
    ELCallVoid(box.glass, @"updateCompositor");
    ELCallVoid(box.glass, @"updateMaterial");
    ELCallVoid(box.glass, @"refresh");
}

static void ELAttach(UIVisualEffectView *view, UIVisualEffect *effect) {
    ELGlassBox *box = objc_getAssociatedObject(view, kBoxKey);
    if (!box) { box = [ELGlassBox new]; objc_setAssociatedObject(view, kBoxKey, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    box.effect = effect;
    ELHost(view);
}

static void ELDetach(UIVisualEffectView *view) {
    ELGlassBox *box = objc_getAssociatedObject(view, kBoxKey);
    if (!box) return;
    [box.glass removeFromSuperview]; [box.tint removeFromSuperview];
    box.glass = nil; box.tint = nil; box.effect = nil;
}

#pragma mark - hooks, without a tweak's help

static IMP ELReplace(Class cls, SEL selector, IMP replacement) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return NULL;
    IMP original = method_getImplementation(method);
    const char *types = method_getTypeEncoding(method);
    if (class_addMethod(cls, selector, replacement, types)) return original;      // the class did not have one of its own
    return method_setImplementation(class_getInstanceMethod(cls, selector), replacement);
}

static IMP gInitWithEffect = NULL, gSetEffect = NULL, gLayout = NULL, gMoved = NULL;

static id ELInitWithEffect(UIVisualEffectView *self, SEL selector, UIVisualEffect *effect) {
    if (!ELIsOurs(effect)) return ((id (*)(id, SEL, id))gInitWithEffect)(self, selector, effect);
    self = ((id (*)(id, SEL, id))gInitWithEffect)(self, selector, ELNoGlass());
    if (self) ELAttach(self, effect);
    return self;
}
static void ELSetEffect(UIVisualEffectView *self, SEL selector, UIVisualEffect *effect) {
    if (!ELIsOurs(effect)) {
        const BOOL had = objc_getAssociatedObject(self, kBoxKey) != nil;
        if (had) ELDetach(self);
        ((void (*)(id, SEL, id))gSetEffect)(self, selector, effect);      // what the app asks for now, not a stand-in
        return;
    }
    ((void (*)(id, SEL, id))gSetEffect)(self, selector, ELNoGlass());
    ELAttach(self, effect);
}
static void ELLayout(UIVisualEffectView *self, SEL selector) {
    ((void (*)(id, SEL))gLayout)(self, selector);
    ELUpdate(self);
}
static void ELMoved(UIVisualEffectView *self, SEL selector) {
    ((void (*)(id, SEL))gMoved)(self, selector);
    ELHost(self);
}

#pragma mark - the version an app sees

// #available(iOS 26, *) and Swift's own checks ask dyld, not NSProcessInfo: both are answered.
typedef struct { uint32_t platform; uint32_t version; } ELBuildVersion;
extern int _availability_version_check(uint32_t count, ELBuildVersion *versions) __attribute__((weak_import));

static int ELAppAvailability(uint32_t count, ELBuildVersion *versions) {
    if (!gReportedPacked || !_availability_version_check) return _availability_version_check ? _availability_version_check(count, versions) : 0;
    for (uint32_t i = 0; i < count; i++) {
        if (versions[i].platform != 2 && versions[i].platform != 7) return _availability_version_check(count, versions);   // iOS, and its simulator
        if (versions[i].version > gReportedPacked) return 0;
    }
    return count ? 1 : 0;
}
__attribute__((used)) static struct { const void *replacement; const void *replacee; }
    _interpose_availability __attribute__((section("__DATA,__interpose"))) = { (const void *)ELAppAvailability, (const void *)_availability_version_check };

static IMP gSystemVersion = NULL, gAtLeast = NULL;

static NSOperatingSystemVersion ELSystemVersion(id self, SEL selector) {
    if (!gReportedPacked) return ((NSOperatingSystemVersion (*)(id, SEL))gSystemVersion)(self, selector);
    return (NSOperatingSystemVersion){gReportedPacked >> 16, (gReportedPacked >> 8) & 255, gReportedPacked & 255};
}
static BOOL ELAtLeast(id self, SEL selector, NSOperatingSystemVersion version) {
    if (!gReportedPacked) return ((BOOL (*)(id, SEL, NSOperatingSystemVersion))gAtLeast)(self, selector, version);
    const uint32_t asked = ((uint32_t)MAX(0, version.majorVersion) << 16) | ((uint32_t)MAX(0, version.minorVersion) << 8) | (uint32_t)MAX(0, version.patchVersion);
    return asked <= gReportedPacked;
}

#pragma mark - start

__attribute__((constructor)) static void ELGlassStart(void) {
    @autoreleasepool {
        NSString *choice = ELInfoString(kEngineKey);
        if (!choice.length) return;                                  // patched without the choice: nothing of this runs
        gWanted = ![choice isEqual:@"off"];
        if (gWanted) gEngine = ELPickEngine(choice);
        gReported = ELInfoString(kVersionKey);
        if (gReported.length && ![gReported isEqual:@"auto"]) {
            gReportedPacked = ELPackVersion(gReported);
            gSystemVersion = ELReplace(NSProcessInfo.class, @selector(operatingSystemVersion), (IMP)ELSystemVersion);
            gAtLeast = ELReplace(NSProcessInfo.class, @selector(isOperatingSystemAtLeastVersion:), (IMP)ELAtLeast);
        }
        // iOS 26 has both classes itself: an app that runs there keeps them.
        if (!NSClassFromString(@"UIGlassEffect")) {
            Class alias = objc_allocateClassPair(ELGlassEffect.class, "UIGlassEffect", 0);
            if (alias) objc_registerClassPair(alias);                 // with the pair it made: objc_getClass cannot find it before this
        }
        if (!NSClassFromString(@"UIGlassContainerEffect")) {
            Class alias = objc_allocateClassPair(UIVisualEffect.class, "UIGlassContainerEffect", 0);
            if (alias) objc_registerClassPair(alias);
        }
        if (!gWanted) return;                                         // classes stand in; no engine, no glass
        gInitWithEffect = ELReplace(UIVisualEffectView.class, @selector(initWithEffect:), (IMP)ELInitWithEffect);
        gSetEffect = ELReplace(UIVisualEffectView.class, @selector(setEffect:), (IMP)ELSetEffect);
        gLayout = ELReplace(UIVisualEffectView.class, @selector(layoutSubviews), (IMP)ELLayout);
        gMoved = ELReplace(UIVisualEffectView.class, @selector(didMoveToSuperview), (IMP)ELMoved);
    }
}
