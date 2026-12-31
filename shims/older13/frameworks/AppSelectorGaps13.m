// Methods added in iOS 14+ frameworks that apps linked against newer SDKs send
// without checking availability on iOS 13.1.2.
//
// Explicit implementations cover methods where returning zero would be wrong
// (notification settings/content/actions, locale/error/URL helpers, location
// authorization, async audio permissions, and initializers). Unlisted missing
// selectors on iOS 13 forward to a zero-returning responder so they do not raise
// NSInvalidArgumentException; classes that override methodSignatureForSelector:
// continue forwarding normally.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/runtime.h>
#import <os/log.h>
#include <math.h>
#include <pthread.h>
#include <string.h>

@interface NSObject (Encore13SelectorHelpers)
- (instancetype)initWithMass:(CGFloat)mass
                   stiffness:(CGFloat)stiffness
                     damping:(CGFloat)damping
             initialVelocity:(CGVector)velocity;
- (instancetype)initWithQueryString:(NSString *)query attributes:(NSArray *)attributes;
+ (instancetype)actionWithIdentifier:(NSString *)identifier
                               title:(NSString *)title
                             options:(NSUInteger)options;
+ (instancetype)actionWithIdentifier:(NSString *)identifier
                               title:(NSString *)title
                             options:(NSUInteger)options
                textInputButtonTitle:(NSString *)btnTitle
                textInputPlaceholder:(NSString *)placeholder;
+ (int)authorizationStatus;
+ (id)currentTraitCollection;
- (void)setStiffness:(CGFloat)v;
- (void)setDamping:(CGFloat)v;
- (double)settlingDuration;
- (void)setDuration:(double)v;
- (CGPoint)contentOffset;
- (void)setContentOffset:(CGPoint)offset animated:(BOOL)animated;
- (id)tabBar;
- (void)setHidden:(BOOL)hidden;
@end

// MARK: - Zero-reply forwarding fallback

__attribute__((naked)) static void enc13ZeroReply(void) {
    __asm__ volatile(
        "mov x0, #0\n"
        "mov x1, #0\n"
        "movi d0, #0\n"
        "movi d1, #0\n"
        "movi d2, #0\n"
        "movi d3, #0\n"
        "ret\n");
}

static pthread_mutex_t gResponderMu = PTHREAD_MUTEX_INITIALIZER;
static Class gResponderClass;
static id gResponder;
static IMP gOrigMethodSig;
static IMP gOrigClassMethodSig;
static id (*gOrigForward)(id, SEL, SEL);
static id (*gOrigForwardClass)(id, SEL, SEL);
static int gMissingLogBudget = 200;

static BOOL enc13Initializes(SEL selector) {
    const char *name = sel_getName(selector);
    return name && strncmp(name, "init", 4) == 0 && name[4] >= 'A' && name[4] <= 'Z';
}

static id enc13PlainInit(__attribute__((ns_consumed)) id self, SEL _cmd) __attribute__((ns_returns_retained)) {
    os_log_error(OS_LOG_DEFAULT, "encore13: %{public}s is made without %{public}s",
                 object_getClassName(self), sel_getName(_cmd));
    return [self init];
}

static BOOL enc13ForwardsItself(id object, SEL selector, BOOL isClass) {
    IMP orig = isClass ? gOrigClassMethodSig : gOrigMethodSig;
    SEL sigSel = @selector(methodSignatureForSelector:);
    if (!orig || class_getMethodImplementation(object_getClass(object), sigSel) == orig) {
        return NO;
    }
    return [object methodSignatureForSelector:selector] != nil;
}

static BOOL enc13PrepareResponder(SEL selector) {
    BOOL ok = NO;
    pthread_mutex_lock(&gResponderMu);
    if (gResponderClass) {
        if (class_getInstanceMethod(gResponderClass, selector)) {
            ok = YES;
        } else {
            ok = class_addMethod(gResponderClass, selector, (IMP)enc13ZeroReply, "v@:");
        }
    }
    pthread_mutex_unlock(&gResponderMu);
    return ok;
}

