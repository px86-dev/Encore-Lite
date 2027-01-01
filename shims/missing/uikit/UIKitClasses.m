// Objective-C classes UIKit added in iOS 17/18. The classes are declared here under private names (the SDK's
// declarations would pull in superclasses iOS 16 lacks) and take Apple's names at run time and in the symbol table.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

#define RUNTIME(name) __attribute__((objc_runtime_name(#name), visibility("default")))

// Replaces (or adds) a UIKit method. Used lazily, when an object of one of these classes is first made, so it
// wins over the storage-only stand-ins of shims/mobile/UIKitSelectors.m whatever order the constructors ran in.
static void provide(Class cls, const char *selector, id block, const char *types) {
    class_replaceMethod(cls, sel_registerName(selector), imp_implementationWithBlock(block), types);
}

// MARK: - UIShape (UIKitSwift.swift wraps it)

RUNTIME(UIShape)
@interface EncoreShape : NSObject <NSCopying>
@property (nonatomic) NSInteger kind;        // 0 rect, 1 capsule, 2 circle, 3 path
@property (nonatomic) CGFloat cornerRadius, inset;
@property (nonatomic) CGRect fixedRect;
@property (nonatomic, strong) id path, provider;
@end
@implementation EncoreShape
static EncoreShape *shape(NSInteger kind, CGFloat radius) {
    EncoreShape *made = [EncoreShape new];
    made.kind = kind;
    made.cornerRadius = radius;
    made.fixedRect = CGRectNull;
    return made;
}
+ (instancetype)rectShape { return shape(0, 0); }
+ (instancetype)capsuleShape { return shape(1, 0); }
+ (instancetype)circleShape { return shape(2, 0); }
+ (instancetype)rectShapeWithCornerRadius:(CGFloat)r { return shape(0, r); }
+ (instancetype)rectShapeWithCornerRadius:(CGFloat)r cornerCurve:(NSInteger)curve { return shape(0, r); }
+ (instancetype)rectShapeWithCornerRadius:(CGFloat)r cornerCurve:(NSInteger)curve maskedCorners:(NSUInteger)corners {
    return shape(0, r);
}
+ (instancetype)fixedRectShapeWithRect:(CGRect)rect { return [self fixedRectShapeWithRect:rect cornerRadius:0]; }
+ (instancetype)fixedRectShapeWithRect:(CGRect)rect cornerRadius:(CGFloat)r {
    EncoreShape *made = shape(0, r);
    made.fixedRect = rect;
    return made;
}
+ (instancetype)fixedRectShapeWithRect:(CGRect)rect cornerRadius:(CGFloat)r cornerCurve:(NSInteger)curve
                         maskedCorners:(NSUInteger)corners {
    return [self fixedRectShapeWithRect:rect cornerRadius:r];
}
+ (instancetype)shapeWithBezierPath:(id)path {
    EncoreShape *made = shape(3, 0);
    made.path = path;
    return made;
}
+ (instancetype)shapeWithProvider:(id)provider {
    if ([provider isKindOfClass:EncoreShape.class]) return provider;
    EncoreShape *made = shape(0, 0);
    made.provider = provider;
    return made;
}
- (instancetype)shapeByApplyingInset:(CGFloat)amount {
    EncoreShape *made = [self copy];
    made.inset += amount;
    return made;
}
- (BOOL)isSameShape:(EncoreShape *)other {
    return self.kind == other.kind && self.cornerRadius == other.cornerRadius && self.inset == other.inset && CGRectEqualToRect(self.fixedRect, other.fixedRect)
        && (self.path == other.path || [self.path isEqual:other.path]);
}
- (instancetype)shapeByApplyingInsets:(UIEdgeInsets)insets { return [self shapeByApplyingInset:insets.top]; }
- (id)copyWithZone:(NSZone *)zone {
    EncoreShape *made = shape(self.kind, self.cornerRadius);
    made.fixedRect = self.fixedRect;
    made.path = self.path;
    made.provider = self.provider;
    made.inset = self.inset;
    return made;
}
@end

