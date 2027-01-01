// Methods added after iOS 16 that apps built for a later minimum send without checking (scripts/selector_risk.py).
// Those whose absence only loses an effect go to a responder that returns zero instead of raising; those where zero
// would hang an await or hand back a nil object the caller uses get an implementation on what iOS 16 has.
// respondsToSelector: stays NO for the forwarded ones, so code that does check behaves as before.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <os/log.h>
#include <dlfcn.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// Everything Apple added from iOS 16.1 to 27 (scripts/gen_newer_selectors.py), sorted. Includes AppSelectorGaps.inc.
static const char *const kSelectors[] = {
#include "NewerSelectors.inc"
};
static int compareNames(const void *name, const void *entry) { return strcmp(name, *(const char *const *)entry); }
static BOOL listed(SEL selector) {
    return bsearch(sel_getName(selector), kSelectors, sizeof kSelectors / sizeof *kSelectors, sizeof *kSelectors, compareNames) != NULL;
}

__attribute__((naked)) static void zeroReply(void) {
    __asm__ volatile("mov x0, #0\n" "mov x1, #0\n" "movi d0, #0\n" "movi d1, #0\n" "movi d2, #0\n" "movi d3, #0\n"
                     "ret\n");
}

static Class gResponderClass;
static id gResponder;
static id (*gOriginal)(id, SEL, SEL);
static id (*gOriginalClass)(id, SEL, SEL);

// iOS 15 lacks far more than the headers of a newer SDK say. An app that is here was built for an iOS that has every method it
// sends, so there each of them gets an answer.
static BOOL sOlder;

// A new object of a class that has no such initializer is still one: made without what the longer initializer would have been told.
static id plainInit(id self, SEL _cmd) {
    os_log_error(OS_LOG_DEFAULT, "encore: %{public}s is made without %{public}s", object_getClassName(self), sel_getName(_cmd));
    return ((id (*)(id, SEL))objc_msgSend)(self, @selector(init));
}
static BOOL initializes(SEL selector) {
    const char *name = sel_getName(selector);
    return !strncmp(name, "init", 4) && name[4] >= 'A' && name[4] <= 'Z';
}

// The responder gets a method the first time it is sent.
static BOOL prepareResponder(SEL selector) {
    if (class_getInstanceMethod(gResponderClass, selector)) return YES;
    if (!listed(selector) && !sOlder) return NO;
    class_addMethod(gResponderClass, selector, (IMP)zeroReply, "v@:");
    return YES;
}
// An object that forwards messages itself (a proxy, a list of delegates) knows better. One that is asked may ask for its own target in turn, which leads
// here again: the answer is its own then (GOAT, whose Embrace SDK wraps the delegate of a URLSession).
static BOOL forwardsItself(id object, SEL selector) {
    static _Thread_local int asking;
    if (asking) return YES;
    // KVO forwards an intercepted setter to the implementation on its superclass.
    Class type = object_getClass(object);
    if (sOlder && !strncmp(class_getName(type), "NSKVONotifying_", sizeof("NSKVONotifying_") - 1) &&
        class_getInstanceMethod(class_getSuperclass(type), selector)) return YES;
    static IMP original;
    SEL signature = @selector(methodSignatureForSelector:);
    if (!original) original = class_getMethodImplementation(objc_getClass("NSObject"), signature);
    if (class_getMethodImplementation(type, signature) == original) return NO;
    asking = 1;
    const BOOL does = ((id (*)(id, SEL, SEL))objc_msgSend)(object, signature, selector) != nil;
    asking = 0;
    return does;
}

// The runtime asks for the target of a message that was sent and has no method (from CoreFoundation's ___forwarding___). An app can ask as well, to learn
// whether an object would pass a message on, and has to hear the truth: GOAT's Embrace SDK then sent the challenge of every connection to the stand-in,
// which answers nothing, and no request came to an end. An override that asks its superclass still speaks for the runtime.
static BOOL onlyAsked(id object, const void *caller, IMP mine) {
    static const void *foundation; static dispatch_once_t once;
    dispatch_once(&once, ^{ Dl_info info; if (dladdr((const void *)CFRetain, &info)) foundation = info.dli_fbase; });
    Dl_info info;
    return foundation && dladdr(caller, &info) && info.dli_fbase != foundation &&
        class_getMethodImplementation(object_getClass(object), @selector(forwardingTargetForSelector:)) == mine;
}

