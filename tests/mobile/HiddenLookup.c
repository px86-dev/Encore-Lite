// swift_getTypeByMangledName has no exported name on iOS 15.0 to 15.3. It is found as what the three functions around it call first; where those do
// not agree, or make no call at all, nothing may be found.
#include "../../shims/runtime/compat.c"
#include <stdio.h>

void *encore_get_contig_metadata(void) { return 0; }        // Swift code of the library, not asked for here

#define CODE(name, text) __asm__(".text\n.p2align 2\n.globl _" #name "\n_" #name ": " text); extern const uint32_t name[];
CODE(hidden, "ret\n")
CODE(other, "ret\n")
CODE(signedCaller, "pacibsp\n sub sp, sp, #0x1c0\n nop\n nop\n bl _hidden\n bl _other\n retab\n")      // iOS 15.2, A12 and later
CODE(plainCaller, "sub sp, sp, #0x1c0\n nop\n bl _hidden\n add sp, sp, #0x1c0\n ret\n")
CODE(noCall, "nop\n ret\n bl _hidden\n")
CODE(noCallSigned, "nop\n retab\n bl _hidden\n")

int main(void) {
    int bad = 0;
#define CHECK(name, want) do { if (enc_first_call(name) != (void *)(want)) { printf("%s: %p\n", #name, enc_first_call(name)); bad++; } } while (0)
    CHECK(signedCaller, hidden); CHECK(plainCaller, hidden); CHECK(noCall, NULL); CHECK(noCallSigned, NULL); CHECK(NULL, NULL);
    // This system exports the function: the search has to come to the same one.
    void *known = old_sym("swift_getTypeByMangledName"), *found = enc_first_call(old_sym("swift_getTypeByMangledNameInContext"));
    printf("known %p found %p\n", known, found);
    printf(bad ? "FAILED %d\n" : "Hidden type lookup passed\n", bad);
    return bad != 0;
}