static BOOL enc13ShouldLogMissing(void) {
    BOOL log = NO;
    pthread_mutex_lock(&gResponderMu);
    if (gMissingLogBudget > 0) {
        gMissingLogBudget--;
        log = YES;
    }
    pthread_mutex_unlock(&gResponderMu);
    return log;
}

static id enc13ForwardMissing(id self, SEL _cmd, SEL selector) {
    if (enc13Initializes(selector) && !enc13ForwardsItself(self, selector, NO)) {
        Class cls = object_getClass(self);
        BOOL addedOrPresent = NO;
        pthread_mutex_lock(&gResponderMu);
        addedOrPresent = class_addMethod(cls, selector, (IMP)enc13PlainInit, "@@:") ||
                         class_getInstanceMethod(cls, selector) != NULL;
        pthread_mutex_unlock(&gResponderMu);
        if (addedOrPresent) return self;
    }
    if (!enc13ForwardsItself(self, selector, NO) && enc13PrepareResponder(selector)) {
        if (enc13ShouldLogMissing()) {
            os_log_error(OS_LOG_DEFAULT, "encore13: missing method %{public}s on %{public}s",
                         sel_getName(selector), object_getClassName(self));
        }
        return gResponder;
    }
    return gOrigForward ? gOrigForward(self, _cmd, selector) : nil;
}

static id enc13ForwardMissingClass(id self, SEL _cmd, SEL selector) {
    if (!enc13ForwardsItself(self, selector, YES) && enc13PrepareResponder(selector)) {
        if (enc13ShouldLogMissing()) {
            os_log_error(OS_LOG_DEFAULT, "encore13: missing class method %{public}s on %{public}s",
                         sel_getName(selector), object_getClassName(self));
        }
        return gResponder;
    }
    return gOrigForwardClass ? gOrigForwardClass(self, _cmd, selector) : nil;
}

// MARK: - Explicit implementations

static const char kInterruptionLevelKey = 0;
static const char kRelevanceScoreKey = 0;
static const char kActionIconKey = 0;

static NSInteger enc13ZeroInt(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    return 0;
}

static NSUInteger enc13InterruptionLevel(id self, SEL _cmd) {
    (void)_cmd;
    NSNumber *n = objc_getAssociatedObject(self, &kInterruptionLevelKey);
    return n ? n.unsignedIntegerValue : 1; // UNNotificationInterruptionLevelActive
}

