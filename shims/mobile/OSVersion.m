// Rewritten apps that require a newer iOS often gate their UI on the OS
// version they read at runtime ("Update iOS to use ..."), sometimes requiring
// the latest point release of their minimum major version. When the app's
// MinimumOSVersion is above this device's version, answer the version queries
// made from the app's own code with the newest release of that major line,
// <major>.9.9. Runtime checks for features of later majors (e.g. iOS 26 APIs)
// still fail, as they would on a real device at that major. Calls from system
// frameworks still see the real version. Compiler availability checks
// (#available) must stay truthful: some apps' statically linked checks read
// sysctl kern.osproductversion, so that and uname() are deliberately left alone.
//
// Troubleshooting override: /private/var/tmp/encore-osversion-<bundle id>
// containing a version such as 18.0.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <string.h>
#include "CompatLibrary.h"
#include "../common/RequiredVersion.h"

static NSOperatingSystemVersion reported;
static NSString *reportedString;
static NSString *reportedUAVersion;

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
    if (reported.majorVersion != v.majorVersion) return reported.majorVersion > v.majorVersion;
    if (reported.minorVersion != v.minorVersion) return reported.minorVersion > v.minorVersion;
    return reported.patchVersion >= v.patchVersion;
}

static NSString *appSystemVersion(id self, SEL _cmd) {
    if (calledFromApp(__builtin_return_address(0))) return reportedString;
    return ((NSString * (*)(id, SEL))originalSystemVersion)(self, _cmd);
}

static IMP replace(Class cls, SEL sel, IMP imp) {
    Method m = class_getInstanceMethod(cls, sel);
    return m ? method_setImplementation(m, imp) : NULL;
}

// WebKit constructs WKWebView's default User-Agent inside WebKit.framework using the real
// host OS version ("CPU iPhone OS 17_0 like Mac OS X"), so web views that parse
// navigator.userAgent (such as Notion's Classic WebView Editor) still see the old OS and
// show unsupported-OS banners. Bump any older iOS version token before " like Mac OS X"
// to match the reported version, leaving desktop/custom non-iOS UAs untouched.
static NSString *rewrittenUserAgent(NSString *ua) {
    if (![ua isKindOfClass:NSString.class] || !ua.length || !reportedUAVersion.length) return ua;
    NSRange like = [ua rangeOfString:@" like Mac OS X"];
    if (like.location == NSNotFound || like.location < 4) return ua;
    NSUInteger start = like.location;
    while (start > 0) {
        unichar c = [ua characterAtIndex:start - 1];
        if ((c >= '0' && c <= '9') || c == '_') start--;
        else break;
    }
    if (start == like.location || start < 3) return ua;
    if (![[ua substringWithRange:NSMakeRange(start - 3, 3)] isEqualToString:@"OS "]) return ua;
    NSString *ver = [ua substringWithRange:NSMakeRange(start, like.location - start)];
    NSInteger major = [[ver componentsSeparatedByString:@"_"].firstObject integerValue];
    if (major <= 0 || major >= reported.majorVersion) return ua;
    return [ua stringByReplacingCharactersInRange:NSMakeRange(start, like.location - start) withString:reportedUAVersion];
}

static IMP originalWKInit, originalWKSetCustomUA, originalWKCustomUA;
static BOOL wkHooked;
static char autoUAKey;

