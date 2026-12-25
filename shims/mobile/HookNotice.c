// The Swift runtime of iOS 16 is repaired by hooking a few of its functions (shims/runtime/compat.c). That takes the jailbreak's hook
// library, which an app only gets with tweak injection. Without it apps end at random places (Muse and VirPulse on RootHide, issue 16),
// so tell EncoreLaunch in SpringBoard, which says so if the app is gone soon after.
#include "../common/ApplicationPath.h"
#include "../common/ElleKit.h"
#include <mach-o/dyld.h>
#include <notify.h>
#include <stdint.h>
#include <unistd.h>

__attribute__((constructor))
static void encoreTellWithoutHooks(void) {
    char path[1200];
    uint32_t size = sizeof path;
    if (_NSGetExecutablePath(path, &size) || !encore_application_path(path) || encoreHookFunction()) return;
    int token = 0;
    if (notify_register_check("dev.px86.encore-lite.no-hooks", &token) != NOTIFY_STATUS_OK) return;     // tweak/launch/EncoreLaunch.m
    notify_set_state(token, (uint64_t)getpid());
    notify_post("dev.px86.encore-lite.no-hooks");       // the token is kept: the state goes with the last one
}
