// EncoreLaunch: show that an app is still being adapted, or say that it could not be, instead of letting it crash without a word.
//
// Its icon goes on looking as it does during a download, with the ring that fills, until encore-patch has finished with it.
// Loaded into SpringBoard. An app that needs a newer iOS stops at launch until encore-patch has replaced its program, and opening it
// meanwhile disturbs the decryption, which launches it too. The decryption's own launches are suspended ones and pass.
#import "Waiting.h"
#import "../Localization.h"
#import "../Capabilities.h"
#include <dlfcn.h>
#include <errno.h>
#include <notify.h>
#include <signal.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <os/log.h>

static id get(id object, const char *name) {
    SEL s = sel_registerName(name);
    return [object respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(object, s) : nil;
}

// Only when the method has the arguments it has on iOS 15.6, 16.7 and 17.3: another version may differ.
static IMP hook(const char *cls, const char *name, const char *types, id block) {
    Method m = class_getInstanceMethod(objc_getClass(cls), sel_registerName(name));
    char plain[64] = {0}; size_t n = 0;                     // the encoding without the offsets
    for (const char *t = m ? method_getTypeEncoding(m) : ""; *t && n < sizeof plain - 1; t++) if (*t < '0' || *t > '9') plain[n++] = *t;
    if (strcmp(plain, types)) { os_log_error(OS_LOG_DEFAULT, "EncoreLaunch: no %{public}s %{public}s (%{public}s)", cls, name, plain); return NULL; }
    return method_setImplementation(m, imp_implementationWithBlock(block));
}

// The alert goes through the system's notification service, which SpringBoard itself answers: never wait for it on the main thread.
static void explain(NSString *header, NSString *message, NSString *app, uint32_t host) {
    static dispatch_queue_t queue; static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("dev.encore.launch", DISPATCH_QUEUE_SERIAL); });
    dispatch_async(queue, ^{
        static CFTypeRef shown; static dispatch_source_t timer;
        CFTypeRef (*create)(CFAllocatorRef, CFTimeInterval, CFOptionFlags, SInt32 *, CFDictionaryRef) = dlsym(RTLD_DEFAULT, "CFUserNotificationCreate");
        SInt32 (*cancel)(CFTypeRef) = dlsym(RTLD_DEFAULT, "CFUserNotificationCancel");
        if (!create || !cancel) return;
        void (^dismiss)(void) = ^{
            if (timer) { dispatch_source_cancel(timer); timer = nil; }
            if (shown) { cancel(shown); CFRelease(shown); shown = NULL; }
        };
        dismiss();                          // tapped again: one alert, not a pile
        NSDictionary *alert = @{
            @"AlertHeader": header,
            @"AlertMessage": message,
            @"DefaultButtonTitle": ELText(@"OK", @"好"),
        };
        SInt32 error = 0;
        shown = create(NULL, 0, 0, &error, (__bridge CFDictionaryRef)alert);
        if (error) os_log_error(OS_LOG_DEFAULT, "EncoreLaunch: no alert (%d)", (int)error);
        if (!shown || !app) return;
        // It would stay until someone taps OK: take it away when the app is ready.
        timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
        dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), NSEC_PER_SEC, NSEC_PER_SEC / 4);
        dispatch_source_set_event_handler(timer, ^{ @autoreleasepool { if (!encoreWaitsOn(app, ENCORE_LAUNCH_STATE, ENCORE_LAUNCH_MARKS, host)) dismiss(); } });
        dispatch_resume(timer);
    });
}

// ---- the ring on the icon ----
//
// An icon view asks its icon (SBLeafIcon) how far the download is, and the icon asks the app. An app that is installed (SBApplication) does not
// answer that, so it is none. Here the icon answers for an app that waits. What the App Store itself says about a download comes first, and
// fills three quarters of the ring. There it stays during the patching, and then it fills up.
// Everything is on the main thread, except looking at the files.

enum { ProgressNone, ProgressWaiting, ProgressLoading };        // SpringBoardHome's numbers

@interface EncoreLook : NSObject { @public BOOL waits, looking; NSTimeInterval looked, done; }
@end
@implementation EncoreLook
@end

static const double kDownload = 0.75;                           // of the ring
static BOOL rings;                                              // whether icons can show it: otherwise a tap is answered with words
static NSHashTable *iconViews;
static NSMutableDictionary<NSString *, EncoreLook *> *looks;    // by the path of the app
static NSTimer *ticks;
static NSMutableDictionary<NSString *, NSNumber *> *loaded;     // by identifier: when the App Store last said that it loads