static void applyRewrittenDefaultUA(id webView) {
    if (!originalWKSetCustomUA) return;
    SEL uaSel = sel_registerName("_userAgent");
    if (![webView respondsToSelector:uaSel]) return;
    NSString *base = ((id (*)(id, SEL))objc_msgSend)(webView, uaSel);
    NSString *fixed = rewrittenUserAgent(base);
    if (fixed && ![fixed isEqualToString:base]) {
        ((void (*)(id, SEL, id))originalWKSetCustomUA)(webView, sel_registerName("setCustomUserAgent:"), fixed);
        objc_setAssociatedObject(webView, &autoUAKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

// Keep raw void* for initWithFrame:configuration: so ARC does not alter the +1/ns_consumes_self retain balance.
static void *wkInitWithFrame(void *selfPtr, SEL _cmd, CGRect frame, void *configuration) {
    void *obj = ((void *(*)(void *, SEL, CGRect, void *))originalWKInit)(selfPtr, _cmd, frame, configuration);
    if (!obj) return NULL;
    @autoreleasepool {
        id selfObj = (__bridge id)obj;
        NSString *cur = originalWKCustomUA ? ((id (*)(id, SEL))originalWKCustomUA)(selfObj, sel_registerName("customUserAgent")) : nil;
        if (!cur.length) applyRewrittenDefaultUA(selfObj);
    }
    return obj;
}

static NSString *wkCustomUserAgent(id self, SEL _cmd) {
    if (objc_getAssociatedObject(self, &autoUAKey)) return nil;
    return ((NSString *(*)(id, SEL))originalWKCustomUA)(self, _cmd);
}

static void wkSetCustomUserAgent(id self, SEL _cmd, NSString *ua) {
    if (ua.length) {
        objc_setAssociatedObject(self, &autoUAKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ((void (*)(id, SEL, id))originalWKSetCustomUA)(self, _cmd, rewrittenUserAgent(ua));
        return;
    }
    objc_setAssociatedObject(self, &autoUAKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    ((void (*)(id, SEL, id))originalWKSetCustomUA)(self, _cmd, ua);
    applyRewrittenDefaultUA(self);
}

static void installWKWebViewHooks(void) {
    if (wkHooked) return;
    Class wk = objc_getClass("WKWebView");
    if (!wk) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        originalWKCustomUA = replace(wk, sel_registerName("customUserAgent"), (IMP)wkCustomUserAgent);
        originalWKSetCustomUA = replace(wk, sel_registerName("setCustomUserAgent:"), (IMP)wkSetCustomUserAgent);
        originalWKInit = replace(wk, sel_registerName("initWithFrame:configuration:"), (IMP)wkInitWithFrame);
        wkHooked = YES;
    });
}

static void onImageAdded(const struct mach_header *mh, intptr_t vmaddr_slide) {
    (void)mh; (void)vmaddr_slide;
    if (!wkHooked) installWKWebViewHooks();
}

__attribute__((constructor))
static void installReportedVersion(void) {
    NSString *minimum = encoreRequiredVersion(NSBundle.mainBundle.infoDictionary);
    if (!minimum) return;
    NSOperatingSystemVersion target = {[minimum componentsSeparatedByString:@"."][0].integerValue, 9, 9};
    NSString *overridePath = [@"/private/var/tmp/encore-osversion-" stringByAppendingString:NSBundle.mainBundle.bundleIdentifier ?: @""];
    NSString *override = [[NSString stringWithContentsOfFile:overridePath encoding:NSUTF8StringEncoding error:NULL]
                          stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (override.length) {
        NSArray<NSString *> *parts = [override componentsSeparatedByString:@"."];
        target = (NSOperatingSystemVersion){parts[0].integerValue,
            parts.count > 1 ? parts[1].integerValue : 0, parts.count > 2 ? parts[2].integerValue : 0};
    }
    NSProcessInfo *process = NSProcessInfo.processInfo;
    if (!override.length && target.majorVersion <= process.operatingSystemVersion.majorVersion) return;
    if (target.majorVersion == 0 || [process isOperatingSystemAtLeastVersion:target]) return;
    reported = target;
    reportedString = target.patchVersion
        ? [NSString stringWithFormat:@"%ld.%ld.%ld", (long)target.majorVersion, (long)target.minorVersion, (long)target.patchVersion]
        : [NSString stringWithFormat:@"%ld.%ld", (long)target.majorVersion, (long)target.minorVersion];
    reportedUAVersion = [reportedString stringByReplacingOccurrencesOfString:@"." withString:@"_"];
    Class processClass = NSProcessInfo.class;
    originalVersion = replace(processClass, @selector(operatingSystemVersion), (IMP)appVersion);
    originalVersionString = replace(processClass, @selector(operatingSystemVersionString), (IMP)appVersionString);
    originalAtLeast = replace(processClass, @selector(isOperatingSystemAtLeastVersion:), (IMP)appAtLeast);
    originalSystemVersion = replace(UIDevice.class, @selector(systemVersion), (IMP)appSystemVersion);
    installWKWebViewHooks();
    if (!wkHooked) _dyld_register_func_for_add_image(onImageAdded);
}
