// Whether an installed app still waits for encore-patch. Shared by EncoreLaunch and its test on the Mac.
#import <Foundation/Foundation.h>
#import "../AppleApps.h"
#import "../Capabilities.h"
#import "../../shims/common/SystemVersion.h"
#include <fcntl.h>
#include <string.h>
#include <unistd.h>

// Written by encore-patch (publish in patcher/main.mm): the paths of the apps it will not adapt now, because the user restored them
// or adapting them failed ("left"), and why it failed ("failed"). Without the file nothing is held back.
#define ENCORE_LAUNCH_STATE @"/private/var/tmp/encore-launch.plist"
#define ENCORE_LAUNCH_MARKS @"/private/var/tmp/encore-decrypted"

// Is the program as the App Store delivered it? encore-patch replaces it last, so this also tells when it has finished.
// `built`: the iOS it was built for, as 0x00MMmmpp, or 0. `patched`: it loads Encore's rewritten library.
static BOOL encoreProgram(NSString *program, uint32_t *built, BOOL *patched) {
    *built = 0;
    if (patched) *patched = NO;
    int fd = open(program.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return NO;
    uint32_t header[8] = {0}; NSMutableData *commands = nil;
    if (pread(fd, header, 32, 0) == 32 && header[0] == 0xFEEDFACF && header[5] < (16 << 20)) {
        commands = [NSMutableData dataWithLength:header[5]];
        if (pread(fd, commands.mutableBytes, header[5], 32) != (ssize_t)header[5]) commands = nil;
    }
    close(fd);
    const uint8_t *bytes = commands.bytes; size_t size = commands.length; BOOL encrypted = NO;
    for (size_t at = 0, i = 0; i < header[4] && at + 24 <= size; i++) {
        uint32_t c[6]; memcpy(c, bytes + at, 24);
        if (c[1] < 8 || c[1] > size - at) return NO;
        if (c[0] == 0x2c) encrypted = c[4] != 0;            // LC_ENCRYPTION_INFO_64, cryptid
        if (c[0] == 0x32) *built = c[3];                    // LC_BUILD_VERSION
        if (c[0] == 0x25) *built = c[2];                    // LC_VERSION_MIN_IPHONEOS
        if (patched && (c[0] == 0xc || c[0] == 0x80000018) && c[2] < c[1] && at + c[1] <= size) {
            const char *name = (const char *)bytes + at + c[2];
            *patched |= !strncmp(name, "/usr/lib/Encore", 15) ||
                        strstr(name, "/encore-lite/EncoreApps16.dylib") != NULL ||
                        strstr(name, "/e/EncoreApps16.dylib") != NULL;
        }
        at += c[1];
    }
    return encrypted;
}
static BOOL encoreEncrypted(NSString *program) { uint32_t built; return encoreProgram(program, &built, NULL); }

// Why encore-patch could not adapt the app, if it is still as the App Store delivered it.
static NSString *encoreFailure(NSString *app, NSString *state, uint32_t host) {
    NSDictionary *failed = [NSDictionary dictionaryWithContentsOfFile:state][@"failed"];
    if (![failed isKindOfClass:NSDictionary.class]) return nil;
    NSString *(^plain)(NSString *) = ^(NSString *path) { return [path hasPrefix:@"/private/"] ? [path substringFromIndex:8] : path; };
    for (NSString *path in failed) {
        if (![plain(path) isEqual:plain(app)] || ![failed[path] isKindOfClass:NSString.class]) continue;
        NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[app stringByAppendingPathComponent:@"Info.plist"]];
        NSString *program = info[@"CFBundleExecutable"], *identifier = info[@"CFBundleIdentifier"], *minimum = info[@"MinimumOSVersion"];
        if (![program isKindOfClass:NSString.class] || ![identifier isKindOfClass:NSString.class]) return nil;
        NSString *binary = [app stringByAppendingPathComponent:program];
        if ((host >> 16) == 15) {
            uint32_t built; BOOL patched = NO;
            (void)encoreProgram(binary, &built, &patched);
            const BOOL relevant = ELFixtureBundle(identifier) || ([minimum isKindOfClass:NSString.class] && ELVersionNumber(minimum) > host);
            return relevant && !patched ? failed[path] : nil;
        }
        return encoreEncrypted(binary) ? failed[path] : nil;
    }
    return nil;
}

