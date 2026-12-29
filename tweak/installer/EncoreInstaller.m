// EncoreInstaller: let iOS 16 download and install apps that require iOS 17 or 18, and iOS 17 those that require 18.
//
// Loaded into installd and its helpers, where the installer compares an app's minimum version with the system's, and
// into appstored, where the App Store tells Apple which version to send. Apps from Apple are left alone. Also loaded into
// the App Store and TestFlight for their local compatibility checks.
// Create /private/var/tmp/encore-installer.off to get the system's own behaviour back.
#import "../AppleApps.h"
#import "../DecryptDayMode.h"
#import "../System.h"
#import "../UpdatePolicy.h"
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <os/log.h>
#include <sqlite3.h>
#include <sys/param.h>
#include <unistd.h>

// The newest version whose apps iOS 16 and 17 can decrypt: apps that require iOS 26 come only with newer FairPlay data.
static NSString *const kVersion = @"18.7", *const kBuild = @"22H20";

static BOOL enabled(void) { return access("/private/var/tmp/encore-installer.off", F_OK) != 0; }
// Those come from decrypt.day, once the App Store offers them.
static NSString *const kNewestVersion = @"27.2", *const kNewestBuild = @"24B156";

// Apps from decrypt.day (tweak/store) are installed with the version spoof off.
static BOOL installs(void) { return enabled() || ELDecryptDay() != ELDecryptDayOff; }

// What Apple is told when an app is asked for, nil for the truth. If only the newest apps come from decrypt.day, the others come from Apple, which
// must not send a version for iOS 26: this phone could not open it.
static BOOL asksForNewest(void) { return ELDecryptDay() == ELDecryptDayAll; }
static NSString *storeVersion(void) { return asksForNewest() ? kNewestVersion : enabled() ? kVersion : nil; }
static NSString *storeBuild(void) { return asksForNewest() ? kNewestBuild : enabled() ? kBuild : nil; }
// What the App Store's pages are told, which decide whether there is a button to tap.
static NSString *pageVersion(void) { return ELDecryptDay() != ELDecryptDayOff ? kNewestVersion : enabled() ? kVersion : nil; }

static IMP hook(Class cls, const char *name, id block) {
    Method m = cls ? class_getInstanceMethod(cls, sel_registerName(name)) : NULL;
    return m ? method_setImplementation(m, imp_implementationWithBlock(block)) : NULL;
}

// ------------------------------------------------------------------------------------------------- installing

