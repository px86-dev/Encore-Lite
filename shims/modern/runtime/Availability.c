// `#available` for versions up to the app's own minimum. Code built for that minimum has the check compiled away
// and uses the newer API regardless, while a dependency built for an older target asks at run time and, told the
// truth, takes the old path: the two halves then disagree (swift-perception in Proton VPN force-casts its own
// registrar to Observation's and traps). Versions above the minimum are answered truthfully, so nothing newer is
// switched on. Only apps on the ported SwiftUI and widgets use encore_availability_check: rewrite_app.py renames their import of
// __availability_version_check to the function below.
#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <mach-o/loader.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

typedef struct { uint32_t platform, version; } encore_build_version;   // version is 0xMMMMmmpp
extern bool _availability_version_check(uint32_t count, encore_build_version versions[]);

static uint32_t minimum;

static void read_minimum(void *unused) {
    CFTypeRef text = CFBundleGetMainBundle() ? CFBundleGetValueForInfoDictionaryKey(CFBundleGetMainBundle(), CFSTR("MinimumOSVersion")) : NULL;
    if (!text || CFGetTypeID(text) != CFStringGetTypeID()) return;
    CFArrayRef parts = CFStringCreateArrayBySeparatingStrings(NULL, (CFStringRef)text, CFSTR("."));
    if (!parts) return;
    uint32_t major = CFArrayGetCount(parts) > 0 ? (uint32_t)CFStringGetIntValue(CFArrayGetValueAtIndex(parts, 0)) : 0;
    uint32_t minor = CFArrayGetCount(parts) > 1 ? (uint32_t)CFStringGetIntValue(CFArrayGetValueAtIndex(parts, 1)) : 0;
    minimum = major << 16 | (minor & 0xff) << 8;
    CFRelease(parts);
}

// The same for iOS 17 only, for swift-perception's own framework in apps on iOS 16's SwiftUI. What it does for iOS 17 is use
// Observation, which the compat library provides; for later versions it would call Swift runtime functions iOS 16 lacks.
__attribute__((visibility("default"), used))
bool encore_observation_check(uint32_t count, encore_build_version versions[]) {
    static dispatch_once_t once;
    dispatch_once_f(&once, NULL, read_minimum);
    for (uint32_t i = 0; i < count; i++)
        if (versions[i].platform == PLATFORM_IOS && versions[i].version >> 16 == 17 && versions[i].version <= minimum) return true;
    return _availability_version_check(count, versions);
}

__attribute__((visibility("default"), used))
bool encore_availability_check(uint32_t count, encore_build_version versions[]) {
    static dispatch_once_t once;
    dispatch_once_f(&once, NULL, read_minimum);
    for (uint32_t i = 0; i < count; i++)
        if (versions[i].platform == PLATFORM_IOS && versions[i].version <= minimum) return true;
    return _availability_version_check(count, versions);
}

// The same once more for swift-perception inside another program, whose check serves everything else in there as well. The answer is
// yes for iOS 17 when the question comes from one of swift-perception's own functions: it points at the type of the registrar it
// falls back to, or calls withObservationTracking. rewrite_app.py renames the import only in programs that contain the library, or
// SwiftUIIntrospect, or SwiftUI's code for a Section (in_introspect and in_section below).
typedef struct { const uint8_t *base, *text, *textEnd; struct { uintptr_t from, to; } data[8]; int segments; uintptr_t code, codeEnd; } image_ranges;

