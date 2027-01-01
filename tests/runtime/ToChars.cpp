// The library's std::to_chars against that of this Mac.
#include <charconv>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <limits>
#include <xlocale.h>
#define __asm__(name)
#include "../../shims/missing/runtime/ToChars.cpp"
#undef __asm__

static int bad;
template <typename T, typename F, typename G> void same(const char *what, T value, F ours, G theirs) {
    char a[1200], b[1200]; Result x = ours(a, a + sizeof a); std::to_chars_result y = theirs(b, b + sizeof b);
    const size_t n = (size_t)(x.end - a), m = (size_t)(y.ptr - b);
    if (x.error != (int)y.ec || n != m || memcmp(a, b, n)) { if (bad++ < 12) printf("%s %a: %.*s, not %.*s\n", what, (double)value, (int)n, a, (int)m, b); }
}
template <typename T> void all(T v) {
    same("plain", v, [&](char *a, char *b) { return shortest(a, b, v, 0); }, [&](char *a, char *b) { return std::to_chars(a, b, v); });
    std::chars_format formats[] = {std::chars_format::scientific, std::chars_format::fixed, std::chars_format::general, std::chars_format::hex};
    for (auto f : formats) {
        if (f == std::chars_format::general && std::fabs(v) >= 1e6) { /* checked below with digits */ }
        same("format", v, [&](char *a, char *b) { return shortest(a, b, v, (int)f); }, [&](char *a, char *b) { return std::to_chars(a, b, v, f); });
        for (int n : {0, 1, 6, 17, 40}) same("digits", v, [&](char *a, char *b) { return precise(a, b, v, (int)f, n); }, [&](char *a, char *b) { return std::to_chars(a, b, v, f, n); });
    }
}
int main() {
    static_assert((int)std::chars_format::scientific == Scientific && (int)std::chars_format::fixed == Fixed && (int)std::chars_format::hex == Hex, "");
    const double some[] = {0, -0.0, 1, -1, 0.1, 0.2, 0.3, 1.5, 100, 123456, 1234567, 1e5, 1e6, 1e15, 1e16, 1e17, 1e21, 1e22, 1e23, 1e-4, 1e-5, 1e-7, 1e100, 1e-100, 3.14159265358979, 1.0 / 3, 5e-324, 1.7976931348623157e308,
                           2.2250738585072014e-308, 9007199254740992, INFINITY, -INFINITY, 299792458, 6.02214076e23};
    for (double v : some) { all(v); all((float)v); }
    srand48(7);
    for (int i = 0; i < 20000; i++) {
        unsigned long long r = (unsigned long long)mrand48() << 32 ^ (unsigned)mrand48(); double d; memcpy(&d, &r, 8); float f; memcpy(&f, &r, 4);
        if (std::isfinite(d)) same("random", d, [&](char *a, char *b) { return shortest(a, b, d, 0); }, [&](char *a, char *b) { return std::to_chars(a, b, d); });
        if (std::isfinite(f)) same("random", f, [&](char *a, char *b) { return shortest(a, b, f, 0); }, [&](char *a, char *b) { return std::to_chars(a, b, f); });
    }
    char few[2]; if (shortest(few, few + 2, 0.25, 0).error != EOVERFLOW) { puts("too little room"); bad++; }
    printf(bad ? "FAILED %d\n" : "std::to_chars passed\n", bad); return bad != 0;
}