static NSString *pathOf(id application) {
    NSURL *url = get(application, "bundleURL");
    return [url isKindOfClass:NSURL.class] ? url.path : nil;
}
static NSString *pathOfIcon(id icon) { return pathOf(get(icon, "application")); }
static void redraw(NSString *path) {
    SEL update = sel_registerName("_updateProgressAnimated:");
    for (id view in iconViews.allObjects) if (!path || [pathOfIcon(get(view, "icon")) isEqual:path]) ((void (*)(id, SEL, BOOL))objc_msgSend)(view, update, YES);
}
static void look(NSString *path);
static void tick(void) {
    BOOL any = NO;
    for (NSString *path in looks.allKeys) if (looks[path]->waits) { any = YES; look(path); }
    if (!any) { [ticks invalidate]; ticks = nil; }
}
static void look(NSString *path) {
    static dispatch_queue_t queue; static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("dev.encore.launch.look", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0)); });
    EncoreLook *one = looks[path];
    if (!one) looks[path] = one = [EncoreLook new];
    if (one->looking) return;
    one->looking = YES;
    dispatch_async(queue, ^{ @autoreleasepool {
        const BOOL waits = encoreWaitsOn(path, ENCORE_LAUNCH_STATE, ENCORE_LAUNCH_MARKS, ELHostVersion());
        dispatch_async(dispatch_get_main_queue(), ^{
            const BOOL first = !one->looked, changed = one->waits != waits;
            one->looking = NO; one->looked = NSProcessInfo.processInfo.systemUptime; one->waits = waits;
            if (waits && !ticks) ticks = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) { tick(); }];
            if (changed && !waits) {                    // the ring fills up, and is gone after that
                one->done = one->looked;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC * 7 / 10), dispatch_get_main_queue(), ^{ one->done = 0; redraw(path); });
            }
            if (changed || first) redraw(path);
        });
    } });
}
// What is known, without waiting for it: a view that asked too early is drawn again.
static EncoreLook *waitingIcon(id icon) {
    if (!NSThread.isMainThread) return nil;
    NSString *path = pathOfIcon(icon);
    if (![path containsString:@"/containers/Bundle/Application/"]) return nil;
    EncoreLook *one = looks[path];
    const NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (!one || now - one->looked > 2) look(path);
    if (one && one->looked) return one->waits || one->done ? one : nil;
    // Not looked at yet. If it was loading a moment ago the ring stays, not to go and come back.
    static EncoreLook *presumed;
    if (!presumed) { presumed = [EncoreLook new]; presumed->waits = YES; }
    NSString *identifier = get(icon, "applicationBundleID");
    return identifier && loaded[identifier] && now - loaded[identifier].doubleValue < 3 ? presumed : nil;
}
static double filled(EncoreLook *one) { return one->waits ? kDownload : 1; }
// The download fills only the first part, for the ring not to go back when the patching begins. Which apps will need that is not known yet: the
// others are done a little earlier than it looked.
static BOOL sharesRing(id icon) {
    NSString *identifier = get(icon, "applicationBundleID");
    return [identifier isKindOfClass:NSString.class] && identifier.length && !ELAppleIdentifier(identifier) && access("/private/var/tmp/encore-installer.off", F_OK);
}
static BOOL has(const char *cls, const char *name) { return class_getInstanceMethod(objc_getClass(cls), sel_registerName(name)) != NULL; }
static void hookIcons(void) {
    if (!has("SBLeafIcon", "progressState") || !has("SBLeafIcon", "progressPercent") || !has("SBLeafIcon", "isProgressPaused")
        || !has("SBIconView", "_updateProgressAnimated:") || !has("SBIconView", "icon") || !has("SBHApplicationIcon", "application")) return;
    iconViews = [NSHashTable weakObjectsHashTable]; looks = [NSMutableDictionary dictionary]; loaded = [NSMutableDictionary dictionary];
    __block IMP state = NULL, percent = NULL, paused = NULL, update = NULL;
    SEL stateName = sel_registerName("progressState"), percentName = sel_registerName("progressPercent"), pausedName = sel_registerName("isProgressPaused"),
        updateName = sel_registerName("_updateProgressAnimated:");
    // The views first: without them nothing would be drawn again when the app is ready.
    update = hook("SBIconView", "_updateProgressAnimated:", "v@:B", ^(id self, BOOL animated) {
        [iconViews addObject:self];
        ((void (*)(id, SEL, BOOL))update)(self, updateName, animated);
    });
    if (!update) return;
    percent = hook("SBLeafIcon", "progressPercent", "d@:", ^double(id self) {
        const long long own = state ? ((long long (*)(id, SEL))state)(self, stateName) : ProgressLoading;
        EncoreLook *one = own == ProgressNone ? waitingIcon(self) : nil;
        if (one) return filled(one);
        const double real = ((double (*)(id, SEL))percent)(self, percentName);
        return own != ProgressNone && sharesRing(self) ? real * kDownload : real;
    });
    paused = hook("SBLeafIcon", "isProgressPaused", "B@:", ^BOOL(id self) {
        const long long own = state ? ((long long (*)(id, SEL))state)(self, stateName) : ProgressLoading;
        return own == ProgressNone && waitingIcon(self) ? NO : ((BOOL (*)(id, SEL))paused)(self, pausedName);
    });
    if (!percent || !paused) return;
    state = hook("SBLeafIcon", "progressState", "q@:", ^long long(id self) {
        const long long own = ((long long (*)(id, SEL))state)(self, stateName);
        if (own != ProgressNone && NSThread.isMainThread && sharesRing(self)) loaded[get(self, "applicationBundleID")] = @(NSProcessInfo.processInfo.systemUptime);
        return own == ProgressNone && waitingIcon(self) ? ProgressLoading : own;
    });
    rings = state != NULL;
    // encore-patch says when it begins and ends, and what it gave up: icons that are on the screen do not ask again by themselves.
    static int changes;
    notify_register_dispatch("dev.px86.encore-lite.waiting", &changes, dispatch_get_main_queue(), ^(int token) {
        NSMutableSet *shown = [NSMutableSet set];
        for (id view in iconViews.allObjects) { NSString *path = pathOfIcon(get(view, "icon")); if ([path containsString:@"/containers/Bundle/Application/"]) [shown addObject:path]; }
        for (NSString *path in shown) look(path);
        for (NSString *path in looks.allKeys) if (![shown containsObject:path] && !looks[path]->looking) [looks removeObjectForKey:path];     // deleted, or not on a page
    });
}