// MARK: - UIHoverStyle (iPhone has no pointer, so the style is only remembered)

RUNTIME(UIHoverStyle)
@interface EncoreHoverStyle : NSObject <NSCopying>
@property (nonatomic, strong) id effect, shape;
@property (nonatomic, getter=isEnabled) BOOL enabled;
@end
@implementation EncoreHoverStyle
+ (instancetype)styleWithEffect:(id)effect shape:(id)shape {
    EncoreHoverStyle *style = [self new];
    style.effect = effect;
    style.shape = shape;
    style.enabled = YES;
    return style;
}
+ (instancetype)styleWithShape:(id)shape { return [self styleWithEffect:nil shape:shape]; }
+ (instancetype)automaticStyle { return [self styleWithEffect:nil shape:nil]; }
- (id)copyWithZone:(NSZone *)zone {
    EncoreHoverStyle *style = [EncoreHoverStyle styleWithEffect:self.effect shape:self.shape];
    style.enabled = self.enabled;
    return style;
}
@end

// MARK: - Text item menus (iOS 16's UITextView never asks its delegate for them)

RUNTIME(UITextItemMenuPreview)
@interface EncoreTextItemMenuPreview : NSObject
@property (nonatomic, strong) UIView *view;
@end
@implementation EncoreTextItemMenuPreview
+ (instancetype)defaultPreview { return [self new]; }
- (instancetype)initWithView:(UIView *)view {
    if ((self = [super init])) _view = view;
    return self;
}
@end

RUNTIME(UITextItemMenuConfiguration)
@interface EncoreTextItemMenuConfiguration : NSObject
@property (nonatomic, strong) id preview;
@property (nonatomic, strong) UIMenu *menu;
@end
@implementation EncoreTextItemMenuConfiguration
+ (instancetype)configurationWithPreview:(id)preview menu:(UIMenu *)menu {
    EncoreTextItemMenuConfiguration *configuration = [self new];
    configuration.preview = preview;
    configuration.menu = menu;
    return configuration;
}
+ (instancetype)configurationWithMenu:(UIMenu *)menu {
    return [self configurationWithPreview:[EncoreTextItemMenuPreview defaultPreview] menu:menu];
}
@end

// MARK: - View controller transitions

RUNTIME(UIZoomTransitionOptions)
@interface EncoreZoomOptions : NSObject <NSCopying>
@property (nonatomic, copy) id interactiveDismissShouldBegin, alignmentRectProvider;
@property (nonatomic, strong) UIColor *dimmingColor;
@property (nonatomic, strong) UIVisualEffect *dimmingVisualEffect;
@end
@implementation EncoreZoomOptions
- (id)copyWithZone:(NSZone *)zone {
    EncoreZoomOptions *copy = [EncoreZoomOptions new];
    copy.interactiveDismissShouldBegin = self.interactiveDismissShouldBegin;
    copy.alignmentRectProvider = self.alignmentRectProvider;
    copy.dimmingColor = self.dimmingColor;
    copy.dimmingVisualEffect = self.dimmingVisualEffect;
    return copy;
}
@end

// Handed to the alignment provider by the zoom transition, which iOS 16 does not have.
RUNTIME(UIZoomTransitionAlignmentRectContext)
@interface EncoreZoomAlignmentContext : NSObject
@property (nonatomic, strong) UIViewController *zoomedViewController;
@property (nonatomic, strong) UIView *sourceView;
@end
@implementation EncoreZoomAlignmentContext
@end