static bool ranges_of(uintptr_t address, image_ranges *out) {
    Dl_info info;
    if (!dladdr((const void *)address, &info) || !info.dli_fbase) return false;
    const struct mach_header_64 *h = info.dli_fbase;
    if (h->magic != MH_MAGIC_64) return false;
    const uint8_t *at = (const uint8_t *)(h + 1); intptr_t slide = 0;
    *out = (image_ranges){.base = info.dli_fbase};
    for (uint32_t i = 0; i < h->ncmds; i++, at += ((const struct load_command *)at)->cmdsize) {
        const struct segment_command_64 *g = (const void *)at;
        if (g->cmd != LC_SEGMENT_64) continue;
        if (!strncmp(g->segname, "__TEXT", 16)) {
            slide = (intptr_t)h - (intptr_t)g->vmaddr;
            out->text = out->base; out->textEnd = out->base + g->vmsize;
            const struct section_64 *s = (const void *)(g + 1);
            for (uint32_t k = 0; k < g->nsects; k++)
                if (!strncmp(s[k].sectname, "__text", 16)) { out->code = (uintptr_t)(s[k].addr + slide); out->codeEnd = out->code + s[k].size; }
        } else if (!strncmp(g->segname, "__DATA", 6) && out->segments < 8) {
            out->data[out->segments].from = (uintptr_t)(g->vmaddr + slide);
            out->data[out->segments++].to = (uintptr_t)(g->vmaddr + slide + g->vmsize);
        }
    }
    return out->text && address >= out->code && address < out->codeEnd;
}
static bool in_data(const image_ranges *r, uintptr_t a, size_t size) {
    for (int i = 0; i < r->segments; i++) if (a >= r->data[i].from && a + size <= r->data[i].to) return true;
    return false;
}
static bool in_text(const image_ranges *r, uintptr_t a) { return a >= (uintptr_t)r->text && a + 16 <= (uintptr_t)r->textEnd; }

// Whether `a` is the metadata of the struct Perception(Core)._PerceptionRegistrar.
static bool is_registrar(const image_ranges *r, uintptr_t a) {
    if ((a & 7) || !in_data(r, a, 16) || ((const uint64_t *)a)[0] != 0x200) return false;
    const uintptr_t type = ((const uintptr_t *)a)[1];
    if ((type & 3) || !in_text(r, type)) return false;
    const int32_t *d = (const int32_t *)type;
    const uintptr_t name = (uintptr_t)(d + 2) + d[2], parent = (uintptr_t)(d + 1) + d[1];
    if (!in_text(r, name) || strcmp((const char *)name, "_PerceptionRegistrar") || (parent & 3) || !in_text(r, parent)) return false;
    const uintptr_t module = parent + 8 + ((const int32_t *)parent)[2];
    return (((const uint32_t *)parent)[0] & 31) == 0 && in_text(r, module) && !strncmp((const char *)module, "Perception", 10);
}

static uintptr_t page_of(uint32_t i, uintptr_t pc) {
    int64_t n = (int64_t)((i >> 29 & 3) | (i >> 5 & 0x7FFFF) << 2);
    return (pc & ~(uintptr_t)0xFFF) + (uintptr_t)((n << 43 >> 43) * 4096);
}
static bool leaves(uint32_t i) { return i == 0xD65F03C0 || (i & 0xFC000000) == 0x14000000 || (i & 0xFFE0001F) == 0xD4200000 || (i & 0xFFFFFC1F) == 0xD61F0000; }
static bool begins(uint32_t i) { return (i & 0xFFC003FF) == 0xD10003FF || (i & 0xFFC003E0) == 0xA98003E0 || (i & 0xFFC003E0) == 0x6D8003E0; }

