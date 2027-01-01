// The types of a forced cast that fails, for the crash report (../../common/CrashNote.h). Reports of iOS 15 name no function and no message for it: WhatsApp
// on iOS 15.0 ends this way as it is opened (issue 325). The cast is tried as `as?` first, which leaves the value alone when it fails.
#include <dlfcn.h>
#include <stdbool.h>
#include <stddef.h>
#include "../../common/CrashNote.h"

typedef struct { const char *data; size_t length; } TypeName;
typedef bool (*Cast)(void *, void *, const void *, const void *, size_t);
extern __attribute__((swiftcall)) TypeName swift_getTypeName(const void *type, bool qualified);
extern const void *swift_getDynamicType(void *value, const void *type, bool existentialMetatype);
enum { kUnconditional = 1, kDestroyOnFailure = 4 };

static Cast original;
__attribute__((constructor)) static void find(void) {
    void *core = original ? NULL : dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_LAZY);
    if (core) original = (Cast)dlsym(core, "swift_dynamicCast");
}

__attribute__((visibility("default"), used)) bool swift_dynamicCast(void *to, void *from, const void *source, const void *target, size_t flags) {
    if (!original) find();
    if (!(flags & kUnconditional)) return original(to, from, source, target, flags);
    if (original(to, from, source, target, flags & ~(size_t)(kUnconditional | kDestroyOnFailure))) return true;
    const TypeName is = swift_getTypeName(source, true), holds = swift_getTypeName(swift_getDynamicType(from, source, true), true), wanted = swift_getTypeName(target, true);
    encore_crash_note("cast of %.*s (%.*s) to %.*s", (int)is.length, is.data, (int)holds.length, holds.data, (int)wanted.length, wanted.data);
    return original(to, from, source, target, flags);           // ends the app, as it did
}
