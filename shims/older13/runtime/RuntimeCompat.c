// Swift runtime entry points added after iOS 13.1, emitted by newer compilers,
// plus libSystem symbols absent from 17A860.
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach/mach.h>
#include <objc/runtime.h>
#include <os/log.h>
#include <pthread.h>
#include <signal.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/ucontext.h>
#include <unistd.h>

// MARK: - libSystem symbols added in iOS 14

__attribute__((visibility("default")))
int __darwin_check_fd_set_overflow(int fd, const void *buf, int check) {
    (void)buf;
    if (fd < 0) return 0;
    if (!check && fd >= 1024) return 0;
    return 1;
}

__attribute__((visibility("default")))
bool _dyld_shared_cache_contains_path(const char *path) {
    if (!path || !*path) return false;
    // iOS 13.1 has no public shared-cache query; return false so callers fall
    // back to normal filesystem/dyld handling.
    return false;
}

// MARK: - Swift runtime helpers

typedef const void *(*enc13_tbm_fn)(const char *, size_t, const void *, const void *const *);
typedef const void *(*enc13_fn_meta_fn)(size_t, const void *const *, const uint32_t *, const void *);

static enc13_tbm_fn g_enc13_orig_tbm;
static enc13_fn_meta_fn g_enc13_orig_fn_meta;
static pthread_once_t g_enc13_core_once = PTHREAD_ONCE_INIT;

static void enc13_resolve_core(void) {
    void *core = dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_NOLOAD | RTLD_LAZY);
    if (!core) core = dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_LAZY);
    if (core) {
        g_enc13_orig_tbm = (enc13_tbm_fn)dlsym(core, "swift_getTypeByMangledNameInContext");
        g_enc13_orig_fn_meta = (enc13_fn_meta_fn)dlsym(core, "swift_getFunctionTypeMetadata");
    }
}

static enc13_tbm_fn enc13_orig_tbm(void) {
    pthread_once(&g_enc13_core_once, enc13_resolve_core);
    return g_enc13_orig_tbm;
}

static enc13_fn_meta_fn enc13_orig_fn_meta(void) {
    pthread_once(&g_enc13_core_once, enc13_resolve_core);
    return g_enc13_orig_fn_meta;
}

// Standard _Concurrency ("Sc*") substitutions exported by libswift_Concurrency.dylib.
struct enc13_sc_entry {
    char code;
    const char *sym; // without leading underscore for dlsym
    const void *desc;
};

static struct enc13_sc_entry g_sc_table[] = {
    {'A', "$sScAMp", NULL},
    {'F', "$sScFMp", NULL},
    {'I', "$sScIMp", NULL},
    {'f', "$sScfMp", NULL},
    {'i', "$sSciMp", NULL},
    {'C', "$sScCMn", NULL},
    {'E', "$sScEMn", NULL},
    {'G', "$sScGMn", NULL},
    {'J', "$sScJMn", NULL},
    {'M', "$sScMMn", NULL},
    {'P', "$sScPMn", NULL},
    {'S', "$sScSMn", NULL},
    {'T', "$sScTMn", NULL},
    {'c', "$sSccMn", NULL},
    {'e', "$sSceMn", NULL},
    {'g', "$sScgMn", NULL},
    {'s', "$sScsMn", NULL},
    {'t', "$sSctMn", NULL},
};

static struct enc13_sc_entry *enc13_find_sc(char code) {
    size_t count = sizeof(g_sc_table) / sizeof(g_sc_table[0]);
    for (size_t i = 0; i < count; i++) {
        if (g_sc_table[i].code == code) {
            if (!g_sc_table[i].desc) {
                g_sc_table[i].desc = dlsym(RTLD_DEFAULT, g_sc_table[i].sym);
            }
            return g_sc_table[i].desc ? &g_sc_table[i] : NULL;
        }
    }
    return NULL;
}

#define ENC13_REL_LIMIT ((intptr_t)0x7f000000)

typedef struct enc13_arena {
    char *base;
    char *next;
    char *end;
    struct enc13_arena *link;
} enc13_arena;

typedef struct enc13_cache_entry {
    const char *key;
    size_t len;
    const char *value;
    size_t vlen;
    struct enc13_cache_entry *link;
} enc13_cache_entry;

static pthread_mutex_t g_sc_mu = PTHREAD_MUTEX_INITIALIZER;
static enc13_arena *g_sc_arenas;
static enc13_cache_entry *g_sc_cache[256];

static int enc13_in_range(const void *a, const void *b) {
    intptr_t d = (intptr_t)a - (intptr_t)b;
    return d > -ENC13_REL_LIMIT && d < ENC13_REL_LIMIT;
}

