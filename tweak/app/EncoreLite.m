// Encore Lite: the app that controls Encore Lite on the phone.
//
//   App Store compatibility   the switch EncoreInstaller asks (Settings.h): while it is off the phone reports its real iOS
//   Keep decrypted original IPA   off by default: while the file kKeepDecryptedFile exists, encore-patch keeps the decrypted copy of the App Store files
//   Original decrypted IPAs   the decrypted originals encore-patch kept in Documents/Encore-Lite/Decrypted, shared or deleted one by one
//   decrypt.day downloads     a single on/off switch: on, every app installs a decrypted copy from decrypt.day; off, apps come from the App Store and are decrypted on the device (DecryptDay.m, Install.m)
//   Import IPA                an app from a file, chosen here or opened with this app elsewhere: already decrypted, or the user's own
//   Update patches automatically   while off, patched apps wait for the user after an update of Encore Lite
//   Apps                      those that need a newer iOS and what became of them, with Patch, Stop, Restore and Delete for each
//   Live Log                  what encore-patch and its decryption helper write, as they write it
//   Stored Files              the App Store files that encore-patch keeps to restore an app, and its temporary folders
//   Clear Logs                empties those logs
//   Recent Crashes            what ended the listed apps, from the crash reports
//   Export Logs               one zip of Encore's logs and the crash reports that concern it
//
// It runs as mobile and changes no app itself. encore-patch says what there is in files (report in patcher/main.mm) and does what this
#import "../DecryptDayMode.h"
#import "../KeepDecrypted.h"
#import "../Capabilities.h"
#import "../Settings.h"
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <UserNotifications/UserNotifications.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <unistd.h>
#include <zlib.h>
#import "../Localization.h"
#import "DecryptDay.h"
#import "Install.h"
#include <dlfcn.h>
#include <objc/message.h>


static NSString *const kExports = @"/private/var/tmp/encore-exports";       // exportApp in patcher/main.mm
static NSString *const kKeepDecryptedFile = @"/private/var/tmp/encore-keep-decrypted.on";        // KeepDecrypted.h
// What the user keeps in Documents/Encore-Lite (patcher/main.mm writes it, owned by mobile like this app).
static NSString *const kDecryptedExports = @"/private/var/mobile/Documents/Encore-Lite/Decrypted";
static NSString *const kPatchedExports = @"/private/var/mobile/Documents/Encore-Lite/Patched";
static NSString *const kOfferedKey = @"EncoreOfferedExports";               // files the share sheet was already opened for
static NSString *const kCrashes = @"/private/var/mobile/Library/Logs/CrashReporter";
static NSString *const kChoices = @"/private/var/tmp/encore-choices";       // read by serveRequests in patcher/main.mm

// ---- places -----------------------------------------------------------------

// The daemon's logs and state are in the jailbreak's folder: none on rootful, /var/jb on rootless, and on RootHide one with a new name
// after each jailbreak. This app is in it (<root>/Applications/EncoreLite.app), so it knows the name.
static NSString *rootHideRoot(void) {
    NSString *path = NSBundle.mainBundle.bundlePath, *below = @"/Applications/EncoreLite.app";
    return [path containsString:@"/.jbroot-"] && [path hasSuffix:below] ? [path substringToIndex:path.length - below.length] : nil;
}
static BOOL rootless(void) { struct stat st; return !rootHideRoot() && !stat("/var/jb", &st) && S_ISDIR(st.st_mode); }
static NSString *jailbreakPath(NSString *path) { return [(rootHideRoot() ?: rootless() ? @"/var/jb" : @"") stringByAppendingString:path]; }
static NSString *jailbreakName(void) { return rootHideRoot() ? @"RootHide" : rootless() ? @"rootless" : @"rootful"; }
static NSString *stateFolder(void) {                    // kState in patcher/main.mm
#ifdef ENCORE_TEST_STATE
    return @ENCORE_TEST_STATE;
#else
    return rootless() ? @"/var/root/Library/encore-lite" : jailbreakPath(@"/var/lib/encore-lite");
#endif
}
static BOOL openApp(NSString *identifier) {
    id workspace = ((id (*)(id, SEL))objc_msgSend)(NSClassFromString(@"LSApplicationWorkspace"), NSSelectorFromString(@"defaultWorkspace"));
    return ((BOOL (*)(id, SEL, id))objc_msgSend)(workspace, NSSelectorFromString(@"openApplicationWithBundleID:"), identifier);
}
// encore-patch keeps the lists in the jailbreak's own folder as well (share in patcher/main.mm), for a phone that does not let this app into root's.
static NSString *stateFile(NSString *name) {
    NSString *path = [stateFolder() stringByAppendingPathComponent:name];
    if (rootless() && access(path.fileSystemRepresentation, R_OK) && errno != ENOENT) {
        NSString *shared = [jailbreakPath(@"/var/lib/encore-lite") stringByAppendingPathComponent:name];
        if (!access(shared.fileSystemRepresentation, R_OK)) return shared;
    }
    return path;
}
// Why the state folder cannot be read: what is said about each folder on the way to it. Empty if it can.
static NSString *stateAccess(void) {
    if (!access(stateFolder().fileSystemRepresentation, R_OK | X_OK) || errno == ENOENT) return @"";
    NSMutableString *out = [NSMutableString stringWithFormat:@"State folder: %s\n", strerror(errno)]; NSString *path = @"/";
    for (NSString *part in stateFolder().pathComponents) {
        path = [path stringByAppendingPathComponent:part]; struct stat st;
        if (lstat(path.fileSystemRepresentation, &st)) [out appendFormat:@"  %@: %s\n", path, strerror(errno)];
        else [out appendFormat:@"  %@: %o, owner %d:%d\n", path, st.st_mode, st.st_uid, st.st_gid];
    }
    return out;
}
static NSArray<NSString *> *logFiles(void) { return @[jailbreakPath(@"/var/log/encore-patch.log"), jailbreakPath(@"/var/log/encore-decrypt.log")]; }

static NSString *packageVersion(void) {
    static NSString *version; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *status = [NSString stringWithContentsOfFile:jailbreakPath(@"/var/lib/dpkg/status") encoding:NSUTF8StringEncoding error:nil];
        for (NSString *package in [status componentsSeparatedByString:@"\n\n"]) {
            NSArray *lines = [package componentsSeparatedByString:@"\n"];
            if (![lines containsObject:@"Package: dev.px86.encore-lite"]) continue;
            for (NSString *line in lines) if ([line hasPrefix:@"Version: "]) version = [line substringFromIndex:9];
        }
        version = version ?: NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"];
    });
    return version;
}

// ---- what encore-patch says -------------------------------------------------

#include "CrashDetails.h"
static NSArray<NSDictionary *> *appList(void) { return [NSArray arrayWithContentsOfFile:stateFile(@"status.plist")]; }
static NSDictionary *workingNow(void) {
    NSDictionary *w = [NSDictionary dictionaryWithContentsOfFile:stateFile(@"working.plist")];
    pid_t pid = [w[@"pid"] intValue];
    return pid > 0 && !(kill(pid, 0) && errno == ESRCH) ? w : nil;          // left behind by a run that was cut off
}
// nil, or why it could not be asked.
static NSString *ask(NSString *identifier, NSString *action) {
    NSString *folder = kChoices, *path = [folder stringByAppendingPathComponent:identifier];
    mkdir(folder.fileSystemRepresentation, 0777);                       // encore-patch makes it; in case it has not run yet
    NSString *temporary = [folder stringByAppendingPathComponent:[@"." stringByAppendingString:identifier]]; NSError *error;
    if (![action writeToFile:temporary atomically:NO encoding:NSUTF8StringEncoding error:&error]) return error.localizedDescription;
    return rename(temporary.fileSystemRepresentation, path.fileSystemRepresentation) ? @(strerror(errno)) : nil;
}

// launchd starts encore-patch when something changes in that folder. It writes a new list then: it may have missed an app.
static void askForList(void) {
    NSString *file = [kChoices stringByAppendingPathComponent:@".list"];
    mkdir(kChoices.fileSystemRepresentation, 0777);
    int fd = open(file.fileSystemRepresentation, O_CREAT | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0644);
    if (fd >= 0) { close(fd); unlink(file.fileSystemRepresentation); }
}

// While this file exists encore-patch leaves patched apps as they are until asked (kManual there). It watches the folder, so a change
// starts it.
static BOOL updatesByItself(void) { return !ELIsOff(ELSettingFile(EL_PATCHES_MANUAL), EL_PATCHES_MANUAL_OLDER, EL_PATCHES_AUTO_ASKED); }

// Takes the requests that have ended out of `asked`, and says why the last of them failed. nil if none ended, "" without a failure.
static NSString *settle(NSMutableDictionary<NSString *, NSDate *> *asked) {
    if (!asked.count) return nil;
    NSDictionary *results = [NSDictionary dictionaryWithContentsOfFile:stateFile(@"result.plist")]; NSString *said = nil;
    for (NSString *identifier in asked.allKeys) {
        NSDictionary *result = results[identifier];
        NSDate *ended = [result isKindOfClass:NSDictionary.class] ? result[@"date"] : nil;
        // The file has whole seconds.
        if (![ended isKindOfClass:NSDate.class] || ended.timeIntervalSince1970 < floor(asked[identifier].timeIntervalSince1970)) continue;
        [asked removeObjectForKey:identifier];
        if (text(result[@"error"]).length || !said) said = text(result[@"error"]);
    }
    return ELReason(said);
}

// ---- permission for the network ---------------------------------------------

// iOS keeps for each app whether it may use Wi-Fi and mobile data. Some iPhones, such as those made for mainland China, start with "no" and ask
// when an app is opened, but never for one that a jailbreak installed: this app could not reach the App Store. And iOS forgets the answer each
// time the app is registered, which every update of the package does, and Sileo once more after it. So this app allows itself both when it is
// opened for the first time after that. What is chosen in Settings later stays.
// In /var/preferences/com.apple.networkextension.plist these are WiFiBehavior and CellularBehavior: 1 is no, 2 is yes.
static NSString *const kMayUse = @"kCTCellularDataUsagePolicyAlwaysAllow";
static CFTypeRef telephony(void) {
    CFTypeRef (*connect)(CFAllocatorRef, void *, void *) = dlsym(dlopen("/System/Library/Frameworks/CoreTelephony.framework/CoreTelephony", RTLD_LAZY), "_CTServerConnectionCreate");
    return connect ? connect(NULL, NULL, NULL) : NULL;
}
static NSDictionary *networkPolicy(void) {
    CFTypeRef server = telephony(); CFDictionaryRef policy = NULL;         // first: it loads the library
    int64_t (*copy)(CFTypeRef, CFStringRef, CFDictionaryRef *) = dlsym(RTLD_DEFAULT, "_CTServerConnectionCopyCellularUsagePolicy");
    if (server && copy) copy(server, (__bridge CFStringRef)NSBundle.mainBundle.bundleIdentifier, &policy);
    if (server) CFRelease(server);
    return CFBridgingRelease(policy);
}
static NSString *networkState(void) {                   // for the logs
    NSDictionary *policy = networkPolicy();
    if (!policy) return @"unknown";
    NSString *(^say)(NSString *) = ^(NSString *key) { return [policy[key] isEqual:kMayUse] ? @"allowed" : [NSString stringWithFormat:@"blocked (%@)", policy[key]]; };
    return [NSString stringWithFormat:@"Wi-Fi %@, mobile data %@", say(@"kCTWiFiDataUsagePolicy"), say(@"kCTCellularDataUsagePolicy")];
}
// Says whether it gave the permission just now.
static BOOL allowNetwork(void) {
    NSString *const key = @"networkAllowed", *identifier = NSBundle.mainBundle.bundleIdentifier;
    id proxy = ((id (*)(id, SEL, id))objc_msgSend)(NSClassFromString(@"LSApplicationProxy"), NSSelectorFromString(@"applicationProxyForIdentifier:"), identifier);
    NSDate *registered = [proxy respondsToSelector:NSSelectorFromString(@"registeredDate")] ? [proxy valueForKey:@"registeredDate"] : nil;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (registered && [[defaults objectForKey:key] isEqual:registered]) return NO;
    CFTypeRef server = telephony();
    int64_t (*set)(CFTypeRef, CFStringRef, CFDictionaryRef) = dlsym(RTLD_DEFAULT, "_CTServerConnectionSetCellularUsagePolicy");
    const BOOL done = server && set && !set(server, (__bridge CFStringRef)identifier,
                                            (__bridge CFDictionaryRef)@{@"kCTCellularDataUsagePolicy": kMayUse, @"kCTWiFiDataUsagePolicy": kMayUse});
    if (server) CFRelease(server);
    if (done && registered) [defaults setObject:registered forKey:key];         // otherwise again next time
    return done;
}

// ---- App Store compatibility ------------------------------------------------

static BOOL reportsNewer(void) { return !ELStoreIsOff(); }
static BOOL hasDecryptDay(void) { return EL_DECRYPT_DAY_AVAILABLE && ELCapabilityEnabled(ELCapStore); }
static NSString *decryptDayName(void) { return ELDecryptDayOn() ? @"on" : @"off"; }       // for the logs
static NSString *setDecryptDay(BOOL on) {
    if (!on) return unlink(EL_DECRYPT_DAY_FILE) && errno != ENOENT ? @(strerror(errno)) : nil;
    // Written beside it first: the App Store may look at any time. The control app runs as mobile and owns the file, so it
    // can always remove it again — the flag must never be created by a root process (it would land in a sticky directory
    // that mobile cannot then unlink).
    const char *next = EL_DECRYPT_DAY_FILE ".new";
    unlink(next);
    int fd = open(next, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0644);
    if (fd < 0) return @(strerror(errno));
    const BOOL whole = write(fd, "on", 2) == 2;
    if (close(fd) || !whole || rename(next, EL_DECRYPT_DAY_FILE)) { NSString *why = @(strerror(errno)); unlink(next); return why; }
    return nil;
}
// The switches are on without their file, in either place. Where the sandbox refuses the folder that lasts, the wish is left in /private/var/tmp (Settings.h).
static NSString *setSwitch(NSString *name, const char *older, const char *asked, BOOL on) {
    const char *file = ELSettingFile(name).fileSystemRepresentation; int fd = -1;
    mkdir(kChoices.fileSystemRepresentation, 0777);         // two of them are in there
    if (on) {
        BOOL there = unlink(file) && errno != ENOENT; there |= unlink(older) && errno != ENOENT;
        if (!there) { unlink(asked); askForList(); return nil; }
        fd = open(asked, O_CREAT | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0644);
    } else {
        if (unlink(asked) && errno != ENOENT) return @(strerror(errno));
        fd = open(file, O_CREAT | O_WRONLY | O_CLOEXEC, 0644);
        if (fd < 0) fd = open(older, O_CREAT | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0644);
    }
    if (fd < 0) return @(strerror(errno));
    close(fd); askForList(); return nil;            // encore-patch starts, and makes it last
}
// The other way around: the file's presence means the switch is on.
static NSString *setSwitchOn(NSString *file, BOOL on) {
    if (on) {
        int fd = open(file.fileSystemRepresentation, O_CREAT | O_WRONLY | O_CLOEXEC, 0644);
        if (fd < 0) return @(strerror(errno));
        close(fd); return nil;
    }
    return unlink(file.fileSystemRepresentation) && errno != ENOENT ? @(strerror(errno)) : nil;
}

