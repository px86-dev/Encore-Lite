#pragma once
#include <stdio.h>
#include <string.h>

// The protocol as older compilers wrote it, by its name: `So9NSCopying`, or `6Module5Proto` for one of Swift's own. The runtime finds the Objective-C
// protocol itself then, which enc_existential has to do for a synthetic descriptor, and that takes a function hook. It counts differently
// for substitutions (`A`, and `0` for the words of an identifier), so only a name without any can have it. 0: not this one.
static inline size_t enc_protocol_text(const char *protocol, char *out, size_t room) {
    if (!protocol || !*protocol || !room) return 0;
    size_t length = strlen(protocol);
    if (strncmp(protocol, "_Tt", 3)) {
        for (size_t i = 0; i < length; i++) if ((unsigned char)protocol[i] >= 0x80) return 0;
        int n = snprintf(out, room, "So%zu%s", length, protocol);
        return n > 0 && (size_t)n < room ? (size_t)n : 0;
    }
    if (length < 6 || protocol[3] != 'P' || protocol[length - 1] != '_') return 0;
    const char *at = protocol + 4, *end = protocol + length - 1;
    for (int part = 0; part < 2; part++) {              // module, name
        size_t n = 0; const char *digits = at;
        while (at < end && *at >= '0' && *at <= '9' && n < 4096) n = n * 10 + (size_t)(*at++ - '0');
        if (at == digits || *digits == '0' || !n || n > (size_t)(end - at)) return 0;
        at += n;
    }
    size_t n = (size_t)(end - protocol) - 4;
    if (at != end || n >= room) return 0;
    memcpy(out, protocol + 4, n);
    return n;
}

static inline int enc_has_substitution(const char *name, size_t len) {
    for (size_t i = 0; i < len; i++) {
        unsigned char c = (unsigned char)name[i];
        if (c >= 0x01 && c <= 0x17) i += 4;
        else if (c >= 0x18 && c <= 0x1f) i += 8;
        else if (c == 'A' || c == '0') return 1;
    }
    return 0;
}