static char *enc13_alloc_near(const void *near, size_t size) {
    size_t aligned = (size + 7u) & ~(size_t)7u;
    for (enc13_arena *a = g_sc_arenas; a; a = a->link) {
        if (enc13_in_range(a->base, near) && enc13_in_range(a->end, near) &&
            (size_t)(a->end - a->next) >= aligned) {
            char *p = a->next;
            a->next += aligned;
            return p;
        }
    }
    size_t arena = aligned > 0x40000 ? (aligned + 0x3fffu) & ~(size_t)0x3fffu : 0x40000;
    static const intptr_t steps[] = {
        0x10000000, -0x10000000, 0x30000000, -0x30000000, 0x50000000, -0x50000000
    };
    for (unsigned k = 0; k < sizeof(steps) / sizeof(steps[0]); k++) {
        uintptr_t hint = ((uintptr_t)near + (uintptr_t)steps[k]) & ~(uintptr_t)0x3fffu;
        char *m = (char *)mmap((void *)hint, arena, PROT_READ | PROT_WRITE,
                               MAP_PRIVATE | MAP_ANON, -1, 0);
        if (m == MAP_FAILED) continue;
        if (!enc13_in_range(m, near) || !enc13_in_range(m + arena, near)) {
            munmap(m, arena);
            continue;
        }
        enc13_arena *a = (enc13_arena *)malloc(sizeof(*a));
        if (!a) {
            munmap(m, arena);
            return NULL;
        }
        a->base = m;
        a->next = m + aligned;
        a->end = m + arena;
        a->link = g_sc_arenas;
        g_sc_arenas = a;
        return m;
    }
    static char reserve[1 << 20] __attribute__((aligned(16384)));
    static bool reserve_used;
    if (!reserve_used && aligned <= sizeof(reserve) &&
        enc13_in_range(reserve, near) &&
        enc13_in_range(reserve + sizeof(reserve), near)) {
        enc13_arena *a = (enc13_arena *)malloc(sizeof(*a));
        if (!a) return NULL;
        reserve_used = true;
        a->base = reserve;
        a->next = reserve + aligned;
        a->end = reserve + sizeof(reserve);
        a->link = g_sc_arenas;
        g_sc_arenas = a;
        return reserve;
    }
    return NULL;
}

static bool enc13_parse_id_span(const char *name, size_t len, size_t i, size_t *end_out) {
    if (i >= len || name[i] < '1' || name[i] > '9') return false;
    size_t id_len = 0;
    size_t j = i;
    while (j < len && name[j] >= '0' && name[j] <= '9') {
        size_t digit = (size_t)(name[j] - '0');
        if (id_len > (len - j - 1) / 10) return false;
        id_len = id_len * 10 + digit;
        if (id_len > len - j - 1) return false;
        j++;
    }
    if (id_len == 0 || j + id_len > len) return false;
    *end_out = j + id_len;
    return true;
}

static bool enc13_parse_backref_span(const char *name, size_t len, size_t i, size_t *end_out) {
    if (i >= len || name[i] != 'A') return false;
    size_t j = i + 1;
    while (j < len && name[j] >= 'a' && name[j] <= 'z') j++;
    if (j < len && name[j] >= 'A' && name[j] <= 'Z') {
        *end_out = j + 1;
        return true;
    }
    return false;
}

static const char *enc13_shape_text(const void *shape, int unique) {
    if (!shape) return NULL;
    const int32_t *text = (const int32_t *)shape + (unique ? 1 : 2);
    return (const char *)text + *text;
}

static size_t enc13_shape_prefix(const char *shape) {
    if (!shape) return 0;
    size_t i = 0;
    while (shape[i] && i < 1024) {
        unsigned char c = (unsigned char)shape[i];
        if (c >= 0x01 && c <= 0x17) {
            i += 5;
            continue;
        }
        if (c >= 0x18 && c <= 0x1f) {
            i += 9;
            continue;
        }
        if (c >= '1' && c <= '9') {
            size_t id_len = 0;
            size_t j = i;
            while (shape[j] >= '0' && shape[j] <= '9' && j < 1024) {
                id_len = id_len * 10 + (size_t)(shape[j] - '0');
                j++;
            }
            if (id_len > 0 && j + id_len <= 1024) {
                i = j + id_len;
                continue;
            }
        }
        if (c == '_' && shape[i + 1] == 'p') return i + 2;
        i++;
    }
    return 0;
}

static bool enc13_copy_relocated(char *to, const char *from, size_t len) {
    size_t i = 0;
    while (i < len) {
        unsigned char c = (unsigned char)from[i];
        if (c >= 0x01 && c <= 0x17) {
            if (i + 5 > len) return false;
            int32_t old_rel = 0;
            memcpy(&old_rel, from + i + 1, 4);
            intptr_t target = (intptr_t)(from + i + 1) + (intptr_t)old_rel;
            intptr_t new_rel_wide = target - (intptr_t)(to + i + 1);
            if (new_rel_wide < INT32_MIN || new_rel_wide > INT32_MAX) return false;
            int32_t new_rel = (int32_t)new_rel_wide;
            to[i] = (char)c;
            memcpy(to + i + 1, &new_rel, 4);
            i += 5;
            continue;
        }
        if (c >= 0x18 && c <= 0x1f) {
            if (i + 9 > len) return false;
            memcpy(to + i, from + i, 9);
            i += 9;
            continue;
        }
        to[i] = from[i];
        i++;
    }
    return true;
}

