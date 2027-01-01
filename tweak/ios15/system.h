#pragma once
// iOS 15.0 to 15.8, on every jailbreak. One library is for all: what it needs is in 15.0 (19A346) and in 15.8.8 (docs/IOS15.md).
static const char *const kProvided15[] = {
    "/usr/lib/EncoreApps16.dylib", "/usr/lib/swift/libswiftObservation.dylib", "/usr/lib/swift/libswiftSynchronization.dylib",
    "/usr/lib/swift/libswift_errno.dylib", "/usr/lib/swift/libswift_stdio.dylib", "/usr/lib/swift/libswift_signal.dylib",
    "/System/Library/Frameworks/ImagePlayground.framework/ImagePlayground",
    "/System/Library/Frameworks/ContactProvider.framework/ContactProvider",
};
static const ELSystem kSystem15 = {
    .major = 15, .oldestMinor = 0, .newestMinor = -1, .byMinor = true, .folder = "15",
    .provided = kProvided15, .providedCount = sizeof kProvided15 / sizeof *kProvided15,
    .runtimeHooks = "", .fromOriginals = true, .uikit = false, .packs = false, .arriveLate = false,
    .capabilities = ELCapPatch | ELCapAutomatic | ELCapLaunchGating | ELCapInstaller | ELCapStore | ELCapEncrypted | ELCapExport,
};