static bool in_perception(uintptr_t address) {
    enum { FAR = 8192 };
    image_ranges r;
    if (!ranges_of(address, &r)) return false;
    static const void *tracking; static dispatch_once_t once;
    dispatch_once(&once, ^{ tracking = dlsym(RTLD_DEFAULT, "$s11Observation04withA8Tracking_8onChangexxyXE_yyYbcyXKtlF"); });
    const uint32_t *first = (const uint32_t *)r.code, *last = (const uint32_t *)r.codeEnd, *at = (const uint32_t *)address, *from = at, *to = at;
    while (from > first && at - from < FAR && !(begins(*from) && leaves(from[-1]))) from--;
    while (to < last && to - at < FAR && !(to > at && begins(*to) && leaves(to[-1]))) to++;
    uintptr_t pages[32] = {0};
    for (const uint32_t *p = from; p < to; p++) {
        const uint32_t i = *p;
        if ((i & 0x9F000000) == 0x90000000) pages[i & 31] = page_of(i, (uintptr_t)p);
        else if ((i & 0xFFC00000) == 0x91000000 && pages[i >> 5 & 31]) { if (is_registrar(&r, pages[i >> 5 & 31] + (i >> 10 & 0xFFF))) return true; }
        else if ((i & 0xFC000000) == 0x94000000 && tracking) {      // through a stub: adrp x16, ldr x16, br x16
            const uint32_t *stub = p + ((int32_t)(i << 6) >> 6);
            if (!in_text(&r, (uintptr_t)stub) || (stub[0] & 0x9F00001F) != 0x90000010 || (stub[1] & 0xFFC003FF) != 0xF9400210) continue;
            const uintptr_t slot = page_of(stub[0], (uintptr_t)stub) + ((stub[1] >> 10 & 0xFFF) << 3);
            if (in_data(&r, slot, 8) && *(const void *const *)slot == tracking) return true;
        }
    }
    return false;
}
// Where the function that called us at `ra` returns to. It does not always keep a frame pointer, so its prologue tells where it
// saved the address; `sp` is its stack pointer.
static uintptr_t caller_of(uintptr_t ra, uintptr_t sp) {
    const uint32_t *at = (const uint32_t *)ra; size_t moved = 0;
    for (int back = 1; back < 128; back++) {
        const uint32_t i = at[-back];
        if ((i & 0xFFC003FF) == 0xD10003FF) moved += i >> 10 & 0xFFF;                                   // sub sp, sp, #n
        const int64_t offset = (int64_t)((int32_t)(i << 10) >> 25) * 8;
        if ((i & 0xFFC07FFF) == 0xA9007BFD) return *(const uintptr_t *)(sp + moved + (size_t)offset + 8);     // stp x29, x30, [sp, #n]
        if ((i & 0xFFC07FFF) == 0xA9807BFD) return *(const uintptr_t *)(sp + moved + 8);                      // stp x29, x30, [sp, #-n]!
        if ((i & 0xFFC003E0) == 0xA98003E0) moved += (size_t)-offset;                                   // stp x, y, [sp, #-n]!
    }
    return 0;
}

static const uint32_t *called(const uint32_t *at) { return at + ((int32_t)(*at << 6) >> 6); }      // by a BL
static bool calls(uint32_t i) { return (i & 0xFC000000) == 0x94000000; }

// Whether `address` is where SwiftUIIntrospect's version check goes on after asking for the second time. All its versions share one function:
// 0 if the next iOS is there, 1 if this one is, 2 if neither (0 cbnz over cinc). An app for iOS 17 names iOS 17 and later only, so on
// iOS 16 it would find no view at all (issue 94). The shape is exact, because other code asks twice in a row as well: it is once in
// each of Grok, Element X, Bloomnote and SwiftUIIntrospect.framework, and in no program without the library.
static bool in_introspect(uintptr_t address) {
    image_ranges r;
    if ((address & 3) || !ranges_of(address, &r)) return false;
    const uint32_t *pc = (const uint32_t *)address, *after = NULL;
    if (address < r.code + 40 || address + 16 > r.codeEnd || !calls(pc[-1])) return false;
    uint32_t to = 32; bool compares = false, sets = false;
    for (int i = 0; i < 4 && !after; i++)
        if ((pc[i] & 0xFFE0FC00) == 0x1A801400 && (pc[i] & 31) == (pc[i] >> 5 & 31) && (pc[i] & 31) == (pc[i] >> 16 & 31)) { after = pc + i + 1; to = pc[i] & 31; }     // cinc to, to, eq
    if (!after) return false;
    for (const uint32_t *p = pc; p < after - 1; p++) { compares |= *p == 0x7100001F; sets |= *p == (0x52800020 | to); }        // cmp w0, #0; mov to, #1
    if (!compares || !sets) return false;
    for (const uint32_t *p = pc - 2; p >= pc - 9; p--) {
        if (!calls(*p)) continue;
        if (called(p) != called(pc - 1)) return false;
        for (const uint32_t *q = p + 1; q < p + 4; q++)
            if ((*q & 0xFF00001F) == 0x35000000 && q + ((int32_t)(*q << 8) >> 13) == after) return true;                       // cbnz w0, after
        return false;
    }
    return false;
}