static bool enc13_skip_extended_existential(const char *name, size_t len, size_t i, size_t *end_out) {
    size_t k = i + 5;
    int open = 1;
    while (k < len && open > 0) {
        unsigned char t = (unsigned char)name[k];
        if (t == 0x0a || t == 0x0b) {
            if (k + 5 > len) return false;
            open++;
            k += 5;
            continue;
        }
        if (t >= 0x01 && t <= 0x17) {
            if (k + 5 > len) return false;
            k += 5;
            continue;
        }
        if (t >= 0x18 && t <= 0x1f) {
            if (k + 9 > len) return false;
            k += 9;
            continue;
        }
        if (t >= '1' && t <= '9') {
            size_t span_end = 0;
            if (enc13_parse_id_span(name, len, k, &span_end)) {
                k = span_end;
                continue;
            }
        }
        if (t == 'S' && k + 1 < len) {
            if (name[k + 1] == 'c' && k + 2 < len) {
                k += 3;
                continue;
            }
            k += 2;
            continue;
        }
        if (t == 'A') {
            size_t span_end = 0;
            if (enc13_parse_backref_span(name, len, k, &span_end)) {
                k = span_end;
                continue;
            }
        }
        if (t == 'X' && k + 1 < len && name[k + 1] == 'j') {
            open--;
            k += 2;
            continue;
        }
        k++;
    }
    if (open != 0) return false;
    *end_out = k;
    return true;
}

static bool enc13_ref_is_missing(const char *name, size_t i, size_t len) {
    if (i + 5 > len || name[i] != 0x02) return false;
    int32_t off = 0;
    memcpy(&off, name + i + 1, 4);
    const void *const *slot = (const void *const *)(name + i + 1 + off);
    return *slot == NULL;
}

static bool enc13_has_missing_type_ref(const char *name, size_t len) {
    size_t i = 0;
    while (i < len) {
        unsigned char c = (unsigned char)name[i];
        if (c >= 0x01 && c <= 0x17) {
            if (i + 5 > len) return false;
            if (enc13_ref_is_missing(name, i, len)) return true;
            i += 5;
            continue;
        }
        if (c >= 0x18 && c <= 0x1f) {
            if (i + 9 > len) return false;
            i += 9;
            continue;
        }
        if (c >= '1' && c <= '9') {
            size_t span_end = 0;
            if (enc13_parse_id_span(name, len, i, &span_end)) {
                i = span_end;
                continue;
            }
        }
        i++;
    }
    return false;
}

static const char *enc13_objc_protocol_name(const char *ref) {
    int32_t off = 0, off2 = 0;
    memcpy(&off, ref, 4);
    const char *loc = ref + off;
    memcpy(&off2, loc, 4);
    void *const *slot = (void *const *)(loc + off2);
    const void *proto = *slot;
    const char *n = proto ? ((const char *const *)proto)[1] : NULL;
    return n && n[0] ? n : NULL;
}

typedef struct enc13_protocol {
    const char *name;
    const void *descriptor;
    struct enc13_protocol *link;
} enc13_protocol;

static enc13_protocol *g_protocols;

// Caller holds g_sc_mu.
static const void *enc13_protocol_descriptor(const char *name, const void *near) {
    for (enc13_protocol *p = g_protocols; p; p = p->link) {
        if ((p->name == name || strcmp(p->name, name) == 0) &&
            enc13_in_range(p->descriptor, near)) {
            return p->descriptor;
        }
    }
    size_t len = strlen(name);
    // module: flags, parent, name | protocol: flags, parent, name, nReqSig, nReqs, assocNames | strings
    int32_t *m = (int32_t *)enc13_alloc_near(near, 9 * 4 + 4 + len + 1);
    if (!m) return NULL;
    int32_t *d = m + 3;
    char *strings = (char *)(m + 9);
    memcpy(strings, "__C", 4);
    memcpy(strings + 4, name, len + 1);
    m[0] = 0x40; // unique module descriptor
    m[1] = 0;
    m[2] = (int32_t)(strings - (char *)&m[2]);
    d[0] = 0x43; // unique protocol descriptor
    d[1] = (int32_t)((char *)m - (char *)&d[1]);
    d[2] = (int32_t)(strings + 4 - (char *)&d[2]);
    d[3] = d[4] = d[5] = 0;
    enc13_protocol *p = (enc13_protocol *)malloc(sizeof(*p));
    if (p) {
        p->name = name;
        p->descriptor = d;
        p->link = g_protocols;
        g_protocols = p;
    }
    return d;
}

static bool enc13_is_sc_candidate(const char *name, size_t len, size_t i) {
    if (i + 3 > len) return false;
    if (name[i] != 'S' || name[i + 1] != 'c') return false;
    return enc13_find_sc(name[i + 2]) != NULL;
}