// ---- zip writer -------------------------------------------------------------
@interface Zip : NSObject
- (void)add:(NSString *)name data:(NSData *)data;
- (NSData *)finish;
@end
@implementation Zip {
    NSMutableData *_out;
    NSMutableArray *_central;
}
- (instancetype)init { if ((self = [super init])) { _out = [NSMutableData data]; _central = [NSMutableArray array]; } return self; }
static void put16(NSMutableData *d, uint16_t v) { [d appendBytes:&v length:2]; }
static void put32(NSMutableData *d, uint32_t v) { [d appendBytes:&v length:4]; }
- (void)add:(NSString *)name data:(NSData *)data {
    NSData *nameData = [name dataUsingEncoding:NSUTF8StringEncoding];
    uint32_t crc = (uint32_t)crc32(0, data.bytes, (uInt)data.length);
    // deflate (raw) with libz
    NSMutableData *comp = [NSMutableData dataWithLength:data.length + 64];
    z_stream s = {0}; deflateInit2(&s, Z_BEST_COMPRESSION, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY);
    s.next_in = (Bytef *)data.bytes; s.avail_in = (uInt)data.length;
    s.next_out = (Bytef *)comp.mutableBytes; s.avail_out = (uInt)comp.length;
    int method = 8; NSData *body;
    if (deflate(&s, Z_FINISH) == Z_STREAM_END) { comp.length = s.total_out; body = comp; }
    else { method = 0; body = data; }   // store if deflate overflowed
    deflateEnd(&s);
    uint32_t offset = (uint32_t)_out.length;
    put32(_out, 0x04034b50); put16(_out, 20); put16(_out, 0); put16(_out, method);
    put16(_out, 0); put16(_out, 0x21); put32(_out, crc);
    put32(_out, (uint32_t)body.length); put32(_out, (uint32_t)data.length);
    put16(_out, (uint16_t)nameData.length); put16(_out, 0);
    [_out appendData:nameData]; [_out appendData:body];
    NSMutableData *c = [NSMutableData data];
    put32(c, 0x02014b50); put16(c, 20); put16(c, 20); put16(c, 0); put16(c, method);
    put16(c, 0); put16(c, 0x21); put32(c, crc);
    put32(c, (uint32_t)body.length); put32(c, (uint32_t)data.length);
    put16(c, (uint16_t)nameData.length); put16(c, 0); put16(c, 0); put16(c, 0); put16(c, 0);
    put32(c, 0); put32(c, offset); [c appendData:nameData];
    [_central addObject:c];
}
- (NSData *)finish {
    uint32_t start = (uint32_t)_out.length, size = 0;
    for (NSData *c in _central) { [_out appendData:c]; size += (uint32_t)c.length; }
    put32(_out, 0x06054b50); put16(_out, 0); put16(_out, 0);
    put16(_out, (uint16_t)_central.count); put16(_out, (uint16_t)_central.count);
    put32(_out, size); put32(_out, start); put16(_out, 0);
    return _out;
}
@end

// ---- logs -------------------------------------------------------------------

// A crash report is a line of JSON about it, then JSON with the rest.
static NSDictionary *reportHead(NSData *report) {
    const char *end = report.length ? memchr(report.bytes, '\n', report.length) : NULL;
    if (!end) return nil;
    NSDictionary *head = [NSJSONSerialization JSONObjectWithData:[report subdataWithRange:NSMakeRange(0, (NSUInteger)(end - (const char *)report.bytes))] options:0 error:nil];
    return [head isKindOfClass:NSDictionary.class] ? head : nil;
}
static NSString *processOf(NSDictionary *head) { return text(head[@"app_name"]).length ? text(head[@"app_name"]) : text(head[@"name"]); }
// The listed app the report is about, or one of whose extensions it is about.
static NSDictionary *appOf(NSDictionary *head, NSArray<NSDictionary *> *apps) {
    NSString *identifier = text(head[@"bundleID"]);
    for (NSDictionary *app in apps) {
        NSString *own = text(app[@"id"]);
        if (own.length && ([identifier isEqual:own] || [identifier hasPrefix:[own stringByAppendingString:@"."]])) return app;
    }
    return nil;
}
// Crash reports of the listed apps and their extensions, and of what Encore is part of. Not those of other apps: the zip gets shared.
static BOOL concerns(NSData *report, NSArray<NSDictionary *> *apps) {
    NSDictionary *head = reportHead(report);
    if (!head) return NO;
    if ([@[@"encore-patch", @"decrypt", @"EncoreLite", @"SpringBoard", @"installd", @"appstored", @"AppStore"] containsObject:processOf(head)]) return YES;
    if ([text(head[@"bug_type"]) isEqual:@"298"]) return YES;        // memory was short: that also ends encore-patch
    NSString *identifier = text(head[@"bundleID"]);
    if (!apps) return identifier.length && ![identifier hasPrefix:@"com.apple."];      // encore-patch has not made its list: it may be the problem
    return appOf(head, apps) != nil;
}
// The reports of the last week, the newest first.
static NSArray<NSDictionary *> *recentReports(void) {
    NSMutableArray<NSDictionary *> *reports = [NSMutableArray array]; NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *name in [fm contentsOfDirectoryAtPath:kCrashes error:nil]) {
        if (![name.pathExtension isEqual:@"ips"]) continue;
        // Reports of battery and disk use are no crashes and would take the place of some.
        if ([name containsString:@"_resource-"] && ![name hasPrefix:@"decrypt."] && ![name hasPrefix:@"encore-patch."]) continue;
        NSString *path = [kCrashes stringByAppendingPathComponent:name];
        NSDate *date = [fm attributesOfItemAtPath:path error:nil].fileModificationDate;
        if (date.timeIntervalSinceNow > -7 * 86400 && date) [reports addObject:@{@"path": path, @"date": date}];
    }
    [reports sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"date" ascending:NO]]];
    return reports;
}

// ---- crashes ----------------------------------------------------------------

// What ended the process, in a line or two, and then where: the frames of the thread that did.
static NSString *causeOf(NSData *report, NSString **frames) {
    NSDictionary *body = reportBody(report);
    NSArray *images = list(body[@"usedImages"]);
    NSArray *stack = list(body[@"lastExceptionBacktrace"]);          // where an Objective-C exception was thrown
    if (!stack.count) stack = list(dictionary(entry(list(body[@"threads"]), body[@"faultingThread"]))[@"frames"]);
    NSMutableString *lines = [NSMutableString string]; NSUInteger number = 0;
    for (id each in stack) {
        NSDictionary *frame = dictionary(each), *image = dictionary(entry(images, frame[@"imageIndex"]));
        NSString *symbol = text(frame[@"symbol"]);
        [lines appendFormat:@"%2lu  %@  %@\n", (unsigned long)number, text(image[@"name"]).length ? text(image[@"name"]) : @"???",
            symbol.length ? symbol : [NSString stringWithFormat:@"+%#llx", [frame[@"imageOffset"] unsignedLongLongValue]]];
        if (++number == 20) break;
    }
    if (frames) *frames = lines;
    // Something dyld missed, then what a library said as it gave up, then the kind of fault.
    NSDictionary *termination = dictionary(body[@"termination"]), *exception = dictionary(body[@"exception"]);
    NSString *privacy = privacyDetail(termination);
    if (privacy) return privacy;
    if ([text(termination[@"namespace"]) isEqual:@"DYLD"]) {
        NSArray *reasons = list(termination[@"reasons"]).count ? list(termination[@"reasons"]) : list(termination[@"details"]);
        NSString *first = text(reasons.firstObject);
        return first.length ? [NSString stringWithFormat:@"%@: %@", text(termination[@"indicator"]), first] : text(termination[@"indicator"]);
    }
    for (id said in dictionary(body[@"asi"]).allValues) {
        NSString *first = text(list(said).firstObject);
        if (first.length && ![first hasPrefix:@"abort() called"]) return first;
    }
    NSString *type = text(exception[@"type"]), *signal = text(exception[@"signal"]);
    if (type.length) return signal.length ? [NSString stringWithFormat:@"%@ (%@)", type, signal] : type;
    return text(termination[@"indicator"]).length ? text(termination[@"indicator"]) : EL(@"crashes.unknown");
}
// Those of the listed apps: app, process, date, path and cause.
static NSArray<NSDictionary *> *crashes(NSArray<NSDictionary *> *apps) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *report in recentReports()) @autoreleasepool {
        NSData *data = [NSData dataWithContentsOfFile:report[@"path"] options:NSDataReadingMappedIfSafe error:nil];
        NSDictionary *head = data ? reportHead(data) : nil, *app = head ? appOf(head, apps) : nil;
        if (!app || ![text(head[@"bug_type"]) isEqual:@"309"]) continue;       // 309: a crash
        [out addObject:@{@"name": text(app[@"name"]), @"process": processOf(head), @"date": report[@"date"], @"path": report[@"path"], @"cause": causeOf(data, NULL)}];
        if (out.count == 50) break;
    }
    return out;
}
// What the system's installer said about installs that failed: such an app never gets to encore-patch, so its logs do not name it.
static NSString *const kInstaller = @"/private/var/installd/Library/Logs/MobileInstallation";
static NSData *failedInstalls(void) {
    NSMutableArray<NSString *> *failed = [NSMutableArray array];
    for (NSString *name in @[@"mobile_installation.log.1", @"mobile_installation.log.0"]) @autoreleasepool {
        NSData *data = [NSData dataWithContentsOfFile:[kInstaller stringByAppendingPathComponent:name]];
        NSString *log = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding] : nil;
        for (NSString *line in [log componentsSeparatedByString:@"\n"]) {
            if (![line containsString:@"ErrorDomain"] && ![line containsString:@" failed"] && ![line containsString:@"Install Failed"]) continue;
            [failed addObject:line.length > 1500 ? [line substringToIndex:1500] : line];
        }
    }
    if (failed.count > 100) [failed removeObjectsInRange:NSMakeRange(0, failed.count - 100)];
    return failed.count ? [[failed componentsJoinedByString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding] : nil;
}

// ---- logs, exported ---------------------------------------------------------

static NSString *const kZip = @"EncoreLite-logs-";
static void removeZips(void) {
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:NSTemporaryDirectory() error:nil])
        if ([name hasPrefix:kZip] && [name.pathExtension isEqual:@"zip"]) unlink([NSTemporaryDirectory() stringByAppendingPathComponent:name].fileSystemRepresentation);
}
// What was kept in Documents/Encore-Lite for a day and is older than that. The patcher does the same for its root-run parts (removeOldExports).
static void removeOldIPAs(void) {
    NSDate *old = [NSDate dateWithTimeIntervalSinceNow:-24 * 3600]; NSFileManager *files = NSFileManager.defaultManager;
    for (NSString *folder in @[kDecryptedExports, kPatchedExports]) {
        for (NSString *name in [files contentsOfDirectoryAtPath:folder error:nil]) {
            if (![name.pathExtension isEqual:@"ipa"]) continue;
            NSString *path = [folder stringByAppendingPathComponent:name];
            NSDictionary *attributes = [files attributesOfItemAtPath:path error:nil];
            NSDate *modified = [attributes[NSFileModificationDate] isKindOfClass:NSDate.class] ? attributes[NSFileModificationDate] : nil;
            if ([attributes[NSFileType] isEqual:NSFileTypeRegular] && modified && [modified compare:old] == NSOrderedAscending)
                unlink(path.fileSystemRepresentation);
        }
    }
}
static NSURL *exportLogs(void) {
    Zip *zip = [Zip new]; NSArray *apps = appList(); struct utsname machine; uname(&machine);
    NSMutableString *summary = [NSMutableString stringWithFormat:@"Encore Lite %@\nDate: %@\nModel: %s\niOS: %@\nApp Store compatibility: %@\ndecrypt.day downloads: %@\nKeep decrypted original IPA: %@\nAutomatic updates: %@\nJailbreak: %@\nNetwork: %@\n",
        packageVersion(), NSDate.date, machine.machine, UIDevice.currentDevice.systemVersion, reportsNewer() ? @"on" : @"off", decryptDayName(), ELKeepDecryptedOn() ? @"on" : @"off", updatesByItself() ? @"on" : @"off", jailbreakName(), networkState()];
    NSDictionary *active = workingNow();
    NSDate *started = active[@"stepStarted"];
    if (active && [started isKindOfClass:NSDate.class])
        [summary appendFormat:@"Current stage: %@ (%.0f s)\n", active[@"step"], MAX(0.0, -started.timeIntervalSinceNow)];
    void (^add)(NSString *, NSString *) = ^(NSString *path, NSString *folder) {
        NSError *error; NSData *data = [NSData dataWithContentsOfFile:path options:0 error:&error];
        [summary appendFormat:@"%@: %@\n", path.lastPathComponent, data ? @"found" : error.localizedDescription];
        if (data) [zip add:[folder stringByAppendingPathComponent:path.lastPathComponent] data:data];
    };
    for (NSString *path in logFiles()) add(path, @"logs");
    [summary appendString:stateAccess()];
    add(@"/private/var/tmp/encore-launch.plist", @"state");
    add(stateFile(@"decrypting.log"), @"logs");
    for (NSString *name in @[@"status.plist", @"working.plist", @"result.plist", @"failures.plist", @"skip.plist", @"here.plist", @"versions.plist"]) add(stateFile(name), @"state");
    NSData *failed = failedInstalls();
    [summary appendFormat:@"Installer log: %@\n", access([kInstaller stringByAppendingPathComponent:@"mobile_installation.log.0"].fileSystemRepresentation, R_OK) ? @(strerror(errno)) : failed ? @"has failed installs" : @"no failed installs"];
    if (failed) [zip add:@"logs/failed-installs.log" data:failed];
    for (NSDictionary *app in apps) {
        NSString *identifier = text(app[@"id"]);
        NSData *record = [NSData dataWithContentsOfFile:stateFile([NSString stringWithFormat:@"apps/%@/record.plist", identifier])];
        if (record) [zip add:[NSString stringWithFormat:@"state/apps/%@.plist", identifier] data:record];
    }
    // The newest 40 of the last week.
    NSArray<NSDictionary *> *reports = recentReports();
    int count = 0, cellular = 0;
    for (NSDictionary *report in reports) @autoreleasepool {
        NSString *name = [report[@"path"] lastPathComponent];
        BOOL isCellular = [name hasPrefix:@"CommCenter-"] || [name hasPrefix:@"CommCenter."];
        if (count == 40 && !isCellular) continue;
        NSData *data = [NSData dataWithContentsOfFile:report[@"path"] options:NSDataReadingMappedIfSafe error:nil];
        if (isCellular) {
            // Count only the known signal-loss stack. Never share a CommCenter report.
            if ([processOf(reportHead(data)) isEqual:@"CommCenter"] && cellularFailure(reportBody(data))) cellular++;
            continue;
        }
        if (data && concerns(data, apps)) { [zip add:[@"crashes" stringByAppendingPathComponent:[report[@"path"] lastPathComponent]] data:data]; count++; }
    }
    [summary appendFormat:@"Crash reports: %d\n", count];
    if (cellular) [summary appendFormat:@"CommCenter strlen / NEPathEventObserver crashes in the last week: %d\n", cellular];
    [zip add:@"summary.txt" data:[summary dataUsingEncoding:NSUTF8StringEncoding]];
    NSDateFormatter *format = [NSDateFormatter new];
    format.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; format.dateFormat = @"yyyy-MM-dd-HHmm";
    NSString *name = [NSString stringWithFormat:@"%@%@.zip", kZip, [format stringFromDate:NSDate.date]];
    NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:name]];
    return [[zip finish] writeToURL:url atomically:YES] ? url : nil;
}

