#pragma once
// EXPERIMENTAL initial iOS 13.1 host: only compiled when ENCORE_EXPERIMENTAL_IOS13 is defined.
// No features are enabled on this host yet.
static const char *const kProvided13[] = {
    "/usr/lib/EncoreApps16.dylib", "/usr/lib/swift/libswift_Concurrency.dylib",
};
static const ELSystem kSystem13 = {
    .major = 13, .oldestMinor = 1, .newestMinor = 1, .byMinor = false,
    .provided = kProvided13, .providedCount = sizeof kProvided13 / sizeof *kProvided13,
    .runtimeHooks = "", .fromOriginals = false, .uikit = false, .packs = false, .arriveLate = false,
    .capabilities = 0,
};