static bool enc13_needs_translation(const char *name, size_t len) {
    size_t i = 0;
    while (i < len) {
        unsigned char c = (unsigned char)name[i];
        if (c == 0x0a || c == 0x0b) {
            if (i + 5 <= len) return true;
        }
        if (c == 0x0c) {
            if (i + 5 <= len) return true;
        }
        if ((c == 0x01 || c == 0x02) && i + 7 <= len &&
            name[i + 5] == 'Y' && name[i + 6] == 'c') {
            return true;
        }
        if (c >= 0x01 && c <= 0x17) {
            if (i + 5 > len) return false;
            if (enc13_ref_is_missing(name, i, len)) return true;
            i += 5;
            continue;
        }
        if (c >= 0x18 && c <= 0x1f) {
            if (i + 9 > len) return false;
            i += 9;
            continue;
        }
        if (c >= '1' && c <= '9') {
            size_t span_end = 0;
            if (enc13_parse_id_span(name, len, i, &span_end)) {
                i = span_end;
                continue;
            }
        }
        if (c == 'S') {
            if (enc13_is_sc_candidate(name, len, i)) return true;
            if (i + 1 < len) {
                i += 2;
                continue;
            }
        }
        if (c == 'A') {
            size_t span_end = 0;
            if (enc13_parse_backref_span(name, len, i, &span_end)) {
                i = span_end;
                continue;
            }
        }
        if ((c == 'X' || c == 'Q') && i + 1 < len) {
            i += 2;
            continue;
        }
        if (c == 'Y' && i + 1 < len && (name[i + 1] == 'b' || name[i + 1] == 'a')) {
            return true;
        }
        i++;
    }
    return false;
}