// ---- the live log -----------------------------------------------------------

// Hands out the lines that were added to a file since the last time. The file may not exist yet, and may be replaced.
@interface Tail : NSObject
- (instancetype)initWithPath:(NSString *)path last:(off_t)bytes;      // start that far from the end
- (NSArray<NSString *> *)lines;
@property (nonatomic) BOOL shortened;       // the file lost lines: what follows starts near its end again
@end
@implementation Tail { NSString *_path; off_t _at; ino_t _file; BOOL _cut; }
- (instancetype)initWithPath:(NSString *)path last:(off_t)bytes {
    if ((self = [super init])) {
        struct stat st; _path = path;
        if (!stat(path.fileSystemRepresentation, &st)) { _file = st.st_ino; _at = MAX(st.st_size - bytes, 0); _cut = _at > 0 && bytes; }
    }
    return self;
}
- (NSArray<NSString *> *)lines {
    int fd = open(_path.fileSystemRepresentation, O_RDONLY | O_CLOEXEC); struct stat st;
    if (fd < 0) return @[];
    if (fstat(fd, &st)) { close(fd); return @[]; }
    if (st.st_ino != _file) { _file = st.st_ino; _at = 0; _cut = NO; }
    if (st.st_size < _at) { _at = MAX(st.st_size - (64 << 10), 0); _cut = _at > 0; _shortened = YES; }
    // At most this much at once: the rest comes with the next call.
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)MIN(st.st_size - _at, 256 << 10)];
    ssize_t got = pread(fd, data.mutableBytes, data.length, _at); close(fd);
    if (got <= 0) return @[];
    const char *bytes = data.bytes; ssize_t whole = got;
    while (whole && bytes[whole - 1] != '\n') whole--;             // a line that is still being written waits
    if (!whole && got < 256 << 10) return @[];
    if (!whole) whole = got;
    _at += whole; data.length = (NSUInteger)whole;
    NSString *string = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
    NSMutableArray *lines = [[string componentsSeparatedByString:@"\n"] mutableCopy];
    if ([lines.lastObject length] == 0) [lines removeLastObject];
    if (_cut && lines.count) [lines removeObjectAtIndex:0];         // began in the middle
    _cut = NO;
    return lines;
}
@end

// The helper writes `[HH:MM:SS] @evt event=... level=... msg="..." key=value`.
static NSString *readable(NSString *line) {
    NSString *stamp = @"";
    if ([line hasPrefix:@"["] && [line rangeOfString:@"] @evt "].location == 9) {
        stamp = [line substringToIndex:11]; line = [line substringFromIndex:11];
    }
    NSString *indent = [stamp stringByAppendingString:@"    "];
    if (![line hasPrefix:@"@evt "]) return [indent stringByAppendingString:line];
    NSRange message = [line rangeOfString:@" msg=\""];
    if (message.location == NSNotFound) return [indent stringByAppendingString:[line substringFromIndex:5]];
    NSString *rest = [line substringFromIndex:NSMaxRange(message)]; NSMutableString *out = [NSMutableString stringWithString:indent];
    NSUInteger i = 0;
    for (; i < rest.length && [rest characterAtIndex:i] != '"'; i++) {
        if ([rest characterAtIndex:i] == '\\' && i + 1 < rest.length) i++;
        [out appendFormat:@"%C", [rest characterAtIndex:i]];
    }
    if (i + 1 < rest.length) [out appendString:[rest substringFromIndex:i + 1]];
    return out;
}

@interface LogController : UIViewController
@end
@implementation LogController {
    UITextView *_text;
    Tail *_patch, *_decrypt;
    NSTimer *_timer;
    BOOL _paused;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = EL(@"logs.live");
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    _text = [[UITextView alloc] initWithFrame:self.view.bounds];
    _text.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _text.editable = NO; _text.alwaysBounceVertical = YES;
    _text.textContainerInset = UIEdgeInsetsMake(12, 8, 12, 8);
    [self.view addSubview:_text];
    _patch = [[Tail alloc] initWithPath:logFiles().firstObject last:64 << 10];
    // Of a decryption that has ended encore-patch's own log says enough.
    _decrypt = [[Tail alloc] initWithPath:stateFile(@"decrypting.log") last:[workingNow()[@"step"] isEqual:@"Decrypting"] ? 64 << 10 : 0];
    [self showButton];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(update) name:UIApplicationDidBecomeActiveNotification object:nil];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [_timer invalidate];
    _timer = [NSTimer timerWithTimeInterval:0.5 target:self selector:@selector(update) userInfo:nil repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    [self update];
}
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; [self toEnd]; }
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; [_timer invalidate]; _timer = nil; }
- (void)showButton {
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:_paused ? EL(@"logs.resume") : EL(@"logs.pause") style:UIBarButtonItemStylePlain target:self action:@selector(toggle)];
}
// What is written meanwhile is not lost: the files are read on from where this stopped.
- (void)toggle { _paused = !_paused; [self showButton]; if (!_paused) { [self update]; [self toEnd]; } }
- (void)toEnd {
    [_text layoutIfNeeded];
    if (_text.text.length) [_text scrollRangeToVisible:NSMakeRange(_text.text.length - 1, 1)];
}
- (void)update {
    if (_paused) return;
    NSMutableArray<NSString *> *lines = [[_patch lines] mutableCopy];
    if (_patch.shortened) { _text.text = @""; _patch.shortened = NO; }          // by encore-patch, or cleared
    for (NSString *line in [_decrypt lines]) [lines addObject:readable(line)];
    if (!lines.count) {
        if (!_text.text.length) [self show:EL(@"logs.empty") color:UIColor.secondaryLabelColor];
        return;
    }
    // Stay where the user scrolled to, unless that is the end.
    BOOL atEnd = _text.contentOffset.y + _text.bounds.size.height - _text.adjustedContentInset.bottom >= _text.contentSize.height - 40;
    [self show:[[lines componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"] color:UIColor.labelColor];
    if (atEnd) {
        NSTextStorage *all = _text.textStorage;
        if (all.length > 300000) {          // keep the newer part, from the start of a line
            NSRange end = [all.string rangeOfString:@"\n" options:0 range:NSMakeRange(all.length - 200000, 200000)];
            if (end.location != NSNotFound) [all deleteCharactersInRange:NSMakeRange(0, NSMaxRange(end))];
        }
        [self toEnd];
    }
}
- (void)show:(NSString *)string color:(UIColor *)color {
    [_text.textStorage appendAttributedString:[[NSAttributedString alloc] initWithString:string attributes:@{
        NSFontAttributeName: [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular], NSForegroundColorAttributeName: color}]];
}
@end

// ---- stored files -----------------------------------------------------------

static NSString *const kTemporary = @"/private/var/tmp", *const kClean = @"temporary-files";
static NSString *sizeText(unsigned long long bytes) { return [NSByteCountFormatter stringFromByteCount:(long long)bytes countStyle:NSByteCountFormatterCountStyleFile]; }

@interface StoredController : UITableViewController
@end
@implementation StoredController {
    NSArray<NSDictionary *> *_kept;             // entries of status.plist
    NSArray<NSString *> *_temporary;            // names in kTemporary
    NSMutableDictionary<NSString *, NSDate *> *_asked;
    BOOL _busy;                                 // encore-patch is at work, and may need its temporary folder
    NSTimer *_timer;
}
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) _asked = [NSMutableDictionary dictionary];
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = EL(@"files.stored");
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:EL(@"delete.all") style:UIBarButtonItemStylePlain target:self action:@selector(confirmDeletingAll)];
    self.navigationItem.rightBarButtonItem.tintColor = UIColor.systemRedColor;
}
// What "Delete All" asks for: each app with files, and what a cut-off run left, if none is at work.
- (NSArray<NSString *> *)deletable {
    NSMutableArray *keys = [[_kept valueForKey:@"id"] mutableCopy] ?: [NSMutableArray array];
    if (_temporary.count && !_busy) [keys addObject:kClean];
    [keys removeObjectsInArray:_asked.allKeys];
    return keys;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [_timer invalidate];
    _timer = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
    [self refresh];
}
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; [_timer invalidate]; _timer = nil; }
- (void)refresh {
    NSArray *kept = [appList() filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"kept > 0"]];
    kept = [kept sortedArrayUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"kept" ascending:NO]]] ?: @[];
    NSArray *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:kTemporary error:nil];
    names = [names filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF BEGINSWITH 'encore-patch-'"]] ?: @[];
    BOOL busy = workingNow() != nil; NSString *error = settle(_asked);
    BOOL changed = error || busy != _busy || ![kept isEqual:_kept] || ![names isEqual:_temporary];
    _kept = kept; _temporary = names; _busy = busy;
    self.navigationItem.rightBarButtonItem.enabled = [self deletable].count > 0;
    if (changed) [self.tableView reloadData];
    if (error.length) [self tell:EL(@"error.operation") because:error];
}
- (void)tell:(NSString *)title because:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"ok") style:UIAlertActionStyleDefault handler:nil]];
    [(self.presentedViewController ?: self) presentViewController:alert animated:YES completion:nil];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return MAX((NSInteger)(section ? _temporary.count : _kept.count), 1); }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if (section) return EL(@"files.temporary");
    unsigned long long all = 0; for (NSDictionary *app in _kept) all += [app[@"kept"] unsignedLongLongValue];
    return all ? [NSString stringWithFormat:EL(@"files.size"), sizeText(all)] : EL(@"files.originals");
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    return section ? EL(@"files.temporary.hint")
        : EL(@"files.originals.hint");
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *content = [UIListContentConfiguration valueCellConfiguration]; NSString *key = kClean;
    if (at.row >= (NSInteger)(at.section ? _temporary.count : _kept.count)) {
        content.text = EL(@"files.empty"); content.textProperties.color = UIColor.secondaryLabelColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone; key = nil;
    } else if (at.section) {
        content.text = _temporary[at.row]; content.secondaryText = _busy ? EL(@"files.inUse") : EL(@"files.left");
    } else {
        NSDictionary *app = _kept[at.row]; key = app[@"id"];
        content.text = app[@"name"]; content.secondaryText = sizeText([app[@"kept"] unsignedLongLongValue]);
    }
    if (key && _asked[key]) {
        UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [spinner startAnimating]; cell.accessoryView = spinner;
    }
    cell.contentConfiguration = content;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    if (at.row >= (NSInteger)(at.section ? _temporary.count : _kept.count)) return;
    NSDictionary *app = at.section ? nil : _kept[at.row]; NSString *key = app ? app[@"id"] : kClean;
    if (_asked[key]) return;
    NSString *folder = app ? stateFile([NSString stringWithFormat:@"apps/%@/originals", key]) : [kTemporary stringByAppendingPathComponent:_temporary[at.row]];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:app ? app[@"name"] : _temporary[at.row] message:folder preferredStyle:UIAlertControllerStyleActionSheet];
    if (app) [sheet addAction:[UIAlertAction actionWithTitle:EL(@"files.view") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self list:app]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"files.filza") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self openInFilza:folder]; }]];
    if (app || !_busy)
        [sheet addAction:[UIAlertAction actionWithTitle:EL(@"files.delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self confirmDeleting:app]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    UITableViewCell *cell = [table cellForRowAtIndexPath:at];
    sheet.popoverPresentationController.sourceView = cell; sheet.popoverPresentationController.sourceRect = cell.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)list:(NSDictionary *)app {
    NSArray *files = [NSDictionary dictionaryWithContentsOfFile:stateFile([NSString stringWithFormat:@"apps/%@/record.plist", app[@"id"]])][@"files"];
    UIViewController *page = [UIViewController new]; UITextView *view = [UITextView new];
    view.editable = NO; view.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular]; view.textContainerInset = UIEdgeInsetsMake(12, 8, 12, 8);
    view.text = files.count ? [files componentsJoinedByString:@"\n"] : EL(@"files.unreadable");
    page.view = view; page.title = app[@"name"];
    [self.navigationController pushViewController:page animated:YES];
}
- (void)openInFilza:(NSString *)folder {
    NSURL *url = [NSURL URLWithString:[@"filza://view" stringByAppendingString:[folder stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet]]];
    [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL opened) {
        if (!opened) [self tell:EL(@"files.filza.error") because:EL(@"files.filza.hint")];
    }];
}
- (void)askToDelete:(NSArray<NSString *> *)keys {
    NSString *error = nil;
    for (NSString *key in keys) {
        NSDate *now = NSDate.date;
        if ((error = ask(key, [key isEqual:kClean] ? @"clean" : @"discard"))) break;
        _asked[key] = now;
    }
    self.navigationItem.rightBarButtonItem.enabled = [self deletable].count > 0;
    [self.tableView reloadData];
    if (error) [self tell:EL(@"error.request") because:error];
}
- (void)confirmDeletingAll {
    // Only what the question is about, should the lists change meanwhile.
    NSArray *keys = [self deletable]; NSUInteger count = 0; unsigned long long bytes = 0;
    for (NSDictionary *app in _kept) if ([keys containsObject:app[@"id"]]) { count++; bytes += [app[@"kept"] unsignedLongLongValue]; }
    if (!keys.count) return;
    if (!count) { [self confirmDeleting:nil]; return; }
    NSString *what = count == 1 ? EL(@"files.oneApp") : [NSString stringWithFormat:EL(@"files.appCount"), (unsigned long)count];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:EL(@"files.delete.title"), what]
        message:[NSString stringWithFormat:EL(@"files.delete.allWarning"), sizeText(bytes)]
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"delete.all") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self askToDelete:keys]; }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)confirmDeleting:(NSDictionary *)app {
    NSString *key = app ? app[@"id"] : kClean;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:app ? [NSString stringWithFormat:EL(@"files.delete.title"), app[@"name"]] : EL(@"files.delete.temporary")
        message:app ? EL(@"files.delete.warning")
                    : EL(@"files.delete.left") preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [self askToDelete:@[key]];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end

// ---- decrypt.day download screen --------------------------------------------
// One report: what it says in short, then all of it.
@interface CrashReport : UIViewController
@property (nonatomic, copy) NSDictionary *crash;
@end
@implementation CrashReport
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = self.crash[@"name"];
    UITextView *view = [UITextView new];
    view.editable = NO; view.alwaysBounceVertical = YES; view.textContainerInset = UIEdgeInsetsMake(12, 8, 12, 8);
    view.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    NSData *data = [NSData dataWithContentsOfFile:self.crash[@"path"]]; NSString *frames = @"";
    NSString *cause = data ? causeOf(data, &frames) : self.crash[@"cause"];
    NSString *all = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
    view.text = [NSString stringWithFormat:@"%@\n%@\n\n%@\n\n%@\n%@\n%@", self.crash[@"process"],
        [NSDateFormatter localizedStringFromDate:self.crash[@"date"] dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterMediumStyle],
        cause, frames, EL(@"crashes.full"), all ?: EL(@"crashes.gone")];
    self.view = view;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAction target:self action:@selector(share)];
}
- (void)share {
    // A copy: what the report is handed to cannot open it where it is.
    NSString *copy = [NSTemporaryDirectory() stringByAppendingPathComponent:[self.crash[@"path"] lastPathComponent]];
    unlink(copy.fileSystemRepresentation);
    if (![NSFileManager.defaultManager copyItemAtPath:self.crash[@"path"] toPath:copy error:nil]) return;
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:copy]] applicationActivities:nil];
    share.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
    share.completionWithItemsHandler = ^(UIActivityType type, BOOL completed, NSArray *items, NSError *error) {
        if (completed || !type) unlink(copy.fileSystemRepresentation);
    };
    [self presentViewController:share animated:YES completion:nil];
}
@end

