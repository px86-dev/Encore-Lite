#pragma once
// Which part of Encore Lite a phone uses. The hooks, encore-patch and the control app are built once and are the same everywhere: what differs
// between iOS 15, 16 and 17 is in ios15/system.h, ios16/system.h and ios17/system.h, and each has its own libraries. Nobody who uses it has to know.
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#import <Foundation/Foundation.h>

// Features of the shared hooks, patcher and control app. A host enables only what has been ported and tested for it.
enum {
    ELCapPatch = 1u << 0,                   // patch an app on request
    ELCapAutomatic = 1u << 1,               // launchd's automatic patching
    ELCapLaunchGating = 1u << 2,            // EncoreLaunch in SpringBoard
    ELCapInstaller = 1u << 3,               // EncoreInstaller in installd/appstored/App Store/TestFlight
    ELCapStore = 1u << 4,                   // EncoreStore and decrypt.day downloads
    ELCapEncrypted = 1u << 5,               // encrypted App Store input and decryption
    ELCapExport = 1u << 6,                  // export an IPA
    ELCapWidgets = 1u << 7,                 // widget memory limit helper
};
#define ELCapLegacy (ELCapPatch | ELCapAutomatic | ELCapLaunchGating | ELCapInstaller | ELCapStore | ELCapEncrypted | ELCapExport | ELCapWidgets)

typedef struct {
    int major, oldestMinor, newestMinor;    // supported minor range; newestMinor -1: for all
    bool byMinor;                           // the libraries and lists are in a folder for each minor version: .../17.3
    const char *folder;                     // or one folder for all of them, by this name
    const char *const *provided; size_t providedCount;      // the libraries that take the place of the system's, by install name
    const char *runtimeHooks;               // empty: leave them
    bool fromOriginals;                     // updating a patch starts again from the App Store's files
    bool uikit;                             // EncoreUIKit16 is for it
    bool packs;                             // its library has the runtime functions that know parameter packs: exported apps call them there
    bool arriveLate;                        // an app's files can follow long after its folder, of which launchd says nothing
    uint32_t capabilities;                  // ELCap... bits
} ELSystem;

#include "ios15/system.h"
#include "ios16/system.h"
#include "ios17/system.h"
#if defined(ENCORE_EXPERIMENTAL_IOS13) && ENCORE_EXPERIMENTAL_IOS13
#include "ios13/system.h"
#endif

// NULL: an iOS that Encore Lite does not know, where nothing may be touched.
static inline const ELSystem *ELSystemFor(NSOperatingSystemVersion v) {
    const ELSystem *all[] = {
#if defined(ENCORE_EXPERIMENTAL_IOS13) && ENCORE_EXPERIMENTAL_IOS13
        &kSystem13,
#endif
        &kSystem15, &kSystem16, &kSystem17
    };
    for (size_t i = 0; i < sizeof all / sizeof *all; i++)
        if (all[i]->major == v.majorVersion && v.minorVersion >= all[i]->oldestMinor && (all[i]->newestMinor < 0 || v.minorVersion <= all[i]->newestMinor)) return all[i];
    return NULL;
}
static inline const ELSystem *ELSystemHere(void) {
#if TARGET_OS_OSX                           // the tests on a Mac
    const char *asked = getenv("ENCORE_SYSTEM");
    if (!asked) return &kSystem16;
    int major = 0, minor = 0;
    if (sscanf(asked, "%d.%d", &major, &minor) < 1) return NULL;
    NSOperatingSystemVersion v = {major, minor, 0};
    return ELSystemFor(v);
#else
    static const ELSystem *here; static dispatch_once_t once;
    dispatch_once(&once, ^{ here = ELSystemFor(NSProcessInfo.processInfo.operatingSystemVersion); });
    return here;
#endif
}
// The folder of this version's libraries and lists: "17.3". Empty without byMinor.
static inline NSString *ELSystemFolder(void) {
    const ELSystem *here = ELSystemHere();
    if (!here || !here->byMinor) return @"";
    if (here->folder) return @(here->folder);
    return [NSString stringWithFormat:@"%d.%ld", here->major, (long)NSProcessInfo.processInfo.operatingSystemVersion.minorVersion];
}
// "iOS 16", for messages.
static inline NSString *ELSystemName(void) {
    const ELSystem *here = ELSystemHere();
    return [NSString stringWithFormat:@"iOS %ld", here ? (long)here->major : (long)NSProcessInfo.processInfo.operatingSystemVersion.majorVersion];
}