// iOS 16 draws its own modal styles but has no zoom transition: zoom keeps the default presentation.
RUNTIME(UIViewControllerTransition)
@interface EncoreTransition : NSObject
@property (nonatomic) NSInteger modalStyle;          // UIModalTransitionStyle, -1 for zoom
@property (nonatomic, copy) id zoomOptions, sourceProvider;
@end
static const char kPreferredTransition = 0;
@implementation EncoreTransition
static EncoreTransition *transition(NSInteger style) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        provide(UIViewController.class, "setPreferredTransition:", ^(UIViewController *self, EncoreTransition *value) {
            objc_setAssociatedObject(self, &kPreferredTransition, value, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if ([value isKindOfClass:EncoreTransition.class] && value.modalStyle >= 0)
                self.modalTransitionStyle = (UIModalTransitionStyle)value.modalStyle;
        }, "v@:@");
        provide(UIViewController.class, "preferredTransition", ^id(UIViewController *self) {
            return objc_getAssociatedObject(self, &kPreferredTransition);
        }, "@@:");
    });
    EncoreTransition *made = [EncoreTransition new];
    made.modalStyle = style;
    return made;
}
+ (instancetype)coverVerticalTransition { return transition(UIModalTransitionStyleCoverVertical); }
+ (instancetype)flipHorizontalTransition { return transition(UIModalTransitionStyleFlipHorizontal); }
+ (instancetype)crossDissolveTransition { return transition(UIModalTransitionStyleCrossDissolve); }
// Partial curl raises for most presentations; keep the default instead.
+ (instancetype)partialCurlTransition { return transition(-1); }
+ (instancetype)zoomWithOptions:(id)options sourceViewProvider:(id)provider {
    EncoreTransition *made = transition(-1);
    made.zoomOptions = options;
    made.sourceProvider = provider;
    return made;
}
+ (instancetype)zoomWithOptions:(id)options sourceBarButtonItemProvider:(id)provider {
    return [self zoomWithOptions:options sourceViewProvider:provider];
}
@end

// MARK: - Scenes

RUNTIME(UIWindowSceneProminentPlacement)
@interface EncoreProminentPlacement : NSObject <NSCopying>
@end
@implementation EncoreProminentPlacement
+ (instancetype)prominentPlacement { return [self new]; }
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

// -[UIApplication activateSceneSessionForRequest:errorHandler:] is provided by shims/mobile/AppSelectorGaps.m,
// which reports the request as unsupported.
RUNTIME(UISceneSessionActivationRequest)
@interface EncoreSceneActivationRequest : NSObject <NSCopying>
@property (nonatomic, copy) NSString *role;
@property (nonatomic, strong) UISceneSession *session;
@property (nonatomic, strong) NSUserActivity *userActivity;
@property (nonatomic, copy) id options;
@end
@implementation EncoreSceneActivationRequest
+ (instancetype)requestWithRole:(NSString *)role {
    EncoreSceneActivationRequest *request = [self new];
    request.role = role;
    return request;
}
+ (instancetype)request { return [self requestWithRole:UIWindowSceneSessionRoleApplication]; }
+ (instancetype)requestWithSession:(UISceneSession *)session {
    EncoreSceneActivationRequest *request = [self requestWithRole:session.role];
    request.session = session;
    return request;
}
- (id)copyWithZone:(NSZone *)zone {
    EncoreSceneActivationRequest *copy = [EncoreSceneActivationRequest requestWithRole:self.role];
    copy.session = self.session;
    copy.userActivity = self.userActivity;
    copy.options = self.options;
    return copy;
}
@end

// MARK: - UITab, shown through iOS 16's view-controller-based tab bar

RUNTIME(UITab)
@interface EncoreTab : NSObject
@property (nonatomic, strong, readonly) NSString *identifier;
@property (nonatomic, copy) NSString *title, *subtitle, *badgeValue;
@property (nonatomic, strong) UIImage *image, *selectedImage;
@property (nonatomic, strong) id userInfo;
@property (nonatomic) NSInteger preferredPlacement;
@property (nonatomic, getter=isHidden) BOOL hidden;
@property (nonatomic, getter=isHiddenByDefault) BOOL hiddenByDefault;
@property (nonatomic, getter=isEnabled) BOOL enabled;
@property (nonatomic) BOOL allowsHiding;
@property (nonatomic, weak) UITabBarController *tabBarController;
#if ENCORE_SYSTEM == 17
@property (nonatomic, weak) EncoreTab *encoreParent17;
@property (nonatomic, readonly) UIViewController *viewController;
- (NSArray *)encoreVisibleTabs17;
- (EncoreTab *)encoreFind17:(NSString *)identifier;
- (void)encoreRefreshTabs17;
- (BOOL)hasVisiblePlacement;
#endif
@end