static id forwardMissing(id self, SEL _cmd, SEL selector) {
    if (onlyAsked(self, __builtin_return_address(0), (IMP)forwardMissing)) return gOriginal ? gOriginal(self, _cmd, selector) : nil;
    if (sOlder && initializes(selector) && !forwardsItself(self, selector) && class_addMethod(object_getClass(self), selector, (IMP)plainInit, "@@:")) return self;
    if (prepareResponder(selector) && !forwardsItself(self, selector)) {
        os_log_error(OS_LOG_DEFAULT, "encore: missing method %{public}s on %{public}s", sel_getName(selector),
                     object_getClassName(self));
        return gResponder;
    }
    return gOriginal ? gOriginal(self, _cmd, selector) : nil;
}

static id forwardMissingClass(id self, SEL _cmd, SEL selector) {
    if (onlyAsked(self, __builtin_return_address(0), (IMP)forwardMissingClass)) return gOriginalClass ? gOriginalClass(self, _cmd, selector) : nil;
    if (prepareResponder(selector) && !(sOlder && forwardsItself(self, selector))) return gResponder;
    return gOriginalClass ? gOriginalClass(self, _cmd, selector) : nil;
}

// Adds a method only where the system has none. Classes of frameworks the process has not loaded are absent.
static void add(const char *className, const char *selector, id block, const char *types, BOOL onClass) {
    Class cls = objc_getClass(className);
    if (!cls) return;
    if (onClass) cls = object_getClass(cls);
    SEL sel = sel_registerName(selector);
    if (class_getInstanceMethod(cls, sel)) return;
    IMP imp = imp_implementationWithBlock(block);
    if (!class_addMethod(cls, sel, imp, types)) imp_removeBlock(imp);
}

#include "NamedStores.h"

#include "EventKitAccess.h"

// duration and bounce, as iOS 17 defines them, in the mass/stiffness/damping iOS 16 takes.
static void spring(double duration, double bounce, double *stiffness, double *damping) {
    double period = duration > 0 ? duration : 0.5, ratio = bounce >= 0 ? 1 - bounce : 1 / (1 + bounce);
    double omega = 2 * M_PI / period;
    *stiffness = omega * omega;
    *damping = 2 * ratio * omega;
}

static void installAnimation(void) {
    add("UISpringTimingParameters", "initWithDuration:bounce:initialVelocity:", ^id(id self, double duration, double bounce, CGVector velocity) {
        double stiffness, damping;
        spring(duration, bounce, &stiffness, &damping);
        return ((id (*)(id, SEL, double, double, double, CGVector))objc_msgSend)(
            self, sel_registerName("initWithMass:stiffness:damping:initialVelocity:"), 1.0, stiffness, damping, velocity);
    }, "@@:dd{CGVector=dd}", NO);
    add("UISpringTimingParameters", "initWithDuration:bounce:", ^id(id self, double duration, double bounce) {
        double stiffness, damping;
        spring(duration, bounce, &stiffness, &damping);
        return ((id (*)(id, SEL, double, double, double, CGVector))objc_msgSend)(
            self, sel_registerName("initWithMass:stiffness:damping:initialVelocity:"), 1.0, stiffness, damping, CGVectorMake(0, 0));
    }, "@@:dd", NO);
    add("CASpringAnimation", "initWithPerceptualDuration:bounce:", ^id(id self, double duration, double bounce) {
        double stiffness, damping;
        spring(duration, bounce, &stiffness, &damping);
        id animation = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("init"));
        ((void (*)(id, SEL, double))objc_msgSend)(animation, sel_registerName("setStiffness:"), stiffness);
        ((void (*)(id, SEL, double))objc_msgSend)(animation, sel_registerName("setDamping:"), damping);
        double settle = ((double (*)(id, SEL))objc_msgSend)(animation, sel_registerName("settlingDuration"));
        ((void (*)(id, SEL, double))objc_msgSend)(animation, sel_registerName("setDuration:"), settle);
        return animation;
    }, "@@:dd", NO);
}

// iOS 17 renamed countryCode to regionCode. An unrelated system class also has a regionCode, so selector_risk.py's
// any-class check does not list it.
static void installLocale(void) {
    add("NSLocale", "regionCode", ^id(NSLocale *self) { return self.countryCode; }, "@@:", NO);
    add("NSLocale", "languageIdentifier", ^id(NSLocale *self) {
        NSString *identifier = [self.localeIdentifier componentsSeparatedByString:@"@"].firstObject;
        return [NSLocale canonicalLanguageIdentifierFromString:identifier];
    }, "@@:", NO);
}