@interface CrashController : UITableViewController
@end
@implementation CrashController {
    NSArray<NSDictionary *> *_crashes;           // nil while they are read
}
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad { [super viewDidLoad]; self.title = EL(@"crashes"); }
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray *found = crashes(appList());
        dispatch_async(dispatch_get_main_queue(), ^{ self->_crashes = found; [self.tableView reloadData]; });
    });
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return MAX((NSInteger)_crashes.count, 1); }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    return EL(@"crashes.hint");
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    if (!_crashes.count) {
        content.text = _crashes ? EL(@"crashes.none") : EL(@"crashes.reading"); content.textProperties.color = UIColor.secondaryLabelColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        NSDictionary *crash = _crashes[at.row];
        content.text = crash[@"name"];
        content.secondaryText = [NSString stringWithFormat:@"%@\n%@",
            [NSDateFormatter localizedStringFromDate:crash[@"date"] dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle], crash[@"cause"]];
        content.secondaryTextProperties.color = UIColor.secondaryLabelColor; content.secondaryTextProperties.numberOfLines = 3;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    cell.contentConfiguration = content;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    if (!_crashes.count) return;
    CrashReport *page = [CrashReport new]; page.crash = _crashes[at.row];
    [self.navigationController pushViewController:page animated:YES];
}
@end

@interface DownloadVC : UIViewController
- (void)start:(NSString *)appID name:(NSString *)name;       // `name`: what the App Store calls the app
@end
@implementation DownloadVC {
    UIButton *_close;
    UIActivityIndicatorView *_spinner;
    UIImageView *_result;
    UILabel *_status;
    DecryptDayDownloader *_downloader;
    BOOL _installing;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;

    _close = [UIButton buttonWithType:UIButtonTypeSystem];
    _close.titleLabel.font = [UIFont systemFontOfSize:17];
    [_close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];

    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    _result = [UIImageView new];
    _result.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:44];

    _status = [UILabel new];
    _status.font = [UIFont systemFontOfSize:15];
    _status.textAlignment = NSTextAlignmentCenter;
    _status.numberOfLines = 0;

    for (UIView *v in @[_close, _spinner, _result, _status]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [self.view addSubview:v];
    }
    UILayoutGuide *g = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_close.topAnchor constraintEqualToAnchor:g.topAnchor constant:8],
        [_close.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:20],
        [_close.heightAnchor constraintEqualToConstant:44],
        [_spinner.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_spinner.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [_result.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_result.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [_status.topAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:40],
        [_status.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:32],
        [_status.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-32],
    ]];
}
- (void)start:(NSString *)appID name:(NSString *)name {
    if (_installing) return;
    [_downloader cancel];
    _close.hidden = NO;
    _result.image = nil;
    [_spinner startAnimating];
    [_close setTitle:EL(@"cancel") forState:UIControlStateNormal];
    _status.textColor = UIColor.secondaryLabelColor;
    _status.text = EL(@"starting");
    _downloader = [DecryptDayDownloader new];
    __weak typeof(self) weakSelf = self;
    [_downloader downloadApp:appID inHost:self.view.window progress:^(NSString *message) {
        typeof(self) me = weakSelf;
        if (me && me->_spinner.animating) me->_status.text = message;
    } completion:^(NSString *status, NSString *path, NSString *error) {
        if (error) [weakSelf finish:status failed:YES];
        else [weakSelf install:path appID:appID name:name];
    }];
}
- (void)install:(NSString *)path appID:(NSString *)appID name:(NSString *)name {
    _installing = YES;
    _close.hidden = YES;                    // iOS cannot stop an installation halfway
    UIApplication *app = UIApplication.sharedApplication;
    __block UIBackgroundTaskIdentifier task = [app beginBackgroundTaskWithExpirationHandler:^{ [app endBackgroundTask:task]; task = UIBackgroundTaskInvalid; }];
    EncoreInstallIPA(path, [appID stringByReplacingOccurrencesOfString:@"id" withString:@""], name, NO, stateFolder(), ^(NSString *message) {
        self->_status.text = message;
    }, ^(NSString *error) {
        self->_installing = NO;
        self->_close.hidden = NO;
        if (error) [self finish:error failed:YES];
        else [self returnToStore];
        if (task != UIBackgroundTaskInvalid) [app endBackgroundTask:task];
    });
}
// The App Store is still on the page the download was started from.
- (void)returnToStore {
    BOOL inFront = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    [self dismissViewControllerAnimated:!inFront completion:nil];
    if (!inFront) return;                   // the user is elsewhere by now
    openApp(@"com.apple.AppStore");
}
- (void)finish:(NSString *)status failed:(BOOL)failed {
    [_spinner stopAnimating];
    _result.image = [UIImage systemImageNamed:failed ? @"exclamationmark.triangle" : @"checkmark.circle"];
    _result.tintColor = failed ? UIColor.systemRedColor : UIColor.systemGreenColor;
    _status.textColor = UIColor.labelColor;
    _status.text = status;
    if (!failed) [_close setTitle:EL(@"done") forState:UIControlStateNormal];
}
- (void)closeTapped {
    [_downloader cancel];
    [self dismissViewControllerAnimated:YES completion:nil];
}
@end

// ---- the screen -------------------------------------------------------------

@interface UIImage (Private)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)identifier format:(int)format scale:(CGFloat)scale;
@end
// In the size of the Home Screen (2): iOS keeps what it drew, and of a size only this app asks for that can be an empty one, from while the app was replaced.
static UIImage *noIcon(void) { return [UIImage systemImageNamed:@"app.dashed"]; }
static UIImage *iconOf(NSString *identifier) {
    UIImage *icon = [UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]
        ? [UIImage _applicationIconImageForBundleIdentifier:identifier format:2 scale:UIScreen.mainScreen.scale] : nil;
    return icon ?: noIcon();
}

// ---- installed apps with a version for a newer iOS ----------------------------

static NSString *const kNewerChanged = @"EncoreNewerChanged";
static NSString *const kNewestStore = @"27.2";          // what the App Store is told (kVersion in EncoreInstaller.m): it offers nothing that needs more
static NSComparisonResult compareVersions(NSString *one, NSString *two) {
    NSArray<NSString *> *a = [one componentsSeparatedByString:@"."], *b = [two componentsSeparatedByString:@"."];
    for (NSUInteger i = 0; i < MAX(a.count, b.count); i++) {
        const NSInteger x = i < a.count ? a[i].integerValue : 0, y = i < b.count ? b[i].integerValue : 0;
        if (x != y) return x < y ? NSOrderedAscending : NSOrderedDescending;
    }
    return NSOrderedSame;
}

// Whether what is installed is the release the App Store offers. Chrome calls itself 160.8195.43 and has the full number, 160.0.8195.43, as its build:
// that one counts where it is the App Store's and the short one leaves out nothing but the 0 in it (issue 166).
static BOOL isRelease(NSDictionary *now, NSString *offered) {
    NSString *version = text(now[@"version"]);
    if (compareVersions(version, offered) == NSOrderedSame) return YES;
    NSMutableArray<NSString *> *full = [[text(now[@"build"]) componentsSeparatedByString:@"."] mutableCopy];
    if (full.count < 3 || ![full[1] isEqual:@"0"] || ![text(now[@"build"]) isEqual:offered]) return NO;
    [full removeObjectAtIndex:1];
    return [[full componentsJoinedByString:@"."] isEqual:version];
}

// The apps that were here already, as encore-patch keeps them (hereAlready in patcher/main.mm). 2: picked in the list of updates.
static NSDictionary *hereAlready(void) { return [NSDictionary dictionaryWithContentsOfFile:stateFile(@"here.plist")]; }
static BOOL picked(NSDictionary *here, NSString *identifier) { return [here[identifier] intValue] == 2; }
// Without a patch, as encore-patch notes it: an app can ask for a newer iOS than it needs, and then the iOS it asks for is no answer (Surest).
static BOOL runsHere(NSDictionary *note) {
    if (note[@"now"][@"runs"]) return [note[@"now"][@"runs"] boolValue];
    NSString *minimum = text(note[@"now"][@"minimum"]);
    return minimum.length && compareVersions(minimum, UIDevice.currentDevice.systemVersion) != NSOrderedDescending;
}

// The App Store's daemon knows which installed apps have an update, but not what they need: that is in Apple's public list of apps.
// For apps that are not patched the daemon only knows updates that run here (EncoreInstaller), so all of those are looked up in that list.
// Nothing is installed by this. The daemon is asked for a fresh list first: its own can be months old.
@interface NewerVersions : NSObject
@property (nonatomic, readonly) NSArray<NSDictionary *> *apps;      // patched ones: id, name, version, minimum, track; nil before the first answer
@property (nonatomic, readonly) NSArray<NSDictionary *> *others;    // the same for those that are not patched, most of which run here as they are
@property (nonatomic, readonly) BOOL loading;
@property (nonatomic, readonly) NSString *error;
+ (instancetype)shared;
- (void)load:(BOOL)again;
- (void)forget;                 // what was found with the switch the other way
@end
@implementation NewerVersions { NSArray<NSDictionary *> *_apps; NSDate *_when; NSObject *_run; }
// Without what was updated since: the daemon's list lags behind. Muse calls itself 21.0.0, and the App Store the same one 21.0.
- (NSArray<NSDictionary *> *)apps {
    if (!reportsNewer()) return nil;
    NSDictionary *notes = [NSDictionary dictionaryWithContentsOfFile:stateFile(@"versions.plist")]; NSArray *patched = ELPatchedApps(); NSDictionary *here = hereAlready();
    return [_apps filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *app, NSDictionary *bindings) {
        NSDictionary *now = notes[app[@"id"]][@"now"];
        return [patched containsObject:app[@"id"]] && !picked(here, app[@"id"]) && (!text(now[@"version"]).length || !isRelease(now, app[@"version"]));
    }]];
}
- (NSArray<NSDictionary *> *)others {
    if (!reportsNewer()) return nil;
    NSDictionary *notes = [NSDictionary dictionaryWithContentsOfFile:stateFile(@"versions.plist")], *here = hereAlready(); NSArray *patched = ELPatchedApps();
    return [_apps filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *app, NSDictionary *bindings) {
        return (picked(here, app[@"id"]) || ![patched containsObject:app[@"id"]]) && text(notes[app[@"id"]][@"now"][@"version"]).length && !isRelease(notes[app[@"id"]][@"now"], app[@"version"])
            && compareVersions(text(notes[app[@"id"]][@"now"][@"version"]), app[@"version"]) == NSOrderedAscending;
    }]];
}
+ (instancetype)shared { static NewerVersions *one; static dispatch_once_t once; dispatch_once(&once, ^{ one = [self new]; }); return one; }
- (void)changed { [NSNotificationCenter.defaultCenter postNotificationName:kNewerChanged object:nil]; }
- (void)end:(NSObject *)run apps:(NSArray *)apps error:(NSString *)error {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_run != run) return;
        self->_run = nil; self->_loading = NO; self->_error = error;
        if (apps) { self->_apps = apps; self->_when = NSDate.date; }
        [self changed];
    });
}
- (void)forget { _apps = nil; _when = nil; }
- (void)load:(BOOL)again {
    if (!again && (_loading || (_when && _when.timeIntervalSinceNow > -1800))) return;
    dlopen("/System/Library/PrivateFrameworks/AppStoreDaemon.framework/AppStoreDaemon", RTLD_LAZY);
    id store = [NSClassFromString(@"ASDSoftwareUpdatesStore") new]; NSObject *run = _run = [NSObject new];
    SEL reload = NSSelectorFromString(@"reloadFromServerWithCompletionBlock:"), get = NSSelectorFromString(@"getUpdatesWithCompletionBlock:");
    _loading = YES; _error = nil; [self changed];
    if (![store respondsToSelector:reload] || ![store respondsToSelector:get]) { [self end:run apps:nil error:EL(@"newer.missing")]; return; }
    ((void (*)(id, SEL, id))objc_msgSend)(store, reload, ^(const void *first, const void *second) {
        // iOS 15 hands over the updates alone: there is no error then, but whatever was in its place. Do not touch it.
        ((void (*)(id, SEL, id))objc_msgSend)(store, get, ^(NSArray *updates, const void *second) {
            NSError *error = nil;
            if (!updates && second) if (@available(iOS 16, *)) error = (__bridge NSError *)second;
            if ([updates isKindOfClass:NSArray.class]) [self lookUp:updates run:run];
            else [self end:run apps:nil error:error.localizedDescription ?: EL(@"newer.silent")];
        });
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 90 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self end:run apps:nil error:EL(@"newer.silent")]; });
}
- (void)lookUp:(NSArray *)updates run:(NSObject *)run {
    NSMutableDictionary<NSString *, NSMutableArray<NSString *> *> *byCountry = [NSMutableDictionary dictionary]; NSMutableDictionary *installed = [NSMutableDictionary dictionary];
    NSRegularExpression *country = [NSRegularExpression regularExpressionWithPattern:@"apps\\.apple\\.com/([a-z]{2})/" options:0 error:nil];
    for (id update in updates) {
        NSDictionary *raw = [update respondsToSelector:NSSelectorFromString(@"rawUpdateDictionary")] ? [update valueForKey:@"rawUpdateDictionary"] : nil;
        if (![raw isKindOfClass:NSDictionary.class]) continue;
        NSString *track = [NSString stringWithFormat:@"%@", raw[@"id"]], *identifier = text(raw[@"bundleId"]), *url = text(raw[@"url"]);
        if (track.longLongValue <= 0 || !identifier.length) continue;
        NSTextCheckingResult *m = [country firstMatchInString:url options:0 range:NSMakeRange(0, url.length)];
        NSString *code = m ? [url substringWithRange:[m rangeAtIndex:1]] : @"us";
        if (!byCountry[code]) byCountry[code] = [NSMutableArray array];
        [byCountry[code] addObject:track]; installed[track] = identifier;
    }
    // By the number of the App Store that an app is from, as iOS noted it. Without one, the App Store that most of the others are from.
    NSDictionary *notes = [NSDictionary dictionaryWithContentsOfFile:stateFile(@"versions.plist")], *names = [NSDictionary dictionaryWithContentsOfFile:stateFile(@"names.plist")];
    NSArray *patched = ELPatchedApps(); NSCountedSet *fronts = [NSCountedSet set]; NSString *usual = nil;
    for (NSString *identifier in names) { NSString *front = text(notes[identifier][@"front"]); if (front.longLongValue > 0) [fronts addObject:front]; }
    for (NSString *front in fronts) if (!usual || [fronts countForObject:front] > [fronts countForObject:usual]) usual = front;
    if (reportsNewer()) for (NSString *identifier in names) {
        NSString *track = text(notes[identifier][@"track"]), *front = text(notes[identifier][@"front"]);
        if (front.longLongValue <= 0) front = usual ?: @"us";
        // The daemon knows the updates of patched ones.
        if (track.longLongValue <= 0 || installed[track] || (!runsHere(notes[identifier]) && [patched containsObject:identifier])) continue;
        if (!byCountry[front]) byCountry[front] = [NSMutableArray array];
        [byCountry[front] addObject:track]; installed[track] = identifier;
    }
    NSMutableArray *found = [NSMutableArray array]; __block NSError *failed = nil; dispatch_group_t group = dispatch_group_create();
    NSString *system = UIDevice.currentDevice.systemVersion;
    for (NSString *code in byCountry) for (NSUInteger i = 0; i < byCountry[code].count; i += 50) {
        NSArray *some = [byCountry[code] subarrayWithRange:NSMakeRange(i, MIN(50, byCountry[code].count - i))];
        NSString *front = code.longLongValue > 0 ? code : nil, *country = front ? @"" : [@"&country=" stringByAppendingString:code];
        NSMutableURLRequest *url = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"https://itunes.apple.com/lookup?entity=software%@&id=%@", country, [some componentsJoinedByString:@","]]]];
        if (front) [url setValue:front forHTTPHeaderField:@"X-Apple-Store-Front"];
        dispatch_group_enter(group);
        [[NSURLSession.sharedSession dataTaskWithRequest:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSDictionary *answer = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            NSArray *results = [answer isKindOfClass:NSDictionary.class] && [answer[@"results"] isKindOfClass:NSArray.class] ? answer[@"results"] : nil;
            @synchronized (found) {
                if (!results) failed = error ?: [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse userInfo:nil];
                for (NSDictionary *app in results) {
                    if (![app isKindOfClass:NSDictionary.class]) continue;
                    NSString *track = [NSString stringWithFormat:@"%@", app[@"trackId"]], *minimum = text(app[@"minimumOsVersion"]);
                    if (!installed[track] || !minimum.length || compareVersions(minimum, kNewestStore) == NSOrderedDescending || compareVersions(minimum, system) != NSOrderedDescending) continue;
                    [found addObject:@{@"id": installed[track], @"track": track, @"name": text(app[@"trackName"]), @"version": text(app[@"version"]), @"minimum": minimum}];
                }
            }
            dispatch_group_leave(group);
        }] resume];
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        // Half a list would look like all of it.
        if (failed) { [self end:run apps:nil error:failed.localizedDescription]; return; }
        [self end:run apps:[found sortedArrayUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"name" ascending:YES selector:@selector(localizedCaseInsensitiveCompare:)]]] error:nil];
    });
}
@end