static const char *enc13_translate_mangled(const char *name, size_t len, size_t *out_len) {
    *out_len = len;
    if (!name || !len || !enc13_needs_translation(name, len)) return NULL;

    Dl_info di;
    memset(&di, 0, sizeof(di));
    bool cacheable = dladdr(name, &di) != 0;

    pthread_mutex_lock(&g_sc_mu);
    size_t bucket = (((uintptr_t)name >> 3) ^ len) % 256;
    if (cacheable) {
        for (enc13_cache_entry *e = g_sc_cache[bucket]; e; e = e->link) {
            if (e->key == name && e->len == len) {
                const char *val = e->value;
                *out_len = e->vlen;
                pthread_mutex_unlock(&g_sc_mu);
                return val;
            }
        }
    }

    // Pass 1: compute output size, slot count, and pre-resolve 0x0c synthetic descriptors
    // before allocating the output buffer.
    size_t text_cap = 0;
    size_t sc_count = 0;
    bool changed = false;
    bool ok = true;
    size_t i = 0;
    while (i < len) {
        unsigned char c = (unsigned char)name[i];
        if (c == 0x0a || c == 0x0b) {
            if (i + 5 > len) { ok = false; break; }
            int32_t rel = 0;
            memcpy(&rel, name + i + 1, 4);
            const char *shape = name + i + 1 + rel;
            const char *text = enc13_shape_text(shape, c == 0x0a);
            size_t prefix = enc13_shape_prefix(text);
            size_t end = 0;
            if (!prefix || !enc13_skip_extended_existential(name, len, i, &end)) {
                ok = false;
                break;
            }
            text_cap += prefix;
            changed = true;
            i = end;
            continue;
        }
        if (c == 0x0c) {
            if (i + 5 > len) { ok = false; break; }
            const char *proto = enc13_objc_protocol_name(name + i + 1);
            const void *desc = proto ? enc13_protocol_descriptor(proto, name) : NULL;
            if (!desc) { ok = false; break; }
            text_cap += 5;
            changed = true;
            i += 5;
            continue;
        }
        if ((c == 0x01 || c == 0x02) && i + 7 <= len &&
            name[i + 5] == 'Y' && name[i + 6] == 'c') {
            changed = true;
            i += 7;
            continue;
        }
        if (c >= 0x01 && c <= 0x17) {
            if (i + 5 > len) { ok = false; break; }
            if (enc13_ref_is_missing(name, i, len)) {
                if (i + 5 < len && name[i + 5] == 'y') { ok = false; break; }
                text_cap += 2;
                changed = true;
                i += 5;
                continue;
            }
            text_cap += 5;
            i += 5;
            continue;
        }
        if (c >= 0x18 && c <= 0x1f) {
            if (i + 9 > len) { ok = false; break; }
            text_cap += 9;
            i += 9;
            continue;
        }
        if (c >= '1' && c <= '9') {
            size_t span_end = 0;
            if (enc13_parse_id_span(name, len, i, &span_end)) {
                text_cap += span_end - i;
                i = span_end;
                continue;
            }
        }
        if (c == 'S') {
            if (enc13_is_sc_candidate(name, len, i)) {
                if (i + 4 < len && name[i + 3] == 'Y' && name[i + 4] == 'c') {
                    changed = true;
                    i += 5;
                    continue;
                }
                text_cap += 5;
                sc_count++;
                changed = true;
                i += 3;
                continue;
            }
            if (i + 1 < len) {
                text_cap += 2;
                i += 2;
                continue;
            }
        }
        if (c == 'A') {
            size_t span_end = 0;
            if (enc13_parse_backref_span(name, len, i, &span_end)) {
                text_cap += span_end - i;
                i = span_end;
                continue;
            }
        }
        if ((c == 'X' || c == 'Q') && i + 1 < len) {
            text_cap += 2;
            i += 2;
            continue;
        }
        if (c == 'Y' && i + 1 < len && (name[i + 1] == 'b' || name[i + 1] == 'a')) {
            changed = true;
            i += 2;
            continue;
        }
        text_cap += 1;
        i += 1;
    }
    if (!ok || !changed) {
        pthread_mutex_unlock(&g_sc_mu);
        return NULL;
    }

    size_t text_aligned = (text_cap + 1 + 7u) & ~(size_t)7u;
    size_t total = text_aligned + sc_count * sizeof(const void *);
    char *buf = enc13_alloc_near(name, total);
    if (!buf) {
        pthread_mutex_unlock(&g_sc_mu);
        return NULL;
    }

    // Pass 2: emit translated mangled name with relocated relative references.
    const void **slots = (const void **)(buf + text_aligned);
    size_t slot_idx = 0;
    size_t at = 0;
    i = 0;
    while (i < len) {
        unsigned char c = (unsigned char)name[i];
        if (c == 0x0a || c == 0x0b) {
            if (i + 5 > len) { ok = false; break; }
            int32_t rel = 0;
            memcpy(&rel, name + i + 1, 4);
            const char *shape = name + i + 1 + rel;
            const char *text = enc13_shape_text(shape, c == 0x0a);
            size_t prefix = enc13_shape_prefix(text);
            size_t end = 0;
            if (!prefix || !enc13_skip_extended_existential(name, len, i, &end) ||
                !enc13_copy_relocated(buf + at, text, prefix)) {
                ok = false;
                break;
            }
            at += prefix;
            i = end;
            continue;
        }
        if (c == 0x0c) {
            if (i + 5 > len) { ok = false; break; }
            const char *proto = enc13_objc_protocol_name(name + i + 1);
            const void *desc = proto ? enc13_protocol_descriptor(proto, name) : NULL;
            if (!desc) { ok = false; break; }
            intptr_t rel_wide = (intptr_t)desc - (intptr_t)(buf + at + 1);
            if (rel_wide < INT32_MIN || rel_wide > INT32_MAX) { ok = false; break; }
            int32_t rel = (int32_t)rel_wide;
            buf[at] = 0x01;
            memcpy(buf + at + 1, &rel, 4);
            at += 5;
            i += 5;
            continue;
        }
        if ((c == 0x01 || c == 0x02) && i + 7 <= len &&
            name[i + 5] == 'Y' && name[i + 6] == 'c') {
            i += 7;
            continue;
        }
        if (c >= 0x01 && c <= 0x17) {
            if (i + 5 > len) { ok = false; break; }
            if (enc13_ref_is_missing(name, i, len)) {
                if (i + 5 < len && name[i + 5] == 'y') { ok = false; break; }
                buf[at++] = 'y';
                buf[at++] = 't';
                i += 5;
                continue;
            }
            int32_t old_rel = 0;
            memcpy(&old_rel, name + i + 1, 4);
            intptr_t target = (intptr_t)(name + i + 1) + (intptr_t)old_rel;
            intptr_t new_rel_wide = target - (intptr_t)(buf + at + 1);
            if (new_rel_wide < INT32_MIN || new_rel_wide > INT32_MAX) { ok = false; break; }
            int32_t new_rel = (int32_t)new_rel_wide;
            buf[at] = (char)c;
            memcpy(buf + at + 1, &new_rel, 4);
            at += 5;
            i += 5;
            continue;
        }
        if (c >= 0x18 && c <= 0x1f) {
            if (i + 9 > len) { ok = false; break; }
            memcpy(buf + at, name + i, 9);
            at += 9;
            i += 9;
            continue;
        }
        if (c >= '1' && c <= '9') {
            size_t span_end = 0;
            if (enc13_parse_id_span(name, len, i, &span_end)) {
                size_t span = span_end - i;
                memcpy(buf + at, name + i, span);
                at += span;
                i = span_end;
                continue;
            }
        }
        if (c == 'S') {
            if (enc13_is_sc_candidate(name, len, i)) {
                if (i + 4 < len && name[i + 3] == 'Y' && name[i + 4] == 'c') {
                    i += 5;
                    continue;
                }
                struct enc13_sc_entry *entry = enc13_find_sc(name[i + 2]);
                if (!entry || !entry->desc || slot_idx >= sc_count) { ok = false; break; }
                const void **slot = &slots[slot_idx++];
                *slot = entry->desc;
                intptr_t rel_wide = (intptr_t)slot - (intptr_t)(buf + at + 1);
                if (rel_wide < INT32_MIN || rel_wide > INT32_MAX) { ok = false; break; }
                int32_t rel = (int32_t)rel_wide;
                buf[at] = 0x02; // indirect symbolic reference
                memcpy(buf + at + 1, &rel, 4);
                at += 5;
                i += 3;
                continue;
            }
            if (i + 1 < len) {
                buf[at++] = name[i++];
                buf[at++] = name[i++];
                continue;
            }
        }
        if (c == 'A') {
            size_t span_end = 0;
            if (enc13_parse_backref_span(name, len, i, &span_end)) {
                size_t span = span_end - i;
                memcpy(buf + at, name + i, span);
                at += span;
                i = span_end;
                continue;
            }
        }
        if ((c == 'X' || c == 'Q') && i + 1 < len) {
            buf[at++] = name[i++];
            buf[at++] = name[i++];
            continue;
        }
        if (c == 'Y' && i + 1 < len && (name[i + 1] == 'b' || name[i + 1] == 'a')) {
            i += 2;
            continue;
        }
        buf[at++] = name[i++];
    }

    if (!ok) {
        pthread_mutex_unlock(&g_sc_mu);
        return NULL;
    }
    buf[at] = '\0';

    if (cacheable) {
        enc13_cache_entry *ce = (enc13_cache_entry *)malloc(sizeof(*ce));
        if (ce) {
            ce->key = name;
            ce->len = len;
            ce->value = buf;
            ce->vlen = at;
            ce->link = g_sc_cache[bucket];
            g_sc_cache[bucket] = ce;
        }
    }
    pthread_mutex_unlock(&g_sc_mu);
    *out_len = at;
    return buf;
}