// Did encore-patch sign this copy of the app? Its file says so ("signed", also paths), not the app: anything can load a library with our name.
static inline BOOL encoreSigned(NSString *app, NSString *state) {
    NSArray *all = [NSDictionary dictionaryWithContentsOfFile:state][@"signed"];
    if (![app containsString:@"/containers/Bundle/Application/"] || ![all isKindOfClass:NSArray.class]) return NO;
    NSString *(^plain)(NSString *) = ^(NSString *path) { return [path hasPrefix:@"/private/"] ? [path substringFromIndex:8] : path; };
    for (NSString *path in all) if ([path isKindOfClass:NSString.class] && [plain(path) isEqual:plain(app)]) return YES;
    return NO;
}

static BOOL encoreWaitsOn(NSString *app, NSString *state, NSString *marks, uint32_t host) {
    if (![app containsString:@"/containers/Bundle/Application/"]) return NO;
    NSDictionary *said = [NSDictionary dictionaryWithContentsOfFile:state];
    NSArray *left = said[@"left"], *waits = said[@"waits"];
    NSString *(^plain)(NSString *) = ^(NSString *path) { return [path hasPrefix:@"/private/"] ? [path substringFromIndex:8] : path; };
    if ([left isKindOfClass:NSArray.class]) for (NSString *path in left)
        if ([path isKindOfClass:NSString.class] && [plain(path) isEqual:plain(app)]) return NO;
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[app stringByAppendingPathComponent:@"Info.plist"]];
    NSString *minimum = info[@"MinimumOSVersion"], *program = info[@"CFBundleExecutable"], *identifier = info[@"CFBundleIdentifier"];
    for (id value in @[minimum ?: @0, program ?: @0, identifier ?: @0]) if (![value isKindOfClass:NSString.class]) return NO;
    const uint32_t required = ELVersionNumber(minimum);
    if (ELAppleIdentifier(identifier)) return NO;       // as in automaticPass
    uint32_t built; BOOL patched = NO; BOOL encrypted = encoreProgram([app stringByAppendingPathComponent:program], &built, &patched);
    if ((host >> 16) == 15) {
        // iOS 15 holds the fixture and any app that asks for a newer iOS until encore-patch has replaced it. Not one that was thinned for this
        // iOS, unless its libraries need more (`waits`): nobody will patch it.
        if (!ELFixtureBundle(identifier) && !(required > host)) return NO;
        BOOL named = NO;
        if ([waits isKindOfClass:NSArray.class]) for (NSString *path in waits) named |= [path isKindOfClass:NSString.class] && [plain(path) isEqual:plain(app)];
        if (!ELFixtureBundle(identifier) && !named && built && built <= host) return NO;
        return !patched;
    }
    if (![left isKindOfClass:NSArray.class]) return NO;
    // Installed from decrypt.day: not encrypted, but marked until it is signed again (waitingMark in patcher/main.mm).
    // The mark names the copy that is being replaced, if there is one.
    NSString *replaced = [NSString stringWithContentsOfFile:[marks stringByAppendingPathComponent:identifier] encoding:NSUTF8StringEncoding error:nil];
    if (!encrypted && replaced && ![plain(replaced) isEqual:plain(app)]) return YES;
    // Keep this in sync with installedApps in patcher/main.mm.
    // Except for those whose libraries need a newer iOS, or that were patched before: it names them.
    if ([waits isKindOfClass:NSArray.class]) for (NSString *path in waits) if ([path isKindOfClass:NSString.class] && [plain(path) isEqual:plain(app)]) return encrypted;
    if (built && built <= host) return NO;
    return encrypted && required > host;
}