#ifndef ENCORE_MODERN
#define CREATE "6create10isExpanded7content6header6footerACyxq_q0_GAA7BindingVySbGSg_q_xq0_tFZ"
extern const char newestCreate __asm__("_$s7SwiftUI7SectionV" CREATE), expandedCreate __asm__("_$s7EncoreX7SectionV" CREATE), expandedType __asm__("_$s7EncoreX7SectionVMa");
// Whether `address` is in SwiftUI's own code for making a Section, which newer SDKs compile into the app: with iOS 26's function, or with the
// four fields of iOS 17, or with the three before. Unoptimized code asks for the version although the app needs iOS 18. WeakAvailability.c
// has given this program the Section with four fields, so three do not fit, and Chrome ended as its menu opened (issues 83, 131 and 141).
static bool in_section(uintptr_t address) {
    enum { FAR = 1024 };
    image_ranges r;
    if ((address & 3) || !ranges_of(address, &r)) return false;
    const uint32_t *first = (const uint32_t *)r.code, *last = (const uint32_t *)r.codeEnd, *at = (const uint32_t *)address, *from = at;
    bool creates = false, expanded = false;
    while (from > first && at - from < FAR && !(begins(*from) && leaves(from[-1]))) from--;
    for (const uint32_t *p = from; p < last && p - at < FAR && !(p > at && begins(*p) && leaves(p[-1])); p++) {
        if (!calls(*p)) continue;
        const uint32_t *stub = called(p);
        if (!in_text(&r, (uintptr_t)stub) || (stub[0] & 0x9F00001F) != 0x90000010 || (stub[1] & 0xFFC003FF) != 0xF9400210) continue;
        const uintptr_t slot = page_of(stub[0], (uintptr_t)stub) + ((stub[1] >> 10 & 0xFFF) << 3);
        if (!in_data(&r, slot, 8)) continue;
        const void *function = *(const void *const *)slot;
        creates |= function == &newestCreate || function == &expandedCreate;
        expanded |= function == &expandedType;
    }
    return creates && expanded;
}
#undef CREATE

// Whether `address` is in code that chooses between SwiftUI's types of iOS 26 for tag(_:) and task(name:) and those before. In a program built for iOS 26
// the choice is compiled away where such a view is made, but the function that tells its type asks all the same. Told the truth, it named the older type, with
// another layout, for a value of the newer one: AFM Sandbox ended, and tabs and pickers read their tags from the wrong place. The library has the newer ones.
typedef struct { const void *value; size_t state; } encore_md_resp;
typedef struct { uintptr_t word[4]; } encore_tag_lookup;
extern __attribute__((swiftcall)) encore_md_resp encore_tag_modifier_md(size_t request, const void *tag_type, const void *hashable_wt)
    __asm__("_$s7SwiftUI24_TagTraitWritingModifierVMa");
extern const char tagModifierViewMc __asm__("_$s7SwiftUI24_TagTraitWritingModifierVyxGAA04ViewF0AAMc");
extern const char taskType __asm__("_$s7SwiftUI14_TaskModifier2VMa"), taskValueType __asm__("_$s7SwiftUI19_TaskValueModifier2VMa");
static uint32_t built_for(uintptr_t address);
static bool in_newer_type(uintptr_t address) {
    enum { FAR = 1024 };
    image_ranges r;
    if ((address & 3) || !ranges_of(address, &r)) return false;
    const uint32_t *first = (const uint32_t *)r.code, *last = (const uint32_t *)r.codeEnd, *at = (const uint32_t *)address, *from = at;
    while (from > first && at - from < FAR && !(begins(*from) && leaves(from[-1]))) from--;
    for (const uint32_t *p = from; p < last && p - at < FAR && !(p > at && begins(*p) && leaves(p[-1])); p++) {
        if (!calls(*p)) continue;
        const uint32_t *stub = called(p);
        if (!in_text(&r, (uintptr_t)stub) || (stub[0] & 0x9F00001F) != 0x90000010 || (stub[1] & 0xFFC003FF) != 0xF9400210) continue;
        const uintptr_t slot = page_of(stub[0], (uintptr_t)stub) + ((stub[1] >> 10 & 0xFFF) << 3);
        if (!in_data(&r, slot, 8)) continue;
        const void *function = *(const void *const *)slot;
        if (function == (const void *)&encore_tag_modifier_md || function == &taskType || function == &taskValueType) return true;
    }
    return false;
}

