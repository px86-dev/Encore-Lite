// Instance methods that iOS 14+ UIKit adds to existing classes.
//
// Apps linked against newer SDKs call these directly. iOS 13.1.2 lacks them,
// so the first call raises "unrecognized selector" and aborts the process.
// Real iOS 13.1.2 methods are never overwritten; each selector is installed
// only when class_getInstanceMethod(cls, selector) is NULL.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <os/log.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

enum {
    kVoid = 0, kObject = 1, kInteger = 2, kDouble = 3,
    kPoint = 4, kSize = 5, kRect = 6, kInsets = 7,
    kSetObject = 8, kSetInteger = 9, kGetObject = 10, kGetInteger = 11,
    kBoolean = 12, kSetBool = 13, kGetBool = 14,
    kSetDouble = 15, kGetDouble = 16,
};

typedef struct { const char *className, *selector, *getter; int kind; } StandIn;

static const StandIn kGenerated13[] = {
#include "UIKitSelectorTable13.inc"
};

static const char kShowsExpansionKey = 0;

static BOOL encoreShowsExpansion(id self, SEL _cmd) {
    return [objc_getAssociatedObject(self, &kShowsExpansionKey) boolValue];
}

static void encoreSetShowsExpansion(id self, SEL _cmd, BOOL value) {
    objc_setAssociatedObject(self, &kShowsExpansionKey, @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void encoreNothing(id self, SEL _cmd) {}

static CGPoint encoreAnchorPoint(UIView *self, SEL _cmd) {
    return self.layer.anchorPoint;
}

static void encoreSetAnchorPoint(UIView *self, SEL _cmd, CGPoint point) {
    self.layer.anchorPoint = point;
}

static void encoreUpdateSupportedOrientations(UIViewController *self, SEL _cmd) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIViewController attemptRotationToDeviceOrientation];
    });
}

static id encoreActivePresentationController(UIViewController *self, SEL _cmd) {
    return (self.presentingViewController || self.isBeingPresented) ? self.presentationController : nil;
}

