// std::to_chars for floating point: libc++ has it since iOS 16.3, and apps for later systems link it without asking (LINE). As a stand-in it said that
// nothing was written. Without a format or a number of digits it gives the shortest text that reads back as the same value.
#include <cerrno>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <xlocale.h>

namespace {
struct Result { char *end; int error; };                    // to_chars_result: a pointer and an errc
enum Format { Scientific = 1, Fixed = 2, Hex = 4, General = 3 };

Result give(char *first, char *last, const char *text, size_t length) {
    if ((size_t)(last - first) < length) return {last, EOVERFLOW};       // errc::value_too_large
    memcpy(first, text, length);
    return {first + length, 0};
}
template <typename T> T parse(const char *text);
template <> float parse<float>(const char *text) { return strtof(text, nullptr); }
template <> double parse<double>(const char *text) { return strtod(text, nullptr); }

// Hexadecimal from the bits: printf rounds a tie down, and writes the smallest numbers another way. `digits` below 0: as many as there are.
template <typename T> size_t hexadecimal(char *out, size_t size, T value, int digits) {
    constexpr bool single = sizeof(T) == 4;
    constexpr int places = single ? 6 : 13, bits = single ? 23 : 52, bias = single ? 127 : 1023;
    uint64_t raw = 0; memcpy(&raw, &value, sizeof value);
    const bool minus = raw >> (sizeof(T) * 8 - 1) & 1; int exponent = (int)(raw >> bits & (single ? 0xff : 0x7ff));
    uint64_t all = raw & ((1ULL << bits) - 1);
    if (exponent) all |= 1ULL << bits; else exponent = all ? 1 : bias;                  // no leading 1: as small as it gets, or 0
    all <<= places * 4 - bits;
    int shown = digits;
    if (digits < 0) for (shown = places; shown && !(all >> (places - shown) * 4 & 15); shown--) {}
    if (const int drop = (places - shown) * 4; drop > 0) {
        const uint64_t rest = all & ((1ULL << drop) - 1), half = 1ULL << (drop - 1);
        all >>= drop; all += rest > half || (rest == half && all & 1);
    }
    const int kept = shown < places ? shown : places;
    size_t n = (size_t)snprintf(out, size, "%s%llu", minus ? "-" : "", all >> kept * 4);
    if (shown > 0) n += (size_t)snprintf(out + n, size - n, ".%0*llx", kept, all & ((1ULL << kept * 4) - 1));
    for (int i = kept; i < shown; i++) out[n++] = '0';
    return n + (size_t)snprintf(out + n, size - n, "p%+d", exponent - bias);
}
size_t print(char *buffer, size_t size, double value, int format, int digits) {
    char how[] = {'%', '.', '*', format == Scientific ? 'e' : format == Fixed ? 'f' : 'g', 0};
    return (size_t)snprintf_l(buffer, size, nullptr, how, digits, value);
}
template <typename T> Result special(char *first, char *last, T value, bool &done) {
    done = !std::isfinite(value);
    if (!done) return {};
    const char *text = std::isnan(value) ? (std::signbit(value) ? "-nan" : "nan") : value < 0 ? "-inf" : "inf";
    return give(first, last, text, strlen(text));
}
template <typename T> Result shortest(char *first, char *last, T value, int format) {
    bool done; Result r = special(first, last, value, done); if (done) return r;
    char science[64], fixed[512]; size_t s = 0; int digits = 0;
    if (format == Hex) return give(first, last, science, hexadecimal(science, sizeof science, value, -1));
    for (; digits <= 17; digits++) if ((s = print(science, sizeof science, value, Scientific, digits)) && parse<T>(science) == value) break;
    if (format == Scientific) return give(first, last, science, s);
    const int exponent = atoi(strchr(science, 'e') + 1), after = digits > exponent ? digits - exponent : 0;
    size_t f = print(fixed, sizeof fixed, value, Fixed, after);
    if (format == General) return exponent < -4 || exponent >= 6 ? give(first, last, science, s) : give(first, last, fixed, f);
    if (format == Fixed) return give(first, last, fixed, f);
    return f <= s ? give(first, last, fixed, f) : give(first, last, science, s);         // no format: the shorter one
}
template <typename T> Result precise(char *first, char *last, T value, int format, int digits) {
    bool done; Result r = special(first, last, value, done); if (done) return r;
    if (digits < 0) digits = 6;
    const size_t size = (size_t)digits + 400; char small[1024], *text = size <= sizeof small ? small : (char *)malloc(size);
    if (!text) return {last, EOVERFLOW};
    r = give(first, last, text, format == Hex ? hexadecimal(text, size, value, digits) : print(text, size, value, format, digits));
    if (text != small) free(text);
    return r;
}
}

// long double is double on iOS.
#define EXPORT extern "C" __attribute__((visibility("default")))
#define KIND(type, letter) \
    EXPORT Result encore_to_chars_##letter(char *first, char *last, type value) __asm__("__ZNSt3__18to_charsEPcS0_" #letter); \
    Result encore_to_chars_##letter(char *first, char *last, type value) { return shortest(first, last, value, 0); } \
    EXPORT Result encore_to_chars_##letter##f(char *first, char *last, type value, int format) __asm__("__ZNSt3__18to_charsEPcS0_" #letter "NS_12chars_formatE"); \
    Result encore_to_chars_##letter##f(char *first, char *last, type value, int format) { return shortest(first, last, value, format); } \
    EXPORT Result encore_to_chars_##letter##fi(char *first, char *last, type value, int format, int digits) __asm__("__ZNSt3__18to_charsEPcS0_" #letter "NS_12chars_formatEi"); \
    Result encore_to_chars_##letter##fi(char *first, char *last, type value, int format, int digits) { return precise(first, last, value, format, digits); }
KIND(float, f)
KIND(double, d)
extern "C" {
__attribute__((visibility("default"))) Result encore_to_chars_e(char *a, char *b, long double v) __asm__("__ZNSt3__18to_charsEPcS0_e");
Result encore_to_chars_e(char *a, char *b, long double v) { return shortest(a, b, (double)v, 0); }
__attribute__((visibility("default"))) Result encore_to_chars_ef(char *a, char *b, long double v, int f) __asm__("__ZNSt3__18to_charsEPcS0_eNS_12chars_formatE");
Result encore_to_chars_ef(char *a, char *b, long double v, int f) { return shortest(a, b, (double)v, f); }
__attribute__((visibility("default"))) Result encore_to_chars_efi(char *a, char *b, long double v, int f, int n) __asm__("__ZNSt3__18to_charsEPcS0_eNS_12chars_formatEi");
Result encore_to_chars_efi(char *a, char *b, long double v, int f, int n) { return precise(a, b, (double)v, f, n); }
}
