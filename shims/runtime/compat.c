#include "CrashNote.c"
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <dlfcn.h>
#include <stdlib.h>
#include <pthread.h>
#include <objc/runtime.h>
#include <unistd.h>
#include <fcntl.h>
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <os/log.h>
#include <execinfo.h>
#include "../common/ElleKit.h"

// Some local baseline objects call these diagnostics. In regular builds
// they must never inspect arbitrary arguments, write to disk or redirect stderr.
void encore_dbg2(const char *tag, void *a, void *b) {}
uint64_t encore_stub_hit(uint32_t id) { return 0; }

void *g_encore_orig_bridge = 0;
extern void *encore_get_contig_metadata(void);
__attribute__((constructor))
static void encore_init_static_array_meta(void) {
    extern unsigned char encore_static_array_meta[512] __asm__("_$ss20__StaticArrayStorageCN");
    void *dst = (void *)encore_static_array_meta;
    void *src = encore_get_contig_metadata();
    if (dst && src) {
        memcpy(dst, src, 512);
    }
    // On iOS 15.6 the original bridge lives in the Swift Foundation overlay, not Foundation.framework; looking it up
    // through RTLD_DEFAULT would find this library's own symbol and recurse.
    void *orig = 0;
    const char *bridge = "$sSa10FoundationE19_bridgeToObjectiveCSo7NSArrayCyF";
    for (int i = 0; i < 2 && !orig; i++) {
        void *fh = dlopen(i == 0 ? "/System/Library/Frameworks/Foundation.framework/Foundation" : "/usr/lib/swift/libswiftFoundation.dylib", RTLD_LAZY);
        if (fh) orig = dlsym(fh, bridge);
    }
    if (!orig) orig = dlsym(RTLD_DEFAULT, bridge);
    g_encore_orig_bridge = orig;
}

typedef struct encore_qent { void *q; void *w; struct encore_qent *next; } encore_qent;
static pthread_mutex_t g_qmu = PTHREAD_MUTEX_INITIALIZER;
static encore_qent *g_qhead = 0;
void *encore_queue_put_if_absent(void *q, void *w) {
    pthread_mutex_lock(&g_qmu);
    for (encore_qent *e = g_qhead; e; e = e->next) {
        if (e->q == q) { void *old = e->w; pthread_mutex_unlock(&g_qmu); return old; }
    }
    encore_qent *e = (encore_qent *)malloc(sizeof(encore_qent));
    e->q = q; e->w = w; e->next = g_qhead; g_qhead = e;
    pthread_mutex_unlock(&g_qmu);
    return w;
}

// Resolve the original runtime entry point in libswiftCore itself: this
// library also defines some of these names to wrap them for rewritten apps.
static void *old_sym(const char *name) {
    static void *core;
    if (!core) core = dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_LAZY | RTLD_NOLOAD);
    void *fn = core ? dlsym(core, name) : NULL;
    return fn ? fn : dlsym(RTLD_DEFAULT, name);
}

// ---------------------------------------------------------------------------
// Swift 6 compilers reference Objective-C protocols in mangled names with
// symbolic-reference kind 0x0c. iOS 16's demangler only knows kinds 0x01-0x0b
// and returns NULL for the whole type, so `any SomeObjCProtocol` (and every
// type containing it) fails to resolve. Rewrite such references to a kind 0x01
// reference to a synthetic `__C` protocol descriptor (enc_protocol_descriptor).
//
// iOS 16 only accepts 4-byte relative symbolic references, so a translated
// copy must stay within +/-2 GB of everything it references: copies are
// allocated from arenas mapped next to the original name. Each translation is
// cached for the life of the process (the names are static image data), so a
// nested lookup on the same thread never invalidates an outer one.

#include <mach/mach.h>
#include <mach-o/loader.h>
#include <os/log.h>
#include <unistd.h>
#include <sys/mman.h>

#define ENC_REL_LIMIT ((intptr_t)0x7f000000)

typedef struct enc_arena { char *base, *next, *end; struct enc_arena *link; } enc_arena;
typedef struct enc_entry { const char *key; size_t len; const char *value; size_t vlen; struct enc_entry *link; } enc_entry;
static pthread_mutex_t g_mangle_mu = PTHREAD_MUTEX_INITIALIZER;
static enc_arena *g_arenas;
static enc_entry *g_mangle_table[1024];

static int enc_in_range(const void *a, const void *b) {
    intptr_t d = (intptr_t)a - (intptr_t)b;
    return d > -ENC_REL_LIMIT && d < ENC_REL_LIMIT;
}

// An unused hole between two segments of the image containing `near`, big enough for `size` bytes and clear of
// earlier arenas. A relinked framework keeps the shared cache's segment spacing: it reserves over 1 GB of which
// these holes are never used, and the loaded frameworks together can leave no other address in range free.
static char *enc_image_hole(const void *near, size_t size) {
    Dl_info di;
    if (!dladdr(near, &di) || !di.dli_fbase) return NULL;
    const struct mach_header_64 *mh = di.dli_fbase;
    // A shared-cache image's segment gaps hold other images, never free memory.
    if (mh->magic != MH_MAGIC_64 || (mh->flags & MH_DYLIB_IN_CACHE)) return NULL;
    uintptr_t start[32], end[32], text = 0;
    unsigned n = 0;
    const struct load_command *lc = (const void *)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const void *)((const char *)lc + lc->cmdsize)) {
        const struct segment_command_64 *seg = (const void *)lc;
        if (lc->cmd != LC_SEGMENT_64 || !seg->vmsize || n == 32) continue;
        if (!strcmp(seg->segname, SEG_TEXT)) text = seg->vmaddr;
        start[n] = seg->vmaddr; end[n] = seg->vmaddr + seg->vmsize; n++;
    }
    uintptr_t slide = (uintptr_t)mh - text, page = (uintptr_t)getpagesize();
    for (unsigned i = 0; i < n; i++) {
        uintptr_t hole = ((end[i] + slide + page - 1) & ~(page - 1)) + page, limit = UINTPTR_MAX;
        for (unsigned j = 0; j < n; j++)
            if (start[j] >= end[i] && start[j] + slide < limit) limit = (start[j] + slide) & ~(page - 1);
        if (limit == UINTPTR_MAX) continue;            // past the last segment: not this image's memory
        for (enc_arena *a = g_arenas; a; a = a->link)
            if ((uintptr_t)a->base < limit && (uintptr_t)a->end > hole) hole = (uintptr_t)a->end;
        if (hole + size + page > limit || !enc_in_range((void *)hole, near) || !enc_in_range((void *)(hole + size), near))
            continue;
        // MAP_FIXED replaces whatever is there: only take memory that is still dyld's empty reservation.
        vm_address_t at = hole;
        vm_size_t length = 0;
        natural_t depth = 1024;
        struct vm_region_submap_info_64 info;
        mach_msg_type_number_t count = VM_REGION_SUBMAP_INFO_COUNT_64;
        if (vm_region_recurse_64(mach_task_self(), &at, &length, &depth, (vm_region_recurse_info_t)&info, &count) != KERN_SUCCESS
            || at > hole || at + length < hole + size || info.share_mode != SM_EMPTY || info.user_tag)
            continue;
        void *m = mmap((void *)hole, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON | MAP_FIXED, -1, 0);
        if (m != MAP_FAILED) return m;
    }
    return NULL;
}