// Classify a SwiftUI View.tag(_:includeOptional:) emitted runtime-available accessor in an iOS 26+ binary:
// 0 = not a tag accessor, 1 = underlying type metadata, 2 = View conformance.
static int classify_tag_accessor(uintptr_t address) {
    enum { FAR = 1024 };
    image_ranges r;
    if ((address & 3) || built_for(address) < 0x1A0000 || !ranges_of(address, &r)) return 0;
    static const void *legacyTag; static dispatch_once_t once;
    dispatch_once(&once, ^{ legacyTag = dlsym(RTLD_DEFAULT, "$s7SwiftUI16TagValueTraitKeyVMa"); });
    if (!legacyTag) return 0;
    const uint32_t *first = (const uint32_t *)r.code, *last = (const uint32_t *)r.codeEnd, *at = (const uint32_t *)address, *from = at;
    bool newer = false, older = false, conf = false;
    uintptr_t pages[32] = {0};
    while (from > first && at - from < FAR && !(begins(*from) && leaves(from[-1]))) from--;
    for (const uint32_t *p = from; p < last && p - at < FAR && !(p > at && begins(*p) && leaves(p[-1])); p++) {
        const uint32_t insn = *p;
        if ((insn & 0x9F000000) == 0x90000000) {
            pages[insn & 31] = page_of(insn, (uintptr_t)p);
        } else if ((insn & 0xFFC00000) == 0xF9400000) {
            const uint32_t rn = insn >> 5 & 31;
            if (pages[rn]) {
                const uintptr_t slot = pages[rn] + ((insn >> 10 & 0xFFF) << 3);
                if (!(slot & 7) && in_data(&r, slot, 8) && *(const void *const *)slot == &tagModifierViewMc) conf = true;
            }
            pages[insn & 31] = 0;
        } else if (calls(insn)) {
            const uint32_t *stub = called(p);
            if (!in_text(&r, (uintptr_t)stub) || (stub[0] & 0x9F00001F) != 0x90000010 || (stub[1] & 0xFFC003FF) != 0xF9400210) continue;
            const uintptr_t slot = page_of(stub[0], (uintptr_t)stub) + ((stub[1] >> 10 & 0xFFF) << 3);
            if (!in_data(&r, slot, 8)) continue;
            const void *function = *(const void *const *)slot;
            newer |= function == (const void *)&encore_tag_modifier_md;
            older |= function == legacyTag;
        }
    }
    return (newer && older) ? (conf ? 2 : 1) : 0;
}

