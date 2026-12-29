#pragma once
#import <Foundation/Foundation.h>
#include <notify.h>
#include <time.h>

// One worker, one current app. Only a UI hint, never used to authorize launches.
// Darwin notifications carry no paths, names or logs across the store sandbox.
#define EL_ACTIVITY "dev.px86.encore-lite.activity.v1"
static inline uint32_t ELAppKey(NSString *identifier) {
    const unsigned char *p = (const unsigned char *)identifier.UTF8String;
    if (!p || !*p) return 0;
    uint32_t h = 2166136261u;
    while (*p) h = (h ^ *p++) * 16777619u;
    return h ?: 1;
}


static inline void ELReportActivity(NSString *identifier) {

    static int token = -1;
    if (token < 0 && notify_register_check(EL_ACTIVITY, &token)) return;
    uint64_t value = identifier ? ((uint64_t)time(NULL) << 32) | ELAppKey(identifier) : 0;
    if (!notify_set_state(token, value)) notify_post(EL_ACTIVITY);
}

#import <UIKit/UIKit.h>
static uint32_t ELActiveKey;
static int ELActivityToken = -1;
static void (^ELRefreshUI)(void);
static dispatch_block_t ELExpiry;

static void ELReadActivity(void) {
    uint64_t value = 0;
    if (ELActivityToken < 0 || notify_get_state(ELActivityToken, &value)) return;
    int64_t age = (int64_t)time(NULL) - (int64_t)(value >> 32);
    uint32_t key = age >= 0 && age < 600 ? (uint32_t)value : 0;
    if (ELExpiry) { dispatch_block_cancel(ELExpiry); ELExpiry = nil; }
    // If the entire worker group is killed there may be no final notification.
    if (key) {
        ELExpiry = dispatch_block_create(0, ^{ ELExpiry = nil; ELReadActivity(); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (600 - age) * NSEC_PER_SEC),
                       dispatch_get_main_queue(), ELExpiry);
    }
    if (key == ELActiveKey) return;
    ELActiveKey = key;
    ELRefreshUI();
}
static void ELObserveActivity(void (^refresh)(void)) {
    ELRefreshUI = [refresh copy];
    if (notify_register_dispatch(EL_ACTIVITY, &ELActivityToken, dispatch_get_main_queue(),
                                 ^(int token) { ELReadActivity(); })) return;
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { ELReadActivity(); }];
    ELReadActivity();
}
