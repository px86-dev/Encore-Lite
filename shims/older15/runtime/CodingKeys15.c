// Puts CodingKeys15.swift's functions in the place of Dictionary's, where the system does not know CodingKeyRepresentable.
#include "../../common/ElleKit.h"

__attribute__((visibility("hidden"))) void *encoreOriginalDictionary[2];
extern const char encoreDictionaryEncode[], encoreDictionaryDecode[], encoreDictionaryEncodeEntry[];

// Dictionary.encode(to:) is given K, V, K: Encodable, K: Hashable and V: Encodable in x2 to x6. The system's function does not use the fourth, and its
// only caller, compiled together with it, leaves x5 as it was. Ours needs it for the dictionary's type, and whatever was in x5 went into the runtime's
// table of types: ChatGPT crashed there right after signing in (issues 220, 301 and 325). So it is looked up.
extern const void *swift_conformsToProtocol(const void *type, const void *protocol);
extern const char hashable[] __asm__("_$sSHMp");
#ifdef ENCORE_TEST_CODING_KEYS
static int encoreLeftOut;                   // how often the caller had not passed it
int encoreLeftOutCount(void) { return encoreLeftOut; }
#endif
__attribute__((visibility("hidden"), used)) const void *encoreKeyIsHashable(const void *key, const void *given) {
    const void *table = swift_conformsToProtocol(key, hashable);
#ifdef ENCORE_TEST_CODING_KEYS
    encoreLeftOut += table != given;
#endif
    return table ? table : given;
}
__asm__(".text\n.p2align 2\n.globl _encoreDictionaryEncodeEntry\n.private_extern _encoreDictionaryEncodeEntry\n"
        "_encoreDictionaryEncodeEntry:\n"
        "stp x29, x30, [sp, #-80]!\nmov x29, sp\nstp x0, x1, [sp, #16]\nstp x2, x3, [sp, #32]\nstp x4, x6, [sp, #48]\nstp x20, x21, [sp, #64]\n"
        "mov x0, x2\nmov x1, x5\nbl _encoreKeyIsHashable\nmov x5, x0\n"
        "ldp x0, x1, [sp, #16]\nldp x2, x3, [sp, #32]\nldp x4, x6, [sp, #48]\nldp x20, x21, [sp, #64]\nldp x29, x30, [sp], #80\n"
        "b _encoreDictionaryEncode\n");
__asm__(".text\n.p2align 2\n.globl _encoreOriginalDictionaryEncode, _encoreOriginalDictionaryDecode\n"
        ".private_extern _encoreOriginalDictionaryEncode\n.private_extern _encoreOriginalDictionaryDecode\n"
        "_encoreOriginalDictionaryEncode:\nadrp x16, _encoreOriginalDictionary@PAGE\nldr x16, [x16, _encoreOriginalDictionary@PAGEOFF]\nbr x16\n"
        "_encoreOriginalDictionaryDecode:\nadrp x16, _encoreOriginalDictionary@PAGE+8\nldr x16, [x16, _encoreOriginalDictionary@PAGEOFF+8]\nbr x16\n");

__attribute__((constructor)) static void install(void) {
    void *core = dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_LAZY | RTLD_NOLOAD);
#ifndef ENCORE_TEST_CODING_KEYS             // the test runs on a newer system, with a protocol of its own
    if (!core || dlsym(core, "$ss22CodingKeyRepresentableMp")) return;
#endif
    void *encode = dlsym(core, "$sSDsSERzSER_rlE6encode2toys7Encoder_p_tKF"), *decode = dlsym(core, "$sSDsSeRzSeR_rlE4fromSDyxq_Gs7Decoder_p_tKcfC");
    EncoreHookFunction hook = encoreHookFunction();
    if (!hook || !encode || !decode) return;
    hook(encode, (void *)encoreDictionaryEncodeEntry, &encoreOriginalDictionary[0]);
    hook(decode, (void *)encoreDictionaryDecode, &encoreOriginalDictionary[1]);
}