// Intercept Swift's 0x09 AccessorFunctionReference in swift_getTypeByMangledName (called by both
// swift_getOpaqueTypeMetadata and swift_getOpaqueTypeConformance) for iOS 26+ binaries' emitted
// View.tag(_:includeOptional:)QOMQ accessors. This covers binaries that statically link a custom
// compiler-rt version check (e.g. sysctlbyname("kern.osproductversion") in Google Antigravity)
// instead of importing __availability_version_check or ___isPlatformVersionAtLeast.
__attribute__((visibility("hidden")))
int encore_resolve_tag_opaque(const char *name, size_t len, const void *const *args, encore_tag_lookup *result) {
    if (!name || !args || len < 5) return 0;
    const unsigned char first = (unsigned char)name[0];
    if (first != 0xff && first != 0x09) return 0;
    size_t k = 0;
    while (k < len && (unsigned char)name[k] == 0xff) k++;
    if (k + 5 != len || (unsigned char)name[k] != 0x09) return 0;
    int32_t offset = 0;
    memcpy(&offset, name + k + 1, sizeof offset);
    const uintptr_t fn = (uintptr_t)(name + k + 1) + (intptr_t)offset;
    if (!fn || (fn & 3)) return 0;
    // Lock-free open-addressing cache keyed by accessor address; low 2 bits:
    // 0 = empty, 1 = non-tag, 2 = metadata, 3 = conformance.
    enum { TAG_CACHE_SIZE = 4096, TAG_CACHE_MASK = TAG_CACHE_SIZE - 1, TAG_CACHE_PROBE = 16 };
    static _Atomic uintptr_t tag_known[TAG_CACHE_SIZE];
    const uint32_t start = ((uint32_t)(fn >> 2) * 2654435761u) & TAG_CACHE_MASK;
    int kind = -1;
    uint32_t empty_idx = TAG_CACHE_SIZE;
    for (uint32_t step = 0; step < TAG_CACHE_PROBE; step++) {
        const uint32_t idx = (start + step) & TAG_CACHE_MASK;
        const uintptr_t seen = atomic_load_explicit(&tag_known[idx], memory_order_relaxed);
        if (seen == 0) {
            empty_idx = idx;
            break;
        }
        if ((seen & ~(uintptr_t)3) == fn) {
            kind = (int)(seen & 3) - 1;
            break;
        }
    }
    if (kind < 0) {
        kind = classify_tag_accessor(fn);
        const uintptr_t val = fn | (uintptr_t)(kind + 1);
        if (empty_idx < TAG_CACHE_SIZE) {
            uintptr_t expected = 0;
            if (!atomic_compare_exchange_strong_explicit(&tag_known[empty_idx], &expected, val,
                                                         memory_order_relaxed, memory_order_relaxed)) {
                for (uint32_t step = 0; step < TAG_CACHE_PROBE; step++) {
                    const uint32_t idx = (start + step) & TAG_CACHE_MASK;
                    expected = 0;
                    if (atomic_compare_exchange_strong_explicit(&tag_known[idx], &expected, val,
                                                                 memory_order_relaxed, memory_order_relaxed)) break;
                    if ((expected & ~(uintptr_t)3) == fn) break;
                }
            }
        } else {
            atomic_store_explicit(&tag_known[start], val, memory_order_relaxed);
        }
    }
    if (!kind) return 0;

    typedef encore_md_resp (*mc_md_fn)(size_t, const void *, const void *);
    typedef const void *(*get_wt_fn)(const void *, const void *, const void *const *);
    static mc_md_fn modified_content_md;
    static const void *modified_content_view_mc;
    static get_wt_fn get_witness_table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        modified_content_md = (mc_md_fn)dlsym(RTLD_DEFAULT, "$s7SwiftUI15ModifiedContentVMa");
        modified_content_view_mc = dlsym(RTLD_DEFAULT, "$s7SwiftUI15ModifiedContentVyxq_GAA4ViewA2aERzAA0E8ModifierR_rlMc");
        get_witness_table = (get_wt_fn)dlsym(RTLD_DEFAULT, "swift_getWitnessTable");
    });
    if (!modified_content_md) return 0;
    if (kind == 1) {
        encore_md_resp mod = encore_tag_modifier_md(0xff, args[1], args[3]);
        encore_md_resp mc = modified_content_md(0, args[0], mod.value);
        *result = (encore_tag_lookup){{(uintptr_t)mc.value, mc.state, 0, 0}};
        return 1;
    }
    if (!modified_content_view_mc || !get_witness_table) return 0;
    encore_md_resp mod = encore_tag_modifier_md(0xff, args[1], args[3]);
    encore_md_resp mc = modified_content_md(0xff, args[0], mod.value);
    const void *modWT = get_witness_table(&tagModifierViewMc, mod.value, NULL);
    const void *conds[2] = { args[2], modWT };
    const void *mcWT = get_witness_table(modified_content_view_mc, mc.value, conds);
    *result = (encore_tag_lookup){{(uintptr_t)mcWT, 0, 0, 0}};
    return 1;
}
#else
static bool in_section(uintptr_t address) { (void)address; return false; }
static bool in_newer_type(uintptr_t address) { (void)address; return false; }
#endif