// What encore-patch wrote down about the versions of an app: now, before (the latest first), name, track.
static NSDictionary<NSString *, NSDictionary *> *versionNotes(void) { return [NSDictionary dictionaryWithContentsOfFile:stateFile(@"versions.plist")] ?: @{}; }
static NSString *versionName(NSDictionary *version) {
    if (!text(version[@"version"]).length) return @"?";
    return text(version[@"store"]).length ? [NSString stringWithFormat:EL(@"versions.id"), version[@"version"], version[@"store"]] : version[@"version"];
}
static NSString *dayOf(NSDate *date) { return [date isKindOfClass:NSDate.class] ? [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterNoStyle] : @""; }

// The versions that apps had before they were updated.
@interface VersionsController : UITableViewController
+ (NSArray<NSDictionary *> *)updated;
@end
@implementation VersionsController { NSArray<NSDictionary *> *_apps; }
+ (NSArray<NSDictionary *> *)updated {
    NSDictionary *notes = versionNotes(); NSMutableArray *out = [NSMutableArray array];
    for (NSString *identifier in notes) if ([notes[identifier][@"before"] count]) {
        NSMutableDictionary *app = [notes[identifier] mutableCopy]; app[@"id"] = identifier; [out addObject:app];
    }
    return [out sortedArrayUsingComparator:^(NSDictionary *a, NSDictionary *b) { return [b[@"before"][0][@"until"] compare:a[@"before"][0][@"until"]]; }];
}
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad { [super viewDidLoad]; self.title = EL(@"versions"); }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; _apps = VersionsController.updated; [self.tableView reloadData]; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return MAX((NSInteger)_apps.count, 1); }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return EL(@"versions.footer"); }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    if (!_apps.count) {
        content.text = EL(@"versions.none"); content.textProperties.color = UIColor.secondaryLabelColor; cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        NSDictionary *app = _apps[at.row], *last = app[@"before"][0];
        content.text = text(app[@"name"]); content.secondaryText = [NSString stringWithFormat:EL(@"versions.row"), last[@"version"], app[@"now"][@"version"], dayOf(last[@"until"])];
        content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        // Asked for one that is deleted, iOS draws an empty icon and keeps that for when the app is back.
        content.image = [NSDictionary dictionaryWithContentsOfFile:stateFile(@"names.plist")][app[@"id"]] ? iconOf(app[@"id"]) : noIcon();
        content.imageProperties.maximumSize = content.imageProperties.reservedLayoutSize = CGSizeMake(36, 36);
        content.imageProperties.tintColor = UIColor.tertiaryLabelColor;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    cell.contentConfiguration = content;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    if (at.row >= (NSInteger)_apps.count) return;
    NSDictionary *app = _apps[at.row];
    NSMutableString *message = [NSMutableString stringWithFormat:EL(@"versions.now"), versionName(app[@"now"])];
    for (NSDictionary *version in app[@"before"]) [message appendFormat:EL(@"versions.before"), versionName(version), dayOf(version[@"until"])];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:text(app[@"name"]) message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"versions.copy") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        UIPasteboard.generalPasteboard.string = [NSString stringWithFormat:@"%@\n%@\nApp Store ID %@\n%@", app[@"name"], app[@"id"], text(app[@"track"]), message];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"ok") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end

// The decrypted originals that encore-patch keeps in Documents/Encore-Lite/Decrypted, the newest first.
static NSArray<NSDictionary *> *decryptedExports(void) {
    NSFileManager *files = NSFileManager.defaultManager; NSMutableArray *out = [NSMutableArray array];
    for (NSString *name in [files contentsOfDirectoryAtPath:kDecryptedExports error:nil]) {
        if (![name.pathExtension isEqual:@"ipa"]) continue;
        NSString *path = [kDecryptedExports stringByAppendingPathComponent:name];
        NSDictionary *attributes = [files attributesOfItemAtPath:path error:nil];
        if (![attributes[NSFileType] isEqual:NSFileTypeRegular]) continue;
        NSDate *modified = [attributes[NSFileModificationDate] isKindOfClass:NSDate.class] ? attributes[NSFileModificationDate] : NSDate.distantPast;
        [out addObject:@{@"name": name, @"path": path, @"size": attributes[NSFileSize] ?: @0, @"modified": modified}];
    }
    return [out sortedArrayUsingComparator:^(NSDictionary *a, NSDictionary *b) { return [b[@"modified"] compare:a[@"modified"]]; }];
}

// What is saved there, with the share sheet or a swipe. Each row is a file, a tap shares it (Save to Files is in the sheet), swiping left deletes it.
@interface DecryptedController : UITableViewController
@end
@implementation DecryptedController { NSArray<NSDictionary *> *_files; }
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad { [super viewDidLoad]; self.title = EL(@"keep.files"); }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; _files = decryptedExports(); [self.tableView reloadData]; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return MAX((NSInteger)_files.count, 1); }
// As Filza and DumpDecrypter show a folder, without /private.
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return @"/var/mobile/Documents/Encore-Lite/Decrypted"; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    if (!_files.count) {
        content.text = EL(@"keep.files.empty"); content.textProperties.color = UIColor.secondaryLabelColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        NSDictionary *file = _files[at.row];
        content.text = file[@"name"]; content.secondaryText = sizeText([file[@"size"] unsignedLongLongValue]);
        content.textProperties.numberOfLines = 1; content.textProperties.lineBreakMode = NSLineBreakByTruncatingMiddle;
        content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    }
    cell.contentConfiguration = content;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    if (at.row >= (NSInteger)_files.count) return;
    UITableViewCell *cell = [table cellForRowAtIndexPath:at];
    NSURL *url = [NSURL fileURLWithPath:_files[at.row][@"path"]];
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    share.popoverPresentationController.sourceView = cell; share.popoverPresentationController.sourceRect = cell.bounds;
    [self presentViewController:share animated:YES completion:nil];
}
- (UISwipeActionsConfiguration *)tableView:(UITableView *)table trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)at {
    if (at.row >= (NSInteger)_files.count) return nil;
    NSDictionary *file = _files[at.row];
    UIContextualAction *remove = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:EL(@"delete")
        handler:^(UIContextualAction *action, UIView *view, void (^done)(BOOL)) {
            NSError *error = nil;
            if (![NSFileManager.defaultManager removeItemAtPath:file[@"path"] error:&error]) {
                done(NO);
                dispatch_async(dispatch_get_main_queue(), ^{
                    UIAlertController *alert = [UIAlertController alertControllerWithTitle:EL(@"error.operation") message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
                    [alert addAction:[UIAlertAction actionWithTitle:EL(@"ok") style:UIAlertActionStyleDefault handler:nil]];
                    [self presentViewController:alert animated:YES completion:nil];
                });
                return;
            }
            self->_files = decryptedExports(); [table reloadData]; done(YES);
        }];
    UISwipeActionsConfiguration *swipe = [UISwipeActionsConfiguration configurationWithActions:@[remove]];
    swipe.performsFirstActionWithFullSwipe = NO;
    return swipe;
}
@end

// First the patched apps, then those that run here without a patch. One of these is updated only after it was picked: encore-patch notes that, and
// EncoreInstaller lets the App Store have the newer version of it.
@interface NewerController : UITableViewController
@end
@implementation NewerController { NSDictionary *_notes, *_here; NSArray<NSDictionary *> *_apps, *_others; NSString *_waiting; }
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = EL(@"newer.row");
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(again) forControlEvents:UIControlEventValueChanged];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed) name:kNewerChanged object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed) name:UIApplicationDidBecomeActiveNotification object:nil];
    [NewerVersions.shared load:NO];
}
- (void)again { [NewerVersions.shared load:YES]; }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self changed]; }
- (void)changed { _notes = versionNotes(); _here = hereAlready(); _apps = NewerVersions.shared.apps; _others = NewerVersions.shared.others; if (!NewerVersions.shared.loading) [self.refreshControl endRefreshing]; [self.tableView reloadData]; }
- (NSArray<NSDictionary *> *)in:(NSInteger)section { return section ? _others : _apps; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return MAX((NSInteger)[self in:section].count, 1); }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section { return section ? EL(@"others.header") : EL(@"newer.header"); }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return section ? EL(@"others.footer") : NewerVersions.shared.error ?: EL(@"newer.footer"); }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration]; NSArray *apps = [self in:at.section];
    if (!apps.count) {
        content.text = !reportsNewer() ? EL(@"store.off") : NewerVersions.shared.loading ? EL(@"newer.loading") : apps ? EL(@"newer.none") : EL(@"newer.failed");
        content.textProperties.color = UIColor.secondaryLabelColor; cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        NSDictionary *app = apps[at.row];
        content.text = app[@"name"]; content.textProperties.numberOfLines = 1;
        content.secondaryText = [NSString stringWithFormat:EL(@"newer.needs"), text(_notes[app[@"id"]][@"now"][@"version"]).length ? _notes[app[@"id"]][@"now"][@"version"] : @"?", app[@"version"], app[@"minimum"]];
        content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        if ([_waiting isEqual:app[@"id"]]) content.secondaryText = EL(@"others.wait");
        else if (picked(_here, app[@"id"])) { content.secondaryText = EL(@"others.picked"); content.secondaryTextProperties.color = UIColor.systemOrangeColor; }
        content.image = iconOf(app[@"id"]);
        content.imageProperties.maximumSize = content.imageProperties.reservedLayoutSize = CGSizeMake(36, 36);
        content.imageProperties.tintColor = UIColor.tertiaryLabelColor;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    cell.contentConfiguration = content;
    return cell;
}
- (void)openStore:(NSDictionary *)app {
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:[@"itms-apps://apps.apple.com/app/id" stringByAppendingString:app[@"track"]]] options:@{} completionHandler:nil];
}
- (void)say:(NSString *)title because:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"ok") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
// Not before encore-patch has noted it: the App Store would still get the version for this iOS.
- (void)openStore:(NSDictionary *)app when:(BOOL)allowed tries:(int)left {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
        if (![self->_waiting isEqual:app[@"id"]]) return;
        const BOOL done = [ELPatchedApps() containsObject:app[@"id"]] == allowed;
        if (!done && left) { [self openStore:app when:allowed tries:left - 1]; return; }
        self->_waiting = nil; [self changed];
        if (!self.view.window) return;
        if (!done) [self say:EL(@"error.request") because:EL(@"others.busy")];
        else if (allowed) [self openStore:app];
    });
}
- (void)request:(NSString *)action for:(NSDictionary *)app {
    NSString *error = ask(app[@"id"], action);
    if (error) { [self say:EL(@"error.request") because:error]; return; }
    _waiting = app[@"id"]; [self changed];
    [self openStore:app when:![action isEqual:@"unwant"] tries:60];
}
- (void)choose:(NSDictionary *)app {
    // One that was left alone and does not run without a patch: from now on it is patched, or the App Store would bring the version for this iOS.
    const BOOL already = picked(_here, app[@"id"]), runs = runsHere(_notes[app[@"id"]]);
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:already ? EL(@"newer.ask") : EL(@"others.ask"), app[@"name"]]
        message:[NSString stringWithFormat:runs ? EL(@"others.warning") : EL(@"newer.warning"), versionName(_notes[app[@"id"]][@"now"]), app[@"version"], app[@"minimum"]] preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:already ? EL(@"newer.open") : EL(@"others.yes") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        if (already) [self openStore:app]; else [self request:runs ? @"want" : @"adapt" for:app];
    }]];
    if (already) [alert addAction:[UIAlertAction actionWithTitle:EL(@"others.undo") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self request:@"unwant" for:app]; }]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    NSArray *apps = [self in:at.section];
    if (at.row >= (NSInteger)apps.count || _waiting) return;
    NSDictionary *app = apps[at.row];
    if (at.section) { [self choose:app]; return; }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:EL(@"newer.ask"), app[@"name"]]
        message:[NSString stringWithFormat:EL(@"newer.warning"), versionName(_notes[app[@"id"]][@"now"]), app[@"version"], app[@"minimum"]] preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"newer.open") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self openStore:app];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end

