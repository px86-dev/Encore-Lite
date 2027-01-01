// Rewritten apps that require a newer iOS often gate their UI on the OS
// version they read at runtime ("Update iOS to use ..."), sometimes requiring
// the latest point release of their minimum major version. When the app's
// MinimumOSVersion is above this device's version, answer the version queries
// made from the app's own code with the latest real release of that major line
// (17.7, 18.7, 26.7, 27.2); other majors keep <major>.9.9. A fictitious 18.9.9
// was treated as an unknown OS by server-driven onboarding: Google's TOS/OOBE
// update gate then kept asking for it on every launch. Runtime checks for
// features of later majors (e.g. iOS 26 APIs) still fail, as they would on a
// real device at that major. Calls from system frameworks still see the real
// version. Compiler availability checks (#available) must stay truthful: some
// apps' statically linked checks read sysctl kern.osproductversion, so that and
// uname() are deliberately left alone.
//
// Troubleshooting override: /private/var/tmp/encore-osversion-<bundle id>
// or Documents/encore-osversion.txt in the app, containing a version such as 18.0.
// These overrides apply only to native queries. WebKit keeps its own settings.
#import <Foundation/Foundation.h>
#include "../common/RequiredVersion.h"

static BOOL versionAtLeast(NSOperatingSystemVersion current, NSOperatingSystemVersion required) {
    if (current.majorVersion != required.majorVersion) return current.majorVersion > required.majorVersion;
    if (current.minorVersion != required.minorVersion) return current.minorVersion > required.minorVersion;
    return current.patchVersion >= required.patchVersion;
}

static NSOperatingSystemVersion parseVersion(NSString *text) {
    NSArray<NSString *> *parts = [text componentsSeparatedByString:@"."];
    return (NSOperatingSystemVersion){
        parts.count > 0 ? parts[0].integerValue : 0,
        parts.count > 1 ? parts[1].integerValue : 0,
        parts.count > 2 ? parts[2].integerValue : 0
    };
}

// The latest real release of a major line, for servers and apps that compare against one.
static NSString *latestVersion(NSInteger major) {
    if (major == 17) return @"17.7";
    if (major == 18) return @"18.7";
    if (major == 26) return @"26.7";
    if (major == 27) return @"27.2";
    return [NSString stringWithFormat:@"%ld.9.9", (long)major];
}

static NSString *formatVersion(NSOperatingSystemVersion v) {
    return v.patchVersion
        ? [NSString stringWithFormat:@"%ld.%ld.%ld", (long)v.majorVersion, (long)v.minorVersion, (long)v.patchVersion]
        : [NSString stringWithFormat:@"%ld.%ld", (long)v.majorVersion, (long)v.minorVersion];
}

static BOOL selectReportedVersion(NSOperatingSystemVersion host,
                                  NSString *minimum,
                                  NSString *override,
                                  NSOperatingSystemVersion *outTarget) {
    if (!minimum.length && !override.length) return NO;
    NSOperatingSystemVersion minimumVer = minimum.length ? parseVersion(minimum) : (NSOperatingSystemVersion){0, 0, 0};
    NSOperatingSystemVersion target = (NSOperatingSystemVersion){0, 0, 0};
    if (override.length) {
        target = parseVersion(override);
    } else if (minimumVer.majorVersion > 0) {
        target = parseVersion(latestVersion(minimumVer.majorVersion));
        if (!versionAtLeast(target, minimumVer)) target = minimumVer;
    }
    if (target.majorVersion <= 0) return NO;
    if (!override.length && versionAtLeast(host, minimumVer)) return NO;
    if (versionAtLeast(host, target)) return NO;
    if (outTarget) *outTarget = target;
    return YES;
}

#ifndef ENCORE_TEST_OSVERSION
#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <objc/runtime.h>
#include <string.h>
#include "CompatLibrary.h"

static NSOperatingSystemVersion reported;
static NSString *reportedString;

static BOOL calledFromApp(const void *address) {
    Dl_info info;
    if (!dladdr(address, &info) || !info.dli_fname) return NO;
    return strstr(info.dli_fname, "/containers/Bundle/Application/") != NULL && !encoreIsEmbedded(info.dli_fname);
}

static IMP originalVersion, originalVersionString, originalAtLeast, originalSystemVersion;

static NSOperatingSystemVersion appVersion(id self, SEL _cmd) {
    if (calledFromApp(__builtin_return_address(0))) return reported;
    return ((NSOperatingSystemVersion (*)(id, SEL))originalVersion)(self, _cmd);
}

static NSString *appVersionString(id self, SEL _cmd) {
    NSString *real = ((NSString * (*)(id, SEL))originalVersionString)(self, _cmd);
    if (!calledFromApp(__builtin_return_address(0))) return real;
    NSRange build = [real rangeOfString:@" (Build"];
    NSString *suffix = build.location == NSNotFound ? @"" : [real substringFromIndex:build.location];
    return [NSString stringWithFormat:@"Version %@%@", reportedString, suffix];
}

static BOOL appAtLeast(id self, SEL _cmd, NSOperatingSystemVersion v) {
    if (!calledFromApp(__builtin_return_address(0)))
        return ((BOOL (*)(id, SEL, NSOperatingSystemVersion))originalAtLeast)(self, _cmd, v);
    return versionAtLeast(reported, v);
}

static NSString *appSystemVersion(id self, SEL _cmd) {
    if (calledFromApp(__builtin_return_address(0))) return reportedString;
    return ((NSString * (*)(id, SEL))originalSystemVersion)(self, _cmd);
}

static IMP replace(Class cls, SEL sel, IMP imp) {
    Method m = class_getInstanceMethod(cls, sel);
    return m ? method_setImplementation(m, imp) : NULL;
}

static NSString *readOverrideVersion(NSString *bundleID) {
    NSString *home = NSHomeDirectory();
    NSArray<NSString *> *paths = @[
        [home stringByAppendingPathComponent:@"Documents/encore-osversion.txt"],
        [@"/private/var/tmp/encore-osversion-" stringByAppendingString:bundleID ?: @""],
    ];
    for (NSString *path in paths) {
        NSString *text = [[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL]
                          stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length) return text;
    }
    return nil;
}

__attribute__((constructor))
static void installReportedVersion(void) {
    NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;
    NSString *minimum = encoreRequiredVersion(NSBundle.mainBundle.infoDictionary);
    NSString *override = readOverrideVersion(bundleID);
    NSProcessInfo *process = NSProcessInfo.processInfo;
    NSOperatingSystemVersion target = {0, 0, 0};
    if (selectReportedVersion(process.operatingSystemVersion, minimum, override, &target) &&
        ![process isOperatingSystemAtLeastVersion:target]) {
        reported = target;
        reportedString = formatVersion(target);
        Class processClass = NSProcessInfo.class;
        originalVersion = replace(processClass, @selector(operatingSystemVersion), (IMP)appVersion);
        originalVersionString = replace(processClass, @selector(operatingSystemVersionString), (IMP)appVersionString);
        originalAtLeast = replace(processClass, @selector(isOperatingSystemAtLeastVersion:), (IMP)appAtLeast);
        originalSystemVersion = replace(UIDevice.class, @selector(systemVersion), (IMP)appSystemVersion);
    }
}
#endif