// The iOS version that the program with this address was built for. The patcher leaves it in the file.
static uint32_t built_for(uintptr_t address) {
    Dl_info info;
    if (!dladdr((const void *)address, &info) || !info.dli_fbase) return 0;
    const struct mach_header_64 *h = info.dli_fbase;
    if (h->magic != MH_MAGIC_64) return 0;
    const struct load_command *at = (const void *)(h + 1);
    for (uint32_t i = 0; i < h->ncmds; i++, at = (const void *)((const char *)at + at->cmdsize))
        if (at->cmd == LC_BUILD_VERSION) return ((const struct build_version_command *)at)->minos;
    return 0;
}

// Unoptimized Swift asks through a function that only passes the question on. Then it is its caller that matters.
static bool passes_on(uintptr_t address) {
    image_ranges r;
    if ((address & 3) || !ranges_of(address, &r) || address < r.code + 64 || address + 32 > r.codeEnd) return false;
    const uint32_t *at = (const uint32_t *)address; int back = 2;
    while (back <= 16 && at[-back] != 0xA9BF7BFD && !calls(at[-back]) && !leaves(at[-back])) back++;                           // stp x29, x30, [sp, #-16]!
    if (back > 16 || at[-back] != 0xA9BF7BFD || at[1 - back] != 0x910003FD) return false;                                       // mov x29, sp
    for (int i = 0; i < 8 && !calls(at[i]); i++) if (at[i] == 0xD65F03C0) return true;
    return false;
}

__attribute__((used)) static bool perception_check(uint32_t count, encore_build_version versions[], uintptr_t sp, uintptr_t ra, const uintptr_t *fp) {
    if (_availability_version_check(count, versions)) return true;
    static dispatch_once_t once;
    dispatch_once_f(&once, NULL, read_minimum);
    if (count != 1 || versions[0].platform != PLATFORM_IOS) return false;
    const uint32_t version = versions[0].version, major = version >> 16;
    if (major < 26 && (major != 17 || version > minimum)) return false;
    uintptr_t caller = caller_of(ra, sp);
    if (caller && fp && !((uintptr_t)fp & 7) && passes_on(caller)) caller = fp[1];         // the function asked keeps the frame pointer as it is
    static _Atomic uintptr_t known[256];                                // who asked for what, and the answer in its lowest bit
    const uintptr_t key = ((caller ? caller : ra) * 31 + ra * 7 + version) << 1;
    _Atomic uintptr_t *entry = &known[((caller ^ ra) >> 2 ^ version >> 8) % 256];
    const uintptr_t seen = atomic_load_explicit(entry, memory_order_relaxed);
    if ((seen & ~(uintptr_t)1) == key) return seen & 1;
    bool yes = false;
    if (major >= 26) yes = version <= built_for(ra) && (in_newer_type(ra) || (caller && in_newer_type(caller)));
    else yes = in_perception(ra) || (caller && in_perception(caller));
    if (!yes && version == 0x110000) yes = in_introspect(ra) || (caller && (in_introspect(caller) || in_section(caller)));
    atomic_store_explicit(entry, key | yes, memory_order_relaxed);
    return yes;
}
__attribute__((naked, visibility("default"), used))
bool encore_perception_check(uint32_t count, encore_build_version versions[]) {
    __asm__("mov x2, sp\n\tmov x3, x30\n\tmov x4, x29\n\tb _perception_check");
}
// clang's own question, from a program that leaves the function for it to iOS. The one who asks is the caller itself here.
__attribute__((used)) static int32_t platform_at_least(uint32_t platform, uint32_t major, uint32_t minor, uint32_t patch, uintptr_t sp, uintptr_t ra, const uintptr_t *fp) {
    encore_build_version version = {platform, major << 16 | (minor & 0xff) << 8 | (patch & 0xff)};
    return perception_check(1, &version, sp, ra, fp);
}
__attribute__((naked, visibility("default"), used))
int32_t encore_platform_at_least(uint32_t platform, uint32_t major, uint32_t minor, uint32_t patch) {
    __asm__("mov x4, sp\n\tmov x5, x30\n\tmov x6, x29\n\tb _platform_at_least");
}