typedef NS_ENUM(NSInteger, Tab) { TabApps, TabTroubleshooting, TabSettings };
enum { SectionOff, SectionFile, SectionNewer, SectionUpdateAll, SectionApps, SectionSwitch, SectionKeep, SectionDecryptDay, SectionUpdates, SectionHide, SectionFiles, SectionLogs };
static NSArray<NSNumber *> *sectionsOf(Tab tab) {
    return tab == TabApps ? @[@(SectionOff), @(SectionFile), @(SectionNewer), @(SectionUpdateAll), @(SectionApps)]
        : tab == TabSettings ? @[@(SectionSwitch), @(SectionUpdates), @(SectionHide), @(SectionKeep), @(SectionDecryptDay)] : @[@(SectionFiles), @(SectionLogs)];
}
static NSString *const kShowNative = @"ShowNativeApps";         // in this app's own settings; hidden unless it is set
static BOOL hidesNative(void) { return ![NSUserDefaults.standardUserDefaults boolForKey:kShowNative]; }

static NSString *const kClear = @"logs";    // a request without an app
// All three tabs.
@interface EncoreController : UITableViewController <UIDocumentPickerDelegate, UISearchResultsUpdating>
@property (nonatomic) Tab part;
- (void)startDecryptDownload:(NSString *)appStoreID name:(NSString *)name;
- (void)installFile:(NSURL *)file;
@end
@implementation EncoreController {
    NSArray<NSDictionary *> *_apps;             // nil until encore-patch has made a list
    NSArray<NSNumber *> *_sections;             // on screen
    NSArray<NSDictionary *> *_rows;             // those of them on screen, and in which order
    NSUInteger _hidden;                         // and how many are left out because they need no patch
    NSDictionary *_working;
    NSMutableArray<NSMutableDictionary *> *_files;           // apps from IPA files that are not in that list yet: "id", "name", "says"
    NSMutableDictionary<NSString *, NSDate *> *_asked;      // and when
    NSMutableSet<NSString *> *_stopping;        // those of them that are to be stopped
    NSMutableDictionary<NSString *, NSNumber *> *_deleting;      // and whether iOS has deleted them
    NSCache<NSString *, UIImage *> *_icons;
    UISwitch *_switch, *_updates, *_hide, *_keep, *_decryptDay;
    UISearchController *_search;
    NSMutableSet<NSString *> *_offered;         // exported files the share sheet was opened for
    DownloadVC *_download;
    NSTimer *_timer;
    BOOL _exporting;
}
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) { _asked = [NSMutableDictionary dictionary]; _icons = [NSCache new]; _offered = [NSMutableSet set]; _files = [NSMutableArray array]; _stopping = [NSMutableSet set]; _deleting = [NSMutableDictionary dictionary]; }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = _part == TabTroubleshooting ? EL(@"troubleshooting") : _part == TabSettings ? EL(@"settings") : @"Encore Lite";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    _switch = [UISwitch new];
    [_switch addTarget:self action:@selector(switched) forControlEvents:UIControlEventValueChanged];
    _decryptDay = [UISwitch new];
    [_decryptDay addTarget:self action:@selector(switchedDecryptDay) forControlEvents:UIControlEventValueChanged];
    _updates = [UISwitch new];
    [_updates addTarget:self action:@selector(switchedUpdates) forControlEvents:UIControlEventValueChanged];
    _hide = [UISwitch new];
    [_hide addTarget:self action:@selector(switchedHiding) forControlEvents:UIControlEventValueChanged];
    _keep = [UISwitch new];
    [_keep addTarget:self action:@selector(switchedKeepDecrypted) forControlEvents:UIControlEventValueChanged];
    if (_part == TabApps) {
        _search = [[UISearchController alloc] initWithSearchResultsController:nil];
        _search.searchResultsUpdater = self; _search.obscuresBackgroundDuringPresentation = NO;
        _search.searchBar.placeholder = EL(@"apps.search");
        self.navigationItem.searchController = _search; self.definesPresentationContext = YES;
    }

    UIImageView *mark = [[UIImageView alloc] initWithImage:[[UIImage imageNamed:@"mark"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
    mark.tintColor = UIColor.labelColor; mark.contentMode = UIViewContentModeScaleAspectFit;
    UILabel *version = [UILabel new];
    version.text = [NSString stringWithFormat:EL(@"version"), packageVersion()];
    version.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; version.textColor = UIColor.secondaryLabelColor;
    version.textAlignment = NSTextAlignmentCenter;
    UIView *about = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 124)];
    mark.frame = CGRectMake(0, 12, 320, 72); version.frame = CGRectMake(0, 92, 320, 20);
    mark.autoresizingMask = version.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [about addSubview:mark]; [about addSubview:version];
    self.tableView.tableHeaderView = _part == TabSettings ? about : [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, 10)];       // without one iOS leaves a larger gap

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(resume) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(pause) name:UIApplicationWillResignActiveNotification object:nil];
    [center addObserver:self selector:@selector(reload) name:kNewerChanged object:nil];
    [self resume];
}
// Another tab may have changed a setting.
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self readSettings]; [self reload];
}
- (void)readSettings { _switch.on = reportsNewer(); _updates.on = updatesByItself(); _hide.on = hidesNative(); _keep.on = ELKeepDecryptedOn(); [self showDecryptDay]; }
- (void)reload {
    _rows = [self rows];
    // One without rows would still take some room.
    NSMutableArray *sections = [NSMutableArray array];
    for (NSNumber *section in sectionsOf(_part)) if ([self rowsIn:section.integerValue]) [sections addObject:section];
    _sections = sections;
    [self.tableView reloadData];
}
- (void)updateSearchResultsForSearchController:(UISearchController *)search { [self reload]; }
- (NSString *)searched { return _search.active ? [_search.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] : @""; }
// What an alert or sheet is shown from: an open search field is presented itself.
- (UIViewController *)front {
    UIViewController *top = _search.active && !_search.beingDismissed ? _search : self.tabBarController ?: self;
    while (top.presentedViewController && !top.presentedViewController.beingDismissed) top = top.presentedViewController;
    return top;
}
- (void)resume {
    [self pause];
    _timer = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
    [self readSettings];
    if (_part == TabApps && !appList()) askForList();
    if (_switch.on && _part == TabApps) [NewerVersions.shared load:NO];
    [self refresh];
}
- (void)pause { [_timer invalidate]; _timer = nil; }

- (void)refresh {
    NSArray *apps = appList(); NSDictionary *working = workingNow();
    BOOL changed = !(apps == _apps || [apps isEqual:_apps]) || !(working == _working || [working isEqual:_working]);
    NSString *error = settle(_asked);
    if (error) changed = YES;
    if (error.length) [self tell:EL(@"error.operation") because:error];
    _apps = apps; _working = working;
    for (NSString *identifier in _stopping.allObjects) if (!_asked[identifier]) { [_stopping removeObject:identifier]; changed = YES; }
    for (NSString *identifier in _deleting.allKeys) if (_deleting[identifier].boolValue && ![self listed:identifier]) [_deleting removeObjectForKey:identifier];
    // An installed one is like the others as soon as encore-patch lists it.
    for (NSMutableDictionary *app in _files.copy) if ([app[@"installed"] boolValue] && ([self listed:app[@"id"]] || !_asked[app[@"id"]])) { [_files removeObject:app]; changed = YES; }
    if (changed) [self reload];
    [self offerExports];
}
- (void)tell:(NSString *)title because:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"ok") style:UIAlertActionStyleDefault handler:nil]];
    [[self front] presentViewController:alert animated:YES completion:nil];
}
- (void)switched {
    NSString *error = setSwitch(EL_STORE_OFF, EL_STORE_OFF_OLDER, EL_STORE_ON_ASKED, _switch.on);
    if (error) { [_switch setOn:reportsNewer() animated:YES]; [self tell:EL(@"error.setting") because:error]; }
    [NewerVersions.shared forget];
    [NewerVersions.shared load:YES];        // also when off: the App Store must not go on offering what it was given before
    [self reload];
}
- (void)showDecryptDay { _decryptDay.on = ELDecryptDayOn(); }
- (void)switchedDecryptDay {
    NSString *error = setDecryptDay(_decryptDay.on);
    if (error) { [_decryptDay setOn:ELDecryptDayOn() animated:YES]; [self tell:EL(@"error.setting") because:error]; }
    [self reload];
}
// From the App Store's GET* button (openURL below).
- (void)startDecryptDownload:(NSString *)input name:(NSString *)name {
    NSString *s = [input stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"id([0-9]{6,})" options:0 error:nil];
    NSTextCheckingResult *m = [re firstMatchInString:s options:0 range:NSMakeRange(0, s.length)];
    NSString *appID = m ? [s substringWithRange:[m rangeAtIndex:1]] : s;
    if (![appID hasPrefix:@"id"]) appID = [@"id" stringByAppendingString:appID];
    if (appID.length < 4 || ![appID hasPrefix:@"id"]) return;
    if (_download.presentingViewController) { [_download start:appID name:name]; return; }
    DownloadVC *download = _download = [DownloadVC new];
    download.modalPresentationStyle = UIModalPresentationFullScreen;
    void (^present)(void) = ^{ [[self front] presentViewController:download animated:YES completion:^{ [download start:appID name:name]; }]; };
    if (self.presentedViewController) [self dismissViewControllerAnimated:NO completion:present];
    else present();
}
// ---- from a file: it is in the list from the start, and what is being done with it is said there
- (NSDictionary *)listed:(NSString *)identifier {
    for (NSDictionary *app in _apps) if ([app[@"id"] isEqual:identifier]) return app;
    return nil;
}
// What is being done comes first, then what has to be done.
- (NSInteger)rank:(NSDictionary *)app {
    NSString *identifier = app[@"id"], *state = text(app[@"state"]);
    if ([self fileOf:identifier] || [_working[@"id"] isEqual:identifier]) return 0;
    if (_asked[identifier]) return 1;
    return [@[@"failed", @"outdated", @"waiting", @"changed"] containsObject:state] ? 2 : 3;
}
- (NSArray<NSDictionary *> *)rows {
    NSMutableArray<NSDictionary *> *found = [NSMutableArray array];
    for (NSDictionary *app in _files) if (![self listed:app[@"id"]]) [found addObject:app];
    [found addObjectsFromArray:_apps ?: @[]];
    NSString *searched = [self searched]; const BOOL hides = hidesNative(); _hidden = 0;
    NSMutableArray<NSMutableArray *> *ranks = [NSMutableArray array];
    for (int i = 0; i < 4; i++) [ranks addObject:[NSMutableArray array]];
    for (NSDictionary *app in found) {
        const NSInteger rank = [self rank:app];
        if (_deleting[app[@"id"]].boolValue) continue;
        if (hides && rank > 1 && [text(app[@"state"]) isEqual:@"runs"]) { _hidden++; continue; }
        if (searched.length && [text(app[@"name"]) rangeOfString:searched options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location == NSNotFound) continue;
        [ranks[rank] addObject:app];
    }
    NSMutableArray<NSDictionary *> *rows = [NSMutableArray array];
    for (NSArray *rank in ranks) [rows addObjectsFromArray:rank];
    return rows;
}
- (NSDictionary *)fileOf:(NSString *)identifier {
    for (NSDictionary *app in _files) if ([app[@"id"] isEqual:identifier]) return app;
    return nil;
}
- (void)chooseFile {
    UTType *ipa = [UTType typeWithFilenameExtension:@"ipa"];
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:ipa ? @[ipa] : @[UTTypeData]];
    picker.delegate = self;
    [[self front] presentViewController:picker animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls { if (urls.firstObject) [self installFile:urls.firstObject]; }
- (void)drop:(NSMutableDictionary *)app because:(NSString *)error {
    [_files removeObject:app];
    [self reload];
    if (error) [self tell:[NSString stringWithFormat:EL(@"import.failed"), app[@"name"]] because:error];
}
// The file is copied first: iOS's installer cannot read it where it is, and the copy is deleted after.
- (void)installFile:(NSURL *)file {
    _search.active = NO;            // its row has to be there
    NSMutableDictionary *app = [@{@"id": NSUUID.UUID.UUIDString, @"name": file.lastPathComponent.stringByDeletingPathExtension ?: @"IPA", @"says": EL(@"import.read"), @"reading": @YES} mutableCopy];
    NSFileCoordinator *coordinator = app[@"coordinator"] = [NSFileCoordinator new];
    [_files insertObject:app atIndex:0];
    [self reload];
    [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:[_sections indexOfObject:@(SectionApps)]] atScrollPosition:UITableViewScrollPositionTop animated:YES];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *const folder = @"/private/var/tmp/encore-downloads", *copy = [folder stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingString:@".ipa"]];
        NSFileManager *fm = NSFileManager.defaultManager;
        [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
        const BOOL scoped = [file startAccessingSecurityScopedResource];
        NSError *failed = nil; __block NSError *notCopied = nil; __block BOOL copied = NO;
        // Also waits for a file that is still in iCloud.
        [coordinator coordinateReadingItemAtURL:file options:NSFileCoordinatorReadingWithoutChanges error:&failed byAccessor:^(NSURL *readable) {
            NSError *error = nil;
            copied = [fm copyItemAtPath:readable.path toPath:copy error:&error]; notCopied = error;
        }];
        if (scoped) [file stopAccessingSecurityScopedResource];
        // What another app handed over is a copy already, and nobody else deletes it.
        if ([file.URLByDeletingLastPathComponent.path.stringByResolvingSymlinksInPath isEqual:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/Inbox"].stringByResolvingSymlinksInPath]) [fm removeItemAtURL:file error:nil];
        NSString *error = nil; NSDictionary *found = nil;
        if (!copied) error = [NSString stringWithFormat:EL(@"import.copy"), (failed ?: notCopied).localizedDescription ?: EL(@"install.unknown")];
        else found = EncoreReadIPA(copy, &error);
        if (!found) [fm removeItemAtPath:copy error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            [app removeObjectsForKeys:@[@"reading", @"coordinator"]];
            if (app[@"stopped"]) { [fm removeItemAtPath:copy error:nil]; return; }
            if (!found) { [self drop:app because:error]; return; }
            if ([self fileOf:found[@"id"]]) { [fm removeItemAtPath:copy error:nil]; [self drop:app because:EL(@"import.twice")]; return; }
            app[@"id"] = found[@"id"]; app[@"name"] = found[@"name"];
            [self confirm:app from:copy found:found];
        });
    });
}
- (void)confirm:(NSMutableDictionary *)app from:(NSString *)copy found:(NSDictionary<NSString *, NSString *> *)found {
    app[@"says"] = EL(@"import.waits");
    if (found[@"installed"]) [_icons setObject:iconOf(found[@"id"]) forKey:found[@"id"]];        // while it is still there
    [self reload];
    NSString *title, *message, *go;
    if (found[@"installed"]) {          // it would take the place of an app with data
        title = [NSString stringWithFormat:EL(@"import.ask"), found[@"name"]]; go = EL(@"import.replace");
        message = [NSString stringWithFormat:EL(@"import.replaces"), found[@"installed"], found[@"version"]];
    } else {
        title = [NSString stringWithFormat:EL(@"import.new"), found[@"name"]]; go = EL(@"import.install");
        message = [NSString stringWithFormat:EL(@"import.about"), found[@"version"], found[@"minimum"].length ? found[@"minimum"] : @"?"];
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:go style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self install:app from:copy found:found]; }]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        [NSFileManager.defaultManager removeItemAtPath:copy error:nil];
        [self drop:app because:nil];
    }]];
    [[self front] presentViewController:alert animated:YES completion:nil];
}
- (void)install:(NSMutableDictionary *)app from:(NSString *)copy found:(NSDictionary<NSString *, NSString *> *)found {
    UIApplication *me = UIApplication.sharedApplication;
    __block UIBackgroundTaskIdentifier task = [me beginBackgroundTaskWithExpirationHandler:^{ [me endBackgroundTask:task]; task = UIBackgroundTaskInvalid; }];
    app[@"says"] = EL(@"install.start");
    [self reload];
    EncoreInstallIPA(copy, found[@"item"], found[@"item"] ? found[@"name"] : nil, YES, stateFolder(), ^(NSString *message) {
        app[@"says"] = message;
        [self reload];
    }, ^(NSString *error) {
        // Asked for, it comes before patched apps that wait for an update, and also if it was left alone until now.
        if (!error) error = ask(app[@"id"], @"adapt");
        if (error) [self drop:app because:error];
        else {
            self->_asked[app[@"id"]] = NSDate.date; app[@"installed"] = @YES;
            [self->_icons removeObjectForKey:app[@"id"]];
            [self refresh]; [self reload];
        }
        if (task != UIBackgroundTaskInvalid) [me endBackgroundTask:task];
    });
}
- (void)switchedHiding { [NSUserDefaults.standardUserDefaults setBool:!_hide.on forKey:kShowNative]; }
- (void)switchedUpdates {
    NSString *error = setSwitch(EL_PATCHES_MANUAL, EL_PATCHES_MANUAL_OLDER, EL_PATCHES_AUTO_ASKED, _updates.on);
    if (error) { [_updates setOn:updatesByItself() animated:YES]; [self tell:EL(@"error.setting") because:error]; }
    [self reload];
}
- (void)switchedKeepDecrypted {
    NSString *error = setSwitchOn(kKeepDecryptedFile, _keep.on);
    if (error) { [_keep setOn:ELKeepDecryptedOn() animated:YES]; [self tell:EL(@"error.setting") because:error]; }
    [self reload];
}