// ---- opening ----

// `ring`: it was opened from its icon, which shows that it is not ready.
static BOOL held(id application, BOOL ring) {
    NSURL *url = get(application, "bundleURL");
    if (![url isKindOfClass:NSURL.class]) return NO;
    const uint32_t host = ELHostVersion();
    const BOOL waits = encoreWaitsOn(url.path, ENCORE_LAUNCH_STATE, ENCORE_LAUNCH_MARKS, host);
    NSString *failure = waits ? nil : encoreFailure(url.path, ENCORE_LAUNCH_STATE, host);
    if (!waits && !failure) return NO;
    NSString *name = get(application, "displayName");
    if (![name isKindOfClass:NSString.class] || !name.length) name = url.lastPathComponent.stringByDeletingPathExtension;
    if (waits && ring && rings) look(url.path);
    else if (waits) explain([NSString stringWithFormat:ELText(@"“%@” Is Not Ready Yet", @"“%@”尚未就绪"), name],
                       [NSString stringWithFormat:ELText(@"Encore Lite is still adapting it for %@. This usually takes about a minute. Try again shortly.",
                                                         @"Encore Lite 正在适配此 App，以便在 %@ 上运行。通常需要 1 分钟左右，请稍后再试。"), ELSystemName()], url.path, host);
    // It opens all the same, and most likely closes at once: say why.
    else explain([NSString stringWithFormat:ELText(@"“%@” Could Not Be Adapted", @"“%@”适配失败"), name],
                 [NSString stringWithFormat:ELText(@"It will probably close right away. Keep the phone unlocked: Encore Lite tries again within half an hour. "
                                                   "If this stays, use Export Logs in the Encore Lite app.\n\n%@",
                                                   @"App 打开后可能会立即退出。请保持设备解锁。若未达到重试上限，Encore Lite 会在半小时内自动重试。如果问题仍未解决，请在 Encore Lite 的“故障排查”中轻点“导出日志”。\n\n%@"), ELReason(failure)], nil, host);
    return waits;
}

extern int proc_pidpath(int pid, void *buffer, uint32_t size);