static void enc13_log_failed(const char *name, size_t len, bool translated) {
    static int budget = 40;
    if (budget <= 0) return;
    budget--;
    Dl_info di;
    memset(&di, 0, sizeof(di));
    const char *image = "?";
    unsigned long offset = 0;
    if (dladdr(name, &di) && di.dli_fname) {
        const char *slash = strrchr(di.dli_fname, '/');
        image = slash ? slash + 1 : di.dli_fname;
        offset = (unsigned long)(name - (const char *)di.dli_fbase);
    }
    char text[160];
    size_t n = 0;
    for (size_t i = 0; i < len && n + 4 < sizeof(text); i++) {
        unsigned char c = (unsigned char)name[i];
        if (c >= 0x20 && c < 0x7f) {
            text[n++] = (char)c;
        } else {
            n += (size_t)snprintf(text + n, sizeof(text) - n, "\\%02x", c);
            if (c >= 0x01 && c <= 0x17) i += 4;
        }
    }
    text[n] = '\0';
    os_log_error(OS_LOG_DEFAULT,
                 "encore13: type lookup failed%{public}s %{public}s+0x%lx len=%zu %{public}s",
                 translated ? " (translated)" : "", image, offset, len, text);
}

__attribute__((visibility("default")))
const void *swift_getTypeByMangledNameInContext(const char *name, size_t length,
    const void *context, const void *const *arguments) {
    enc13_tbm_fn lookup = enc13_orig_tbm();
    if (!lookup) return NULL;
    if (!name || !length) return lookup(name, length, context, arguments);
    bool has_missing = enc13_has_missing_type_ref(name, length);
    if (!has_missing) {
        const void *result = lookup(name, length, context, arguments);
        if (result) return result;
    }
    size_t tlen = 0;
    const char *translated = enc13_translate_mangled(name, length, &tlen);
    if (translated) {
        const void *result = lookup(translated, tlen, context, arguments);
        if (result) return result;
    }
    if (has_missing) {
        return lookup("yt", 2, NULL, NULL);
    }
    enc13_log_failed(name, length, translated != NULL);
    return NULL;
}

typedef struct enc13_existential_cache {
    const void *shape;
    int unique;
    const void *metadata;
    struct enc13_existential_cache *link;
} enc13_existential_cache;

static enc13_existential_cache *g_existential_cache[128];

static const void *enc13_plain_existential(const void *shape, int unique) {
    if (!shape) return NULL;
    size_t bucket = (((uintptr_t)shape >> 3) ^ (size_t)(unique ? 1 : 0)) % 128;
    pthread_mutex_lock(&g_sc_mu);
    for (enc13_existential_cache *e = g_existential_cache[bucket]; e; e = e->link) {
        if (e->shape == shape && e->unique == unique) {
            const void *meta = e->metadata;
            pthread_mutex_unlock(&g_sc_mu);
            return meta;
        }
    }
    const char *text = enc13_shape_text(shape, unique);
    size_t prefix = enc13_shape_prefix(text);
    char *copy = prefix ? enc13_alloc_near(text, prefix + 1) : NULL;
    if (!copy || !enc13_copy_relocated(copy, text, prefix)) {
        pthread_mutex_unlock(&g_sc_mu);
        return NULL;
    }
    copy[prefix] = '\0';
    pthread_mutex_unlock(&g_sc_mu);

    const void *meta = swift_getTypeByMangledNameInContext(copy, prefix, NULL, NULL);
    if (meta) {
        pthread_mutex_lock(&g_sc_mu);
        bool exists = false;
        for (enc13_existential_cache *e = g_existential_cache[bucket]; e; e = e->link) {
            if (e->shape == shape && e->unique == unique) {
                exists = true;
                break;
            }
        }
        if (!exists) {
            enc13_existential_cache *e = (enc13_existential_cache *)malloc(sizeof(*e));
            if (e) {
                e->shape = shape;
                e->unique = unique;
                e->metadata = meta;
                e->link = g_existential_cache[bucket];
                g_existential_cache[bucket] = e;
            }
        }
        pthread_mutex_unlock(&g_sc_mu);
    }
    return meta;
}

