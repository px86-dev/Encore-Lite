#include <dlfcn.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

extern const void *swift_getTypeByMangledNameInContextInMetadataState(
    size_t, const char *, size_t, const void *, const void *const *);
extern void *swift_coroFrameAlloc(size_t, uint32_t);
extern _Bool swift_stdlib_isStackAllocationSafe(size_t, size_t);
extern void swift_willThrowTypedImpl(void *, const void *, const void *);

int main(void) {
    dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_LAZY);
    const void *metadata = swift_getTypeByMangledNameInContextInMetadataState(
        0, "Si", 2, NULL, NULL);
    if (!metadata) {
        fputs("metadata lookup failed\n", stderr);
        return 1;
    }
    void *frame = swift_coroFrameAlloc(64, 0);
    if (!frame) {
        fputs("frame allocation failed\n", stderr);
        return 1;
    }
    free(frame);
    if (swift_stdlib_isStackAllocationSafe(2048, 8)) {
        fputs("large stack allocation accepted\n", stderr);
        return 1;
    }
    swift_willThrowTypedImpl(NULL, NULL, NULL);
    puts("RuntimeCompatProbe passed");
    return 0;
}