// What a row says about an app.
- (NSString *)describe:(NSDictionary *)app color:(UIColor **)color {
    NSString *identifier = app[@"id"], *state = text(app[@"state"]);
    *color = UIColor.secondaryLabelColor;
    NSDictionary *file = [self fileOf:identifier];
    if (_deleting[identifier]) return EL(@"delete.now");
    if ([_stopping containsObject:identifier]) return [_working[@"id"] isEqual:identifier] ? EL(@"stop.now") : EL(@"stop.queued");
    if (file && ![file[@"installed"] boolValue]) return file[@"says"];
    if ([_working[@"id"] isEqual:identifier]) {
        NSString *step = text(_working[@"step"]);
        if ([step isEqual:@"Updating"]) return EL(@"step.updating");
        if ([step isEqual:@"Preparing"]) return EL(@"step.preparing");
        if ([step isEqual:@"Checking"]) return EL(@"step.checking");
        if ([step isEqual:@"Signing"]) return EL(@"step.signing");
        if ([step isEqual:@"Installing"]) return EL(@"step.installing");
        if ([step isEqual:@"Exporting"]) return EL(@"step.exporting");
        if ([step isEqual:@"Patching"]) return EL(@"step.patching");
        if ([step isEqual:@"Decrypting"]) return EL(@"step.decrypting");
        if ([step isEqual:@"Restoring"]) return EL(@"step.restoring");
        return [step stringByAppendingString:@"…"];
    }
    if (_asked[identifier]) return _working ? EL(@"status.busy") : _asked[identifier].timeIntervalSinceNow > -30 ? EL(@"starting") : EL(@"status.service");
    if ([state isEqual:@"patched"]) { *color = UIColor.systemGreenColor; return EL(@"status.patched"); }
    if ([state isEqual:@"outdated"]) {
        const BOOL failed = app[@"reason"] != nil;
        *color = failed ? UIColor.systemRedColor : UIColor.systemOrangeColor;
        return failed ? EL(@"status.updateFailed") : _updates.on && ![app[@"left"] boolValue] ? EL(@"status.updateWaiting") : EL(@"status.updateAvailable");
    }
    if ([state isEqual:@"failed"]) { *color = UIColor.systemRedColor; return [NSString stringWithFormat:EL(@"status.failed"), ELReason(text(app[@"reason"]))]; }
    if ([state isEqual:@"changed"]) { *color = UIColor.systemOrangeColor; return EL(@"status.changed"); }
    return @{@"waiting": EL(@"status.waiting"), @"restored": EL(@"status.restored"), @"elsewhere": EL(@"status.elsewhere"), @"runs": EL(@"status.runs")}[state] ?: EL(@"status.unreadable");
}
- (NSInteger)kind:(NSInteger)section { return _sections[section].integerValue; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _sections.count; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)index { return [self rowsIn:[self kind:index]]; }
- (NSInteger)rowsIn:(NSInteger)section {
    if (_search.active && section != SectionApps) return 0;
    switch (section) {
        case SectionOff: return !_switch.on;
        case SectionUpdateAll: return !_updates.on && [self updatable].count;
        case SectionNewer: return _switch.on;
        case SectionApps: return MAX((NSInteger)_rows.count, 1);
        case SectionKeep: return 2;
        case SectionDecryptDay: return hasDecryptDay();
        case SectionFiles: return 2;
        case SectionLogs: return 4;
        default: return 1;
    }
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)index {
    const NSInteger section = [self kind:index];
    // Above the button that is for the list, if there is one.
    if (section == SectionUpdateAll || (section == SectionApps && ![_sections containsObject:@(SectionUpdateAll)])) return _search.active ? nil : EL(@"apps");
    return section == SectionFiles ? EL(@"files") : section == SectionLogs ? EL(@"logs") : nil;
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)index {
    const NSInteger section = [self kind:index];
    if (section == SectionLogs) return EL(@"logs.hint");
    if (section == SectionNewer) return EL(@"newer.hint");
    if (section == SectionFiles || section == SectionUpdateAll) return nil;
    if (section == SectionOff) return EL(@"store.off.hint");
    if (section == SectionFile) return EL(@"import.hint");
    if (section == SectionHide) return EL(@"native.hint");
    if (section == SectionApps) {
        NSString *hint = _rows.count && !_search.active ? EL(@"apps.hint") : @"";
        if (_hidden && !_search.active) hint = [NSString stringWithFormat:@"%@%@%@", hint, hint.length ? @"\n" : @"", _hidden == 1 ? EL(@"native.one") : [NSString stringWithFormat:EL(@"native.many"), (unsigned long)_hidden]];
        return hint.length ? hint : nil;
    }
    if (section == SectionDecryptDay) return _decryptDay.on ? EL(@"store.downloads.on") : EL(@"store.downloads.off");
    if (section == SectionKeep) return _keep.on ? EL(@"keep.decrypted.on") : EL(@"keep.decrypted.off");
    if (section == SectionUpdates) return _updates.on ? EL(@"updates.on")
        : EL(@"updates.off");
    return _switch.on ? EL(@"store.enabled")
        : [NSString stringWithFormat:EL(@"store.disabled"), UIDevice.currentDevice.systemVersion];
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    const NSInteger kind = [self kind:at.section];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    if (kind == SectionSwitch) {
        content.text = EL(@"store.compatibility");
        cell.accessoryView = _switch;
    } else if (kind == SectionOff) {
        content.text = EL(@"store.off");
        content.image = [UIImage systemImageNamed:@"exclamationmark.triangle.fill"]; content.imageProperties.tintColor = UIColor.systemOrangeColor;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionHide) {
        content.text = EL(@"native");
        cell.accessoryView = _hide;
    } else if (kind == SectionDecryptDay) {
        content.text = EL(@"store.downloads");
        cell.accessoryView = _decryptDay;
    } else if (kind == SectionKeep && at.row == 1) {
        content = [UIListContentConfiguration valueCellConfiguration];
        content.text = EL(@"keep.files"); content.secondaryText = [NSString stringWithFormat:@"%lu", (unsigned long)decryptedExports().count];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionKeep) {
        content.text = EL(@"keep.decrypted");
        cell.accessoryView = _keep;
    } else if (kind == SectionFile) {
        content.text = EL(@"import");
        content.textProperties.numberOfLines = 1; content.textProperties.adjustsFontSizeToFitWidth = YES; content.textProperties.minimumScaleFactor = 0.7;
        content.textProperties.color = self.view.tintColor;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionUpdateAll) {
        content.text = [NSString stringWithFormat:EL(@"updates.all.count"), (unsigned long)[self updatable].count];
        content.textProperties.color = self.view.tintColor;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionUpdates) {
        content.text = EL(@"updates");
        cell.accessoryView = _updates;
    } else if (kind == SectionFiles && at.row == 1) {
        content = [UIListContentConfiguration valueCellConfiguration];
        content.text = EL(@"versions"); content.secondaryText = [NSString stringWithFormat:@"%lu", (unsigned long)VersionsController.updated.count];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionNewer) {
        NewerVersions *newer = NewerVersions.shared;
        content = [UIListContentConfiguration valueCellConfiguration];
        content.text = EL(@"newer.row"); content.secondaryText = newer.apps ? [NSString stringWithFormat:@"%lu", (unsigned long)(newer.apps.count + newer.others.count)] : newer.loading ? EL(@"newer.loading") : nil;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionFiles) {
        unsigned long long all = 0; for (NSDictionary *app in _apps) all += [app[@"kept"] unsignedLongLongValue];
        content = [UIListContentConfiguration valueCellConfiguration];
        content.text = EL(@"files.stored"); content.secondaryText = all ? sizeText(all) : nil;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionLogs && at.row == 0) {
        content.text = EL(@"logs.live");
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionLogs && at.row == 1) {
        content.text = EL(@"crashes");
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionLogs && at.row == 3) {
        content.text = _asked[kClear] ? EL(@"logs.clearing") : EL(@"logs.clear");
        content.textProperties.color = _asked[kClear] ? UIColor.secondaryLabelColor : UIColor.systemRedColor;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (kind == SectionLogs) {
        content.text = _exporting ? EL(@"logs.collecting") : EL(@"logs.export");
        content.textProperties.color = _exporting ? UIColor.secondaryLabelColor : self.view.tintColor;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (!_rows.count) {
        content.text = [self searched].length ? EL(@"apps.notFound") : _apps ? EL(@"apps.empty") : EL(@"apps.searching");
        content.textProperties.color = UIColor.secondaryLabelColor;
    } else {
        NSDictionary *app = _rows[at.row]; NSString *identifier = app[@"id"]; UIColor *color;
        content.text = app[@"name"];
        content.secondaryText = [self describe:app color:&color];
        content.secondaryTextProperties.color = color; content.secondaryTextProperties.numberOfLines = 2;
        UIImage *icon = [_icons objectForKey:identifier];
        if (!icon && ![self fileOf:identifier]) [_icons setObject:(icon = iconOf(identifier)) forKey:identifier];
        content.image = icon ?: noIcon();
        content.imageProperties.maximumSize = content.imageProperties.reservedLayoutSize = CGSizeMake(36, 36);
        content.imageProperties.tintColor = UIColor.tertiaryLabelColor;
        if ([_working[@"id"] isEqual:identifier] || _asked[identifier] || [self fileOf:identifier]) {
            UIActivityIndicatorView *busy = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
            [busy startAnimating]; cell.accessoryView = busy;
        } else cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    }
    cell.contentConfiguration = content;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    UITableViewCell *cell = [table cellForRowAtIndexPath:at];
    const NSInteger kind = [self kind:at.section];
    if (kind == SectionLogs && at.row == 0) [self.navigationController pushViewController:[LogController new] animated:YES];
    if (kind == SectionNewer) [self.navigationController pushViewController:[NewerController new] animated:YES];
    if (kind == SectionFile) [self chooseFile];
    if (kind == SectionOff) self.tabBarController.selectedIndex = TabSettings;
    if (kind == SectionFiles) [self.navigationController pushViewController:at.row == 1 ? [VersionsController new] : [StoredController new] animated:YES];
    if (kind == SectionKeep && at.row == 1) [self.navigationController pushViewController:[DecryptedController new] animated:YES];
    if (kind == SectionLogs && at.row == 1) [self.navigationController pushViewController:[CrashController new] animated:YES];
    if (kind == SectionLogs && at.row == 2 && !_exporting) [self exportFrom:cell];
    if (kind == SectionLogs && at.row == 3 && !_asked[kClear]) [self confirmClearing];
    if (kind == SectionUpdateAll && [self updatable].count) [self confirmUpdatingAll];
    if (kind == SectionApps && (NSUInteger)at.row < _rows.count) {
        NSDictionary *app = _rows[at.row];
        [self choose:app from:cell];
    }
}

// The apps with an older patch that have not been asked about yet, one whose update failed among them.
- (NSArray<NSString *> *)updatable {
    NSMutableArray<NSString *> *found = [NSMutableArray array];
    for (NSDictionary *app in _apps) {
        NSString *identifier = app[@"id"];
        if ([text(app[@"state"]) isEqual:@"outdated"] && !_asked[identifier] && !_deleting[identifier] && ![_working[@"id"] isEqual:identifier]) [found addObject:identifier];
    }
    return found;
}
- (void)confirmUpdatingAll {
    const NSUInteger count = [self updatable].count;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:EL(@"updates.all.title")
        message:count == 1 ? EL(@"updates.all.one")
            : [NSString stringWithFormat:EL(@"updates.all.many"), (unsigned long)count]
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"updates.all.confirm") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self updateAll]; }]];
    [[self front] presentViewController:alert animated:YES completion:nil];
}
// encore-patch takes the requests one after the other.
- (void)updateAll {
    for (NSString *identifier in [self updatable]) {
        NSDate *now = NSDate.date;
        NSString *error = ask(identifier, @"adapt");
        if (error) { [self tell:EL(@"error.request") because:error]; break; }
        _asked[identifier] = now;
    }
    [self reload];
}

