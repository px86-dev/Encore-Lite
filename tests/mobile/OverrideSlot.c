// Finds the runtime's place for a replacement in code like that of iOS 16 and of iOS 17.1 on the A12 and later, where a load comes in between
// (Duolingo without tweak injection). Not where the value is lost before the question, or where the place is taken.
#include "../../shims/runtime/compat.c"
#include <stdio.h>

void *encore_get_contig_metadata(void) { return 0; }        // Swift code of the library, not asked for here

#define SLOT(name, value) __asm__(".section __DATA,__data\n.p2align 3\n.globl _" name "_slot\n_" name "_slot: .quad " value "\n");
#define CODE(name, between) __asm__(".text\n.p2align 2\n.globl _" name "\n_" name ": nop\n adrp x8, _" name "_slot@PAGE\n ldr x26, [x8, _" name "_slot@PAGEOFF]\n" \
                                    between " cbz x26, 1f\n nop\n1: ret\n .space 256\n");
#define CASE(name, value, between) SLOT(#name, value) CODE(#name, between) extern const uint32_t name[]; extern void *name##_slot;
CASE(ios16, "0", "")
CASE(ios17, "0", " ldr x0, [x25, #0x18]\n")
CASE(lost, "0", " ldr x26, [x25, #0x18]\n")
CASE(taken, "1", "")

int main(void) {
    int bad = 0;
#define CHECK(name, want) do { int got = enc_set_override(name), set = name##_slot == (void *)enc_override_type_by_name; \
        if (got != want || set != want) { printf("%s: %d %d\n", #name, got, set); bad++; } } while (0)
    CHECK(ios16, 1); CHECK(ios17, 1); CHECK(lost, 0); CHECK(taken, 0);
    char text[64];
#define TEXT(protocol, want) do { size_t n = enc_protocol_text(protocol, text, sizeof text); \
        if (n != strlen(want) || memcmp(text, want, n)) { printf("%s: %.*s\n", protocol, (int)n, text); bad++; } } while (0)
    TEXT("NSCopying", "So9NSCopying"); TEXT("_TtP6Module5Proto_", "6Module5Proto"); TEXT("_TtP6Module5Prot_", ""); TEXT("_TtP6Module5Proto_x", "");
    TEXT("_TtP6ModuleP33_0123456789ABCDEF0123456789ABCDEF5Proto_", ""); TEXT("ANameThatIsLongerThanTheRoomThereIsForItInThisTestSoItIsNotTaken", "");
    // Swift's demangler reads both spellings of these alike (3633 names of the library and of apps were compared).
#define WORDS(name, want) do { enc_spelled w[ENC_SPELLED]; const size_t len = strlen(name); const int count = enc_spell_words(name, len, w); char got[256]; size_t n = 0; int k = 0; \
        for (size_t i = 0; count >= 0 && i < len;) if (k < count && w[k].from == i) { n += (size_t)sprintf(got + n, "%s", w[k].text); i = w[k++].to; } else got[n++] = name[i++]; \
        got[n] = 0; if (strcmp(count < 0 ? "-" : got, want)) { printf("%s: %s\n", name, count < 0 ? "-" : got); bad++; } } while (0)
    WORDS("Si15stringsProvider_Si07profileB0Sit", "Si15stringsProvider_Si15profileProviderSit");
    WORDS("Si13windowManager_Si03bigaB0t", "Si13windowManager_Si16bigwindowManagert");
    WORDS("Si13windowManager_Si0A0t", "Si13windowManager_Si6windowt"); WORDS("q0_3one_Sit", "q0_3one_Sit"); WORDS("SayAA_pG", "-"); WORDS("SA0A0", "-");
    printf(bad ? "FAILED %d\n" : "Place for a replacement passed\n", bad);
    return bad != 0;
}