__attribute__((visibility("default")))
const void *swift_getExtendedExistentialTypeMetadata(const void *shape, const void *const *arguments) {
    (void)arguments;
    return enc13_plain_existential(shape, 0);
}

__attribute__((visibility("default")))
const void *swift_getExtendedExistentialTypeMetadata_unique(const void *shape, const void *const *arguments) {
    (void)arguments;
    return enc13_plain_existential(shape, 1);
}

__attribute__((visibility("default")))
const void *swift_getExtendedFunctionTypeMetadata(
    size_t flags, size_t diffKind,
    const void *const *params, const uint32_t *paramFlags,
    const void *result, const void *globalActor,
    uint32_t extFlags, const void *thrownError) {
    (void)diffKind;
    (void)globalActor;
    (void)extFlags;
    (void)thrownError;
    enc13_fn_meta_fn fn = enc13_orig_fn_meta();
    if (!fn) return NULL;
    size_t baseFlags = flags & 0x07ffffffu;
    const uint32_t *cleanParamFlags = NULL;
    uint32_t stackFlags[64];
    uint32_t *heapFlags = NULL;
    if ((baseFlags & 0x02000000u) && paramFlags != NULL) {
        size_t numParams = baseFlags & 0x0000ffffu;
        uint32_t *dst = stackFlags;
        if (numParams > 64) {
            heapFlags = (uint32_t *)malloc(numParams * sizeof(uint32_t));
            dst = heapFlags;
        }
        if (dst) {
            for (size_t k = 0; k < numParams; k++) {
                dst[k] = paramFlags[k] & 0x3ffu;
            }
            cleanParamFlags = dst;
        } else {
            baseFlags &= ~(size_t)0x02000000u;
        }
    }
    const void *meta = fn(baseFlags, params, cleanParamFlags, result);
    free(heapFlags);
    return meta;
}

// iOS 13.1 has the four-argument lookup; the metadata-state variant is iOS 13.4+.
__attribute__((visibility("default")))
const void *swift_getTypeByMangledNameInContextInMetadataState(size_t metadataState,
    const char *name, size_t length, const void *context, const void *const *arguments) {
    (void)metadataState;
    return swift_getTypeByMangledNameInContext(name, length, context, arguments);
}

// Swift 6 coroutine accessors allocate their frame through this entry point and free it with free().
__attribute__((visibility("default")))
void *swift_coroFrameAlloc(size_t size, uint32_t allocatorId) {
    (void)allocatorId;
    return malloc(size ? size : 1);
}

// Returning false makes newer stdlib bulk allocations fall back to the heap.
__attribute__((visibility("default")))
_Bool swift_stdlib_isStackAllocationSafe(size_t byteCount, size_t alignment) {
    (void)byteCount;
    (void)alignment;
    return 0;
}

// Debugger hook for typed throws; no runtime state is required for correct unwinding.
__attribute__((visibility("default")))
void swift_willThrowTypedImpl(void *value, const void *type, const void *errorConformance) {
    (void)value;
    (void)type;
    (void)errorConformance;
}

// MARK: - Opt-in crash diagnostic trap (avoids ReportCrash on emulators)

static char g_enc13_alt_stack[65536];

static inline uint64_t enc13_strip_pac(uint64_t addr) {
    return addr & 0x0000007fffffffffULL;
}

static void enc13_log_frame(const char *tag, uint64_t raw_addr) {
    uint64_t stripped = enc13_strip_pac(raw_addr);
    Dl_info di;
    memset(&di, 0, sizeof(di));
    const char *image = "?";
    const char *sym = "?";
    unsigned long long img_off = stripped;
    unsigned long long sym_off = 0;
    if (stripped && dladdr((void *)(uintptr_t)stripped, &di)) {
        if (di.dli_fname) {
            const char *slash = strrchr(di.dli_fname, '/');
            image = slash ? slash + 1 : di.dli_fname;
        }
        if (di.dli_fbase) {
            img_off = stripped - (uint64_t)(uintptr_t)di.dli_fbase;
        }
        if (di.dli_sname) {
            sym = di.dli_sname;
            if (di.dli_saddr) {
                sym_off = stripped - (uint64_t)(uintptr_t)di.dli_saddr;
            }
        }
    }
    os_log_fault(OS_LOG_DEFAULT,
                 "encore13_crash: %{public}s raw=0x%llx %{public}s+0x%llx %{public}s+0x%llx",
                 tag, (unsigned long long)raw_addr, image, img_off, sym, sym_off);
}

