// Constant arrays of apps built for iOS 18: their class is __StaticArrayStorage, which iOS 17.0 does not have either.
//
// The stand-in and the guess from the contents, when an image is loaded, are those of iOS 16 (shims/mobile/StaticArrays.c). Where an app
// hands an array to Objective-C the element type is known, so there the array gets the class that fits before Foundation sees it: a guess
// can be wrong, and there is none for structs and enumerations.
#include "../../../shims/mobile/StaticArrays.c"

// A class symbol points behind three words: layout string, destructor and value witnesses.
__asm__(".data\n.p2align 4\n.private_extern _encoreStaticArrayFull\n.globl _encoreStaticArrayFull\n_encoreStaticArrayFull:\n.space 24\n"
        ".globl _$ss20__StaticArrayStorageCN\n.alt_entry _$ss20__StaticArrayStorageCN\n_$ss20__StaticArrayStorageCN:\n.space 512\n.text\n");
extern unsigned char encoreStaticArrayFull[24 + 512];

// Called by the constructor in runtime/compat.c, which copies 512 bytes from here.
__attribute__((visibility("hidden"))) void *encore_get_contig_metadata(void) {
    const char *full = coreMetadata("$syXlN");          // of a type without a declaration the symbol is at the value witnesses, a word before the metadata
    const unsigned char *of = full ? typedStorage(full + 8) : NULL;
    if (of) memcpy(encoreStaticArrayFull, of - 24, 24);
    return (void *)of;
}

// Array._bridgeToObjectiveC() -> NSArray: the array in x0 and its element type in x1, as in C.
__attribute__((visibility("default")))
void *encoreBridgeArray(uint64_t *storage, const void *element) __asm__("_$sSa10FoundationE19_bridgeToObjectiveCSo7NSArrayCyF");
void *encoreBridgeArray(uint64_t *storage, const void *element) {
    static void *(*original)(void *, const void *);
    if (!original) {
        void *foundation = dlopen("/System/Library/Frameworks/Foundation.framework/Foundation", RTLD_LAZY);
        original = (void *(*)(void *, const void *))dlsym(foundation, "$sSa10FoundationE19_bridgeToObjectiveCSo7NSArrayCyF");
    }
    if (storage && isImmortal(storage[1])) {
        const void *is = (const void *)(uintptr_t)storage[0];
        bool ours = is == (const void *)encoreStaticArrayMeta || is == typedStorage(coreMetadata("$sSSN"))
            || is == typedStorage(coreMetadata("$sSiN")) || is == typedStorage(coreMetadata("$sSdN"))
            || is == typedStorage(coreMetadata("$sSfN"));
        const void *right = ours ? typedStorage(element) : NULL;
        if (right && right != is) { makeWritable(storage); storage[0] = (uint64_t)(uintptr_t)right; }
    }
    return original(storage, element);
}
