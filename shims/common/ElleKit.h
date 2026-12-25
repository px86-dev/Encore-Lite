// ElleKit's function hook, from wherever the jailbreak keeps it: /usr/lib when rootful, below /var/jb when rootless, below a folder
// with a random name on RootHide. The patcher notes that folder next to the library in the app.
#pragma once
#include <dlfcn.h>
#include <fcntl.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

typedef void (*EncoreHookFunction)(void *target, void *replacement, void **original);

static inline void *encoreOpenHookLibrary(const char *root) {
    static const char *const names[] = {"libellekit.dylib", "libsubstrate.dylib"};      // the second: what other hook libraries answer to
    char path[1200];
    for (size_t i = 0; i < 2; i++) {
        snprintf(path, sizeof path, "%s/usr/lib/%s", root, names[i]);
        void *kit = dlopen(path, RTLD_LAZY);
        if (kit && dlsym(kit, "MSHookFunction")) return kit;
    }
    return NULL;
}

static inline EncoreHookFunction encoreHookFunction(void) {
    static EncoreHookFunction found;
    if (found) return found;
    if (!access("/private/var/tmp/encore-no-hooks", F_OK)) return NULL;     // diagnostic: as in an app without tweak injection
    void *kit = encoreOpenHookLibrary("");
    if (!kit) kit = encoreOpenHookLibrary("/var/jb");
    Dl_info own;
    if (!kit && dladdr((const void *)encoreHookFunction, &own) && own.dli_fname) {
        char note[1200], root[1024];
        const char *slash = strrchr(own.dli_fname, '/');
        snprintf(note, sizeof note, "%.*s/jailbreak-root", slash ? (int)(slash - own.dli_fname) : 0, own.dli_fname);
        int file = open(note, O_RDONLY | O_CLOEXEC);
        ssize_t length = file < 0 ? 0 : read(file, root, sizeof root - 1);
        if (file >= 0) close(file);
        if (length > 0) {
            root[length] = 0;
            kit = encoreOpenHookLibrary(root);
        }
    }
    // Loaded already, whatever its name is.
    found = (EncoreHookFunction)(kit ? dlsym(kit, "MSHookFunction") : dlsym(RTLD_DEFAULT, "MSHookFunction"));
    return found;
}