static BOOL thirdParty(id bundle) {
    SEL s = @selector(identifier);
    NSString *identifier = [bundle respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(bundle, s) : nil;
    return [identifier isKindOfClass:NSString.class] && identifier.length && !ELAppleIdentifier(identifier);
}

// The installer also compares with 2.9.9 to recognize old Apple Watch layouts. That answer has to stay as it is.
static BOOL watchLayoutTest(id version) { return [[version description] isEqual:@"2.9.9"]; }

static BOOL allow(BOOL answer, id bundle, id version, NSError *__autoreleasing *error) {
    if (answer || watchLayoutTest(version) || !installs() || !thirdParty(bundle)) return answer;
    if (error) *error = nil;
    return YES;
}

// Whether no app has the identifier of this extension.
static BOOL leftBehind(id bundle) {
    SEL parent = sel_registerName("parentBundleID"), find = sel_registerName("appBundleContainerWithIdentifier:createIfNeeded:created:error:");
    Class containers = objc_getClass("MIBundleContainer");
    if (![containers respondsToSelector:find] || !thirdParty(bundle)) return NO;
    if (![bundle respondsToSelector:parent] || ![((id (*)(id, SEL))objc_msgSend)(bundle, parent) length]) return NO;
    NSMutableArray *names = [NSMutableArray arrayWithObject:((id (*)(id, SEL))objc_msgSend)(bundle, @selector(identifier))];
    SEL signedAs = sel_registerName("codeInfoIdentifier");
    NSString *other = [bundle respondsToSelector:signedAs] ? ((id (*)(id, SEL))objc_msgSend)(bundle, signedAs) : nil;
    if (other.length) [names addObject:other];
    for (NSString *name in names)
        if (((id (*)(id, SEL, id, BOOL, BOOL *, NSError **))objc_msgSend)(containers, find, name, NO, NULL, NULL)) return NO;
    return YES;
}

static void hookInstaller(void) {
    dlopen("/System/Library/PrivateFrameworks/InstalledContentLibrary.framework/InstalledContentLibrary", RTLD_LAZY);
    Class bundle = objc_getClass("MIBundle");
    typedef NSError *__autoreleasing *Error;
    {
        SEL s = sel_registerName("isApplicableToOSVersion:error:");
        __block IMP old = NULL;
        old = hook(bundle, sel_getName(s), ^BOOL(id self, id os, Error error) {
            return allow(((BOOL (*)(id, SEL, id, Error))old)(self, s, os, error), self, os, error);
        });
    }
    {
        SEL s = sel_registerName("isMinimumOSVersion:applicableToOSVersion:error:");
        __block IMP old = NULL;
        old = hook(bundle, sel_getName(s), ^BOOL(id self, id minimum, id os, Error error) {
            return allow(((BOOL (*)(id, SEL, id, id, Error))old)(self, s, minimum, os, error), self, os, error);
        });
    }
    {
        SEL s = sel_registerName("_isMinimumOSVersion:applicableToOSVersion:requiredOS:error:");
        __block IMP old = NULL;
        old = hook(bundle, sel_getName(s), ^BOOL(id self, id minimum, id os, unsigned long long required, Error error) {
            return allow(((BOOL (*)(id, SEL, id, id, unsigned long long, Error))old)(self, s, minimum, os, required, error), self, os, error);
        });
    }
    {   // Extension points that iOS 16 does not know.
        SEL s = sel_registerName("validateBundleMetadataWithError:");
        __block IMP old = NULL;
        old = hook(objc_getClass("MIExtensionKitBundle"), sel_getName(s), ^BOOL(id self, Error error) {
            return allow(((BOOL (*)(id, SEL, Error))old)(self, s, error), self, nil, error);
        });
    }
    {   // An extension whose identifier "is already installed" as an app. The system asks for a data folder of that name, and a program of the
        // extension that was once started by itself leaves one behind: then the app could not be installed again (ChatGPT, issue 5). Only an
        // app that is really there counts.
        SEL s = sel_registerName("hasNoConflictsWithOtherInstalledEntitiesForSigningInfo:error:");
        __block IMP old = NULL;
        old = hook(objc_getClass("MIExecutableBundle"), sel_getName(s), ^BOOL(id self, id signing, Error error) {
            NSError *why = nil;
            if (((BOOL (*)(id, SEL, id, Error))old)(self, s, signing, &why)) return YES;
            if (error) *error = why;
            if (why.code != 81 || ![why.domain isEqual:@"MIInstallerErrorDomain"]) return NO;
            return leftBehind(self) ? allow(NO, self, nil, error) : NO;
        });
    }
    {   // The same on iOS 17, which also says for whom. Passed on as it is, whatever it is.
        SEL s = sel_registerName("hasNoConflictsWithOtherInstalledEntitiesForSigningInfo:forPersona:error:");
        __block IMP old = NULL;
        old = hook(objc_getClass("MIExecutableBundle"), sel_getName(s), ^BOOL(id self, id signing, uintptr_t persona, Error error) {
            NSError *why = nil;
            if (((BOOL (*)(id, SEL, id, uintptr_t, Error))old)(self, s, signing, persona, &why)) return YES;
            if (error) *error = why;
            if (why.code != 81 || ![why.domain isEqual:@"MIInstallerErrorDomain"]) return NO;
            return leftBehind(self) ? allow(NO, self, nil, error) : NO;
        });
    }
}

// ----------------------------------------------------------------------------------------------- downloading

// The request that asks for an app names the system version in its body.
static NSString *sRealVersion, *sRealBuild;      // before the hook
// A request also names the system in its User-Agent ("... iOS/16.4 ... build/20E247 ..."). appstored composes that text once and keeps it, so after
// the switch was changed it went on asking as before.
static NSURLRequest *withStoreAgent(NSURLRequest *request) {
    NSString *agent = [request valueForHTTPHeaderField:@"User-Agent"], *version = storeVersion() ?: sRealVersion, *build = storeBuild() ?: sRealBuild;
    if (!agent.length || !version.length || !build.length) return request;
    NSString *now = [agent stringByReplacingOccurrencesOfString:@"(?<![A-Za-z])iOS/[0-9.]+" withString:[@"iOS/" stringByAppendingString:version]
                                                        options:NSRegularExpressionSearch range:NSMakeRange(0, agent.length)];
    now = [now stringByReplacingOccurrencesOfString:@"(?<![A-Za-z])build/[0-9A-Za-z]+" withString:[@"build/" stringByAppendingString:build]
                                            options:NSRegularExpressionSearch range:NSMakeRange(0, now.length)];
    if ([now isEqual:agent]) return request;
    NSMutableURLRequest *copy = [request mutableCopy];
    [copy setValue:now forHTTPHeaderField:@"User-Agent"];
    return copy;
}
static NSURLRequest *withStoreVersion(NSURLRequest *request) {
    request = withStoreAgent(request);
    NSString *url = request.URL.absoluteString, *version = storeVersion(), *build = storeBuild();
    if (!version || ![url containsString:@"buyProduct"] || ![url containsString:@"buy.itunes.apple.com"] || !request.HTTPBody) return request;
    NSPropertyListFormat format = NSPropertyListXMLFormat_v1_0;
    NSMutableDictionary *body = [NSPropertyListSerialization propertyListWithData:request.HTTPBody options:NSPropertyListMutableContainers format:&format error:nil];
    if (![body isKindOfClass:NSDictionary.class]) return request;
    BOOL changed = NO;
    for (NSString *key in @[@"osVersion", @"mtOsVersion"]) if (body[key]) { body[key] = version; changed = YES; }
    for (NSString *key in @[@"osBuildNumber", @"mtOsBuildNumber"]) if (body[key]) { body[key] = build; changed = YES; }
    NSData *data = changed ? [NSPropertyListSerialization dataWithPropertyList:body format:format options:0 error:nil] : nil;
    if (!data) return request;
    NSMutableURLRequest *copy = [request mutableCopy];
    copy.HTTPBody = data;
    [copy setValue:[NSString stringWithFormat:@"%lu", (unsigned long)data.length] forHTTPHeaderField:@"Content-Length"];
    return copy;
}

// The version has to be the device's own (AMSDevice), not only what the purchase says: with pull request 134, which changed only the requests for
// purchases and updates, the App Store refused every app for iOS 18 ("requires iOS 18.0 or later"; Strava, 28 December).
static void hookStore(void) {
    dlopen("/System/Library/PrivateFrameworks/AppleMediaServices.framework/AppleMediaServices", RTLD_LAZY);
    Class device = object_getClass(objc_getClass("AMSDevice")), session = objc_getClass("AMSURLSession");
    for (NSString *name in @[@"productVersion", @"buildVersion"]) {
        SEL s = NSSelectorFromString(name); const BOOL build = [name isEqual:@"buildVersion"];
        NSString *real = [objc_getClass("AMSDevice") respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(objc_getClass("AMSDevice"), s) : nil;
        if (build) sRealBuild = [real copy]; else sRealVersion = [real copy];
        __block IMP old = NULL;
        old = hook(device, sel_getName(s), ^id(id self) {
            NSString *newer = build ? storeBuild() : storeVersion();
            return newer ?: ((id (*)(id, SEL))old)(self, s);
        });
    }
    {
        SEL s = sel_registerName("dataTaskWithRequest:completionHandler:");
        __block IMP old = NULL;
        old = hook(session, sel_getName(s), ^id(id self, NSURLRequest *request, id handler) {
            return ((id (*)(id, SEL, id, id))old)(self, s, withStoreVersion(request), handler);
        });
    }
    {
        SEL s = sel_registerName("dataTaskWithRequest:");
        __block IMP old = NULL;
        old = hook(session, sel_getName(s), ^id(id self, NSURLRequest *request) {
            return ((id (*)(id, SEL, id))old)(self, s, withStoreVersion(request));
        });
    }
}

// ------------------------------------------------------------------------------------------------- list of updates

// appstored keeps the updates it was given, and tells Apple that those are installed. Apple then has nothing newer to send, and what it does not
// send stays: after the switch was turned off, updates for iOS 18 were offered for good, however often the list was asked for. So the ones that wait
// are forgotten when the version that Apple is told has changed. Not those that are being installed (another state), nor what was installed (1).
// With `hidden`, only those of the apps that are turned off in the control app: Apple offers them because it is told a newer iOS.
static BOOL forgetHidden(sqlite3 *db, NSString *table, int *forgotten) {
    NSDictionary *states = ELSnapshot(); NSMutableArray<NSString *> *apps = [NSMutableArray array]; sqlite3_stmt *row = NULL;
    if (sqlite3_prepare_v2(db, [NSString stringWithFormat:@"SELECT bundle_id FROM %@ WHERE update_state = 0", table].UTF8String, -1, &row, NULL) != SQLITE_OK) return NO;
    while (sqlite3_step(row) == SQLITE_ROW) {
        const char *text = (const char *)sqlite3_column_text(row, 0); NSString *app = text ? @(text) : nil;
        if (ELHidden(app, states)) [apps addObject:app];
    }
    sqlite3_finalize(row);
    for (NSString *app in apps) {
        if (sqlite3_prepare_v2(db, [NSString stringWithFormat:@"DELETE FROM %@ WHERE update_state = 0 AND bundle_id = ?", table].UTF8String, -1, &row, NULL) != SQLITE_OK) return NO;
        sqlite3_bind_text(row, 1, app.UTF8String, -1, SQLITE_TRANSIENT);
        if (sqlite3_step(row) == SQLITE_DONE) *forgotten += sqlite3_changes(db);
        sqlite3_finalize(row);
    }
    return YES;
}
static int forgetUpdates(const char *path, BOOL hidden) {
    sqlite3 *db = NULL; int forgotten = -1;
    if (sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE, NULL) == SQLITE_OK) {
        sqlite3_busy_timeout(db, 3000);
        for (NSString *table in @[@"app_updates", @"mapi_app_update"]) {        // the second has what the newer kind of request brings
            if (hidden) { int some = 0; if (forgetHidden(db, table, &some)) forgotten = MAX(forgotten, 0) + some; continue; }
            NSString *sql = [NSString stringWithFormat:@"DELETE FROM %@ WHERE update_state = 0", table];
            if (sqlite3_exec(db, sql.UTF8String, NULL, NULL, NULL) == SQLITE_OK) forgotten = MAX(forgotten, 0) + sqlite3_changes(db);
        }
    }
    sqlite3_close(db);
    return forgotten;                   // -1: it is not the one with the updates
}
// Its folder has a different name on every phone, but appstored has it open.
static int forgetInStore(BOOL hidden) {
    int forgotten = -1; char path[MAXPATHLEN];
    for (int fd = 3; fd < 512 && forgotten < 0; fd++)
        if (!fcntl(fd, F_GETPATH, path) && strstr(path, "/Persistence/") && !strcmp(path + strlen(path) - 3, ".db")) forgotten = forgetUpdates(path, hidden);
    return forgotten;
}
static void forgetHiddenUpdates(void) {
    if (!storeVersion()) return;            // Apple only offers what this iOS runs
    @synchronized (@"EncoreLiteHidden") {
        int forgotten = forgetInStore(YES);
        if (forgotten) os_log(OS_LOG_DEFAULT, "EncoreInstaller: %d hidden updates forgotten", forgotten);
    }
}
static void forgetOldUpdates(void) {
    NSString *const key = @"EncoreLiteListVersion", *now = storeVersion() ?: sRealVersion;
    @synchronized (key) {
        if (!now.length || [[NSUserDefaults.standardUserDefaults stringForKey:key] isEqual:now]) return;
        const int forgotten = forgetInStore(NO);
        os_log(OS_LOG_DEFAULT, "EncoreInstaller: the store is told iOS %{public}@ now, %d waiting updates forgotten", now, forgotten);
        if (forgotten >= 0) [NSUserDefaults.standardUserDefaults setObject:now forKey:key];
    }
}
// Whoever asks for a new list: the App Store the first, the control app the second.
static void hookUpdates(void) {
    for (NSArray<NSString *> *place in @[@[@"UpdatesService", @"reloadFromServerWithReplyHandler:"], @[@"SoftwareUpdateListener", @"reloadFromServerWithCompletionBlock:"]]) {
        SEL s = NSSelectorFromString(place[1]);
        __block IMP old = NULL;
        old = hook(NSClassFromString(place[0]), sel_getName(s), ^(id self, id reply) {
            @autoreleasepool { forgetOldUpdates(); }
            ((void (*)(id, SEL, id))old)(self, s, reply);
        });
    }
    // Whoever reads the list, counts it for the badge, or updates all of it: without the hidden ones. A new list from Apple brings them back.
    for (NSString *name in @[@"UpdatesService", @"SoftwareUpdateListener"])
        for (NSString *read in @[@"getUpdatesWithReplyHandler:", @"getUpdatesWithCompletionBlock:", @"getUpdatesIncludingMetricsWithReplyHandler:",
                                 @"getUpdatesIncludingMetricsWithCompletionBlock:", @"refreshUpdateCountWithReplyHandler:", @"refreshUpdateCountWithCompletionBlock:",
                                 @"updateAllWithOrder:replyHandler:", @"updateAllWithOrder:completionBlock:"]) {
            SEL s = NSSelectorFromString(read); Method m = class_getInstanceMethod(NSClassFromString(name), s);
            if (!m || method_getTypeEncoding(m)[0] != 'v') continue;
            __block IMP old = NULL;         // numbers, not objects: the first ones have no second argument
            old = hook(NSClassFromString(name), read.UTF8String, ^(id self, uintptr_t one, uintptr_t two) {
                @autoreleasepool { forgetHiddenUpdates(); }
                ((void (*)(id, SEL, uintptr_t, uintptr_t))old)(self, s, one, two);
            });
            os_log(OS_LOG_DEFAULT, "EncoreInstaller: %{public}@ %{public}@ goes without hidden updates", name, read);
        }
    static int changed;
    notify_register_dispatch(EL_POLICY_CHANGED, &changed, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^(int token) { @autoreleasepool { forgetHiddenUpdates(); } });
}

// ------------------------------------------------------------------------------------------------- store pages

static NSInteger number(id value) {     // a JSValue
    SEL s = sel_registerName("toInt32");
    if ([value respondsToSelector:s]) return ((int32_t (*)(id, SEL))objc_msgSend)(value, s);
    return [value respondsToSelector:@selector(integerValue)] ? [value integerValue] : NSIntegerMax;
}

// The scripts behind the store's pages ask the host whether the system is new enough for an app, and put a banner on its
// page when it is not. Only they get the newer answer: the App Store's own code goes on seeing the real version.
static void hookPages(void) {
    dlopen("/System/Library/PrivateFrameworks/JetEngine.framework/JetEngine", RTLD_LAZY);
    SEL s = sel_registerName("isOSAtLeast:::");
    __block IMP old = NULL;
    old = hook(objc_getClass("JetEngine.JSHostObject"), sel_getName(s), ^BOOL(id self, id major, id minor, id patch) {
        if (((BOOL (*)(id, SEL, id, id, id))old)(self, s, major, minor, patch)) return YES;
        NSArray<NSString *> *newest = [pageVersion() componentsSeparatedByString:@"."];
        if (!newest) return NO;
        const NSInteger wanted = number(major), newestMajor = newest[0].integerValue, newestMinor = newest[1].integerValue;
        return (wanted < newestMajor || (wanted == newestMajor && number(minor) <= newestMinor));
    });
}

// ------------------------------------------------------------------------------------------------- TestFlight

// Only TestFlight and its bundled frameworks should see the newer OS. UIKit and other system
// callers still need the real version, as do compiler availability checks.
static BOOL testFlightCaller(const void *address) {
    Dl_info info;
    return dladdr(address, &info) && info.dli_fname &&
        (strstr(info.dli_fname, "/TestFlight.app/") || strstr(info.dli_fname, "/TestFlightCore.framework/")) && enabled();
}

static const NSOperatingSystemVersion betaOS = {18, 7, 0};
static IMP realOS, realOSString, realAtLeast, realDeviceVersion;

static NSOperatingSystemVersion betaVersion(id self, SEL cmd) {
    if (testFlightCaller(__builtin_return_address(0))) return betaOS;
    return ((NSOperatingSystemVersion (*)(id, SEL))realOS)(self, cmd);
}

static NSString *betaVersionString(id self, SEL cmd) {
    if (testFlightCaller(__builtin_return_address(0))) return @"Version 18.7 (Build 22H20)";
    return ((NSString *(*)(id, SEL))realOSString)(self, cmd);
}

static BOOL betaAtLeast(id self, SEL cmd, NSOperatingSystemVersion wanted) {
    if (!testFlightCaller(__builtin_return_address(0)))
        return ((BOOL (*)(id, SEL, NSOperatingSystemVersion))realAtLeast)(self, cmd, wanted);
    if (wanted.majorVersion != betaOS.majorVersion) return wanted.majorVersion < betaOS.majorVersion;
    if (wanted.minorVersion != betaOS.minorVersion) return wanted.minorVersion < betaOS.minorVersion;
    return wanted.patchVersion <= betaOS.patchVersion;
}

static NSString *betaDeviceVersion(id self, SEL cmd) {
    if (testFlightCaller(__builtin_return_address(0))) return @"18.7";
    return ((NSString *(*)(id, SEL))realDeviceVersion)(self, cmd);
}

// Use direct IMPs so the return address above belongs to the caller, not a block trampoline.
static IMP replaceVersion(Class cls, SEL selector, IMP replacement) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    return method ? method_setImplementation(method, replacement) : NULL;
}