static void enc13SetInterruptionLevel(id self, SEL _cmd, NSUInteger level) {
    (void)_cmd;
    objc_setAssociatedObject(self, &kInterruptionLevelKey, @(level), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static double enc13RelevanceScore(id self, SEL _cmd) {
    (void)_cmd;
    NSNumber *n = objc_getAssociatedObject(self, &kRelevanceScoreKey);
    return n ? n.doubleValue : 0.0;
}

static void enc13SetRelevanceScore(id self, SEL _cmd, double score) {
    (void)_cmd;
    objc_setAssociatedObject(self, &kRelevanceScoreKey, @(score), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static id enc13ActionIcon(id self, SEL _cmd) {
    (void)_cmd;
    return objc_getAssociatedObject(self, &kActionIconKey);
}

static id enc13ActionWithIcon(id self, SEL _cmd, NSString *identifier, NSString *title,
                              NSUInteger options, id icon) {
    (void)_cmd;
    id action = [self actionWithIdentifier:identifier title:title options:options];
    if (action && icon) {
        objc_setAssociatedObject(action, &kActionIconKey, icon, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return action;
}

static id enc13TextInputActionWithIcon(id self, SEL _cmd, NSString *identifier, NSString *title,
                                       NSUInteger options, id icon,
                                       NSString *btnTitle, NSString *placeholder) {
    (void)_cmd;
    id action = [self actionWithIdentifier:identifier
                                     title:title
                                   options:options
                      textInputButtonTitle:btnTitle
                      textInputPlaceholder:placeholder];
    if (action && icon) {
        objc_setAssociatedObject(action, &kActionIconKey, icon, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return action;
}

static id enc13LocaleRegionCode(NSLocale *self, SEL _cmd) {
    (void)_cmd;
    return self.countryCode;
}

static id enc13LocaleLanguageIdentifier(NSLocale *self, SEL _cmd) {
    (void)_cmd;
    NSString *identifier = [self.localeIdentifier componentsSeparatedByString:@"@"].firstObject;
    return [NSLocale canonicalLanguageIdentifierFromString:identifier];
}

static id enc13ErrorUnderlyingErrors(NSError *self, SEL _cmd) {
    (void)_cmd;
    id underlying = self.userInfo[NSUnderlyingErrorKey];
    return underlying ? @[underlying] : @[];
}

static id enc13URLWithStringEncodingInvalid(id self, SEL _cmd, NSString *str, BOOL encode) {
    (void)_cmd;
    if (!str) return nil;
    NSURL *url = [(Class)self URLWithString:str];
    if (!url && encode) {
        NSString *encoded = [str stringByAddingPercentEncodingWithAllowedCharacters:
                             [NSCharacterSet URLFragmentAllowedCharacterSet]];
        if (encoded) url = [(Class)self URLWithString:encoded];
    }
    return url;
}

static int enc13LocationAuthStatus(id self, SEL _cmd) {
    (void)_cmd;
    return [[self class] authorizationStatus];
}

static NSInteger enc13MicInjectionPermission(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    return 'srds'; // AVAudioApplicationMicrophoneInjectionPermissionServiceDisabled
}

static void enc13RequestMicInjectionPermission(id self, SEL _cmd, void (^done)(NSInteger)) {
    (void)self; (void)_cmd;
    if (done) {
        dispatch_async(dispatch_get_main_queue(), ^{ done('srds'); });
    }
}

static NSUInteger enc13PersonalVoiceStatus(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    return 2; // AVSpeechSynthesisPersonalVoiceAuthorizationStatusUnsupported
}

static void enc13RequestPersonalVoiceStatus(id self, SEL _cmd, void (^done)(NSUInteger)) {
    (void)self; (void)_cmd;
    if (done) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(2); });
    }
}

static void enc13SpringParams(double duration, double bounce, double *stiffness, double *damping) {
    double period = duration > 0 ? duration : 0.5;
    double ratio = bounce >= 0 ? 1.0 - bounce : 1.0 / (1.0 + bounce);
    double omega = 2.0 * M_PI / period;
    *stiffness = omega * omega;
    *damping = 2.0 * ratio * omega;
}

static id enc13SpringInit3(__attribute__((ns_consumed)) id self, SEL _cmd,
                           double duration, double bounce, CGVector velocity) __attribute__((ns_returns_retained)) {
    (void)_cmd;
    double stiffness, damping;
    enc13SpringParams(duration, bounce, &stiffness, &damping);
    return [self initWithMass:1.0 stiffness:stiffness damping:damping initialVelocity:velocity];
}

static id enc13SpringInit2(__attribute__((ns_consumed)) id self, SEL _cmd,
                           double duration, double bounce) __attribute__((ns_returns_retained)) {
    (void)_cmd;
    double stiffness, damping;
    enc13SpringParams(duration, bounce, &stiffness, &damping);
    return [self initWithMass:1.0 stiffness:stiffness damping:damping initialVelocity:CGVectorMake(0, 0)];
}

static id enc13CASpringInit(__attribute__((ns_consumed)) id self, SEL _cmd,
                            double duration, double bounce) __attribute__((ns_returns_retained)) {
    (void)_cmd;
    double stiffness, damping;
    enc13SpringParams(duration, bounce, &stiffness, &damping);
    id animation = [self init];
    [animation setStiffness:stiffness];
    [animation setDamping:damping];
    [animation setDuration:[animation settlingDuration]];
    return animation;
}

static void enc13StopScrollingAndZooming(id self, SEL _cmd) {
    (void)_cmd;
    CGPoint offset = [self contentOffset];
    [self setContentOffset:offset animated:NO];
}

static void enc13SetTabBarHiddenAnimated(id self, SEL _cmd, BOOL hidden, BOOL animated) {
    (void)_cmd; (void)animated;
    [[self tabBar] setHidden:hidden];
}

static void enc13SetTabBarHidden(id self, SEL _cmd, BOOL hidden) {
    (void)_cmd;
    [[self tabBar] setHidden:hidden];
}

static void enc13ActivateSceneSession(id self, SEL _cmd, id request, void (^failed)(NSError *)) {
    (void)self; (void)_cmd; (void)request;
    if (failed) {
        dispatch_async(dispatch_get_main_queue(), ^{
            failed([NSError errorWithDomain:NSCocoaErrorDomain
                                       code:NSFeatureUnsupportedError
                                   userInfo:nil]);
        });
    }
}

static id enc13TraitReplacingObject(id self, SEL _cmd, id value, id trait) {
    (void)_cmd; (void)value; (void)trait;
    return self;
}

static id enc13TraitWithDynamicRange(id self, SEL _cmd, NSInteger range) {
    (void)_cmd; (void)range;
    return [self currentTraitCollection];
}

static id enc13CSSearchInit(__attribute__((ns_consumed)) id self, SEL _cmd,
                            NSString *query, id context) __attribute__((ns_returns_retained)) {
    (void)_cmd; (void)context;
    return [self initWithQueryString:query attributes:@[]];
}

static id enc13PKToolPickerInit(__attribute__((ns_consumed)) id self, SEL _cmd,
                                NSArray *items) __attribute__((ns_returns_retained)) {
    (void)_cmd; (void)items;
    return [self init];
}

static void enc13AddIfMissing(const char *className, const char *selector,
                              IMP imp, const char *types, BOOL onClass) {
    Class cls = objc_getClass(className);
    if (!cls) return;
    if (onClass) cls = object_getClass(cls);
    SEL sel = sel_registerName(selector);
    if (!class_getInstanceMethod(cls, sel)) {
        class_addMethod(cls, sel, imp, types);
    }
}

static void enc13InstallExplicitSelectors(void) {
    struct {
        const char *className;
        const char *selector;
        IMP imp;
        const char *types;
        BOOL onClass;
    } entries[] = {
        // UserNotifications (iOS 15+)
        {"UNNotificationSettings", "scheduledDeliverySetting", (IMP)enc13ZeroInt, "q@:", NO},
        {"UNNotificationSettings", "timeSensitiveSetting", (IMP)enc13ZeroInt, "q@:", NO},
        {"UNNotificationSettings", "directMessagesSetting", (IMP)enc13ZeroInt, "q@:", NO},
        {"UNNotificationContent", "interruptionLevel", (IMP)enc13InterruptionLevel, "Q@:", NO},
        {"UNNotificationContent", "relevanceScore", (IMP)enc13RelevanceScore, "d@:", NO},
        {"UNMutableNotificationContent", "interruptionLevel", (IMP)enc13InterruptionLevel, "Q@:", NO},
        {"UNMutableNotificationContent", "setInterruptionLevel:", (IMP)enc13SetInterruptionLevel, "v@:Q", NO},
        {"UNMutableNotificationContent", "relevanceScore", (IMP)enc13RelevanceScore, "d@:", NO},
        {"UNMutableNotificationContent", "setRelevanceScore:", (IMP)enc13SetRelevanceScore, "v@:d", NO},
        {"UNNotificationAction", "icon", (IMP)enc13ActionIcon, "@@:", NO},
        {"UNNotificationAction", "actionWithIdentifier:title:options:icon:", (IMP)enc13ActionWithIcon, "@@:@@Q@", YES},
        {"UNTextInputNotificationAction", "actionWithIdentifier:title:options:icon:textInputButtonTitle:textInputPlaceholder:", (IMP)enc13TextInputActionWithIcon, "@@:@@Q@@@", YES},
        // Foundation (iOS 14.5-17)
        {"NSLocale", "regionCode", (IMP)enc13LocaleRegionCode, "@@:", NO},
        {"NSLocale", "languageIdentifier", (IMP)enc13LocaleLanguageIdentifier, "@@:", NO},
        {"NSError", "underlyingErrors", (IMP)enc13ErrorUnderlyingErrors, "@@:", NO},
        {"NSURL", "URLWithString:encodingInvalidCharacters:", (IMP)enc13URLWithStringEncodingInvalid, "@@:@B", YES},
        // CoreLocation (iOS 14+)
        {"CLLocationManager", "authorizationStatus", (IMP)enc13LocationAuthStatus, "i@:", NO},
        {"CLLocationManager", "accuracyAuthorization", (IMP)enc13ZeroInt, "q@:", NO},
        // AVFAudio / AVFoundation (iOS 17+)
        {"AVAudioApplication", "microphoneInjectionPermission", (IMP)enc13MicInjectionPermission, "q@:", NO},
        {"AVAudioApplication", "requestMicrophoneInjectionPermissionWithCompletionHandler:", (IMP)enc13RequestMicInjectionPermission, "v@:@?", YES},
        {"AVSpeechSynthesizer", "personalVoiceAuthorizationStatus", (IMP)enc13PersonalVoiceStatus, "Q@:", YES},
        {"AVSpeechSynthesizer", "requestPersonalVoiceAuthorizationWithCompletionHandler:", (IMP)enc13RequestPersonalVoiceStatus, "v@:@?", YES},
        // UIKit / QuartzCore / CoreSpotlight / PencilKit
        {"UISpringTimingParameters", "initWithDuration:bounce:initialVelocity:", (IMP)enc13SpringInit3, "@@:dd{CGVector=dd}", NO},
        {"UISpringTimingParameters", "initWithDuration:bounce:", (IMP)enc13SpringInit2, "@@:dd", NO},
        {"CASpringAnimation", "initWithPerceptualDuration:bounce:", (IMP)enc13CASpringInit, "@@:dd", NO},
        {"UIScrollView", "stopScrollingAndZooming", (IMP)enc13StopScrollingAndZooming, "v@:", NO},
        {"UITabBarController", "setTabBarHidden:animated:", (IMP)enc13SetTabBarHiddenAnimated, "v@:BB", NO},
        {"UITabBarController", "setTabBarHidden:", (IMP)enc13SetTabBarHidden, "v@:B", NO},
        {"UIApplication", "activateSceneSessionForRequest:errorHandler:", (IMP)enc13ActivateSceneSession, "v@:@@?", NO},
        {"UITraitCollection", "traitCollectionByReplacingObject:forTrait:", (IMP)enc13TraitReplacingObject, "@@:@@", NO},
        {"UITraitCollection", "traitCollectionWithImageDynamicRange:", (IMP)enc13TraitWithDynamicRange, "@@:q", YES},
        {"CSSearchQuery", "initWithQueryString:queryContext:", (IMP)enc13CSSearchInit, "@@:@@", NO},
        {"PKToolPicker", "initWithToolItems:", (IMP)enc13PKToolPickerInit, "@@:@", NO},
    };
    for (size_t i = 0; i < sizeof(entries) / sizeof(*entries); i++) {
        enc13AddIfMissing(entries[i].className, entries[i].selector,
                          entries[i].imp, entries[i].types, entries[i].onClass);
    }
}

__attribute__((constructor))
static void enc13InitAppSelectorGaps(void) {
    Class object = objc_getClass("NSObject");
    if (!object) return;
    gOrigMethodSig = class_getMethodImplementation(object, @selector(methodSignatureForSelector:));
    gOrigClassMethodSig = class_getMethodImplementation(object_getClass(object), @selector(methodSignatureForSelector:));

    Class responder = objc_allocateClassPair(object, "EncoreAppZeroResponder13", 0);
    if (responder) {
        objc_registerClassPair(responder);
        gResponderClass = responder;
        gResponder = [responder new];
        SEL forwarding = sel_registerName("forwardingTargetForSelector:");
        Method instance = class_getInstanceMethod(object, forwarding);
        if (instance) gOrigForward = (id (*)(id, SEL, SEL))method_setImplementation(instance, (IMP)enc13ForwardMissing);
        Method classMethod = class_getClassMethod(object, forwarding);
        if (classMethod) gOrigForwardClass = (id (*)(id, SEL, SEL))method_setImplementation(classMethod, (IMP)enc13ForwardMissingClass);
    }

    enc13InstallExplicitSelectors();
    dispatch_async(dispatch_get_main_queue(), ^{ enc13InstallExplicitSelectors(); });
}
