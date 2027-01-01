// Constants and functions of iOS 15.4 to 16.4 that programs use without asking whether they are there (seen in the logs of the open issues).
// gen_newer_constants.py finds only what came after iOS 16.0.
#import <Foundation/Foundation.h>
#define S(name, text) extern NSString *const c_##name __asm__("_" #name); __attribute__((visibility("default"))) NSString *const c_##name = text;
S(UIActivityTypeSharePlay, @"com.apple.UIKit.activity.SharePlay")
S(UIApplicationOpenNotificationSettingsURLString, @"app-settings:notifications")
S(SKANErrorDomain, @"SKANErrorDomain")
// Whether a web inspector may look into a script (iOS 16.4). There it is up to the entitlements of the program.
__attribute__((visibility("default"))) void encoreSetInspectable(void *context, bool inspectable) __asm__("_JSGlobalContextSetInspectable");
void encoreSetInspectable(void *context, bool inspectable) {}
__attribute__((visibility("default"))) bool encoreIsInspectable(void *context) __asm__("_JSGlobalContextIsInspectable");
bool encoreIsInspectable(void *context) { return false; }