- (void)choose:(NSDictionary *)app from:(UIView *)cell {
    NSString *identifier = app[@"id"], *state = text(app[@"state"]); UIColor *color;
    if (_deleting[identifier] || [_stopping containsObject:identifier]) return;
    if ([self fileOf:identifier] || [_working[@"id"] isEqual:identifier] || _asked[identifier]) { [self chooseStopping:app from:cell]; return; }
    NSMutableString *message = [NSMutableString stringWithFormat:EL(@"apps.version"), text(app[@"version"]), text(app[@"minimum"]), [self describe:app color:&color]];
    if ([app[@"date"] isKindOfClass:NSDate.class])
        [message appendFormat:EL(@"apps.lastPatch"), [NSDateFormatter localizedStringFromDate:app[@"date"] dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle]];
    NSDictionary *last = [versionNotes()[identifier][@"before"] firstObject];
    if (last) [message appendFormat:EL(@"versions.before"), versionName(last), dayOf(last[@"until"])];
    if ([state isEqual:@"outdated"]) {
        if (app[@"reason"]) [message appendFormat:@"\n%@", ELReason(text(app[@"reason"]))];
        [message appendString:EL(@"apps.oldPatch")];
    }
    if (app[@"reason"] && [app[@"tries"] intValue] < 3 && (_updates.on || [state isEqual:@"failed"])) [message appendString:EL(@"apps.retry")];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:app[@"name"] message:message preferredStyle:UIAlertControllerStyleActionSheet];
    if ([@[@"patched", @"outdated", @"runs"] containsObject:state])
        [sheet addAction:[UIAlertAction actionWithTitle:EL(@"apps.open") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { openApp(identifier); }]];
    if ([@[@"waiting", @"restored", @"failed"] containsObject:state])
        [sheet addAction:[UIAlertAction actionWithTitle:EL(@"apps.patch") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self ask:identifier to:@"adapt"]; }]];
    if ([state isEqual:@"runs"])
        [sheet addAction:[UIAlertAction actionWithTitle:EL(@"apps.patchAnyway") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self ask:identifier to:@"adapt"]; }]];
    if ([state isEqual:@"patched"] && [app[@"libraries"] boolValue])         // not on rootful: all apps share the package's
        [sheet addAction:[UIAlertAction actionWithTitle:EL(@"apps.libraries") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self ask:identifier to:@"libraries"]; }]];
    if ([state isEqual:@"outdated"])
        [sheet addAction:[UIAlertAction actionWithTitle:EL(@"apps.update") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self ask:identifier to:@"adapt"]; }]];
    if ([app[@"restorable"] boolValue])
        [sheet addAction:[UIAlertAction actionWithTitle:EL(@"apps.restore") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self confirmRestoring:app]; }]];
    if ([@[@"patched", @"outdated", @"waiting", @"restored", @"failed"] containsObject:state])
        [sheet addAction:[UIAlertAction actionWithTitle:EL(@"export") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self confirmExporting:app]; }]];
    NSString *exported = [self exportedFile:identifier];
    if (exported) [sheet addAction:[UIAlertAction actionWithTitle:EL(@"export.share") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self shareExport:exported]; }]];
    // For an app that runs without Encore Lite: nothing to put back, only not to patch it.
    if ([@[@"waiting", @"failed"] containsObject:state])
        [sheet addAction:[UIAlertAction actionWithTitle:EL(@"apps.skip") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self ask:identifier to:@"leave"]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"delete.app") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self confirmDeleting:app]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = cell; sheet.popoverPresentationController.sourceRect = cell.bounds;
    [[self front] presentViewController:sheet animated:YES completion:nil];
}
// One that something is being done with, or that waits for its turn.
- (void)chooseStopping:(NSDictionary *)app from:(UIView *)cell {
    NSString *identifier = app[@"id"]; UIColor *color;
    NSMutableDictionary *file = (NSMutableDictionary *)[self fileOf:identifier];
    const BOOL reading = [file[@"reading"] boolValue], arriving = file && ![file[@"installed"] boolValue], working = [_working[@"id"] isEqual:identifier];
    const BOOL can = arriving ? reading : !working || [_working[@"stoppable"] boolValue];
    NSString *what = !can ? arriving ? EL(@"stop.installing") : EL(@"stop.late") : arriving || !working ? nil : [_working[@"keeps"] boolValue] ? EL(@"stop.keeps") : EL(@"stop.leaves");
    NSString *now = [self describe:app color:&color];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:app[@"name"] message:what ? [NSString stringWithFormat:@"%@\n%@", now, what] : now
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    if (can) [sheet addAction:[UIAlertAction actionWithTitle:EL(@"stop") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        if (!arriving) { [self stop:identifier]; return; }
        if (![file[@"reading"] boolValue]) return;          // it went on meanwhile, and asks by itself
        file[@"stopped"] = @YES; [(NSFileCoordinator *)file[@"coordinator"] cancel];
        [self drop:file because:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = cell; sheet.popoverPresentationController.sourceRect = cell.bounds;
    [[self front] presentViewController:sheet animated:YES completion:nil];
}
- (void)stop:(NSString *)identifier {
    [self refresh];
    const BOOL working = [_working[@"id"] isEqual:identifier];
    if (!working && !_asked[identifier]) return;            // finished meanwhile
    // One that would not be patched by itself needs no answer: the request is taken back, unless encore-patch has it already.
    NSString *state = text([self listed:identifier][@"state"]);
    const BOOL byItself = [state isEqual:@"outdated"] ? _updates.on : ![@[@"runs", @"restored", @"patched"] containsObject:state];
    if (!working && !byItself && !unlink([kChoices stringByAppendingPathComponent:identifier].fileSystemRepresentation)) {
        [_asked removeObjectForKey:identifier]; [self reload];
        return;
    }
    [self ask:identifier to:@"stop"];
    if (_asked[identifier]) [_stopping addObject:identifier];
    [self reload];
}
- (void)confirmDeleting:(NSDictionary *)app {
    NSString *identifier = app[@"id"];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:EL(@"delete.title"), app[@"name"]]
        message:EL(@"delete.warning") preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [self refresh];
        if ([self->_working[@"id"] isEqual:identifier]) { [self tell:[NSString stringWithFormat:EL(@"delete.failed"), app[@"name"]] because:EL(@"delete.busy")]; return; }
        self->_deleting[identifier] = @NO;
        [self reload];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSString *error = EncoreUninstall(identifier);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (error) { [self->_deleting removeObjectForKey:identifier]; [self tell:[NSString stringWithFormat:EL(@"delete.failed"), app[@"name"]] because:error]; }
                else { self->_deleting[identifier] = @YES; [self->_icons removeObjectForKey:identifier]; askForList(); }
                [self reload];
            });
        });
    }]];
    [[self front] presentViewController:alert animated:YES completion:nil];
}
- (void)confirmRestoring:(NSDictionary *)app {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:EL(@"restore.title"), app[@"name"]]
        message:EL(@"restore.warning") preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"restore") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self ask:app[@"id"] to:@"leave"]; }]];
    [[self front] presentViewController:alert animated:YES completion:nil];
}
- (void)confirmExporting:(NSDictionary *)app {
    // The libraries of iOS 17 are for one version of it.
    NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion; const ELSystem *here = ELSystemHere();
    NSString *where = here && here->byMinor ? [NSString stringWithFormat:EL(@"export.same"), [NSString stringWithFormat:@"%ld.%ld", (long)v.majorVersion, (long)v.minorVersion]]
        : [NSString stringWithFormat:EL(@"export.later"), ELSystemName()];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:EL(@"export.title"), app[@"name"]]
        message:[NSString stringWithFormat:EL(@"export.hint"), where] preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"export.confirm") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self ask:app[@"id"] to:@"export"]; }]];
    [[self front] presentViewController:alert animated:YES completion:nil];
}
// What encore-patch made for this app, if it is still there. It removes such files after a day.
- (NSString *)exportedFile:(NSString *)identifier {
    NSDictionary *result = [NSDictionary dictionaryWithContentsOfFile:stateFile(@"result.plist")][identifier];
    NSString *file = [result isKindOfClass:NSDictionary.class] && [result[@"action"] isEqual:@"export"] ? text(result[@"file"]) : @"";
    return [file.stringByDeletingLastPathComponent isEqual:kPatchedExports] && !access(file.fileSystemRepresentation, R_OK) ? file : nil;
}
// The share sheet is opened by itself only once for a file: what is kept for a day stays shareable from the app's menu.
- (BOOL)wasOffered:(NSString *)file {
    return [[NSUserDefaults.standardUserDefaults arrayForKey:kOfferedKey] containsObject:file];
}
- (void)markOffered:(NSString *)file {
    if (!file.length || [self wasOffered:file]) return;
    NSFileManager *files = NSFileManager.defaultManager;
    NSMutableArray *shown = [NSMutableArray arrayWithArray:[NSUserDefaults.standardUserDefaults arrayForKey:kOfferedKey] ?: @[]];
    [shown filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id object, NSDictionary *bindings) { return [files fileExistsAtPath:object]; }]];
    [shown addObject:file];
    if (shown.count > 32) [shown removeObjectsInRange:NSMakeRange(0, shown.count - 32)];
    [NSUserDefaults.standardUserDefaults setObject:shown forKey:kOfferedKey];
}
- (void)forgetOffered:(NSString *)file {
    NSArray *shown = [NSUserDefaults.standardUserDefaults arrayForKey:kOfferedKey];
    if (![shown containsObject:file]) return;
    NSMutableArray *left = [shown mutableCopy]; [left removeObject:file];
    [NSUserDefaults.standardUserDefaults setObject:left forKey:kOfferedKey];
}
- (void)offerExports {
    if (_part != TabApps || !self.view.window || self.presentedViewController || self.tabBarController.presentedViewController) return;
    for (NSString *identifier in [NSDictionary dictionaryWithContentsOfFile:stateFile(@"result.plist")]) {
        NSString *file = [self exportedFile:identifier];
        if (!file || [_offered containsObject:file] || [self wasOffered:file] || _asked[identifier]) continue;
        [self shareExport:file];
        return;
    }
}
- (void)shareExport:(NSString *)file {
    [_offered addObject:file]; [self markOffered:file];
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:file]] applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.view;
    share.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    // The file stays where it is for a day (removeOldIPAs); the user may want to share it again.
    [[self front] presentViewController:share animated:YES completion:nil];
}
- (void)ask:(NSString *)identifier to:(NSString *)action {
    if ([action isEqual:@"export"]) {
        NSString *old = [self exportedFile:identifier];
        if (old) { unlink(old.fileSystemRepresentation); [_offered removeObject:old]; [self forgetOffered:old]; }
    }
    NSDate *now = NSDate.date;
    NSString *error = ask(identifier, action);
    if (error) { [self tell:EL(@"error.request") because:error]; return; }
    _asked[identifier] = now;
    [self reload];
}
- (void)confirmClearing {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:EL(@"logs.clear.title")
        message:[EL(@"logs.clear.warning") stringByAppendingString:_working ? EL(@"logs.clear.wait") : @""]
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:EL(@"logs.clear.confirm") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self ask:kClear to:@"clear-logs"]; }]];
    [[self front] presentViewController:alert animated:YES completion:nil];
}
- (void)exportFrom:(UIView *)cell {
    _exporting = YES; [self reload];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSURL *url = exportLogs();
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_exporting = NO; [self reload];
            if (!url) { [self tell:EL(@"logs.export.error") because:nil]; return; }
            UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
            share.popoverPresentationController.sourceView = self.view;
            share.popoverPresentationController.sourceRect = [self.view convertRect:cell.bounds fromView:cell];
            share.completionWithItemsHandler = ^(UIActivityType type, BOOL completed, NSArray *items, NSError *error) {
                if (completed || !type) removeZips();       // not when one of several ways was cancelled: the sheet is still there
            };
            [[self front] presentViewController:share animated:YES completion:nil];
        });
    });
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    NSArray *names = @[EL(@"tab.apps"), EL(@"troubleshooting"), EL(@"settings")], *images = @[@"square.grid.2x2", @"wrench.and.screwdriver", @"gearshape"];
    NSMutableArray<UIViewController *> *pages = [NSMutableArray array];
    for (Tab tab = TabApps; tab <= TabSettings; tab++) {
        EncoreController *page = [EncoreController new]; page.part = tab;
        [pages addObject:[[UINavigationController alloc] initWithRootViewController:page]];
        pages[tab].tabBarItem = [[UITabBarItem alloc] initWithTitle:names[tab] image:[UIImage systemImageNamed:images[tab]] tag:tab];
    }
    UITabBarController *tabs = [UITabBarController new]; tabs.viewControllers = pages;
    self.window.rootViewController = tabs;
    [self.window makeKeyAndVisible];
    removeZips();                           // of an export that was cut off
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ removeOldIPAs(); });
    // Not here: the answer comes from another process. What was asked for before it did not get through, so ask again.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        if (allowNetwork() && reportsNewer()) dispatch_async(dispatch_get_main_queue(), ^{ [NewerVersions.shared load:YES]; });
    });
    // encore-patch sends them in this app's name.
    [UNUserNotificationCenter.currentNotificationCenter requestAuthorizationWithOptions:UNAuthorizationOptionAlert completionHandler:^(BOOL granted, NSError *error) {}];
    return YES;                             // UIKit calls application:openURL:options: after this for a launch by URL too
}
- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey,id> *)options {
    if (url.isFileURL) {
        EncoreController *home = [self home];
        dispatch_async(dispatch_get_main_queue(), ^{ [home installFile:url]; });
        return YES;
    }
    if (hasDecryptDay() && [url.scheme.lowercaseString isEqualToString:@"encorelite"] && [url.host.lowercaseString isEqualToString:@"decrypt"]) {
        NSURLComponents *comp = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
        NSString *value = nil, *name = nil;
        for (NSURLQueryItem *item in comp.queryItems) {
            if ([item.name isEqualToString:@"id"] || [item.name isEqualToString:@"app"]) value = item.value;
            if ([item.name isEqualToString:@"name"]) name = item.value;
        }
        if (!value.length) value = [url.path stringByRemovingPercentEncoding];
        if (value.length) {
            EncoreController *home = [self home];
            dispatch_async(dispatch_get_main_queue(), ^{ [home startDecryptDownload:value name:name]; });
        }
    }
    return YES;
}
// The list of apps shows both, so it has to be the one on screen.
- (EncoreController *)home {
    UITabBarController *tabs = (UITabBarController *)self.window.rootViewController; tabs.selectedIndex = TabApps;
    UINavigationController *first = tabs.viewControllers.firstObject;
    [first popToRootViewControllerAnimated:NO];
    return first.viewControllers.firstObject;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class)); }
}