static void enc13_crash_handler(int sig, siginfo_t *si, void *uctx) {
    static volatile int in_handler = 0;
    if (__sync_fetch_and_add(&in_handler, 1) > 0) {
        _exit(128 + sig);
    }
    ucontext_t *uc = (ucontext_t *)uctx;
    uint64_t pc = 0, lr = 0, sp = 0, fp = 0, far = 0;
    uint32_t esr = 0;
    uint64_t si_addr = (uint64_t)(uintptr_t)(si ? si->si_addr : NULL);
    int si_code = si ? si->si_code : 0;

    if (uc && uc->uc_mcontext) {
        pc = (uint64_t)(uintptr_t)__darwin_arm_thread_state64_get_pc(uc->uc_mcontext->__ss);
        lr = (uint64_t)(uintptr_t)__darwin_arm_thread_state64_get_lr(uc->uc_mcontext->__ss);
        sp = (uint64_t)(uintptr_t)__darwin_arm_thread_state64_get_sp(uc->uc_mcontext->__ss);
        fp = (uint64_t)(uintptr_t)__darwin_arm_thread_state64_get_fp(uc->uc_mcontext->__ss);
        far = uc->uc_mcontext->__es.__far;
        esr = uc->uc_mcontext->__es.__esr;
    }

    os_log_fault(OS_LOG_DEFAULT,
                 "encore13_crash: sig=%d code=%d si_addr=0x%llx far=0x%llx esr=0x%x pc=0x%llx lr=0x%llx sp=0x%llx fp=0x%llx",
                 sig, si_code, (unsigned long long)si_addr, (unsigned long long)far, esr,
                 (unsigned long long)pc, (unsigned long long)lr,
                 (unsigned long long)sp, (unsigned long long)fp);

    if (uc && uc->uc_mcontext) {
        const uint64_t *x = uc->uc_mcontext->__ss.__x;
        os_log_fault(OS_LOG_DEFAULT,
                     "encore13_crash: x0=0x%llx x1=0x%llx x2=0x%llx x3=0x%llx x4=0x%llx x5=0x%llx x6=0x%llx x7=0x%llx",
                     (unsigned long long)x[0], (unsigned long long)x[1],
                     (unsigned long long)x[2], (unsigned long long)x[3],
                     (unsigned long long)x[4], (unsigned long long)x[5],
                     (unsigned long long)x[6], (unsigned long long)x[7]);
    }

    enc13_log_frame("PC", pc);
    enc13_log_frame("LR", lr);

    uint64_t cur_fp = enc13_strip_pac(fp);
    for (int frame = 0; frame < 24; frame++) {
        if (cur_fp == 0 || (cur_fp & 7u) != 0) break;
        uint64_t pair[2] = {0, 0};
        vm_size_t out_sz = 0;
        kern_return_t kr = vm_read_overwrite(mach_task_self(),
                                             (vm_address_t)cur_fp,
                                             sizeof(pair),
                                             (vm_address_t)pair,
                                             &out_sz);
        if (kr != KERN_SUCCESS || out_sz != sizeof(pair)) break;
        char tag[16];
        snprintf(tag, sizeof(tag), "F%02d", frame);
        enc13_log_frame(tag, pair[1]);
        uint64_t next_fp = enc13_strip_pac(pair[0]);
        if (next_fp <= cur_fp) break;
        cur_fp = next_fp;
    }

    _exit(128 + sig);
}

static bool enc13_should_arm_crash_trap(void) {
    if (getenv("ENCORE_CATCH_CRASH") != NULL) return true;
    char exe[1024];
    uint32_t sz = sizeof(exe);
    if (_NSGetExecutablePath(exe, &sz) != 0) return false;
    char *slash = strrchr(exe, '/');
    if (!slash) return false;
    static const char flag[] = "encore_catch_sig.flag";
    size_t dir_len = (size_t)(slash - exe) + 1;
    if (dir_len + sizeof(flag) > sizeof(exe)) return false;
    memcpy(slash + 1, flag, sizeof(flag));
    return access(exe, F_OK) == 0;
}

__attribute__((constructor))
static void enc13_init_crash_trap(void) {
    if (!enc13_should_arm_crash_trap()) return;
    stack_t ss;
    memset(&ss, 0, sizeof(ss));
    ss.ss_sp = g_enc13_alt_stack;
    ss.ss_size = sizeof(g_enc13_alt_stack);
    sigaltstack(&ss, NULL);

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_sigaction = enc13_crash_handler;
    sa.sa_flags = SA_SIGINFO | SA_ONSTACK;
    sigemptyset(&sa.sa_mask);

    static const int sigs[] = {SIGSEGV, SIGBUS, SIGILL, SIGABRT, SIGTRAP};
    for (size_t i = 0; i < sizeof(sigs) / sizeof(sigs[0]); i++) {
        sigaction(sigs[i], &sa, NULL);
    }
    os_log_error(OS_LOG_DEFAULT, "encore13_crash: trap armed");
}