// iOS 17's accessibility properties that ask a block each time. Intune's hooks need the methods to be there. The getters of iOS 16
// cannot be made to ask, so with VoiceOver on the block is asked once, when the caller is done setting the element up.
static void installAccessibility(void) {
    static const char *const names[] = {
        "accessibilityLabel", "accessibilityValue", "accessibilityHint", "accessibilityIdentifier",
        "accessibilityLanguage", "accessibilityTextualContext", "accessibilityUserInputLabels", "accessibilityAttributedUserInputLabels",
        "accessibilityAttributedLabel", "accessibilityAttributedValue", "accessibilityAttributedHint", "accessibilityHeaderElements",
        "accessibilityElements", "automationElements", "accessibilityCustomActions", "accessibilityCustomRotors", "accessibilityPath",
        "isAccessibilityElement", "accessibilityElementsHidden", "accessibilityRespondsToUserInteraction", "accessibilityViewIsModal",
        "accessibilityShouldGroupAccessibilityChildren", "accessibilityTraits", "accessibilityContainerType", "accessibilityNavigationStyle",
        "accessibilityActivationPoint", "accessibilityFrame", "accessibilityActivate", "accessibilityIncrement", "accessibilityDecrement",
        "accessibilityPerformEscape", "accessibilityMagicTap", "accessibilityPreviousTextNavigationElement",
        "accessibilityNextTextNavigationElement", "accessibilityTextInputResponder"};
    enum { OBJECTS = 17, BOOLS = 22, INTEGERS = 25 };       // the kinds of values above, up to these entries
    BOOL (*speaking)(void) = dlsym(RTLD_DEFAULT, "UIAccessibilityIsVoiceOverRunning");
    for (size_t i = 0; i < sizeof names / sizeof *names; i++) {
        char getter[80], setter[80], plain[80];
        snprintf(getter, sizeof getter, "%sBlock", names[i]);
        snprintf(setter, sizeof setter, "set%c%sBlock:", names[i][0] - 32, names[i] + 1);
        snprintf(plain, sizeof plain, "set%c%s:", names[i][0] - 32, names[i] + 1);
        const void *key = names[i]; SEL apply = sel_registerName(plain);
        add("NSObject", getter, ^id(id self) { return objc_getAssociatedObject(self, key); }, "@?@:", NO);
        add("NSObject", setter, ^(id self, id block) {
            objc_setAssociatedObject(self, key, block, OBJC_ASSOCIATION_COPY_NONATOMIC);
            if (!block || i >= INTEGERS || !speaking || !speaking()) return;
            __weak id element = self;
            dispatch_async(dispatch_get_main_queue(), ^{
                id target = element, now = objc_getAssociatedObject(target, key);
                if (!now || ![target respondsToSelector:apply]) return;
                if (i < OBJECTS) ((void (*)(id, SEL, id))objc_msgSend)(target, apply, ((id (^)(void))now)());
                else if (i < BOOLS) ((void (*)(id, SEL, BOOL))objc_msgSend)(target, apply, ((BOOL (^)(void))now)());
                else ((void (*)(id, SEL, uint64_t))objc_msgSend)(target, apply, ((uint64_t (^)(void))now)());
            });
        }, "v@:@?", NO);
    }
}

static void installAudioPermissions(void) {
    // Neither service exists on iOS 16. A zero reply would leave the caller
    // waiting for a prompt and never resume an async permission request.
    const NSInteger disabled = 'srds';  // AVAudioApplicationMicrophoneInjectionPermissionServiceDisabled
    const NSUInteger unsupported = 2;   // AVSpeechSynthesisPersonalVoiceAuthorizationStatusUnsupported
    add("AVAudioApplication", "microphoneInjectionPermission", ^NSInteger(id self) { return disabled; }, "q@:", NO);
    add("AVAudioApplication", "requestMicrophoneInjectionPermissionWithCompletionHandler:", ^(id cls, void (^done)(NSInteger)) {
        if (done) dispatch_async(dispatch_get_main_queue(), ^{ done(disabled); });
    }, "v@:@?", YES);
    add("AVSpeechSynthesizer", "personalVoiceAuthorizationStatus", ^NSUInteger(id cls) { return unsupported; }, "Q@:", YES);
    add("AVSpeechSynthesizer", "requestPersonalVoiceAuthorizationWithCompletionHandler:", ^(id cls, void (^done)(NSUInteger)) {
        if (done) dispatch_async(dispatch_get_main_queue(), ^{ done(unsupported); });
    }, "v@:@?", YES);
}

