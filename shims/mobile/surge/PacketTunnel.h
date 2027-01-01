#pragma once
#import <Foundation/Foundation.h>
#import <Network/Network.h>
#import <os/log.h>
#if ENCORE_SURGE_NE2
#include "UDPTransport.h"
#endif

// This header is private to the iOS 16 OSVersion translation unit.
// Match the executable as well as the bundle so a shared framework, a
// widget or the main app cannot opt in by declaring an extension point.
static BOOL encoreSurgeTunnelMatches(NSDictionary *info, NSString *path, NSInteger hostMajor) {
    if (hostMajor != 16 ||
        ![info[@"CFBundleIdentifier"] isEqual:@"com.nssurge.inc.surge-ios.ne"] ||
        ![info[@"CFBundleVersion"] isEqual:@"4066"] ||
        ![info[@"CFBundleShortVersionString"] isEqual:@"6.1.1"] ||
        ![info[@"CFBundleExecutable"] isEqual:@"Surge-iOS-NE"] ||
        ![path hasSuffix:@"/PlugIns/Surge-iOS-NE.appex/Surge-iOS-NE"]) return NO;
    NSDictionary *ext = info[@"NSExtension"];
    return [ext isKindOfClass:NSDictionary.class] &&
        [ext[@"NSExtensionPointIdentifier"] isEqual:@"com.apple.networkextension.packet-tunnel"] &&
        [ext[@"NSExtensionPrincipalClass"] isEqual:@"PacketTunnelProvider"];
}

typedef struct { unsigned int last, count; } EncoreSurgePathHistory;

#if ENCORE_SURGE_NE2
__attribute__((visibility("hidden"))) bool encoreSurgeNE2Eligible(void) {
    NSBundle *b = NSBundle.mainBundle;
    return encoreSurgeTunnelMatches(b.infoDictionary, b.executablePath,
                                    NSProcessInfo.processInfo.operatingSystemVersion.majorVersion);
}
#endif

// The callback runs on a single serial queue. Bound log volume even if
// the OS repeatedly reports a changing path during an outage.
static BOOL encoreSurgeRecordPath(EncoreSurgePathHistory *history, unsigned int state) {
    if (history->count >= 24 || (history->count && history->last == state)) return NO;
    history->last = state;
    ++history->count;
    return YES;
}

// Observe the system default path, not individual sockets. Do not make
// requests, read endpoint names, query SO_ERROR or change tunnel settings.
static void encoreObserveSurgePath(void) {
    static nw_path_monitor_t observer;
    static EncoreSurgePathHistory history;
    observer = nw_path_monitor_create();
    if (!observer) {
        os_log_error(OS_LOG_DEFAULT, "EncoreSurgeNE1 monitor=unavailable");
        return;
    }
    nw_path_monitor_set_queue(observer, dispatch_get_main_queue());
    nw_path_monitor_set_update_handler(observer, ^(nw_path_t path) {
        unsigned int status = (unsigned int)nw_path_get_status(path);
        unsigned int wifi = nw_path_uses_interface_type(path, nw_interface_type_wifi);
        unsigned int cell = nw_path_uses_interface_type(path, nw_interface_type_cellular);
#if ENCORE_SURGE_NE2
        // Keep updating after the log budget runs out.
        ne2SetPath(status == nw_path_status_satisfied, wifi, cell);
#endif
        unsigned int v4 = nw_path_has_ipv4(path), v6 = nw_path_has_ipv6(path);
        unsigned int dns = nw_path_has_dns(path);
        unsigned int state = (status << 5) | (wifi << 4) | (cell << 3) | (v4 << 2) | (v6 << 1) | dns;
        if (encoreSurgeRecordPath(&history, state)) {
            os_log(OS_LOG_DEFAULT, "EncoreSurgeNE1 path=%{public}u wifi=%{public}u cell=%{public}u v4=%{public}u v6=%{public}u dns=%{public}u",
                   status, wifi, cell, v4, v6, dns);
        }
    });
    nw_path_monitor_start(observer);
}

static BOOL encoreUseNativeSurgeVersion(NSBundle *bundle) {
    if (![bundle.bundleIdentifier isEqual:@"com.nssurge.inc.surge-ios.ne"]) return NO;
    // Called before Encore changes any version methods in this process.
    NSOperatingSystemVersion os = NSProcessInfo.processInfo.operatingSystemVersion;
    if (!encoreSurgeTunnelMatches(bundle.infoDictionary, bundle.executablePath, os.majorVersion)) return NO;
    os_log(OS_LOG_DEFAULT, "EncoreSurgeNE1 native=1 build=4066");
    // Defer Network.framework work until after loader initialization.
    dispatch_async(dispatch_get_main_queue(), ^{
#if ENCORE_SURGE_NE2
        os_log(OS_LOG_DEFAULT, "EncoreSurgeNE3 build=4066 mask=%{public}u", ne2Mask);
#endif
        encoreObserveSurgePath();
    });
    return YES;
}
