// iOS 15's Swift gets the plain type for a protocol whose types are given, `any Clock<Duration>`: how much of its description is that.
#define ENCORE_IOS15
#include "../../shims/runtime/compat.c"
#include <stdio.h>

void *encore_get_contig_metadata(void) { return 0; }        // Swift code of the library, not asked for here

int main(void) {
    int bad = 0;
#define CHECK(text, want) do { size_t n = enc_shape_prefix(text); if (n != strlen(want) || memcmp(text, want, n)) { printf("%s: %.*s\n", text, (int)n, text); bad++; } } while (0)
    CHECK("s5Clock_ps8DurationV0B0RtzXP", "s5Clock_p");
    CHECK("4Main11my_protocol_px5ValueRtzXP", "4Main11my_protocol_p");
    CHECK("4Main1P_Xlx5ValueRtzXP", "4Main1P_Xl");
    CHECK("4Main1P_AA3BoxCXcx5ValueRtzXP", "4Main1P_AA3BoxCXc");
    CHECK("ypRi_s_Ri0_sXPXp", "yp");            // any (~Copyable & ~Escapable).Type
    CHECK("4Main3BoxC", "");
    struct { int32_t flags, text; } metatype = {2, 0}, plain = {0, 0};
    if (!enc_shape_is_metatype(&metatype, 1) || enc_shape_is_metatype(&plain, 1)) { printf("metatypes\n"); bad++; }
    // The protocol itself, from "Self: P" behind "Value == x": a private protocol has no name that the runtime finds.
    static struct { uint32_t flags; int32_t text; uint16_t counts[4], given[4]; struct { uint32_t flags; int32_t who, what; } required[2]; int32_t protocol[6]; char x[4], self[8]; } shape =
        {.flags = 0x1900, .counts = {2, 2, 3, 0}, .given = {1, 0, 1, 0}, .required = {{.flags = 1}, {.flags = 0x80}}, .protocol = {0x10043}, .x = "x", .self = "qd__"};
    shape.required[0].who = (int32_t)(shape.x - (char *)&shape.required[0].who);
    shape.required[1].who = (int32_t)(shape.self - (char *)&shape.required[1].who);
    shape.required[1].what = (int32_t)((char *)shape.protocol - (char *)&shape.required[1].what);
    uintptr_t protocols[2] = {0}; size_t any = 0;
    if (enc_shape_protocols(&shape, 1, protocols, 2, &any) != 1 || protocols[0] != (uintptr_t)shape.protocol || any != 1) { printf("requirements\n"); bad++; }
    shape.protocol[0] = 0x43;                   // only for classes
    if (enc_shape_protocols(&shape, 1, protocols, 2, &any) != 1 || any != 0) { printf("requirements of a class\n"); bad++; }
    printf(bad ? "FAILED %d\n" : "Names of protocols passed\n", bad);
    return bad != 0;
}