// Memory for `size` bytes within relative range of `near`. Caller holds the lock.
static char *enc_alloc_near(const void *near, size_t size) {
    for (enc_arena *a = g_arenas; a; a = a->link)
        if (enc_in_range(a->base, near) && enc_in_range(a->end, near) && (size_t)(a->end - a->next) >= size) {
            char *p = a->next; a->next += (size + 7) & ~(size_t)7; return p;
        }
    size_t arena = size > 0x40000 ? (size + 0x3fff) & ~(size_t)0x3fff : 0x40000;
    static const intptr_t steps[] = {0x10000000, -0x10000000, 0x30000000, -0x30000000, 0x50000000, -0x50000000};
    for (unsigned k = 0; k < sizeof steps / sizeof *steps; k++) {
        uintptr_t hint = ((uintptr_t)near + steps[k]) & ~(uintptr_t)0x3fff;
        char *m = mmap((void *)hint, arena, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
        if (m == MAP_FAILED) continue;
        if (!enc_in_range(m, near) || !enc_in_range(m + arena, near)) { munmap(m, arena); continue; }
        enc_arena *a = malloc(sizeof *a);
        if (!a) { munmap(m, arena); return NULL; }
        a->base = m; a->next = m; a->end = m + arena; a->link = g_arenas; g_arenas = a;
        a->next += (size + 7) & ~(size_t)7;
        return m;
    }
    // Names in an app's own binary have no hole to use. This library loads right after the app, so its
    // zero-filled reserve (no memory until written) is normally in range.
    static char reserve[1 << 20] __attribute__((aligned(16384)));
    static int reserve_used;
    char *m = NULL;
    if (!reserve_used && size <= sizeof reserve && enc_in_range(reserve, near) && enc_in_range(reserve + sizeof reserve, near)) {
        reserve_used = 1;
        m = reserve;
        arena = sizeof reserve;
    }
    if (!m) m = enc_image_hole(near, arena);
    enc_arena *a = m ? malloc(sizeof *a) : NULL;
    if (a) {
        a->base = m; a->next = m + ((size + 7) & ~(size_t)7); a->end = m + arena; a->link = g_arenas; g_arenas = a;
        return m;
    }
    os_log_error(OS_LOG_DEFAULT, "encore: no memory in reach of %p", near);
    return NULL;
}

// Objective-C runtime name of the protocol behind a 0x0c reference at `ref`
// (the 4 operand bytes): rel32 -> rel32 -> __objc_protorefs slot -> protocol_t.
static const char *enc_objc_protocol_name(const char *ref) {
    int32_t off = 0, off2 = 0;
    memcpy(&off, ref, 4);
    const char *loc = ref + off;
    memcpy(&off2, loc, 4);
    void *const *slot = (void *const *)(loc + off2);
    const void *proto = *slot;
    // protocol_t->mangledName (e.g. _TtP6Module5Proto_), which objc_getProtocol()
    // accepts; protocol_getName() would return the demangled Module.Proto.
    const char *n = proto ? ((const char *const *)proto)[1] : NULL;
    return n && n[0] ? n : NULL;
}

// Walk symbolic references (0x01-0x17: 4 bytes, 0x18-0x1f: 8 bytes).
static int enc_has_objc_protocol_ref(const char *name, size_t len) {
    for (size_t i = 0; i < len;) {
        unsigned char c = (unsigned char)name[i];
        if (c >= 0x01 && c <= 0x17) { if (c == 0x0c) return 1; i += 5; }
        else if (c >= 0x18 && c <= 0x1f) i += 9;
        else i++;
    }
    return 0;
}

// A missing type (weak NULL slot behind an indirect 0x02 reference) used as a
// generic argument or tuple element can be replaced in place by `()`. As the
// head of a bound generic (followed by `y`) it cannot.
static int enc_ref_is_missing(const char *name, size_t i, size_t len) {
    if (name[i] != 0x02 || i + 5 > len) return 0;
    int32_t off; memcpy(&off, name + i + 1, 4);
    const void *const *slot = (const void *const *)(name + i + 1 + off);
    return *slot == NULL;
}

// A fake Swift context descriptor for the Objective-C protocol `name`: protocol `name` in module `__C`, which
// iOS 16's runtime resolves with objc_getProtocol(). Referencing it with symbolic kind 0x01 keeps the
// demangler's substitution numbering identical to the original 0x0c reference (one entry). Cached per name.
typedef struct enc_protocol { const char *name; const void *descriptor; struct enc_protocol *link; } enc_protocol;
static enc_protocol *g_protocols;
static const void *enc_protocol_descriptor(const char *name, const void *near) {
    for (enc_protocol *p = g_protocols; p; p = p->link)
        if (p->name == name && enc_in_range(p->descriptor, near)) return p->descriptor;
    size_t len = strlen(name);
    // module: flags, parent, name  |  protocol: flags, parent, name, nReqSig, nReqs, assocNames  |  strings
    int32_t *m = (int32_t *)enc_alloc_near(near, 9 * 4 + 4 + len + 1);
    if (!m) return NULL;
    int32_t *d = m + 3;
    char *strings = (char *)(m + 9);
    memcpy(strings, "__C", 4);
    memcpy(strings + 4, name, len + 1);
    m[0] = 0x40;                                        // unique module descriptor
    m[1] = 0;
    m[2] = (int32_t)(strings - (char *)&m[2]);
    d[0] = 0x43;                                        // unique protocol descriptor
    d[1] = (int32_t)((char *)m - (char *)&d[1]);
    d[2] = (int32_t)(strings + 4 - (char *)&d[2]);
    d[3] = d[4] = d[5] = 0;
    enc_protocol *p = malloc(sizeof *p);
    if (p) { p->name = name; p->descriptor = d; p->link = g_protocols; g_protocols = p; }
    return d;
}

// Where the lists of conformances that make a pack (`HX`) begin and end, in a name. Only the library for iOS 17 has this
// (tweak/ios17/compat/PackNames17.cpp); for iOS 16 lookup.cpp reads such names itself.
enum { ENC_PACKS = 16 };
__attribute__((weak, visibility("hidden")))
unsigned encore_pack_conformances(const char *name, size_t len, unsigned max, size_t *begin, size_t *end) { return 0; }

static int enc_has_pack_conformance(const char *name, size_t len) {
    if (!memmem(name, len, "HX", 2)) return 0;
    for (size_t i = 0; i + 2 <= len; i++) {
        unsigned char c = (unsigned char)name[i];
        if (c >= 0x01 && c <= 0x17) i += 4;
        else if (c >= 0x18 && c <= 0x1f) i += 8;
        else if (c == 'H' && name[i + 1] == 'X') return 1;
    }
    return 0;
}

// The protocol as older compilers wrote it, by its name: `So9NSCopying`, or `6Module5Proto` for one of Swift's own. The runtime finds the Objective-C
// protocol itself then, which enc_existential has to do for a synthetic descriptor, and that takes a function hook. It counts differently
// for substitutions (`A`, and `0` for the words of an identifier), so only a name without any can have it. 0: not this one.
static size_t enc_protocol_text(const char *protocol, char *out, size_t room) {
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
// A protocol's name in the text brings words and shifts the numbers of what comes later, which can refer to earlier words ("07profileB0") and types ("AC").
// The words can be written out: the identifiers that have some, with their whole text. -1 if something else counts, or if this is not understood.
enum { ENC_SPELLED = 48 };
typedef struct { size_t from, to; char text[128]; } enc_spelled;
static int enc_spell_words(const char *name, size_t len, enc_spelled *out) {
    struct { const char *at; size_t length; } words[26]; int known = 0, count = 0; char before = 0;
    for (size_t i = 0; i < len;) {
        const unsigned char c = (unsigned char)name[i]; const char next = i + 1 < len ? name[i + 1] : 0;
        if (c >= 0x01 && c <= 0x17) { i += 5; before = 0; continue; }
        if (c >= 0x18 && c <= 0x1f) { i += 9; before = 0; continue; }
        if (c < '0' || c > '9') {
            if (c == 'A') return -1;                        // a type that was there before
            const size_t step = c == 'S' && next == 'c' ? 3 : c == 'S' || c == 'X' || c == 'Y' || c == 'H' ? 2 : 1;     // "SA", "YA" and "HA" are something else
            before = step == 1 ? (char)c : 0; i += step; continue;
        }
        if (before == 'q' || before == 'd') {               // the number of a generic parameter
            while (i < len && name[i] >= '0' && name[i] <= '9') i++;
            before = 0; continue;
        }
        if (c == '0' && next == '0') return -1;             // Punycode
        size_t at = i, length = 0; int more = c == '0'; const int has = more; char text[128];
        if (more) at++;
        do {
            while (more && at < len && ((name[at] >= 'a' && name[at] <= 'z') || (name[at] >= 'A' && name[at] <= 'Z'))) {
                const int last = name[at] <= 'Z', word = name[at++] - (last ? 'A' : 'a');
                if (word >= known || length + words[word].length >= sizeof text) return -1;
                memcpy(text + length, words[word].at, words[word].length); length += words[word].length;
                if (last) more = 0;
            }
            if (at < len && name[at] == '0') { at++; break; }
            size_t n = 0; const size_t digits = at;
            while (at < len && name[at] >= '0' && name[at] <= '9' && n < 4096) n = n * 10 + (size_t)(name[at++] - '0');
            if (at == digits || !n || n > len - at) return -1;
            const char *part = name + at; size_t start = n;                 // start: of a word, n for none
            for (size_t k = 0; k <= n; k++) {
                const char l = k < n ? part[k] : 0, p = k ? part[k - 1] : 0;
                if (start < n && (l == '_' || !l || (!(p >= 'A' && p <= 'Z') && l >= 'A' && l <= 'Z'))) {
                    if (k - start >= 2 && known < 26) { words[known].at = part + start; words[known++].length = k - start; }
                    start = n;
                }
                if (start == n && k < n && !(l >= '0' && l <= '9') && l != '_') start = k;
            }
            if (has) { if (length + n >= sizeof text) return -1; memcpy(text + length, part, n); length += n; }
            at += n;
        } while (more);
        if (has) {
            if (count == ENC_SPELLED || !length || (text[0] >= '0' && text[0] <= '9')) return -1;
            text[length] = 0; out[count].from = i; out[count].to = at;
            if (snprintf(out[count].text, sizeof out->text, "%zu%s", length, text) >= (int)sizeof out->text) return -1;
            count++;
        }
        i = at; before = 0;
    }
    return count;
}
static const void *(*enc_orig_existential)(size_t, const void *, size_t, const uintptr_t *);

static int enc_has_missing_type_ref(const char *name, size_t len);
static const char *enc_translate_locked(const char *name, size_t len, size_t *out_len) {
    size_t begin[ENC_PACKS], end[ENC_PACKS];
    unsigned packs = enc_has_pack_conformance(name, len) ? encore_pack_conformances(name, len, ENC_PACKS, begin, end) : 0;
    if (!packs && !enc_has_missing_type_ref(name, len) && !enc_has_objc_protocol_ref(name, len)) return NULL;
    // Pass 1: output size. Missing types shrink to "yt"; every other reference keeps its length, or becomes a protocol's name.
    size_t need = packs * 6; char text[512];
    enc_spelled words[ENC_SPELLED]; int full = !enc_orig_existential && !packs ? enc_spell_words(name, len, words) : -1;
    const int spelled = full >= 0; if (!spelled) full = 0;
    int word = 0;
    for (size_t i = 0; i < len;) {
        unsigned char c = (unsigned char)name[i];
        if (word < full && words[word].from == i) { need += strlen(words[word].text); i = words[word++].to; continue; }
        if (enc_ref_is_missing(name, i, len)) {
            if (i + 5 < len && name[i + 5] == 'y') return NULL;
            need += 2; i += 5;
        } else if (c >= 0x01 && c <= 0x17) {
            const char *protocol = spelled && c == 0x0c ? enc_objc_protocol_name(name + i + 1) : NULL;
            size_t written = protocol ? enc_protocol_text(protocol, text, sizeof text) : 0;
            need += written > 5 ? written : 5; i += 5;
        } else if (c >= 0x18 && c <= 0x1f) return NULL;  // not produced for iOS 16 targets
        else { need++; i++; }
    }
    char *out = enc_alloc_near(name, need + 1);
    if (!out) return NULL;
    // Pass 2: write, re-basing relative references to their new position.
    size_t o = 0; word = 0;
    for (size_t i = 0; i < len;) {
        if (word < full && words[word].from == i) { const size_t n = strlen(words[word].text); memcpy(out + o, words[word].text, n); o += n; i = words[word++].to; continue; }
        for (unsigned p = 0; p < packs; p++) if (begin[p] == i) { memcpy(out + o, "SSSHHp", 6); o += 6; }
        unsigned char c = (unsigned char)name[i];
        int pack = 0;
        for (unsigned p = 0; p < packs; p++) pack |= end[p] == i;
        if (pack) { out[o++] = 'H'; out[o++] = 'C'; i += 2; continue; }
        if (enc_ref_is_missing(name, i, len)) {
            out[o++] = 'y'; out[o++] = 't'; i += 5;
        } else if (c >= 0x01 && c <= 0x17) {
            const char *target;
            if (c == 0x0c) {                            // Swift 6 Objective-C protocol reference
                const char *protocol = enc_objc_protocol_name(name + i + 1);
                size_t written = protocol && spelled ? enc_protocol_text(protocol, text, sizeof text) : 0;
                if (written) { memcpy(out + o, text, written); o += written; i += 5; continue; }
                target = protocol ? enc_protocol_descriptor(protocol, name) : NULL;
                if (!target) return NULL;
                c = 0x01;
            } else {
                int32_t off; memcpy(&off, name + i + 1, 4);
                target = name + i + 1 + off;
            }
            intptr_t nd = target - (out + o + 1);
            if (nd <= -ENC_REL_LIMIT || nd >= ENC_REL_LIMIT) return NULL;
            int32_t noff = (int32_t)nd;
            out[o] = (char)c; memcpy(out + o + 1, &noff, 4);
            o += 5; i += 5;
        } else {
            out[o++] = name[i++];
        }
    }
    out[o] = 0;
    *out_len = o;
    return out;
}

// An indirect symbolic reference (0x02) to a type that does not exist on this
// iOS version is a weak-linked NULL slot. Newer runtimes report the type as
// missing; iOS 16's dereferences the NULL and crashes. Check first.
static int enc_has_missing_type_ref(const char *name, size_t len) {
    for (size_t i = 0; i + 5 <= len;) {
        unsigned char c = (unsigned char)name[i];
        if (c >= 0x01 && c <= 0x17) {
            if (c == 0x02) {
                int32_t off; memcpy(&off, name + i + 1, 4);
                const void *const *slot = (const void *const *)(name + i + 1 + off);
                if (!*slot) return 1;
            }
            i += 5;
        } else if (c >= 0x18 && c <= 0x1f) i += 9;
        else i++;
    }
    return 0;
}

// With /private/var/tmp/encore-missing-types present, record each distinct mangled
// name that contained a missing type, with the image and offset of the GOT slot that
// was NULL. Matching the offset against `dyld_info -fixups` names the missing symbol.
static void enc_note_missing_type(const char *name, size_t len) {
    static int enabled = -1;
    static const char *seen[64];
    static int nseen;
    if (enabled < 0) enabled = access("/private/var/tmp/encore-missing-types", F_OK) == 0;
    if (!enabled) return;
    for (int k = 0; k < nseen; k++) if (seen[k] == name) return;
    if (nseen >= 64) return;
    seen[nseen++] = name;
    for (size_t i = 0; i + 5 <= len;) {
        unsigned char c = (unsigned char)name[i];
        if (c >= 0x01 && c <= 0x17) {
            if (c == 0x02) {
                int32_t off; memcpy(&off, name + i + 1, 4);
                const void *const *slot = (const void *const *)(name + i + 1 + off);
                if (!*slot) {
                    Dl_info di;
                    if (dladdr(slot, &di) && di.dli_fname) {
                        int fd = open("/private/var/tmp/encore-missing-types.txt", O_WRONLY | O_CREAT | O_APPEND, 0644);
                        if (fd >= 0) {
                            const char *base = strrchr(di.dli_fname, '/');
                            dprintf(fd, "[%d] %s+0x%lx\n", getpid(), base ? base + 1 : di.dli_fname,
                                    (unsigned long)((const char *)slot - (const char *)di.dli_fbase));
                            close(fd);
                        }
                    }
                }
            }
            i += 5;
        } else if (c >= 0x18 && c <= 0x1f) i += 9; else i++;
    }
}

// A name an app puts together in memory of its own (Claude keeps its names compressed): what is at its address, and near it, changes.
// Returns a copy that stays, the same one for the same name. References are compared by what they lead to.
typedef struct enc_kept { size_t len, refs; const char *name; struct enc_kept *link; const void *targets[]; } enc_kept;
static const char *enc_kept_name(const char *name, size_t len) {
    static enc_kept *table[256];
    size_t refs = 0;
    for (size_t i = 0; i < len; i++) if (name[i] >= 0x01 && name[i] <= 0x17) { if (i + 5 > len) return NULL; refs++; i += 4; }
    enc_kept *k = malloc(sizeof *k + refs * sizeof(void *));
    char *plain = malloc(len + 1);
    if (!k || !plain) { free(k); free(plain); return NULL; }
    memcpy(plain, name, len); plain[len] = 0;
    const void *near = (const void *)enc_kept_name; size_t hash = len, r = 0;     // this library has room for it
    for (size_t i = 0; i < len; i++) {
        unsigned char c = (unsigned char)name[i];
        hash = hash * 31 + c;
        if (c < 0x01 || c > 0x17) continue;
        int32_t off; memcpy(&off, name + i + 1, 4);
        const void *target = name + i + 1 + off;
        if (c == 0x02) target = *(const void *const *)target;
        else near = target;                         // has to be in reach
        k->targets[r++] = target; hash = hash * 31 + ((uintptr_t)target >> 2);
        memset(plain + i + 1, 0, 4); i += 4;
    }
    enc_kept **slot = &table[hash % (sizeof table / sizeof *table)];
    for (enc_kept *e = *slot; e; e = e->link) {
        if (e->len != len || e->refs != refs || memcmp(e->targets, k->targets, refs * sizeof(void *))) continue;
        size_t i = 0;
        while (i < len && e->name[i] == plain[i]) i += plain[i] >= 0x01 && plain[i] <= 0x17 ? 5 : 1;
        if (i >= len) { free(k); free(plain); return e->name; }
    }
    // The pointers of indirect references, then the name.
    char *out = enc_alloc_near(near, refs * sizeof(void *) + len + 1), *text = out + refs * sizeof(void *);
    if (out) {
        memcpy(text, plain, len + 1); r = 0;
        for (size_t i = 0; out && i < len; i++) {
            if (text[i] < 0x01 || text[i] > 0x17) continue;
            const void **cell = (const void **)out + r; *cell = k->targets[r];
            intptr_t off = (text[i] == 0x02 ? (const char *)cell : (const char *)k->targets[r]) - (text + i + 1);
            if (off <= -ENC_REL_LIMIT || off >= ENC_REL_LIMIT) { out = NULL; break; }
            int32_t rel = (int32_t)off; memcpy(text + i + 1, &rel, 4);
            r++; i += 4;
        }
    }
    free(plain);
    if (!out) { free(k); return NULL; }
    k->len = len; k->refs = refs; k->name = text; k->link = *slot; *slot = k;
    return text;
}

#ifdef ENCORE_IOS15
// `any Clock<Duration>`: a protocol whose associated types are given (Swift 5.7). A name has a reference to a description of its
// shape, the types, and "Xj". iOS 15's Swift knows neither. Such a value is laid out like one of `any Clock`, so that is what is said.
// `shape`: the text of the type in that description. The part that says which protocols: "s5Clock_p" of one, "<first>_<others>p" of several (Spotify,
// issue 304), the same with "Xl" for "p" when they are for classes, and with "Xc" when there is a superclass. "yp...", any (~Copyable & ~Escapable), is Any
// (CNBC). What comes after says what the types are, or what the value cannot do.
static int enc_is_lower(unsigned char c) { return c >= 'a' && c <= 'z'; }
static int enc_is_upper(unsigned char c) { return c >= 'A' && c <= 'Z'; }
static size_t enc_skip_identifier(const char *text, size_t i) {         // as Demangler::demangleIdentifier: a length and that many letters, words from before
    int words = 0, puny = 0;
    if (text[i] == '0') { i++; if (text[i] == '0') { i++; puny = 1; } else words = 1; }
    do {
        while (words && (enc_is_lower((unsigned char)text[i]) || enc_is_upper((unsigned char)text[i]))) if (enc_is_upper((unsigned char)text[i++])) words = 0;
        if (text[i] == '0') return i + 1;
        size_t length = 0;
        while (text[i] >= '0' && text[i] <= '9' && length < 1024) length = length * 10 + (size_t)(text[i++] - '0');
        if (!length) return i;
        if (puny && text[i] == '_') i++;
        while (length-- && text[i]) i++;
    } while (words);
    return i;
}
static size_t enc_shape_prefix(const char *shape) {
    if (shape[0] == 'y' && shape[1] == 'p') return 2;
    int list = 0;                               // the "_" behind the first protocol
    for (size_t i = 0; shape[i] && i < 1024;) {
        const unsigned char c = (unsigned char)shape[i];
        if (c >= 0x01 && c <= 0x17) { i += 5; continue; }
        if (c >= 0x18 && c <= 0x1f) { i += 9; continue; }
        if (c >= '0' && c <= '9') { const size_t next = enc_skip_identifier(shape, i); if (next == i) return 0; i = next; continue; }
        if (c == 'A') {                         // something that was there before: "A", which one, and the last of them in a capital
            for (i++; shape[i] && !enc_is_upper((unsigned char)shape[i]) && shape[i] != '_'; i++) {}
            if (shape[i]) i++;
            continue;
        }
        if (c == 'S' && shape[i + 1]) { i += shape[i + 1] == 'c' && shape[i + 2] ? 3 : 2; continue; }       // of the standard library, by a letter
        if (c == 'p' && list) return i + 1;
        if (c == 'X' && (shape[i + 1] == 'l' || shape[i + 1] == 'c')) return i + 2;
        list |= c == '_'; i++;
    }
    return 0;
}
// `any Clock<Duration>.Type` has the same description but for its kind, 2: the type is that of a metatype, which holds other words (LINE).
static int enc_shape_is_metatype(const void *shape, int unique) { return (((const uint32_t *)shape)[unique ? 0 : 1] & 0xff) == 2; }
static const char *enc_shape_text(const void *shape, int unique) {     // {flags, text, ...}, one that is not unique has a cache in front
    const int32_t *text = (const int32_t *)shape + (unique ? 1 : 2);
    return (const char *)text + *text;
}
// Copies `len` bytes of a name to another place; what its references lead to stays the same.
static int enc_copy_name(char *to, const char *from, size_t len) {
    for (size_t i = 0; i < len;) {
        const unsigned char c = (unsigned char)from[i];
        if (c < 0x01 || c > 0x17) { to[i] = from[i]; i++; continue; }
        if (i + 5 > len) return 0;
        int32_t old; memcpy(&old, from + i + 1, 4);
        const intptr_t now = (from + i + 1 + old) - (to + i + 1);
        if (now <= -ENC_REL_LIMIT || now >= ENC_REL_LIMIT) return 0;
        const int32_t rel = (int32_t)now; to[i] = from[i]; memcpy(to + i + 1, &rel, 4); i += 5;
    }
    return 1;
}
static const char *enc_plain_existentials(const char *name, size_t len, size_t *out_len) {
    size_t shapes = 0, grown = len + 1;
    for (size_t i = 0; i < len;) {
        const unsigned char c = (unsigned char)name[i];
        if ((c == 0x0a || c == 0x0b) && i + 5 <= len) { shapes++; grown += 1024; }
        i += c >= 0x01 && c <= 0x17 ? 5 : c >= 0x18 && c <= 0x1f ? 9 : 1;
    }
    if (!shapes) return NULL;
    static struct known { const char *name; size_t len; const char *value; size_t vlen; struct known *link; } *known[64];
    struct known **slot = &known[(((uintptr_t)name >> 2) ^ len) % 64];
    pthread_mutex_lock(&g_mangle_mu);
    for (struct known *k = *slot; k; k = k->link) if (k->name == name && k->len == len) { *out_len = k->vlen; pthread_mutex_unlock(&g_mangle_mu); return k->value; }
    char *out = enc_alloc_near(name, grown); size_t at = 0; int good = out != NULL;
    for (size_t i = 0; good && i < len;) {
        const unsigned char c = (unsigned char)name[i];
        if (c == 0x0a || c == 0x0b) {
            int32_t off; memcpy(&off, name + i + 1, 4);
            const char *text = enc_shape_text(name + i + 1 + off, c == 0x0a); const size_t prefix = enc_shape_prefix(text);
            good = prefix && enc_copy_name(out + at, text, prefix); at += prefix;
            if (good && enc_shape_is_metatype(name + i + 1 + off, c == 0x0a)) { out[at++] = 'X'; out[at++] = 'p'; }
            int open = 1;
            for (i += 5; good && open;) {
                if (i + 1 >= len) { good = 0; break; }
                const unsigned char t = (unsigned char)name[i];
                if (t == 0x0a || t == 0x0b) open++;
                if (name[i] == 'X' && name[i + 1] == 'j') { open--; i += 2; } else i += t >= 0x01 && t <= 0x17 ? 5 : t >= 0x18 && t <= 0x1f ? 9 : 1;
            }
            continue;
        }
        const size_t step = c >= 0x01 && c <= 0x17 ? 5 : c >= 0x18 && c <= 0x1f ? 9 : 1;
        good = i + step <= len && enc_copy_name(out + at, name + i, step); i += step; at += step;
    }
    if (good) out[at] = 0;
    struct known *k = good ? malloc(sizeof *k) : NULL; Dl_info image;
    if (k && dladdr(name, &image)) { *k = (struct known){name, len, out, at, *slot}; *slot = k; } else free(k);
    pthread_mutex_unlock(&g_mangle_mu);
    *out_len = at;
    return good ? out : NULL;
}
// The protocols of a shape, from its requirements ("Self: P") instead of its text. The text has names only, and the runtime finds no private protocol by its
// name ("6Module5Proto33_...LL_p", with the file it is private to). A requirement leads to the description itself.
// {flags, text, counts of parameters, requirements, key arguments, more}, the same counts for what is given, then the requirements {flags, parameter, what}.
// Returns how many, -1 for what is not read here; `any`: 0 if only a class can have them (ProtocolClassConstraint).
static int enc_shape_protocols(const void *shape, int unique, uintptr_t *out, int room, size_t *any) {
    const char *at = (const char *)shape + (unique ? 0 : 4);
    uint32_t flags; uint16_t counts[4]; int found = 0;
    memcpy(&flags, at, 4); memcpy(counts, at + 8, 8); at += 16;
    if ((flags & 0x100) && !(flags & 0x1000)) return -1;            // lists of parameters that are not the usual ones
    if (flags & 0x2000) return -1;                                  // packs
    at += (flags & 0x100 ? 8 : 0) + (flags & 0x200 ? 4 : 0) + (flags & 0x400 ? 4 : 0);
    if (!(flags & 0x800)) at += (counts[0] + 3) & ~3;
    *any = 1;
    for (int i = 0; i < counts[1]; i++, at += 12) {
        uint32_t what; int32_t who, target; memcpy(&what, at, 4); memcpy(&who, at + 4, 4); memcpy(&target, at + 8, 4);
        if (strcmp(at + 4 + who, flags & 0x100 ? "qd__" : "x")) continue;                   // not Self
        if ((what & 0x1f) == 0x1f) { *any = 0; continue; }          // AnyObject
        if ((what & 0x1f) == 2) return -1;                          // a superclass
        if (what & 0x1f) continue;                                  // what its types are
        uintptr_t protocol = (uintptr_t)(at + 8 + (target & ~3));
        if (target & 1) protocol = *(const uintptr_t *)protocol;
        if (!protocol || found == room) return -1;
        if (target & 2) { protocol |= 1; *any = 0; }                // one of Objective-C
        else if (!(*(const uint32_t *)protocol >> 16 & 1)) *any = 0;
        out[found++] = protocol;
    }
    return found;
}
static const void *enc_required_existential(const void *shape, int unique) {
    uintptr_t protocols[16]; size_t any; const int count = enc_shape_protocols(shape, unique, protocols, 16, &any);
    if (count <= 0) return NULL;
    const void *(*make)(size_t, const void *, size_t, const uintptr_t *) = (const void *(*)(size_t, const void *, size_t, const uintptr_t *))old_sym("swift_getExistentialTypeMetadata");
    const void *type = make ? make(any, NULL, (size_t)count, protocols) : NULL;
    if (!type || !enc_shape_is_metatype(shape, unique)) return type;
    const void *(*meta)(const void *) = (const void *(*)(const void *))old_sym("swift_getExistentialMetatypeMetadata");
    return meta ? meta(type) : NULL;
}
static const void *enc_named_existential(const void *shape, int unique) {
    static const void *(*lookup)(const char *, size_t, const void *, const void *const *);
    if (!lookup) lookup = (const void *(*)(const char *, size_t, const void *, const void *const *))dlsym(RTLD_DEFAULT, "swift_getTypeByMangledNameInContext");
    const char *text = enc_shape_text(shape, unique); size_t prefix = enc_shape_prefix(text);
    pthread_mutex_lock(&g_mangle_mu);
    char *copy = prefix ? enc_alloc_near(text, prefix + 3) : NULL;
    pthread_mutex_unlock(&g_mangle_mu);
    if (!copy || !enc_copy_name(copy, text, prefix)) return NULL;
    if (enc_shape_is_metatype(shape, unique)) { copy[prefix++] = 'X'; copy[prefix++] = 'p'; }
    copy[prefix] = 0;
    return lookup(copy, prefix, NULL, NULL);
}
static const void *enc_plain_existential(const void *shape, int unique) {
    const void *type = enc_named_existential(shape, unique);
    return type ? type : enc_required_existential(shape, unique);
}
// Asked for by code of the app itself, once for each type: the result is kept there.
__attribute__((visibility("default"))) const void *swift_getExtendedExistentialTypeMetadata(const void *shape, const void *const *arguments) { return enc_plain_existential(shape, 0); }
__attribute__((visibility("default"))) const void *swift_getExtendedExistentialTypeMetadata_unique(const void *shape, const void *const *arguments) { return enc_plain_existential(shape, 1); }
#endif

// Hook libswiftCore's swift_getTypeByMangledName: see enc_hook_type_by_name.
typedef struct { uintptr_t word[4]; } enc_type_lookup;
typedef enc_type_lookup (*enc_fn_type_by_name)(size_t, const char *, size_t, const void *const *, const void *, const void *);
static enc_fn_type_by_name g_enc_orig_type_by_name;

static const char *encore_translate_mangled(const char *name, size_t len, size_t *out_len) {
    *out_len = len;
    if (!name || !len) return name;
#ifdef ENCORE_IOS15
    if (!g_enc_orig_type_by_name) {                 // with the hook, the names go to lookup.cpp first
        size_t plain = 0; const char *simple = enc_plain_existentials(name, len, &plain);
        if (simple) { name = simple; *out_len = len = plain; }
    }
#endif
    // A type that does not exist on this iOS version resolves to () where it is
    // a generic argument or tuple element, and the whole name becomes () where
    // it is the generic type itself. Newer runtimes report such names as
    // missing; iOS 16 dereferences the NULL reference and crashes. A stored
    // property of that type then takes no space, and the code that would use it
    // only runs where the type exists.
    int missing = enc_has_missing_type_ref(name, len);
    if (missing) enc_note_missing_type(name, len);
    if (!missing && !enc_has_objc_protocol_ref(name, len) && !enc_has_pack_conformance(name, len)) return name;
    Dl_info image;
    const int stays = dladdr(name, &image) != 0;
    pthread_mutex_lock(&g_mangle_mu);
    if (!stays) {
        const char *kept = enc_kept_name(name, len);
        if (!kept) { pthread_mutex_unlock(&g_mangle_mu); if (missing) { *out_len = 2; return "yt"; } return name; }
        name = kept;
    }
    size_t h = (((uintptr_t)name >> 3) ^ len) % (sizeof g_mangle_table / sizeof *g_mangle_table);
    for (enc_entry *e = g_mangle_table[h]; e; e = e->link)
        if (e->key == name && e->len == len) {
            const char *v = e->value; *out_len = e->vlen;
            pthread_mutex_unlock(&g_mangle_mu);
            return v;
        }
    size_t vlen = len;
    const char *v = enc_translate_locked(name, len, &vlen);
    enc_entry *e = malloc(sizeof *e);
    if (e) {
        e->key = name; e->len = len;
        e->value = v ? v : (missing ? "yt" : name); e->vlen = v ? vlen : (missing ? 2 : len);
        e->link = g_mangle_table[h]; g_mangle_table[h] = e;
    }
    pthread_mutex_unlock(&g_mangle_mu);
    if (!v) { if (missing) { *out_len = 2; return "yt"; } return name; }
    *out_len = vlen;
    return v;
}

// Failed-lookup trace (launchd: `launchctl setenv ENCORE_TRACE_LOOKUP 1`): re-run the lookup with
// swift_conformsToProtocol hooked and log each (type, protocol) conformance that does not exist.
struct enc_type_name { const char *data; uintptr_t length; };
static struct enc_type_name (*enc_get_type_name)(const void *, int);
static const void *(*enc_orig_conforms)(const void *, const void *);
static __thread int enc_tracing;
static int enc_trace_all;   // ENCORE_TRACE_CONFORMS: every failed conformance check of the launch
static int enc_conform_calls, enc_generic_calls;
static const void *enc_traced_conforms(const void *type, const void *protocol) {
    const void *witness = enc_orig_conforms(type, protocol);
    if (enc_tracing) enc_conform_calls++;
    if ((enc_tracing || enc_trace_all) && !witness && type && protocol) {
        const char *name = (const char *)protocol + 8 + *(const int32_t *)((const char *)protocol + 8);
        struct enc_type_name t = enc_get_type_name ? enc_get_type_name(type, 1) : (struct enc_type_name){"?", 1};
        // The protocol's module: follow parent context references to the module descriptor (kind 0).
        const char *context = (const char *)protocol, *module = "?";
        for (int depth = 0; depth < 8; depth++) {
            int32_t parent = *(const int32_t *)(context + 4);
            if (!parent) break;
            const char *next = context + 4 + (parent & ~1);
            context = (parent & 1) ? *(const char *const *)next : next;
            if (!context) break;
            if ((*(const uint32_t *)context & 0x1f) == 0) {
                module = context + 8 + *(const int32_t *)(context + 8);
                break;
            }
        }
        if (!enc_trace_all || !strncmp(module, "SwiftUI", 7)) {
            Dl_info ti = {0}, pi = {0};
            dladdr(type, &ti);
            dladdr(protocol, &pi);
            os_log_error(OS_LOG_DEFAULT, "encore: no conformance of %{public}.*s to %{public}s.%{public}s type=%p %{public}s protocol=%p %{public}s",
                         (int)t.length, t.data, module, name, type, ti.dli_fname ? ti.dli_fname : "?", protocol,
                         pi.dli_fname ? pi.dli_fname : "?");
            // A protocol from the system SwiftUI (not the ported one) means an iOS 16 binary is involved.
            if (pi.dli_fname && strstr(pi.dli_fname, "/System/Library/Frameworks/SwiftUI.framework")) {
                void *frames[96];
                int n = backtrace(frames, 96);
                for (int i = 1; i < n; i++) {
                    Dl_info fi = {0};
                    dladdr(frames[i], &fi);
                    const char *image = fi.dli_fname ? strrchr(fi.dli_fname, '/') : NULL;
                    if (image && !strcmp(image + 1, "libswiftCore.dylib")) continue;   // demangler recursion
                    os_log_error(OS_LOG_DEFAULT, "encore:   frame %d %{public}s+0x%lx %{public}s", i, image ? image + 1 : "?",
                                 (unsigned long)((char *)frames[i] - (char *)fi.dli_fbase), fi.dli_sname ? fi.dli_sname : "");
                }
            }
        }
    }
    return witness;
}

struct enc_response { const void *value; size_t state; };
static struct enc_response (*enc_orig_generic)(size_t, const void *const *, const void *);
static struct enc_response enc_traced_generic(size_t request, const void *const *args, const void *descriptor) {
    struct enc_response r = enc_orig_generic(request, args, descriptor);
    if (enc_tracing) enc_generic_calls++;
    if (enc_trace_all && descriptor) {
        Dl_info di = {0};
        if (dladdr(descriptor, &di) && di.dli_fname && strstr(di.dli_fname, "/System/Library/") && strstr(di.dli_fname, "SwiftUI")) {
            const char *name = (const char *)descriptor + 8 + *(const int32_t *)((const char *)descriptor + 8);
            os_log_error(OS_LOG_DEFAULT, "encore: system generic %{public}s from %{public}s", name, strrchr(di.dli_fname, '/') + 1);
        }
    }
    if (enc_tracing && descriptor) {
        const char *name = (const char *)descriptor + 8 + *(const int32_t *)((const char *)descriptor + 8);
        struct enc_type_name t = r.value && enc_get_type_name ? enc_get_type_name(r.value, 0) : (struct enc_type_name){"?", 1};
        os_log_error(OS_LOG_DEFAULT, "encore: generic %{public}s -> %{public}.*s state=%zu", name, (int)t.length, t.data,
                     r.state);
    }
    return r;
}

static void *enc_follow_branch(void *target) {
    if (target && (*(const uint32_t *)target & 0xfc000000) == 0x14000000) {
        int64_t imm = *(const uint32_t *)target & 0x03ffffff;
        if (imm & 0x02000000) imm -= 0x04000000;
        target = (char *)target + imm * 4;
    }
    return target;
}

static void enc_install_trace_hooks(void);

__attribute__((constructor))
static void enc_trace_conformances(void) {
    if (!getenv("ENCORE_TRACE_CONFORMS")) return;
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *n = _dyld_get_image_name(i);
        if (n && (strstr(n, "SwiftUI") || strstr(n, "SafariServices") || strstr(n, "EncoreModern") || strstr(n, "libswiftCore")))
            os_log_error(OS_LOG_DEFAULT, "encore: image %u/%u %{public}s", i, _dyld_image_count(), n);
    }
    enc_trace_all = 1;
    enc_install_trace_hooks();
}

static void enc_install_trace_hooks(void) {
    static int hooked;
    if (!hooked) {
        hooked = 1;
        EncoreHookFunction hook = encoreHookFunction();
        void *target = enc_follow_branch(old_sym("swift_conformsToProtocol"));
        enc_get_type_name = (struct enc_type_name (*)(const void *, int))old_sym("swift_getTypeName");
        if (hook && target) hook(target, (void *)enc_traced_conforms, (void **)&enc_orig_conforms);
        void *generic = enc_follow_branch(old_sym("swift_getGenericMetadata"));
        if (hook && generic) hook(generic, (void *)enc_traced_generic, (void **)&enc_orig_generic);
    }
}

static void enc_trace_lookup(const void *(*retry)(void *), void *context) {
    static int enabled = -1;
    if (enabled < 0) enabled = getenv("ENCORE_TRACE_LOOKUP") != NULL;
    if (!enabled) return;
    enc_install_trace_hooks();
    enc_tracing = 1;
    // Sanity check that the hooks fire at all: a lookup that must instantiate generic metadata.
    static const void *(*plain)(const char *, size_t, const void *, const void *const *);
    if (!plain) plain = (const void *(*)(const char *, size_t, const void *, const void *const *))old_sym("swift_getTypeByMangledNameInContext");
    const void *probe = plain ? plain("SaySaySaySiGGG", 14, NULL, NULL) : NULL;
    os_log_error(OS_LOG_DEFAULT, "encore: probe=%p generic=%d", probe, enc_generic_calls);
    retry(context);
    enc_tracing = 0;
    os_log_error(OS_LOG_DEFAULT, "encore: lookup trace done (hook=%d conforms=%d generic=%d)",
                 enc_orig_conforms != NULL, enc_conform_calls, enc_generic_calls);
}

// Log (to syslog, visible from a sandboxed app with idevicesyslog) every name the C entry points fail to
// resolve: these become NULL metadata and crash the app far from the cause. `image+offset` identifies the name.
static void enc_note_failed_name(const char *name, size_t len, int translated) {
    static int budget = 40;
    if (budget <= 0) return;
    budget--;
    Dl_info di; const char *image = "?"; unsigned long offset = 0;
    if (dladdr(name, &di) && di.dli_fname) {
        const char *b = strrchr(di.dli_fname, '/'); image = b ? b + 1 : di.dli_fname;
        offset = (unsigned long)(name - (const char *)di.dli_fbase);
    }
    char text[160]; size_t n = 0;
    for (size_t i = 0; i < len && n + 4 < sizeof text; i++) {
        unsigned char c = (unsigned char)name[i];
        if (c >= 0x20 && c < 0x7f) text[n++] = (char)c;
        else { n += (size_t)snprintf(text + n, sizeof text - n, "\\%02x", c); if (c >= 1 && c <= 0x17) i += 4; }
    }
    text[n] = 0;
    os_log_error(OS_LOG_DEFAULT, "encore: type name failed%{public}s %{public}s+0x%lx len=%zu %{public}s",
                 translated ? " (translated)" : "", image,
                 offset, len, text);
    encore_crash_note("type name failed: %s+0x%lx len=%zu %s", image, offset, len, text);
}

// Hook libswiftCore's swift_getTypeByMangledName when ElleKit is available.
// Every mangled-name lookup funnels through it: the C entry points, key
// paths, associated type witnesses and reflection. Without ElleKit, apps
// still reach the wrappers below through their rewritten imports.
//
// C++ signature: (MetadataRequest, StringRef, generic argument vector, two
// std::function substitution callbacks by address) returning
// TypeLookupErrorOr<TypeInfo>, which is 32 bytes and therefore returned through
// x8, exactly like this C struct.
// Names iOS 16 cannot decode (parameter packs and newer operators) are resolved
// by scripts/modern/swiftrt/proto/lookup.cpp, which replaces this weak default
// in builds that include it.
__attribute__((weak, visibility("hidden")))
int encore_resolve_type_name(size_t request, const char *name, size_t len, const void *const *args,
                             const void *substitution, int system_failed, enc_type_lookup *result) {
    return 0;
}

static enc_type_lookup enc_hook_type_by_name(size_t request, const char *name, size_t len, const void *const *args,
                                             const void *substitution, const void *witnesses) {
    enc_type_lookup result;
    // Without hooks nothing corrects what iOS makes of the synthetic protocol (enc_existential): a value with room for a witness table that is not there, and all
    // that comes behind it in a tuple is read from the wrong place (Waze and Uber on RootHide). The library's own reader knows such protocols.
    if (!enc_orig_existential && enc_has_objc_protocol_ref(name, len) && !enc_has_missing_type_ref(name, len) &&
        encore_resolve_type_name(request, name, len, args, substitution, 1, &result)) return result;
    size_t tlen = len;
    const char *tname = encore_translate_mangled(name, len, &tlen);
    if (encore_resolve_type_name(request, tname, tlen, args, substitution, 0, &result)) return result;
#ifdef ENCORE_IOS15
    size_t plain = 0; const char *simple = enc_plain_existentials(tname, tlen, &plain);
    if (simple) { tname = simple; tlen = plain; }
#endif
    enc_type_lookup system = g_enc_orig_type_by_name(request, tname, tlen, args, substitution, witnesses);
    // word[3] is the tag: 1 is a TypeLookupError.
    if ((system.word[3] & 0xff) == 1 && encore_resolve_type_name(request, tname, tlen, args, substitution, 1, &result)) return result;
    return system;
}

// The demangler hands a synthetic protocol descriptor (see enc_protocol_descriptor) to the existential type
// constructor as a Swift protocol, which would give the value a witness table slot the compiler did not. Swap
// it for the Objective-C protocol (ProtocolDescriptorRef with the low tag bit), which has none.
static const void *enc_existential(size_t constraint, const void *superclass, size_t count, const uintptr_t *protocols) {
    uintptr_t copy[count > 16 ? 1 : count + 1];
    if (count <= 16) {
        int changed = 0;
        for (size_t i = 0; i < count; i++) {
            copy[i] = protocols[i];
            if (copy[i] & 1) continue;
            pthread_mutex_lock(&g_mangle_mu);
            const char *name = NULL;
            for (enc_protocol *p = g_protocols; p; p = p->link)
                if ((uintptr_t)p->descriptor == copy[i]) { name = p->name; break; }
            pthread_mutex_unlock(&g_mangle_mu);
            void *protocol = name ? (void *)objc_getProtocol(name) : NULL;
            if (protocol) { copy[i] = (uintptr_t)protocol | 1; changed = 1; }
        }
        if (changed) protocols = copy;
    }
    return enc_orig_existential(constraint, superclass, count, protocols);
}

// Apps built with -disable-reflection-names have field records without a name. iOS 16's reflection hands that on as a
// null pointer, and _forEachField (ObservableObject.objectWillChange, for one) unwraps it. Swift 6 treats it as "".
static const void *(*enc_orig_child_metadata)(const void *, intptr_t, const char **);
static const void *enc_child_metadata(const void *type, intptr_t index, const char **field) {   // field->name is first
    const void *result = enc_orig_child_metadata(type, index, field);
    if (field && !*field) *field = "";
    return result;
}

// The same without a function hook: in an exported app on a phone without a jailbreak, or with tweak injection off. swift_getTypeByMangledName has a
// place for a replacement, meant for programs that bring a newer version of it (stdlib/public/CompatibilityOverride). It asks the program
// for one the first time and keeps the answer in a variable of its own. SwiftUI makes that first call before this library is loaded, so the variable
// is set here. It is ordinary data, found by the instructions that read it: adrp and ldr, then cbz on what was loaded. The compiler may put
// something else before the cbz: iOS 17.1 for the A12 and later has a load there.
static enc_type_lookup enc_override_type_by_name(size_t request, const char *name, size_t len, const void *const *args, const void *substitution,
                                                 const void *witnesses, enc_fn_type_by_name original) {
    g_enc_orig_type_by_name = original;
    return enc_hook_type_by_name(request, name, len, args, substitution, witnesses);
}
static int enc_overridden;                      // whether that is done: every name then comes to enc_hook_type_by_name
// `code`: such a function, which was called before, as its first call would overwrite what is set here.
__attribute__((visibility("hidden"))) int encore_set_override(const uint32_t *code, void *replacement) {
    Dl_info own;
    if (!code || !dladdr(code, &own) || !own.dli_fbase) return 0;
    for (int i = 0; i < 48; i++) {
        const uint32_t adrp = code[i], ldr = code[i + 1], base = adrp & 31, value = ldr & 31;
        if ((adrp & 0x9f000000) != 0x90000000 || (ldr & 0xffc00000) != 0xf9400000 || (ldr >> 5 & 31) != base) continue;
        int next = i + 2;                   // past other loads, which leave this value alone
        while (next < i + 5 && (code[next] & 0xffc00000) == 0xf9400000 && (code[next] & 31) != value) next++;
        if ((code[next] & 0xff00001f) != (0xb4000000 | value)) continue;
        int64_t pages = (int64_t)((uint64_t)(adrp >> 5 & 0x7ffff) << 2 | (adrp >> 29 & 3)) << 43 >> 43;
        void **slot = (void **)(((uintptr_t)(code + i) & ~(uintptr_t)4095) + (uintptr_t)(pages * 4096) + (ldr >> 10 & 0xfff) * 8);
        int ours = 0;
        for (int k = 0; k < 2; k++) {
            unsigned long size = 0;
            const uint8_t *data = getsegmentdata((const struct mach_header_64 *)own.dli_fbase, k ? "__DATA_DIRTY" : "__DATA", &size);
            ours |= data && (uint8_t *)slot >= data && (uint8_t *)slot + sizeof *slot <= data + size;
        }
        if (!ours || *slot) return 0;
        __atomic_store_n(slot, replacement, __ATOMIC_RELEASE);
        return 1;
    }
    return 0;
}
static int enc_set_override(const uint32_t *code) {
    const void *(*lookup)(const char *, size_t, const void *, const void *const *) = (const void *(*)(const char *, size_t, const void *, const void *const *))old_sym("swift_getTypeByMangledNameInContext");
    if (!code || !lookup) return 0;
    lookup("Si", 2, NULL, NULL);
    return enc_overridden = encore_set_override(code, (void *)enc_override_type_by_name);
}

// swift_getTypeByMangledName itself. libswiftCore exports it since iOS 15.4: on 15.0 to 15.3 there is no name to ask for, and without it no newer
// type name could be read there (issues 205, 208, 212 and 218). The functions around it call it before anything else, so it is where
// the first call of all three of them goes.
static void *enc_first_call(const uint32_t *code) {
    for (int i = 0; code && i < 64; i++) {
        if ((code[i] & 0xfc000000) == 0x94000000) return (void *)(code + i + ((int32_t)(code[i] << 6) >> 6));      // bl
        if ((code[i] & 0xfffff800) == 0xd65f0800 || (code[i] & 0xfffffc1f) == 0xd65f0000) break;                   // ret
    }
    return NULL;
}
static void *enc_type_by_name(void) {
    void *known = old_sym("swift_getTypeByMangledName");
    if (known) return known;
    static const char *const callers[] = {"swift_getTypeByMangledNameInContext", "swift_getTypeByMangledNameInContextInMetadataState", "swift_getTypeByMangledNameInEnvironment"};
    void *found = NULL; Dl_info here, there;
    for (int i = 0; i < 3; i++) {
        void *caller = old_sym(callers[i]), *called = enc_first_call(caller);
        if (!called || (found && called != found) || !dladdr(caller, &here) || !dladdr(called, &there) || here.dli_fbase != there.dli_fbase) return NULL;
        found = called;
    }
    return found;
}

__attribute__((constructor))
static void encore_hook_mangled_names(void) {
    EncoreHookFunction hook = encoreHookFunction();
    void *target = enc_type_by_name();
    if (hook && target) hook(target, (void *)enc_hook_type_by_name, (void **)&g_enc_orig_type_by_name);
    else if (!enc_set_override(target)) os_log_error(OS_LOG_DEFAULT, "encore: newer type names cannot be read here");
    void *child = enc_follow_branch(old_sym("swift_reflectionMirror_recursiveChildMetadata"));
    if (hook && child) hook(child, (void *)enc_child_metadata, (void **)&enc_orig_child_metadata);
    void *existential = old_sym("swift_getExistentialTypeMetadata");
    // A single-branch entry is too short to patch; follow it.
    if (existential && (*(const uint32_t *)existential & 0xfc000000) == 0x14000000) {
        int64_t imm = *(const uint32_t *)existential & 0x03ffffff;
        if (imm & 0x02000000) imm -= 0x04000000;
        existential = (char *)existential + imm * 4;
    }
    if (hook && existential) hook(existential, (void *)enc_existential, (void **)&enc_orig_existential);
}


typedef const void *(*fn_tbm)(const char *, size_t, const void *, const void *const *);
struct enc_retry { fn_tbm fn; const char *name; size_t len; const void *ctx; const void *const *args; };
static const void *enc_retry_lookup(void *context) {
    struct enc_retry *r = context;
    return r->fn(r->name, r->len, r->ctx, r->args);
}
// What the entry points below say to iOS. A name with an Objective-C protocol stays as it is where nothing but the replacement corrects it, which has to see it.
static const char *enc_entry_name(const char *name, size_t len, size_t *out_len) {
    if (!enc_overridden || !name || !len || !enc_has_objc_protocol_ref(name, len) || enc_has_missing_type_ref(name, len)) return encore_translate_mangled(name, len, out_len);
    *out_len = len;
    return name;
}
const void *swift_getTypeByMangledNameInContext2(const char *name, size_t len, const void *ctx, const void *const *args) {
    static fn_tbm fn; if (!fn) fn = (fn_tbm)old_sym("swift_getTypeByMangledNameInContext");
    size_t tlen = len;
    const char *tname = enc_entry_name(name, len, &tlen);
    const void *result = fn ? fn(tname, tlen, ctx, args) : NULL;
    if (!result) {
        enc_note_failed_name(name, len, tname != name);
        struct enc_retry r = {fn, tname, tlen, ctx, args};
        if (fn) enc_trace_lookup(enc_retry_lookup, &r);
    }
    return result;
}
typedef const void *(*fn_state)(size_t, const char *, size_t, const void *, const void *const *);
const void *swift_getTypeByMangledNameInContextInMetadataState2(size_t st, const char *name, size_t len, const void *ctx, const void *const *args) {
    static fn_state fn; if (!fn) fn = (fn_state)old_sym("swift_getTypeByMangledNameInContextInMetadataState");
    size_t tlen = len;
    const char *tname = enc_entry_name(name, len, &tlen);
    const void *result = fn ? fn(st, tname, tlen, ctx, args) : NULL;
    if (!result) enc_note_failed_name(name, len, tname != name);
    return result;
}
// Swift 6 also emits 0x0c references in names passed to the original entry
// points; rewritten apps reach these through shims/mobile/forced.txt.
const void *swift_getTypeByMangledNameInContext(const char *name, size_t len, const void *ctx, const void *const *args) {
    static fn_tbm fn; if (!fn) fn = (fn_tbm)old_sym("swift_getTypeByMangledNameInContext");
    size_t tlen = len;
    const char *tname = enc_entry_name(name, len, &tlen);
    const void *result = fn ? fn(tname, tlen, ctx, args) : NULL;
    if (!result) {
        enc_note_failed_name(name, len, tname != name);
        struct enc_retry r = {fn, tname, tlen, ctx, args};
        if (fn) enc_trace_lookup(enc_retry_lookup, &r);
    }
    return result;
}
const void *swift_getTypeByMangledNameInContextInMetadataState(size_t st, const char *name, size_t len, const void *ctx, const void *const *args) {
    static fn_state fn; if (!fn) fn = (fn_state)old_sym("swift_getTypeByMangledNameInContextInMetadataState");
    size_t tlen = len;
    const char *tname = enc_entry_name(name, len, &tlen);
    const void *result = fn ? fn(st, tname, tlen, ctx, args) : NULL;
    if (!result) enc_note_failed_name(name, len, tname != name);
    return result;
}
typedef struct { const void *Value; size_t State; } MetadataResponse;
typedef MetadataResponse (*fn_otm)(size_t, const void *const *, const void *, unsigned);
// A NULL opaque-type descriptor is a weak import of an `some View`-style return
// type from a newer SDK (for example SwiftUI keyframes). iOS 16's runtime
// dereferences it. Resolve the missing underlying type to () and the missing
// conformance to NULL, like other missing types.
extern const char encore_empty_tuple_fullmetadata __asm__("_$sytN");
// What a descriptor iOS 16 misreads says (lookup.cpp): a type, or a witness table, which the name's accessor returns the same way.
__attribute__((weak, visibility("hidden"))) const char *encore_opaque_argument(const void *desc, unsigned idx, size_t *length) { return NULL; }
static const void *enc_opaque_argument(const void *const *args, const void *desc, unsigned idx) {
    size_t length = 0;
    const char *name = encore_opaque_argument(desc, idx, &length);
    return name ? swift_getTypeByMangledNameInContext(name, length, desc, args) : NULL;
}
MetadataResponse swift_getOpaqueTypeMetadata2(size_t req, const void *const *args, const void *desc, unsigned idx) {
    static fn_otm fn; if (!fn) fn = (fn_otm)old_sym("swift_getOpaqueTypeMetadata");
    MetadataResponse r = { NULL, 0 };
    if (!desc) {
        r.Value = &encore_empty_tuple_fullmetadata + sizeof(void *); return r;
    }
    if (fn && !(r.Value = enc_opaque_argument(args, desc, idx))) r = fn(req, args, desc, idx);
    return r;
}

typedef const void *(*fn_otc)(const void *const *, const void *, unsigned);
const void *swift_getOpaqueTypeConformance2(const void *const *args, const void *desc, unsigned idx) {
    static fn_otc fn; if (!fn) fn = (fn_otc)old_sym("swift_getOpaqueTypeConformance");
    const void *own = desc ? enc_opaque_argument(args, desc, idx) : NULL;
    return own ? own : fn && desc ? fn(args, desc, idx) : NULL;
}
typedef const void *(*fn_ctp)(const void *, const void *);
const void *swift_conformsToProtocol2(const void *type, const void *protocol) {
    static fn_ctp fn; if (!fn) fn = (fn_ctp)old_sym("swift_conformsToProtocol");
    return fn ? fn(type, protocol) : NULL;
}

typedef const void *(*fn_fm0)(size_t, const void *const *, const uint32_t *, const void *);
typedef const void *(*fn_fmD)(size_t, size_t, const void *const *, const uint32_t *, const void *);
typedef const void *(*fn_fmG)(size_t, size_t, const void *const *, const uint32_t *, const void *, const void *);
const void *swift_getExtendedFunctionTypeMetadata(size_t flags, size_t diffKind, const void *const *params, const uint32_t *paramFlags, const void *result, const void *globalActor, uint32_t extFlags, const void *thrownError) {
    if (globalActor) {
        static fn_fmG f; if (!f) f = (fn_fmG)old_sym("swift_getFunctionTypeMetadataGlobalActor");
        if (f) return f(flags, diffKind, params, paramFlags, result, globalActor);
    }
    if (diffKind) {
        static fn_fmD f; if (!f) f = (fn_fmD)old_sym("swift_getFunctionTypeMetadataDifferentiable");
        if (f) return f(flags, diffKind, params, paramFlags, result);
    }
    static fn_fm0 f; if (!f) f = (fn_fm0)old_sym("swift_getFunctionTypeMetadata");
    return f ? f(flags, params, paramFlags, result) : NULL;
}
void swift_willThrowTypedImpl(void) {}

// Swift Observation stores a borrowed pointer for the duration of a single
// tracking scope. Nested scopes save and restore this thread-local value.
#ifdef ENCORE_MODERN
// The ported SwiftUI reads and writes Swift's reserved slot for this (tls_key::observation_transaction, 106)
// inline, so a thread local of our own left it never learning what a view had read, and no @Observable change
// redrew anything. iOS 16's libswiftCore does not use the slot.
static inline void **tracking_slot(void) {
    uintptr_t base;
    __asm__("mrs %0, TPIDRRO_EL0" : "=r"(base));
    return (void **)(base & ~(uintptr_t)7) + 106;
}
void *_swift_observation_tls_get(void) { return *tracking_slot(); }
void _swift_observation_tls_set(void *value) { *tracking_slot() = value; }
#else
static _Thread_local void *tracking_context;
void *_swift_observation_tls_get(void) { return tracking_context; }
void _swift_observation_tls_set(void *value) { tracking_context = value; }
#endif