static void encorePerformPrimaryAction(id self, SEL _cmd) {
    UIControl *control = (UIControl *)self;
    if (control.enabled) [control sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
}

static CGFloat encoreOneFloat(id self, SEL _cmd) { return 1.0; }
static NSInteger encoreZeroInt(id self, SEL _cmd) { return 0; }
static id encoreNilObj(id self, SEL _cmd) { return nil; }
static id encoreSelf(id self, SEL _cmd) { return self; }

static void encorePrepareDisplay(id self, SEL _cmd, void (^done)(UIImage *)) {
    if (done) {
        UIImage *img = (UIImage *)self;
        dispatch_async(dispatch_get_main_queue(), ^{ done(img); });
    }
}

static id encorePrepareThumbnail(id self, SEL _cmd, CGSize size) {
    (void)size;
    return self;
}

static void encorePrepareThumbnailAsync(id self, SEL _cmd, CGSize size, void (^done)(UIImage *)) {
    (void)size;
    if (done) {
        UIImage *img = (UIImage *)self;
        dispatch_async(dispatch_get_main_queue(), ^{ done(img); });
    }
}

static id encoreSourceItem(UIPopoverPresentationController *self, SEL _cmd) {
    return self.barButtonItem ?: (id)self.sourceView;
}

static void encoreSetSourceItem(UIPopoverPresentationController *self, SEL _cmd, id item) {
    if ([item isKindOfClass:UIBarButtonItem.class]) {
        self.barButtonItem = item;
    } else if ([item isKindOfClass:UIView.class]) {
        self.sourceView = item;
        self.sourceRect = ((UIView *)item).bounds;
    } else if (!item) {
        self.barButtonItem = nil;
        self.sourceView = nil;
    }
}

static id encoreNoTraitObject(id self, SEL _cmd, id trait) { (void)trait; return nil; }
static NSInteger encoreNoTraitInteger(id self, SEL _cmd, id trait) { (void)trait; return 0; }
static CGFloat encoreNoTraitFloat(id self, SEL _cmd, id trait) { (void)trait; return 0; }

@interface EncoreSymbolCompletion13 : NSObject
@property (nonatomic, weak) id sender;
@property (nonatomic, strong) id effect, contentTransition;
@end
@implementation EncoreSymbolCompletion13
- (BOOL)isFinished { return NO; }
@end

static void completeSymbol13(id sender, id effect, id transition, void (^done)(id)) {
    if (!done) return;
    EncoreSymbolCompletion13 *context = [EncoreSymbolCompletion13 new];
    context.sender = sender;
    context.effect = effect;
    context.contentTransition = transition;
    dispatch_async(dispatch_get_main_queue(), ^{ done(context); });
}

static void symbolEffect13(id self, SEL cmd, id effect, id options, BOOL animated, void (^done)(id)) {
    (void)cmd; (void)options; (void)animated;
    completeSymbol13(self, effect, nil, done);
}

static void symbolImage13(id self, SEL cmd, id image, id transition) {
    (void)cmd; (void)transition;
    if ([self respondsToSelector:@selector(setImage:)]) {
        ((void (*)(id, SEL, id))objc_msgSend)(self, @selector(setImage:), image);
    }
}

static void symbolImageOptions13(id self, SEL cmd, id image, id transition, id options) {
    (void)options;
    symbolImage13(self, cmd, image, transition);
}

static void symbolImageCompletion13(id self, SEL cmd, id image, id transition, id options, void (^done)(id)) {
    (void)options;
    symbolImage13(self, cmd, image, transition);
    completeSymbol13(self, nil, transition, done);
}

static void checkGrammar13(id self, SEL cmd, NSString *text, NSRange range, BOOL wait, void (^done)(NSArray *)) {
    (void)self; (void)cmd; (void)text; (void)range; (void)wait;
    if (done) dispatch_async(dispatch_get_main_queue(), ^{ done(@[]); });
}

static IMP implementation13(const StandIn *entry) {
    const void *key = sel_registerName(entry->getter);
    switch (entry->kind) {
        case kVoid: return imp_implementationWithBlock(^(id self) { (void)self; });
        case kObject: return imp_implementationWithBlock(^id(id self) { (void)self; return nil; });
        case kInteger: return imp_implementationWithBlock(^NSInteger(id self) { (void)self; return 0; });
        case kDouble: return imp_implementationWithBlock(^CGFloat(id self) { (void)self; return 0; });
        case kPoint: return imp_implementationWithBlock(^CGPoint(id self) { (void)self; return CGPointZero; });
        case kSize: return imp_implementationWithBlock(^CGSize(id self) { (void)self; return CGSizeZero; });
        case kRect: return imp_implementationWithBlock(^CGRect(id self) { (void)self; return CGRectZero; });
        case kInsets: return imp_implementationWithBlock(^UIEdgeInsets(id self) { (void)self; return UIEdgeInsetsZero; });
        case kSetObject:
            return imp_implementationWithBlock(^(id self, id value) {
                objc_setAssociatedObject(self, key, value, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            });
        case kSetInteger:
            return imp_implementationWithBlock(^(id self, NSInteger value) {
                objc_setAssociatedObject(self, key, @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            });
        case kGetObject:
            return imp_implementationWithBlock(^id(id self) { return objc_getAssociatedObject(self, key); });
        case kGetInteger:
            return imp_implementationWithBlock(^NSInteger(id self) {
                return [objc_getAssociatedObject(self, key) integerValue];
            });
        case kBoolean: return imp_implementationWithBlock(^BOOL(id self) { (void)self; return NO; });
        case kSetBool:
            return imp_implementationWithBlock(^(id self, BOOL value) {
                objc_setAssociatedObject(self, key, @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            });
        case kGetBool:
            return imp_implementationWithBlock(^BOOL(id self) {
                return [objc_getAssociatedObject(self, key) boolValue];
            });
        case kSetDouble:
            return imp_implementationWithBlock(^(id self, double value) {
                objc_setAssociatedObject(self, key, @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            });
        case kGetDouble:
            return imp_implementationWithBlock(^double(id self) {
                return [objc_getAssociatedObject(self, key) doubleValue];
            });
    }
    return NULL;
}

static const char *typeEncoding13(int kind) {
    switch (kind) {
        case kVoid: return "v@:";
        case kSetObject: return "v@:@";
        case kSetInteger: return "v@:q";
        case kSetBool: return "v@:B";
        case kSetDouble: return "v@:d";
        case kBoolean: case kGetBool: return "B@:";
        case kObject: case kGetObject: return "@@:";
        case kInteger: case kGetInteger: return "q@:";
        case kDouble: case kGetDouble: return "d@:";
        case kPoint: return "{CGPoint=dd}@:";
        case kSize: return "{CGSize=dd}@:";
        case kRect: return "{CGRect={CGPoint=dd}{CGSize=dd}}@:";
        case kInsets: return "{UIEdgeInsets=dddd}@:";
    }
    return "v@:";
}

static const char kActionSenderKey = 0;
static const char kControlActionsKey = 0;
static const char kKeyboardGuideKey = 0;
static const char kBouncesHKey = 0;
static const char kBouncesVKey = 0;

@interface UIControl (Encore13ActionAPI)
- (void)addAction:(UIAction *)action forControlEvents:(UIControlEvents)controlEvents;
@end

static const char kActionHandlerKey = 0;

__attribute__((visibility("default")))
void encoreInvokeUIAction(UIAction *action, id sender) {
    if (!action) return;
    id previousSender = objc_getAssociatedObject(action, &kActionSenderKey);
    objc_setAssociatedObject(action, &kActionSenderKey, sender, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        void (^handler)(UIAction *) = objc_getAssociatedObject(action, &kActionHandlerKey);
        if (handler) {
            handler(action);
            return;
        }
        SEL perform = sel_registerName("performWithSender:target:");
        SEL legacyPerform = sel_registerName("_performActionWithSender:");
        if ([action respondsToSelector:perform]) {
            ((void (*)(id, SEL, id, id))objc_msgSend)(action, perform, sender, nil);
        } else if ([action respondsToSelector:legacyPerform]) {
            ((void (*)(id, SEL, id))objc_msgSend)(action, legacyPerform, sender);
        } else {
            @try {
                handler = [action valueForKey:@"handler"];
            } @catch (NSException *exception) {
                (void)exception;
            }
            if (handler) handler(action);
        }
    } @finally {
        objc_setAssociatedObject(action, &kActionSenderKey, previousSender, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

@interface EncoreUIControlActionAdapter13 : NSObject
@property (nonatomic, strong) UIAction *action;
@property (nonatomic) UIControlEvents events;
@property (nonatomic, weak) UIControl *control;
- (void)invoke:(id)sender;
@end

@implementation EncoreUIControlActionAdapter13
- (void)invoke:(id)sender {
    UIControl *control = sender ?: self.control;
    SEL dispatchAction = sel_registerName("sendAction:");
    ((void (*)(id, SEL, UIAction *))objc_msgSend)(control, dispatchAction, self.action);
}
@end

static NSMutableArray<EncoreUIControlActionAdapter13 *> *enc13ControlActions(UIControl *control, BOOL create) {
    NSMutableArray<EncoreUIControlActionAdapter13 *> *list = objc_getAssociatedObject(control, &kControlActionsKey);
    if (!list && create) {
        list = [NSMutableArray array];
        objc_setAssociatedObject(control, &kControlActionsKey, list, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return list;
}

static void enc13AddAction(UIControl *self, SEL _cmd, UIAction *action, UIControlEvents events) {
    (void)_cmd;
    if (!action || events == 0) return;
    NSMutableArray<EncoreUIControlActionAdapter13 *> *list = enc13ControlActions(self, YES);
    NSString *identifier = action.identifier;
    if (identifier.length > 0) {
        for (NSInteger i = (NSInteger)list.count - 1; i >= 0; i--) {
            EncoreUIControlActionAdapter13 *existing = list[(NSUInteger)i];
            if ([existing.action.identifier isEqualToString:identifier]) {
                UIControlEvents overlap = existing.events & events;
                if (overlap) {
                    [self removeTarget:existing action:@selector(invoke:) forControlEvents:overlap];
                    existing.events &= ~overlap;
                    if (existing.events == 0) [list removeObjectAtIndex:(NSUInteger)i];
                }
            }
        }
    }
    EncoreUIControlActionAdapter13 *adapter = [EncoreUIControlActionAdapter13 new];
    adapter.action = action;
    adapter.events = events;
    adapter.control = self;
    [list addObject:adapter];
    [self addTarget:adapter action:@selector(invoke:) forControlEvents:events];
}

static void enc13RemoveAction(UIControl *self, SEL _cmd, UIAction *action, UIControlEvents events) {
    (void)_cmd;
    if (!action || events == 0) return;
    NSMutableArray<EncoreUIControlActionAdapter13 *> *list = enc13ControlActions(self, NO);
    if (!list) return;
    NSString *identifier = action.identifier;
    for (NSInteger i = (NSInteger)list.count - 1; i >= 0; i--) {
        EncoreUIControlActionAdapter13 *existing = list[(NSUInteger)i];
        BOOL match = (existing.action == action) ||
                     (identifier.length > 0 && [existing.action.identifier isEqualToString:identifier]);
        if (!match) continue;
        UIControlEvents overlap = existing.events & events;
        if (overlap) {
            [self removeTarget:existing action:@selector(invoke:) forControlEvents:overlap];
            existing.events &= ~overlap;
            if (existing.events == 0) [list removeObjectAtIndex:(NSUInteger)i];
        }
    }
}

static void enc13RemoveActionForIdentifier(UIControl *self, SEL _cmd, NSString *identifier, UIControlEvents events) {
    (void)_cmd;
    if (!identifier) return;
    NSMutableArray<EncoreUIControlActionAdapter13 *> *list = enc13ControlActions(self, NO);
    if (!list) return;
    for (NSInteger i = (NSInteger)list.count - 1; i >= 0; i--) {
        EncoreUIControlActionAdapter13 *existing = list[(NSUInteger)i];
        if (![existing.action.identifier isEqualToString:identifier]) continue;
        UIControlEvents overlap = existing.events & events;
        if (overlap) {
            [self removeTarget:existing action:@selector(invoke:) forControlEvents:overlap];
            existing.events &= ~overlap;
            if (existing.events == 0) [list removeObjectAtIndex:(NSUInteger)i];
        }
    }
}

static void enc13SendAction(UIControl *self, SEL _cmd, UIAction *action) {
    (void)_cmd;
    encoreInvokeUIAction(action, self);
}

typedef void (^EncoreHandlerVisitor13)(UIAction *, id, SEL, UIControlEvents, BOOL *);
typedef void (^EncoreHandlerRegistration13)(EncoreHandlerVisitor13, BOOL *);

void encoreEnumerateUIControlHandlers13(UIControl *control, EncoreHandlerVisitor13 visitor) {
    if (!visitor) return;
    // UIKit allows adding and removing actions in the visitor. Capture the
    // registrations before invoking it, including each legacy selector's mask.
    NSMutableArray<EncoreHandlerRegistration13> *handlers = [NSMutableArray array];
    for (EncoreUIControlActionAdapter13 *adapter in enc13ControlActions(control, NO)) {
        UIAction *action = adapter.action;
        UIControlEvents events = adapter.events;
        [handlers addObject:^(EncoreHandlerVisitor13 visit, BOOL *stop) { visit(action, nil, NULL, events, stop); }];
    }
    UIControlEvents allEvents = control.allControlEvents;
    for (id entry in control.allTargets) {
        if ([entry isKindOfClass:EncoreUIControlActionAdapter13.class]) continue;
        id target = entry == NSNull.null ? nil : entry;
        NSMutableDictionary<NSString *, NSNumber *> *masksBySelector = [NSMutableDictionary dictionary];
        for (UIControlEvents remaining = allEvents; remaining; remaining &= remaining - 1) {
            UIControlEvents event = remaining & ~(remaining - 1);
            for (NSString *name in [control actionsForTarget:target forControlEvent:event]) {
                masksBySelector[name] = @(masksBySelector[name].unsignedLongLongValue | event);
            }
        }
        for (NSString *name in masksBySelector) {
            SEL selector = sel_registerName(name.UTF8String);
            UIControlEvents events = masksBySelector[name].unsignedLongLongValue;
            [handlers addObject:^(EncoreHandlerVisitor13 visit, BOOL *stop) { visit(nil, target, selector, events, stop); }];
        }
    }
    BOOL stop = NO;
    for (EncoreHandlerRegistration13 handler in handlers) {
        handler(visitor, &stop);
        if (stop) break;
    }
}

static void enc13EnumerateEventHandlers(UIControl *self, SEL _cmd, EncoreHandlerVisitor13 visitor) {
    (void)_cmd;
    encoreEnumerateUIControlHandlers13(self, visitor);
}

static id enc13ControlInitWithPrimaryAction(__attribute__((ns_consumed)) id self, SEL _cmd,
                                            CGRect frame, UIAction *action) __attribute__((ns_returns_retained)) {
    (void)_cmd;
    UIControl *control = [(UIControl *)self initWithFrame:frame];
    if (control && action) {
        enc13AddAction(control, @selector(addAction:forControlEvents:), action,
                       UIControlEventPrimaryActionTriggered);
    }
    return control;
}

static id enc13ButtonInitWithPrimaryAction(__attribute__((ns_consumed)) id self, SEL _cmd,
                                           CGRect frame, UIAction *action) __attribute__((ns_returns_retained)) {
    (void)_cmd;
    UIButton *button = [(UIButton *)self initWithFrame:frame];
    if (button && action) {
        if (action.title.length > 0) [button setTitle:action.title forState:UIControlStateNormal];
        if (action.image) [button setImage:action.image forState:UIControlStateNormal];
        enc13AddAction(button, @selector(addAction:forControlEvents:), action,
                       UIControlEventPrimaryActionTriggered);
    }
    return button;
}

static id enc13ButtonWithTypePrimaryAction(id self, SEL _cmd, UIButtonType type, UIAction *action) {
    (void)_cmd;
    UIButton *button = [(Class)self buttonWithType:type];
    if (button && action) {
        if (action.title.length > 0) [button setTitle:action.title forState:UIControlStateNormal];
        if (action.image) [button setImage:action.image forState:UIControlStateNormal];
        enc13AddAction(button, @selector(addAction:forControlEvents:), action,
                       UIControlEventPrimaryActionTriggered);
    }
    return button;
}

static id enc13ActionWithHandler(id self, SEL _cmd, void (^handler)(UIAction *)) {
    (void)_cmd;
    UIAction *action = [(Class)self actionWithTitle:@"" image:nil identifier:nil handler:handler];
    objc_setAssociatedObject(action, &kActionHandlerKey, handler, OBJC_ASSOCIATION_COPY_NONATOMIC);
    return action;
}

static id enc13ActionSender(id self, SEL _cmd) {
    (void)_cmd;
    return objc_getAssociatedObject(self, &kActionSenderKey);
}

static BOOL enc13YesBool(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    return YES;
}

static UIWindow *enc13SceneKeyWindow(UIWindowScene *scene, SEL _cmd) {
    (void)_cmd;
    for (UIWindow *window in scene.windows) {
        if (window.isKeyWindow) return window;
    }
    return nil;
}

static BOOL enc13BouncesHorizontally(UIScrollView *self, SEL _cmd) {
    (void)_cmd;
    NSNumber *override = objc_getAssociatedObject(self, &kBouncesHKey);
    if (override) return override.boolValue;
    return self.bounces || self.alwaysBounceHorizontal;
}

static void enc13SetBouncesHorizontally(UIScrollView *self, SEL _cmd, BOOL value) {
    (void)_cmd;
    objc_setAssociatedObject(self, &kBouncesHKey, @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    self.alwaysBounceHorizontal = value;
}

static BOOL enc13BouncesVertically(UIScrollView *self, SEL _cmd) {
    (void)_cmd;
    NSNumber *override = objc_getAssociatedObject(self, &kBouncesVKey);
    if (override) return override.boolValue;
    return self.bounces || self.alwaysBounceVertical;
}

static void enc13SetBouncesVertically(UIScrollView *self, SEL _cmd, BOOL value) {
    (void)_cmd;
    objc_setAssociatedObject(self, &kBouncesVKey, @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    self.alwaysBounceVertical = value;
}

@interface EncoreKeyboardLayout13 : NSObject
@property (nonatomic, weak) UIView *view;
@property (nonatomic, strong) UILayoutGuide *guide;
@property (nonatomic, strong) NSLayoutConstraint *top;
- (void)keyboardFrameChanged:(NSNotification *)note;
@end

@implementation EncoreKeyboardLayout13

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)keyboardFrameChanged:(NSNotification *)note {
    UIView *view = self.view;
    UIWindow *window = view.window;
    if (!window) {
        self.top.constant = 0;
        return;
    }

    NSValue *frame = note.userInfo[UIKeyboardFrameEndUserInfoKey];
    CGFloat overlap = 0;
    if (frame && ![note.name isEqualToString:UIKeyboardWillHideNotification]) {
        CGRect keyboardInWindow = [window convertRect:frame.CGRectValue
                                   fromCoordinateSpace:window.screen.coordinateSpace];
        CGRect keyboardInView = [view convertRect:keyboardInWindow fromView:window];
        CGRect covered = CGRectIntersection(view.bounds, keyboardInView);
        // The default guide follows a docked keyboard. Ignore a floating one.
        if (!CGRectIsEmpty(covered) && CGRectGetMaxY(covered) >= CGRectGetMaxY(view.bounds) - 1) {
            overlap = CGRectGetHeight(covered);
        }
    }

    self.top.constant = -MAX(0, overlap - view.safeAreaInsets.bottom);
}

@end

static id enc13KeyboardLayoutGuide(UIView *self, SEL _cmd) {
    (void)_cmd;
    EncoreKeyboardLayout13 *layout = objc_getAssociatedObject(self, &kKeyboardGuideKey);
    if (layout) return layout.guide;

    layout = [EncoreKeyboardLayout13 new];
    layout.view = self;
    Class cls = NSClassFromString(@"UITrackingLayoutGuide") ?: UILayoutGuide.class;
    layout.guide = [cls new];
    UILayoutGuide *guide = layout.guide;
    guide.identifier = @"EncoreKeyboardLayoutGuide";
    [self addLayoutGuide:guide];
    layout.top = [guide.topAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.bottomAnchor];
    [NSLayoutConstraint activateConstraints:@[
        [guide.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [guide.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [guide.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        layout.top,
    ]];

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:layout selector:@selector(keyboardFrameChanged:) name:UIKeyboardWillChangeFrameNotification object:nil];
    [center addObserver:layout selector:@selector(keyboardFrameChanged:) name:UIKeyboardWillHideNotification object:nil];
    objc_setAssociatedObject(self, &kKeyboardGuideKey, layout, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return guide;
}

// MARK: - Opt-in SIGUSR1 view hierarchy & constraint dumper

static bool enc13ShouldArmViewDump(void) {
    if (getenv("ENCORE_DUMP_VIEWS") != NULL) return true;
    char exe[1024];
    uint32_t sz = sizeof(exe);
    if (_NSGetExecutablePath(exe, &sz) != 0) return false;
    char *slash = strrchr(exe, '/');
    if (!slash) return false;
    static const char flag[] = "encore_dump_views.flag";
    size_t dir_len = (size_t)(slash - exe) + 1;
    if (dir_len + sizeof(flag) > sizeof(exe)) return false;
    memcpy(slash + 1, flag, sizeof(flag));
    return access(exe, F_OK) == 0;
}

static BOOL enc13ShouldDumpConstraints(UIView *view) {
    const char *name = object_getClassName(view);
    if (!name) return NO;
    return [view isKindOfClass:UIStackView.class] ||
           [view isKindOfClass:UITextField.class] ||
           strstr(name, "PhoneNumberInput") != NULL ||
           strstr(name, "TUXInputField") != NULL ||
           strstr(name, "TUXButton") != NULL ||
           strstr(name, "CountryCode") != NULL ||
           strstr(name, "OnboardingLanding") != NULL;
}

static void enc13DumpConstraint(NSLayoutConstraint *constraint, const char *indent) {
    id first = constraint.firstItem;
    id second = constraint.secondItem;
    os_log_error(OS_LOG_DEFAULT,
                 "encore13_views: %{public}s  %p %{public}s:%ld rel=%ld %p %{public}s:%ld mul=%.3f c=%.1f p=%.0f",
                 indent, (__bridge void *)first, first ? object_getClassName(first) : "-",
                 (long)constraint.firstAttribute, (long)constraint.relation,
                 (__bridge void *)second, second ? object_getClassName(second) : "-",
                 (long)constraint.secondAttribute, constraint.multiplier, constraint.constant,
                 constraint.priority);
}

static void enc13DumpViewRecursive(UIView *view, int depth, int *remaining) {
    if (!view || *remaining <= 0) return;
    if (depth > 0 && view.hidden) return;
    (*remaining)--;
    CGRect f = view.frame;
    float hugH = [view contentHuggingPriorityForAxis:UILayoutConstraintAxisHorizontal];
    float compH = [view contentCompressionResistancePriorityForAxis:UILayoutConstraintAxisHorizontal];
    char pad[33];
    int n = depth > 16 ? 16 : depth;
    for (int i = 0; i < n * 2; i++) pad[i] = ' ';
    pad[n * 2] = '\0';

    NSMutableString *extra = [NSMutableString string];
    if ([view isKindOfClass:UIStackView.class]) {
        UIStackView *sv = (UIStackView *)view;
        [extra appendFormat:@" axis=%ld align=%ld dist=%ld sp=%.1f",
                            (long)sv.axis, (long)sv.alignment, (long)sv.distribution, sv.spacing];
    }
    if ([view isKindOfClass:UITextField.class]) {
        UITextField *field = (UITextField *)view;
        CGSize intrinsic = field.intrinsicContentSize;
        [extra appendFormat:@" first=%d en=%d intrinsic=(%.1f,%.1f)",
                            field.isFirstResponder, field.enabled, intrinsic.width, intrinsic.height];
    } else if ([view isKindOfClass:UIButton.class]) {
        [extra appendFormat:@" en=%d", ((UIButton *)view).enabled];
    }

    os_log_error(OS_LOG_DEFAULT,
                 "encore13_views: %{public}s%{public}s %p f=(%.1f,%.1f,%.1f,%.1f) h=%d a=%.2f uie=%d hugH=%.0f compH=%.0f%{public}@",
                 pad, object_getClassName(view), (__bridge void *)view, f.origin.x, f.origin.y, f.size.width, f.size.height,
                 view.hidden, view.alpha, view.userInteractionEnabled, hugH, compH, extra);

    if ([view isKindOfClass:UITextField.class] && f.size.width <= 1) {
        // Include the layout engine's constraints, which can live above the superview.
        NSUInteger shown = 0;
        for (NSLayoutConstraint *constraint in [view constraintsAffectingLayoutForAxis:UILayoutConstraintAxisHorizontal]) {
            if (*remaining <= 0 || shown >= 12) break;
            (*remaining)--;
            shown++;
            enc13DumpConstraint(constraint, pad);
        }
    }

    if (enc13ShouldDumpConstraints(view)) {
        NSUInteger ownShown = 0;
        for (NSLayoutConstraint *c in view.constraints) {
            if (*remaining <= 0 || ownShown >= 10) break;
            if (!c.active) continue;
            (*remaining)--;
            ownShown++;
            enc13DumpConstraint(c, pad);
        }
        UIView *sup = view.superview;
        NSUInteger supShown = 0;
        for (NSLayoutConstraint *c in sup.constraints) {
            if (*remaining <= 0 || supShown >= 12) break;
            if (!c.active) continue;
            if (c.firstItem == view || c.secondItem == view) {
                (*remaining)--;
                supShown++;
                enc13DumpConstraint(c, pad);
            }
        }
    }

    for (UIView *sub in view.subviews) {
        if (*remaining <= 0) break;
        enc13DumpViewRecursive(sub, depth + 1, remaining);
    }
}

static dispatch_source_t gViewDumpSource;

static void enc13InstallViewDumper(void) {
    if (!enc13ShouldArmViewDump()) return;
    // Avoid replacing an app's own SIGUSR1 handler.
    struct sigaction current;
    if (sigaction(SIGUSR1, NULL, &current) != 0 || current.sa_handler != SIG_DFL) return;
    gViewDumpSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR1, 0, dispatch_get_main_queue());
    if (!gViewDumpSource) return;
    signal(SIGUSR1, SIG_IGN);
    dispatch_source_set_event_handler(gViewDumpSource, ^{
        int remaining = 220;
        NSArray<UIWindow *> *windows = UIApplication.sharedApplication.windows;
        os_log_error(OS_LOG_DEFAULT, "encore13_views: start windows=%lu", (unsigned long)windows.count);
        for (UIWindow *w in windows) {
            if (w.hidden || w.alpha < 0.01) continue;
            os_log_error(OS_LOG_DEFAULT, "encore13_views: === WINDOW %{public}s key=%d lvl=%.0f f=(%.1f,%.1f,%.1f,%.1f) ===",
                         object_getClassName(w), w.isKeyWindow, w.windowLevel,
                         w.frame.origin.x, w.frame.origin.y, w.frame.size.width, w.frame.size.height);
            enc13DumpViewRecursive(w, 0, &remaining);
            if (remaining <= 0) break;
        }
        os_log_error(OS_LOG_DEFAULT, "encore13_views: done remaining=%d", remaining);
    });
    dispatch_resume(gViewDumpSource);
}

static void addIfMissing(const char *className, const char *selector, IMP imp, const char *types) {
    Class cls = objc_getClass(className);
    SEL sel = sel_registerName(selector);
    if (cls && !class_getInstanceMethod(cls, sel)) {
        class_addMethod(cls, sel, imp, types);
    }
}

static void addClassMethodIfMissing(const char *className, const char *selector, IMP imp, const char *types) {
    Class cls = objc_getClass(className);
    Class meta = cls ? object_getClass(cls) : Nil;
    SEL sel = sel_registerName(selector);
    if (meta && !class_getInstanceMethod(meta, sel)) {
        class_addMethod(meta, sel, imp, types);
    }
}

__attribute__((constructor))
static void installMissingUIKitSelectors13(void) {
    addIfMissing("UITraitCollection", "objectForTrait:", (IMP)encoreNoTraitObject, "@@:@");
    addIfMissing("UITraitCollection", "valueForNSIntegerTrait:", (IMP)encoreNoTraitInteger, "q@:@");
    addIfMissing("UITraitCollection", "valueForCGFloatTrait:", (IMP)encoreNoTraitFloat, "d@:@");

    struct { const char *className, *selector; IMP imp; const char *types; } explicitOnes[] = {
        {"UIControl", "addAction:forControlEvents:", (IMP)enc13AddAction, "v@:@Q"},
        {"UIControl", "removeAction:forControlEvents:", (IMP)enc13RemoveAction, "v@:@Q"},
        {"UIControl", "removeActionForIdentifier:forControlEvents:", (IMP)enc13RemoveActionForIdentifier, "v@:@Q"},
        {"UIControl", "sendAction:", (IMP)enc13SendAction, "v@:@"},
        {"UIControl", "enumerateEventHandlers:", (IMP)enc13EnumerateEventHandlers, "v@:@?"},
        // Install the subclass first so the base method cannot mask it.
        {"UIButton", "initWithFrame:primaryAction:", (IMP)enc13ButtonInitWithPrimaryAction, "@@:{CGRect={CGPoint=dd}{CGSize=dd}}@"},
        {"UIControl", "initWithFrame:primaryAction:", (IMP)enc13ControlInitWithPrimaryAction, "@@:{CGRect={CGPoint=dd}{CGSize=dd}}@"},
        {"UIAction", "sender", (IMP)enc13ActionSender, "@@:"},
        {"UIWindow", "canBecomeKeyWindow", (IMP)enc13YesBool, "B@:"},
        {"UIWindowScene", "keyWindow", (IMP)enc13SceneKeyWindow, "@@:"},
        {"UIScrollView", "bouncesHorizontally", (IMP)enc13BouncesHorizontally, "B@:"},
        {"UIScrollView", "setBouncesHorizontally:", (IMP)enc13SetBouncesHorizontally, "v@:B"},
        {"UIScrollView", "bouncesVertically", (IMP)enc13BouncesVertically, "B@:"},
        {"UIScrollView", "setBouncesVertically:", (IMP)enc13SetBouncesVertically, "v@:B"},
        {"UIView", "keyboardLayoutGuide", (IMP)enc13KeyboardLayoutGuide, "@@:"},
        {"UILabel", "showsExpansionTextWhenTruncated", (IMP)encoreShowsExpansion, "B@:"},
        {"UILabel", "setShowsExpansionTextWhenTruncated:", (IMP)encoreSetShowsExpansion, "v@:B"},
        {"UIView", "anchorPoint", (IMP)encoreAnchorPoint, "{CGPoint=dd}@:"},
        {"UIView", "setAnchorPoint:", (IMP)encoreSetAnchorPoint, "v@:{CGPoint=dd}"},
        {"UIView", "updateTraitsIfNeeded", (IMP)encoreNothing, "v@:"},
        {"UIViewController", "updateTraitsIfNeeded", (IMP)encoreNothing, "v@:"},
        {"UIViewController", "setNeedsUpdateOfSupportedInterfaceOrientations", (IMP)encoreUpdateSupportedOrientations, "v@:"},
        {"UIViewController", "activePresentationController", (IMP)encoreActivePresentationController, "@@:"},
        {"UIControl", "performPrimaryAction", (IMP)encorePerformPrimaryAction, "v@:"},
        {"UIScreen", "potentialEDRHeadroom", (IMP)encoreOneFloat, "d@:"},
        {"UIScreen", "currentEDRHeadroom", (IMP)encoreOneFloat, "d@:"},
        {"UIScreen", "referenceDisplayModeStatus", (IMP)encoreZeroInt, "q@:"},
        {"UIImage", "imageByPreparingForDisplay", (IMP)encoreSelf, "@@:"},
        {"UIImage", "prepareForDisplayWithCompletionHandler:", (IMP)encorePrepareDisplay, "v@:@?"},
        {"UIImage", "imageByPreparingThumbnailOfSize:", (IMP)encorePrepareThumbnail, "@@:{CGSize=dd}"},
        {"UIImage", "prepareThumbnailOfSize:completionHandler:", (IMP)encorePrepareThumbnailAsync, "v@:{CGSize=dd}@?"},
        {"UIImage", "animationRepeatCount", (IMP)encoreZeroInt, "q@:"},
        {"UITextView", "textLayoutManager", (IMP)encoreNilObj, "@@:"},
        {"UIImageView", "addSymbolEffect:options:animated:completion:", (IMP)symbolEffect13, "v@:@@B@?"},
        {"UIImageView", "removeSymbolEffectOfType:options:animated:completion:", (IMP)symbolEffect13, "v@:@@B@?"},
        {"UIImageView", "setSymbolImage:withContentTransition:", (IMP)symbolImage13, "v@:@@"},
        {"UIImageView", "setSymbolImage:withContentTransition:options:", (IMP)symbolImageOptions13, "v@:@@@"},
        {"UIImageView", "setSymbolImage:withContentTransition:options:completion:", (IMP)symbolImageCompletion13, "v@:@@@@?"},
        {"UIBarButtonItem", "setSymbolImage:withContentTransition:", (IMP)symbolImage13, "v@:@@"},
        {"UIBarButtonItem", "setSymbolImage:withContentTransition:options:", (IMP)symbolImageOptions13, "v@:@@@"},
        {"UIBarButtonItem", "setSymbolImage:withContentTransition:options:completion:", (IMP)symbolImageCompletion13, "v@:@@@@?"},
        {"UITextChecker", "requestGrammarCheckingOfString:range:waitForAllResults:completionHandler:", (IMP)checkGrammar13, "v@:@{_NSRange=QQ}B@?"},
        {"UIPopoverPresentationController", "sourceItem", (IMP)encoreSourceItem, "@@:"},
        {"UIPopoverPresentationController", "setSourceItem:", (IMP)encoreSetSourceItem, "v@:@"},
    };
    for (size_t i = 0; i < sizeof(explicitOnes) / sizeof(*explicitOnes); i++) {
        addIfMissing(explicitOnes[i].className, explicitOnes[i].selector,
                     explicitOnes[i].imp, explicitOnes[i].types);
    }

    addClassMethodIfMissing("UIButton", "buttonWithType:primaryAction:", (IMP)enc13ButtonWithTypePrimaryAction, "@@:q@");
    addClassMethodIfMissing("UIAction", "actionWithHandler:", (IMP)enc13ActionWithHandler, "@@:@?");

    for (size_t i = 0; i < sizeof(kGenerated13) / sizeof(*kGenerated13); i++) {
        const StandIn *entry = &kGenerated13[i];
        if (!strcmp(entry->selector, "activateSceneSessionForRequest:errorHandler:")) continue;
        Class cls = objc_getClass(entry->className);
        SEL selector = sel_registerName(entry->selector);
        if (!cls || class_getInstanceMethod(cls, selector)) continue;
        IMP imp = implementation13(entry);
        if (imp) class_addMethod(cls, selector, imp, typeEncoding13(entry->kind));
    }

    enc13InstallViewDumper();
}