// An adapted app that found no hook library, because tweak injection is off for it (shims/mobile/HookNotice.c). Some work all the same:
// speak up only if it is gone within seconds.
static void watchWithoutHooks(int pid, int looks) {
    static NSString *path;
    if (looks == 40) {
        char buffer[4096] = {0};
        path = pid > 1 && proc_pidpath(pid, buffer, sizeof buffer) > 0 ? @(buffer) : nil;
        if (![path containsString:@"/containers/Bundle/Application/"]) return;
    }
    if (kill(pid, 0) && errno == ESRCH) {
        NSString *app = path.stringByDeletingLastPathComponent;
        NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[app stringByAppendingPathComponent:@"Info.plist"]];
        NSString *name = info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"];
        if (![name isKindOfClass:NSString.class] || !name.length) name = app.lastPathComponent.stringByDeletingPathExtension;
        explain([NSString stringWithFormat:ELText(@"“%@” Needs Tweak Injection", @"“%@”未开启插件注入"), name],
                [NSString stringWithFormat:ELText(@"Encore Lite has to repair parts of %@ while this app runs, and tweak injection is turned off for it. "
                        "Turn it on for this app in your jailbreak’s settings (on RootHide: the app list), then open it again.",
                       @"Encore Lite 需要在 App 运行时解决与 %@ 的兼容性问题。请在越狱工具的设置中为此 App 开启插件注入，然后重新打开 App。使用 RootHide 时，请在 App 列表中开启插件注入。"), ELSystemName()], nil, ELHostVersion());
    } else if (looks > 0) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 4), dispatch_get_main_queue(), ^{ watchWithoutHooks(pid, looks - 1); });
}

// ---- signatures ----

// SpringBoard opens an app only if iOS trusts its signature, and a patched app has one that was made on the phone. AppSync Unified has every app
// trusted. This does it for those that encore-patch signed, so they open without AppSync Unified too. The kernel checks all the same.
static void hookTrust(void) {
    enum { Trusted = 8 };                   // what iOS 14 and later say of an app from the App Store
    const char *name = "trustStateForApplication:"; SEL s = sel_registerName(name);
    __block IMP old = NULL;
    old = hook("FBSSignatureValidationService", name, "Q@:@", ^unsigned long long(id self, id application) {
        const unsigned long long state = ((unsigned long long (*)(id, SEL, id))old)(self, s, application);
        NSURL *url = state == Trusted ? nil : get(application, "bundleURL");
        return [url isKindOfClass:NSURL.class] && encoreSigned(url.path, ENCORE_LAUNCH_STATE) ? Trusted : state;
    });
}

__attribute__((constructor)) static void start(void) {
    @autoreleasepool {
        if (!ELCapabilityEnabled(ELCapLaunchGating)) return;
        hookIcons();
        hookTrust();
        static int notices;
        notify_register_dispatch("dev.px86.encore-lite.no-hooks", &notices, dispatch_get_main_queue(), ^(int token) {
            uint64_t pid = 0;
            if (!notify_get_state(token, &pid) && pid && pid < INT_MAX) @autoreleasepool { watchWithoutHooks((int)pid, 40); }
        });
        {   // Icons: the home screen, the dock, the App Library.
            const char *name = "activateApplication:fromIcon:location:activationSettings:actions:"; SEL s = sel_registerName(name);
            __block IMP old = NULL;
            old = hook("SBUIController", name, "v@:@@@@@", ^(id self, id application, id icon, id location, id settings, id actions) {
                if (!held(application, YES)) ((void (*)(id, SEL, id, id, id, id, id))old)(self, s, application, icon, location, settings, actions);
            });
        }
        {   // Everything that asks SpringBoard: the App Store's Open button, Spotlight, links.
            NSString *const __unsafe_unretained *key = (NSString *const __unsafe_unretained *)dlsym(RTLD_DEFAULT, "FBSOpenApplicationOptionKeyActivateSuspended");
            NSString *suspendedKey = key ? *key : nil;
            if (!suspendedKey) return;          // the decryption's launches could not be told apart
            const char *name = "systemService:handleOpenApplicationRequest:withCompletion:"; SEL s = sel_registerName(name);
            __block IMP old = NULL;
            old = hook("SBMainWorkspace", name, "v@:@@@?", ^(id self, id service, id request, void (^completion)(NSError *)) {
                NSDictionary *options = get(get(request, "options"), "dictionary");
                id suspended = [options isKindOfClass:NSDictionary.class] ? options[suspendedKey] : nil;
                if (![suspended respondsToSelector:@selector(boolValue)] || ![suspended boolValue]) {
                    id controller = get(objc_getClass("SBApplicationController"), "sharedInstanceIfExists"), identifier = get(request, "bundleIdentifier");
                    SEL find = sel_registerName("applicationWithBundleIdentifier:");
                    id application = identifier && [controller respondsToSelector:find] ? ((id (*)(id, SEL, id))objc_msgSend)(controller, find, identifier) : nil;
                    if (application && held(application, NO)) { if (completion) completion(nil); return; }
                }
                ((void (*)(id, SEL, id, id, id))old)(self, s, service, request, completion);
            });
        }
        os_log(OS_LOG_DEFAULT, "EncoreLaunch: loaded (icons=%d)", (int)rings);
    }
}