static void installMisc(void) {
    add("CSSearchQuery", "initWithQueryString:queryContext:", ^id(id self, NSString *query, id context) {
        return ((id (*)(id, SEL, id, id))objc_msgSend)(self, sel_registerName("initWithQueryString:attributes:"), query, @[]);
    }, "@@:@@", NO);
    installAudioPermissions();
    // iOS 18's, with attributes. The caller appends what it gets, and nil ends the app (ChatGPT on iOS 17, issue 192). iOS 16's library has
    // it already (shims/uikit/Traits.h).
    add("NSAttributedString", "attributedStringWithAttachment:attributes:", ^id(id self, id attachment, NSDictionary *attributes) {
        NSAttributedString *plain = ((id (*)(id, SEL, id))objc_msgSend)(self, sel_registerName("attributedStringWithAttachment:"), attachment);
        if (!attributes.count) return plain;
        NSMutableAttributedString *text = [plain mutableCopy];
        [text addAttributes:attributes range:NSMakeRange(0, text.length)];
        return text;
    }, "@@:@@", YES);
    add("PKToolPicker", "initWithToolItems:", ^id(id self, NSArray *items) {
        return ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("init"));
    }, "@@:@", NO);
    add("UIScrollView", "stopScrollingAndZooming", ^(id self) {
        CGPoint offset = ((CGPoint (*)(id, SEL))objc_msgSend)(self, sel_registerName("contentOffset"));
        ((void (*)(id, SEL, CGPoint, BOOL))objc_msgSend)(self, sel_registerName("setContentOffset:animated:"), offset, NO);
    }, "v@:", NO);
    add("UITabBarController", "isTabBarHidden", ^BOOL(id self) {
        id bar = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("tabBar"));
        return ((BOOL (*)(id, SEL))objc_msgSend)(bar, sel_registerName("isHidden"));
    }, "B@:", NO);
    add("UITabBarController", "setTabBarHidden:animated:", ^(id self, BOOL hidden, BOOL animated) {
        id bar = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("tabBar"));
        ((void (*)(id, SEL, BOOL))objc_msgSend)(bar, sel_registerName("setHidden:"), hidden);
    }, "v@:BB", NO);
    add("UITabBarController", "setTabBarHidden:", ^(id self, BOOL hidden) {
        id bar = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("tabBar"));
        ((void (*)(id, SEL, BOOL))objc_msgSend)(bar, sel_registerName("setHidden:"), hidden);
    }, "v@:B", NO);
    add("UIApplication", "activateSceneSessionForRequest:errorHandler:", ^(id self, id request, void (^failed)(NSError *)) {
        if (failed) dispatch_async(dispatch_get_main_queue(), ^{
            failed([NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError userInfo:nil]);
        });
    }, "v@:@@?", NO);
    // Copies made "with a change" keep what they were given: a nil trait collection is not usable.
#ifdef ENCORE_MODERN      // TraitMutations.m applies the changes
    add("UITraitCollection", "traitCollectionByModifyingTraits:", ^id(id self, id changes) { return self; }, "@@:@?", NO);
#endif
    add("UITraitCollection", "traitCollectionByReplacingObject:forTrait:", ^id(id self, id value, id trait) { return self; }, "@@:@@", NO);
    add("UITraitCollection", "traitCollectionWithImageDynamicRange:", ^id(id self, NSInteger range) {
        return ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("currentTraitCollection"));
    }, "@@:q", YES);
#ifdef ENCORE_MODERN      // TraitMutations.m applies the changes
    add("UITraitCollection", "traitCollectionWithTraits:", ^id(id self, id changes) {
        return ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("currentTraitCollection"));
    }, "@@:@?", YES);
#endif
}

__attribute__((constructor))
static void installAppSelectorGaps(void) {
    Class object = objc_getClass("NSObject");
    Class responder = objc_allocateClassPair(object, "EncoreAppZeroResponder", 0);
    if (!responder) return;
    objc_registerClassPair(responder);
    gResponder = class_createInstance(responder, 0);
    gResponderClass = responder;
    sOlder = kCFCoreFoundationVersionNumber < 1900;         // iOS 16.0 is 1946
    SEL forwarding = sel_registerName("forwardingTargetForSelector:");
    Method instance = class_getInstanceMethod(object, forwarding);
    if (instance) gOriginal = (id (*)(id, SEL, SEL))method_setImplementation(instance, (IMP)forwardMissing);
    Method classMethod = class_getClassMethod(object, forwarding);
    if (classMethod) gOriginalClass = (id (*)(id, SEL, SEL))method_setImplementation(classMethod, (IMP)forwardMissingClass);
    // The frameworks of the classes below are loaded by the app's own links, after this library.
    dispatch_block_t install = ^{
        installWebKit();
        installEventKit(^id(NSString *key) { return [NSBundle.mainBundle objectForInfoDictionaryKey:key]; });
        installAnimation(); installLocale(); installMisc(); installAccessibility();
    };
    install();
    dispatch_async(dispatch_get_main_queue(), install);
}
