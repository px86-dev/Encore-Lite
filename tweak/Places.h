// Where the parts of Encore Lite leave files for each other: iOS's own /private/var/tmp on rootful and rootless jailbreaks. RootHide keeps all that
// belongs to a jailbreak in its own folder, so there it is the var/tmp in that folder. Every process that RootHide loads tweaks into may read it (appstored
// may not read /private/var/tmp), and iOS's own programs and the control app may write to it. patcher/main.mm has the same in kWork.
#pragma once
#import "PatchedApps.h"

static inline NSString *ELSharedFolderIn(NSString *root) {
    return [root containsString:@"/.jbroot-"] ? [root stringByAppendingString:@"/var/tmp"] : @"/private/var/tmp";
}
static inline NSString *ELSharedFolder(void) {
    static NSString *folder; static dispatch_once_t once;
    dispatch_once(&once, ^{ Dl_info own; folder = ELSharedFolderIn(ELRootOf(dladdr(&once, &own) && own.dli_fname ? @(own.dli_fname) : @"")); });
    return folder;
}
static inline NSString *ELShared(NSString *name) { return [ELSharedFolder() stringByAppendingPathComponent:name]; }

#define EL_OFF_FILE ELShared(@"encore-installer.off")       // the App Store sees the phone as it is while this file exists
#define EL_LAUNCH_STATE ELShared(@"encore-launch.plist")    // which apps are not ready: publish in patcher/main.mm
#define EL_MARKS ELShared(@"encore-decrypted")              // a file for each app that was installed decrypted and has to be signed: app/Install.m
#define EL_CHOICES ELShared(@"encore-choices")              // what the control app asks for: serveRequests in patcher/main.mm
#define EL_EXPORTS ELShared(@"encore-exports")              // exportApp in patcher/main.mm
#define EL_DOWNLOADS ELShared(@"encore-downloads")          // IPAs on their way to iOS's installer