static const char kTabs = 0, kTabOfController = 0;

// The controller's way back to its tab, without keeping the tab alive.
static EncoreTab *tabOfController(UIViewController *controller) {
    EncoreTab *(^lookup)(void) = objc_getAssociatedObject(controller, &kTabOfController);
    return lookup ? lookup() : nil;
}

#if ENCORE_SYSTEM == 17
#include "../../../tweak/ios17/compat/TabController17.inc"
#endif

@implementation EncoreTab {
    UIViewController *(^_provider)(EncoreTab *);
    UIViewController *_viewController;
}
#if ENCORE_SYSTEM == 17
// A batch may create the very first tab. Install before any initializer runs.
+ (void)load { encoreInstallTabs17(); }
#else
static void installTabs(void) {
    provide(UITabBarController.class, "tabs", ^NSArray *(UITabBarController *self) {
        return objc_getAssociatedObject(self, &kTabs) ?: @[];
    }, "@@:");
    void (^set)(UITabBarController *, NSArray *, BOOL) = ^(UITabBarController *self, NSArray *tabs, BOOL animated) {
        objc_setAssociatedObject(self, &kTabs, [tabs copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSMutableArray *controllers = [NSMutableArray array];
        for (EncoreTab *tab in tabs) {
            if (![tab isKindOfClass:EncoreTab.class] || tab.hidden) continue;
            tab.tabBarController = self;
            UIViewController *controller = tab.viewController;
            if (controller) [controllers addObject:controller];
        }
        [self setViewControllers:controllers animated:animated];
    };
    provide(UITabBarController.class, "setTabs:", ^(UITabBarController *self, NSArray *tabs) {
        set(self, tabs, NO);
    }, "v@:@");
    provide(UITabBarController.class, "setTabs:animated:", set, "v@:@B");
    provide(UITabBarController.class, "selectedTab", ^id(UITabBarController *self) {
        UIViewController *selected = self.selectedViewController;
        return selected ? tabOfController(selected) : nil;
    }, "@@:");
    provide(UITabBarController.class, "setSelectedTab:", ^(UITabBarController *self, EncoreTab *tab) {
        if ([tab isKindOfClass:EncoreTab.class] && tab.viewController) self.selectedViewController = tab.viewController;
    }, "v@:@");
    provide(UIViewController.class, "tab", ^id(UIViewController *self) {
        return tabOfController(self);
    }, "@@:");
}
#endif
- (instancetype)initWithTitle:(NSString *)title image:(UIImage *)image identifier:(NSString *)identifier
       viewControllerProvider:(UIViewController * (^)(EncoreTab *))provider {
#if ENCORE_SYSTEM != 17
    static dispatch_once_t once;
    dispatch_once(&once, ^{ installTabs(); });
#endif
    if ((self = [super init])) {
        _title = [title copy];
        _image = image;
        _identifier = [identifier copy];
        _provider = [provider copy];
        _enabled = YES;
        _allowsHiding = YES;
    }
    return self;
}
- (void)applyItem {
    if (!_viewController) return;
    UITabBarItem *item = _viewController.tabBarItem;
    if (!item) {
        item = [[UITabBarItem alloc] initWithTitle:_title image:_image selectedImage:_selectedImage];
        _viewController.tabBarItem = item;
    } else {
        item.title = _title;
        item.image = _image;
        item.selectedImage = _selectedImage;
    }
    item.badgeValue = _badgeValue;
    item.enabled = _enabled;
}
- (UIViewController *)viewController {
    if (!_viewController && _provider) {
        _viewController = _provider(self);
        __weak EncoreTab *weak = self;
        if (_viewController) objc_setAssociatedObject(_viewController, &kTabOfController, ^{ return weak; },
                                                      OBJC_ASSOCIATION_COPY_NONATOMIC);
        [self applyItem];
    }
    return _viewController;
}
#if ENCORE_SYSTEM == 17
- (id)parent { return self.encoreParent17; }
- (id)managingTabGroup {
    for (EncoreTab *p = self.encoreParent17; p; p = p.encoreParent17)
        if ([(id<EncoreGroupNavigation17>)p managingNavigationController]) return p;
    return nil;
}
- (BOOL)hasVisiblePlacement { return !_hidden && (!_encoreParent17 || [_encoreParent17 hasVisiblePlacement]); }
- (NSArray *)encoreVisibleTabs17 { return _hidden ? @[] : @[self]; }
- (EncoreTab *)encoreFind17:(NSString *)identifier { return [_identifier isEqualToString:identifier] ? self : nil; }
- (void)encoreRefreshTabs17 {
    UITabBarController *owner = self.tabBarController;
    if (owner) encoreUpdateTabs17(owner, NO);
}
- (void)setHidden:(BOOL)value {
    if (value == _hidden) return;
    _hidden = value;
    [self encoreRefreshTabs17];
}
#else
- (id)parent { return nil; }
- (id)managingTabGroup { return nil; }
- (BOOL)hasVisiblePlacement { return !_hidden; }
#endif
- (void)setTitle:(NSString *)title { _title = [title copy]; [self applyItem]; }
- (void)setImage:(UIImage *)image { _image = image; [self applyItem]; }
- (void)setSelectedImage:(UIImage *)image { _selectedImage = image; [self applyItem]; }
- (void)setBadgeValue:(NSString *)value { _badgeValue = [value copy]; _viewController.tabBarItem.badgeValue = value; }
- (void)setEnabled:(BOOL)enabled { _enabled = enabled; _viewController.tabBarItem.enabled = enabled; }
@end

// MARK: - UIFontTextStyleExtraLargeTitle answers with LargeTitle (iOS 16 only; iOS 17 has it natively)

#if !defined(ENCORE_SYSTEM) || ENCORE_SYSTEM < 17
static NSString *supported(NSString *style) {
    return [style isEqualToString:@"UICTFontTextStyleExtraLargeTitle"] ? UIFontTextStyleLargeTitle : style;
}

__attribute__((constructor)) static void installExtraLargeTitle(void) {
    struct { Class cls; SEL sel; BOOL traits; } lookups[] = {
        {object_getClass(UIFont.class), @selector(preferredFontForTextStyle:), NO},
        {object_getClass(UIFont.class), @selector(preferredFontForTextStyle:compatibleWithTraitCollection:), YES},
        {object_getClass(UIFontDescriptor.class), @selector(preferredFontDescriptorWithTextStyle:), NO},
        {object_getClass(UIFontDescriptor.class),
         @selector(preferredFontDescriptorWithTextStyle:compatibleWithTraitCollection:), YES},
        {object_getClass(UIFontMetrics.class), @selector(metricsForTextStyle:), NO},
        {UIFontMetrics.class, @selector(initForTextStyle:), NO},
    };
    for (size_t i = 0; i < sizeof lookups / sizeof *lookups; i++) {
        Method method = class_getInstanceMethod(lookups[i].cls, lookups[i].sel);
        if (!method) continue;
        SEL sel = lookups[i].sel;
        IMP original = method_getImplementation(method);
        if (lookups[i].traits) {
            method_setImplementation(method, imp_implementationWithBlock(^id(id self, NSString *style, id traits) {
                return ((id (*)(id, SEL, id, id))original)(self, sel, supported(style), traits);
            }));
        } else if (sel == @selector(initForTextStyle:)) {
            // An init method: ownership passes through unchanged.
            method_setImplementation(method, imp_implementationWithBlock(^void *(void *self, NSString *style) {
                return ((void *(*)(void *, SEL, id))original)(self, sel, supported(style));
            }));
        } else {
            method_setImplementation(method, imp_implementationWithBlock(^id(id self, NSString *style) {
                return ((id (*)(id, SEL, id))original)(self, sel, supported(style));
            }));
        }
    }
}
#endif
