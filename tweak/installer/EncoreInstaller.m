// EncoreInstaller: let iOS 16 download and install apps that require iOS 17 or 18, and iOS 17 those that require 18.
//
// Loaded into installd and its helpers, where the installer compares an app's minimum version with the system's, and
// into appstored, where the App Store tells Apple which version to send. Apps from Apple are left alone. Also loaded into
// the App Store and TestFlight for their local compatibility checks.
// Create /private/var/tmp/encore-installer.off to get the system's own behaviour back until the phone restarts (the control app's switch: Settings.h).
#import "../AppleApps.h"
#import "../DecryptDayMode.h"
#import "../Capabilities.h"
#import "../Settings.h"
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <notify.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <os/log.h>
#include <sqlite3.h>
#include <sys/sysctl.h>
#include <sys/param.h>
#include <sys/stat.h>
#include <unistd.h>

// The version reported to the App Store so it serves apps for newer iOS. Now that iOS 26/27
// apps are decrypted on-device by hermes (see encore-patch), this covers them too, so their
// encrypted builds download natively instead of only through decrypt.day.
static NSString *const kVersion = @"27.2", *const kBuild = @"24B156";

static BOOL enabled(void) { return !ELStoreIsOff(); }

// The spoof is on when compatibility is on, or when decrypt.day is on so the store offers the newer apps it provides. Since
// iOS 26/27 apps are now decrypted on-device too, a single reported version (kVersion) covers every case: the store offers
// them and they download encrypted, to be decrypted by encore-patch, unless decrypt.day has a decrypted copy.
static BOOL installs(void) { return enabled() || ELDecryptDayOn(); }