static void hookTestFlight(void) {
    Class process = object_getClass(NSProcessInfo.processInfo);
    realOS = replaceVersion(process, @selector(operatingSystemVersion), (IMP)betaVersion);
    realOSString = replaceVersion(process, @selector(operatingSystemVersionString), (IMP)betaVersionString);
    realAtLeast = replaceVersion(process, @selector(isOperatingSystemAtLeastVersion:), (IMP)betaAtLeast);
    realDeviceVersion = replaceVersion(objc_getClass("UIDevice"), sel_registerName("systemVersion"), (IMP)betaDeviceVersion);

    dlopen("/System/Library/PrivateFrameworks/AppleMediaServices.framework/AppleMediaServices", RTLD_LAZY);
    Class device = object_getClass(objc_getClass("AMSDevice"));
    for (NSArray *pair in @[@[@"productVersion", @"18.7"], @[@"buildVersion", @"22H20"]]) {
        SEL s = NSSelectorFromString(pair[0]);
        NSString *value = pair[1];
        __block IMP old = NULL;
        old = hook(device, sel_getName(s), ^id(id self) { return enabled() ? value : ((id (*)(id, SEL))old)(self, s); });
    }
}

__attribute__((constructor)) static void start(void) {
    // Nothing at all while the App Store is still being loaded: EncoreStore.m says why.
    if (!strcmp(getprogname(), "AppStore")) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (ELSystemHere()) hookPages(); });
        return;
    }
    @autoreleasepool {
        // iOS 17 has the same methods with the same types, except the one about conflicts, which hook() then leaves out.
        if (!ELSystemHere()) return;
        if (!strcmp(getprogname(), "TestFlight")) {
            if ([NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.TestFlight"]) hookTestFlight();
            return;
        }
        hookInstaller();
        if (!strcmp(getprogname(), "appstored")) { hookStore(); hookUpdates(); }
        os_log(OS_LOG_DEFAULT, "EncoreInstaller: loaded in %{public}s", getprogname());
    }
}