// What Apple is told when an app is asked for, nil for the truth.
static NSString *storeVersion(void) { return installs() ? kVersion : nil; }
static NSString *storeBuild(void) { return installs() ? kBuild : nil; }
// What the App Store's pages are told, which decide whether there is a button to tap.
static NSString *pageVersion(void) { return installs() ? kVersion : nil; }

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
    {   // iOS 15 wants a class or a storyboard named by every extension, also by those of the watch app inside, which stay on this phone unused.
        // Widgets for the watch have neither, so Muse was refused as a whole (issues 218 and 220).
        SEL s = sel_registerName("_validateNSExtensionWithOverlaidDictionary:error:"), place = sel_registerName("bundleURL");
        __block IMP old = NULL;
        old = hook(objc_getClass("MIPluginKitPluginBundle"), sel_getName(s), ^BOOL(id self, id dictionary, Error error) {
            NSError *why = nil;
            if (((BOOL (*)(id, SEL, id, Error))old)(self, s, dictionary, &why)) return YES;
            if (error) *error = why;
            if (why.code != 42 || ![why.domain isEqual:@"MIInstallerErrorDomain"] || ![self respondsToSelector:place]) return NO;
            NSArray *parts = [((NSURL *(*)(id, SEL))objc_msgSend)(self, place) pathComponents];
            return [parts containsObject:@"com.apple.WatchPlaceholder"] || [parts containsObject:@"Watch"] ? allow(NO, self, nil, error) : NO;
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
static NSURLRequest *withStoreAgent(NSURLRequest *request, BOOL truth) {
    NSString *agent = [request valueForHTTPHeaderField:@"User-Agent"], *version = (truth ? nil : storeVersion()) ?: sRealVersion, *build = (truth ? nil : storeBuild()) ?: sRealBuild;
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

// An app that is on the phone and that encore-patch would not patch by itself after an update must not be updated to a version for a newer iOS: it
// would not open any more. So for these Apple is told the truth, and has the versions for them that it has for any phone. The App Store knows an app
// by a number. One that is being downloaded, or was offloaded, is a placeholder and counts as a new one.
@interface NSObject (EncoreRecord)
- (instancetype)initWithStoreItemIdentifier:(uint64_t)item error:(NSError **)error;
- (BOOL)isPlaceholder;
- (NSString *)bundleIdentifier;
@end
static NSString *identifierOf(id number) {
    Class records = objc_getClass("LSApplicationRecord");
    const long long item = [number respondsToSelector:@selector(longLongValue)] ? [number longLongValue] : 0;
    if (item <= 0 || ![records instancesRespondToSelector:@selector(initWithStoreItemIdentifier:error:)]) return nil;
    id record = [[records alloc] initWithStoreItemIdentifier:item error:NULL];
    return !record || ([record respondsToSelector:@selector(isPlaceholder)] && [record isPlaceholder]) ? nil : [record bundleIdentifier];
}
static __thread BOOL sTruth;                                // while the list of updates for such apps is asked for: hookList
static NSString *const kTruth = @"EncoreLiteTruth";         // the same, noted in the request, which another thread sends

static NSURLRequest *withStoreVersion(NSURLRequest *request) {
    NSString *url = request.URL.absoluteString;
    BOOL truth = sTruth || [NSURLProtocol propertyForKey:kTruth inRequest:request], changed = NO;
    NSPropertyListFormat format = NSPropertyListXMLFormat_v1_0; NSMutableDictionary *body = nil;
    if (storeVersion() && [url containsString:@"buyProduct"] && [url containsString:@"buy.itunes.apple.com"] && request.HTTPBody) {
        body = [NSPropertyListSerialization propertyListWithData:request.HTTPBody options:NSPropertyListMutableContainers format:&format error:nil];
        if (![body isKindOfClass:NSDictionary.class]) body = nil;
        NSString *identifier = identifierOf(body[@"salableAdamId"]);
        if (identifier && ![ELPatchedApps() containsObject:identifier]) {
            truth = YES;
            NSMutableURLRequest *noted = [request mutableCopy];
            [NSURLProtocol setProperty:@YES forKey:kTruth inRequest:noted];         // for the last step on iOS 17: hookActivity
            request = noted;
            os_log(OS_LOG_DEFAULT, "EncoreInstaller: %{public}@ is here and not patched, asking for it as iOS %{public}@", identifier, sRealVersion);
        }
    }
    request = withStoreAgent(request, truth);
    NSString *version = truth ? sRealVersion : storeVersion(), *build = truth ? sRealBuild : storeBuild();
    if (!body || !version || !build) return request;
    for (NSString *key in @[@"osVersion", @"mtOsVersion"]) if (body[key]) { body[key] = version; changed = YES; }
    for (NSString *key in @[@"osBuildNumber", @"mtOsBuildNumber"]) if (body[key]) { body[key] = build; changed = YES; }
    NSData *data = changed ? [NSPropertyListSerialization dataWithPropertyList:body format:format options:0 error:nil] : nil;
    if (!data) return request;
    NSMutableURLRequest *copy = [request mutableCopy];
    copy.HTTPBody = data;
    [copy setValue:[NSString stringWithFormat:@"%lu", (unsigned long)data.length] forHTTPHeaderField:@"Content-Length"];
    return copy;
}

// A purchase that Apple answers with a question (the payment sheet for an app this account never had) is sent again once the user agreed. That request
// is composed anew, with the phone's own iOS, and goes straight to the method the two others end in: Apple showed the sheet for an app for iOS 26 and
// then refused it ("requires iOS 26.0"; Hermes Agent, 29 December). Only purchases, and a list that is asked for with the truth, which has to stay that way.
static void hookRetry(Class session) {
    SEL s = sel_registerName("dataTaskWithRequest:signpostID:completionHandler:");
    __block IMP old = NULL;
    old = hook(session, sel_getName(s), ^id(id self, NSURLRequest *request, unsigned long long signpost, id handler) {
        if ([request.URL.absoluteString containsString:@"buyProduct"] || [NSURLProtocol propertyForKey:kTruth inRequest:request]) request = withStoreVersion(request);
        return ((id (*)(id, SEL, id, unsigned long long, id))old)(self, s, request, signpost, handler);
    });
}

// iOS 17 sends a request another way: dataTaskPromiseWithRequest: and all others end in the first of these two, and none of them passes the methods that
// iOS 15 and 16 use (read from AppleMediaServices of 17.2.1). The list for the apps that are not patched was asked for as the newer iOS there, because nobody
// looked at its mark (0.6.14 and before). The headers can be made in between, so the iOS in them is set right at the end, when the body is signed already.
static void hookActivity(Class session) {
    {
        SEL s = sel_registerName("dataTaskWithRequest:signpostID:activity:completionHandler:");
        __block IMP old = NULL;
        old = hook(session, sel_getName(s), ^id(id self, NSURLRequest *request, unsigned long long signpost, id activity, id handler) {
            return ((id (*)(id, SEL, id, unsigned long long, id, id))old)(self, s, withStoreVersion(request), signpost, activity, handler);
        });
    }
    SEL s = sel_registerName("_taskFromSession:request:activity:");
    __block IMP old = NULL;
    old = hook(object_getClass(session), sel_getName(s), ^id(id self, id from, NSURLRequest *request, id activity) {
        if ([request isKindOfClass:NSURLRequest.class]) request = withStoreAgent(request, [NSURLProtocol propertyForKey:kTruth inRequest:request] != nil);
        return ((id (*)(id, SEL, id, id, id))old)(self, s, from, request, activity);
    });
}

// The version has to be the device's own (AMSDevice), not only what the purchase says: with pull request 134, which changed only the requests for
// purchases and updates, the App Store refused every app for iOS 18 ("requires iOS 18.0 or later"; Strava, 28 December).
static void hookStore(void) {
    dlopen("/System/Library/PrivateFrameworks/AppleMediaServices.framework/AppleMediaServices", RTLD_LAZY);
    Class device = object_getClass(objc_getClass("AMSDevice")), session = objc_getClass("AMSURLSession");
    for (NSString *name in @[@"productVersion", @"buildVersion"]) {
        SEL s = NSSelectorFromString(name); const BOOL build = [name isEqual:@"buildVersion"];
        NSString *real = [objc_getClass("AMSDevice") respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(objc_getClass("AMSDevice"), s) : nil;
        if (!real.length) {                     // without it nothing could be asked for as this iOS
            char text[64] = {0}; size_t size = sizeof text - 1;
            if (!sysctlbyname(build ? "kern.osversion" : "kern.osproductversion", text, &size, NULL, 0)) real = @(text);
        }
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
    hookRetry(session);
    hookActivity(session);
    {   // It makes the task later, on a queue of its own, with the first of the two above.
        SEL s = sel_registerName("dataTaskPromiseWithRequest:");
        __block IMP old = NULL;
        old = hook(session, sel_getName(s), ^id(id self, NSURLRequest *request) {
            if (sTruth) {
                NSMutableURLRequest *copy = [request mutableCopy];
                [NSURLProtocol setProperty:@YES forKey:kTruth inRequest:copy];
                request = copy;
            }
            return ((id (*)(id, SEL, id))old)(self, s, request);
        });
    }
}

// ------------------------------------------------------------------------------------------------- the account

// encore-patch needs the App Store account to decrypt an app for iOS 26 or 27, and reads it itself. On a phone with 17.2.1 whose owner was signed in, iOS gave it
// the account but not its token. appstored is a program iOS gives it to, so encore-patch asks here when it has found none (askAppstored in patcher/StoreAccounts.h).
// The answer is a secret: it only goes into a file that is there already, empty and closed to others, which encore-patch makes for it and removes. So
// the signal, which any program can send, does nothing by itself.
#import "../AccountAnswer.h"

// The folder with appstored's databases has a different name on every phone, but appstored has them open.
static NSString *databases(void) {
    char path[MAXPATHLEN];
    for (int fd = 3; fd < 512; fd++)
        if (!fcntl(fd, F_GETPATH, path) && strstr(path, "/Persistence/") && !strcmp(path + strlen(path) - 3, ".db")) return @(path).stringByDeletingLastPathComponent;
    return nil;
}
static id value(id object, NSString *name) {
    SEL s = NSSelectorFromString(name);
    return [object respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(object, s) : nil;
}
static NSArray<NSDictionary *> *storeAccounts(void) {
    NSMutableArray *out = [NSMutableArray array];
    dlopen("/System/Library/Frameworks/Accounts.framework/Accounts", RTLD_LAZY);
    id store = [objc_getClass("ACAccountStore") new]; if (!store) return out;
    id (*with)(id, SEL, id) = (id (*)(id, SEL, id))objc_msgSend;
    id type = with(store, sel_registerName("accountTypeWithAccountTypeIdentifier:"), @"com.apple.account.iTunesStore");
    for (id account in type ? with(store, sel_registerName("accountsWithAccountType:"), type) : nil) {
        NSMutableDictionary *one = [NSMutableDictionary dictionary]; const SEL property = sel_registerName("accountPropertyForKey:");
        one[@"identifier"] = value(account, @"identifier");
        one[@"token"] = value(account, @"ams_secureToken");
        one[@"number"] = [with(account, property, @"dsid") description];
        one[@"storefront"] = [with(account, property, @"storefrontID") description];
        one[@"active"] = @([[account valueForKey:@"active"] boolValue]);
        if (one[@"identifier"]) [out addObject:one];
    }
    return out;
}
static void answerAccount(void) {
    NSString *file = [databases() stringByAppendingPathComponent:EL_ACCOUNT_FILE]; struct stat st;
    const int fd = file ? open(file.fileSystemRepresentation, O_WRONLY | O_NOFOLLOW | O_CLOEXEC) : -1;
    if (fd < 0) return;
    if (!fstat(fd, &st) && S_ISREG(st.st_mode) && !st.st_size && !(st.st_mode & 077) && st.st_nlink == 1) {
        NSArray *accounts = @[];
        @try { accounts = storeAccounts(); } @catch (NSException *e) {}
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:accounts format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
        const BOOL written = data && write(fd, data.bytes, data.length) == (ssize_t)data.length;
        int with = 0; for (NSDictionary *one in accounts) with += one[@"token"] != nil;
        os_log(OS_LOG_DEFAULT, "EncoreInstaller: encore-patch asked for the account: %d of %d with a token, %{public}s", with, (int)accounts.count, written ? "answered" : "not answered");
    }
    close(fd);
}
static void hookAccount(void) {
    static int token;
    notify_register_dispatch(EL_ACCOUNT_ASKED, &token, dispatch_queue_create("dev.px86.encore-lite.account", NULL), ^(int t) { @autoreleasepool { answerAccount(); } });
}

// ------------------------------------------------------------------------------------------------- list of updates

// appstored keeps the updates it was given, and tells Apple that those are installed. Apple then has nothing newer to send, and what it does not
// send stays: after the switch was turned off, updates for iOS 18 were offered for good, however often the list was asked for. So the ones that wait
// are forgotten when the version that Apple is told has changed, for all apps or for one that is not patched any more. Not those that are being
// installed (another state), nor what was installed (1).
static int forgetUpdates(const char *path) {
    sqlite3 *db = NULL; int forgotten = -1;
    if (sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE, NULL) == SQLITE_OK) {
        sqlite3_busy_timeout(db, 3000);
        for (NSString *table in @[@"app_updates", @"mapi_app_update"]) {        // the second has what the newer kind of request brings
            NSString *sql = [NSString stringWithFormat:@"DELETE FROM %@ WHERE update_state = 0", table];
            if (sqlite3_exec(db, sql.UTF8String, NULL, NULL, NULL) == SQLITE_OK) forgotten = MAX(forgotten, 0) + sqlite3_changes(db);
        }
    }
    sqlite3_close(db);
    return forgotten;                   // -1: it is not the one with the updates
}
static void forgetOldUpdates(void) {
    NSString *const key = @"EncoreLiteListVersion3", *const appsKey = @"EncoreLiteListApps", *now = storeVersion() ?: sRealVersion;
    // "3": once for everybody with 0.6.15, because on iOS 17 all apps were asked for as the newer iOS until then.
    @synchronized (key) {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSArray *newer = storeVersion() ? ELPatchedApps() : @[], *before = [defaults arrayForKey:appsKey];      // no list: from 0.5.7, for all apps
        const BOOL same = before && [[NSSet setWithArray:before] isSubsetOfSet:[NSSet setWithArray:newer]];
        if (!now.length) return;
        if (same && [[defaults stringForKey:key] isEqual:now]) { if (![before isEqual:newer]) [defaults setObject:newer forKey:appsKey]; return; }
        int forgotten = -1; char path[MAXPATHLEN];
        // Its folder has a different name on every phone, but appstored has it open.
        for (int fd = 3; fd < 512 && forgotten < 0; fd++)
            if (!fcntl(fd, F_GETPATH, path) && strstr(path, "/Persistence/") && !strcmp(path + strlen(path) - 3, ".db")) forgotten = forgetUpdates(path);
        os_log(OS_LOG_DEFAULT, "EncoreInstaller: the store is told iOS %{public}@ now, %d waiting updates forgotten", now, forgotten);
        if (forgotten >= 0) { [defaults setObject:now forKey:key]; [defaults setObject:newer forKey:appsKey]; }
    }
}
// Two answers of Apple as one.
static id joined(id one, id two) {
    if ([one isKindOfClass:NSArray.class] && [two isKindOfClass:NSArray.class]) return [one arrayByAddingObjectsFromArray:two];
    if (![one isKindOfClass:NSDictionary.class] || ![two isKindOfClass:NSDictionary.class]) return one ?: two;
    NSMutableDictionary *all = [two mutableCopy];
    for (id key in one) all[key] = joined(one[key], two[key]);
    return all;
}
// The list of updates is one request with all apps, and names one iOS. So it is sent twice: as the newer iOS for the apps that are patched, as this
// phone's for all others. UpdatesTask sends it, waits for the answer and keeps that, all in `main`. If one half fails, there is no list: it is asked
// for again, and half of one would look like all of it.
static void hookList(void) {
    Class task = objc_getClass("UpdatesTask"), answer = objc_getClass("UpdatesResponse");
    Ivar apps = class_getInstanceVariable(task, "_apps"), response = class_getInstanceVariable(task, "_response");
    Ivar whole = class_getInstanceVariable(answer, "_dictionary"), later = class_getInstanceVariable(answer, "_rolloutDeferred");
    if (!apps || !response || !whole || !later) { os_log_error(OS_LOG_DEFAULT, "EncoreInstaller: the list of updates cannot be asked for in two parts"); return; }
    SEL s = sel_registerName("main");
    __block IMP old = NULL;
    old = hook(task, sel_getName(s), ^(id self) {
        void (*ask)(id, SEL) = (void (*)(id, SEL))old;
        NSArray *all = object_getIvar(self, apps), *patched = storeVersion() ? ELPatchedApps() : nil;
        NSMutableArray *newer = [NSMutableArray array], *others = [NSMutableArray array]; unsigned long known = 0;
        if (patched) for (id app in all) {
            NSString *identifier = identifierOf([app respondsToSelector:sel_registerName("storeItemID")] ? [app valueForKey:@"storeItemID"] : nil);
            if (identifier) known++;
            [identifier && [patched containsObject:identifier] ? newer : others addObject:app];
        }
        if (!others.count) { ask(self, s); return; }        // also with the switch off
        os_log(OS_LOG_DEFAULT, "EncoreInstaller: updates for %lu patched apps as iOS %{public}@, for %lu others as iOS %{public}@ (%lu of them found here, %lu in the list)",
               (unsigned long)newer.count, storeVersion(), (unsigned long)others.count, sRealVersion, known, (unsigned long)patched.count);
        id first = nil;
        if (newer.count) {
            object_setIvarWithStrongDefault(self, apps, newer);
            ask(self, s);
            first = object_getIvar(self, response);
        }
        if (first || !newer.count) {
            object_setIvarWithStrongDefault(self, apps, others);
            sTruth = YES; ask(self, s); sTruth = NO;
            id second = object_getIvar(self, response);     // still the first if this one failed
            if (first && second && first != second) {
                object_setIvarWithStrongDefault(second, whole, joined(object_getIvar(first, whole), object_getIvar(second, whole)));
                object_setIvarWithStrongDefault(second, later, joined(object_getIvar(first, later), object_getIvar(second, later)));
            }
        }
        object_setIvarWithStrongDefault(self, apps, all);
    });
    // Another kind of request, which Apple can switch on for some phones, has no such place. appstored empties the list itself when this changes.
    SEL kind = sel_registerName("_shouldUseModernUpdates"); Class manager = objc_getClass("UpdatesManager");
    if (class_getClassMethod(manager, kind)) {
        __block IMP old = NULL;
        old = hook(object_getClass(manager), sel_getName(kind), ^BOOL(id self) { return !storeVersion() && ((BOOL (*)(id, SEL))old)(self, kind); });
    } else if (class_getInstanceMethod(manager, kind)) {
        // iOS 17 asks an object, once, and keeps the answer until appstored ends. So it is the same with the switch on and off.
        hook(manager, sel_getName(kind), ^BOOL(id self) { return NO; });
    } else os_log_error(OS_LOG_DEFAULT, "EncoreInstaller: unknown which kind of list is asked for");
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
    {   // iOS 17's App Store asks here, with the apps of the account.
        SEL s = sel_registerName("executeQueryForUpdatesReloadingFromServer:withReplyHandler:");
        __block IMP old = NULL;
        old = hook(objc_getClass("LibraryService"), sel_getName(s), ^(id self, BOOL reload, id reply) {
            if (reload) @autoreleasepool { forgetOldUpdates(); }
            ((void (*)(id, SEL, BOOL, id))old)(self, s, reload, reply);
        });
    }
    // "Update All", and automatic updates: not from an older list.
    SEL s = sel_registerName("main");
    __block IMP old = NULL;
    old = hook(objc_getClass("PerformUpdatesTask"), sel_getName(s), ^(id self) {
        @autoreleasepool { forgetOldUpdates(); }
        ((void (*)(id, SEL))old)(self, s);
    });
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
        dispatch_async(dispatch_get_main_queue(), ^{ if (ELCapabilityEnabled(ELCapInstaller)) hookPages(); });
        return;
    }
    @autoreleasepool {
        // iOS 17 has the same methods with the same types, except the one about conflicts, which hook() then leaves out.
        if (!ELCapabilityEnabled(ELCapInstaller)) return;
        if (!strcmp(getprogname(), "TestFlight")) {
            if ([NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.TestFlight"]) hookTestFlight();
            return;
        }
        hookInstaller();
        if (!strcmp(getprogname(), "appstored")) { hookStore(); hookList(); hookUpdates(); hookAccount(); }
        os_log(OS_LOG_DEFAULT, "EncoreInstaller: loaded in %{public}s", getprogname());
    }
}
