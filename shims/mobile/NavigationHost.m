// A NavigationStack page on iOS 16 can stay in layout without end.
//
// The host that owns the stack raises a generation each time it applies a
// pending request. The coalescer that applies those requests publishes
// objectWillChange whenever that generation moved, and the publication starts
// the next pass. 1Password 8.12.50 stays on its Sign In sheet that way, with
// the main thread in SwiftUI layout until the scene watchdog ends the app.
//
// After the generation has climbed through one short burst, the coalescer's
// own publication is left out until the generation stops moving. The requests
// themselves still run, so the page can finish appearing. Other publications
// stay. A pause starts the burst again, so a later page is covered too. The
// coalescer is found by the instructions that compare the generation and then
// publish; a system SwiftUI without that sequence is left alone.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dispatch/dispatch.h>
#import <CoreFoundation/CoreFoundation.h>
#import <dlfcn.h>
#import <mach/mach_time.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <pthread.h>
#import <stdint.h>
#import <string.h>

#include "../common/ElleKit.h"

enum { climbLimit = 12, hostSlots = 8 };
static const uint64_t burstNs = 500000000ULL;

// ldr x8, [x22, #0x20]; cmp x8, x23; b.ne; ...; bl publish; mov x0, x22
static const uint8_t publishSite[] = {
    0xc8, 0x12, 0x40, 0xf9, 0x1f, 0x01, 0x17, 0xeb, 0x61, 0x00, 0x00, 0x54,
    0xe0, 0x03, 0x16, 0xaa, 0x0e, 0x00, 0x00, 0x14, 0x00, 0x00, 0x80, 0xd2,
    0x96, 0x3b, 0x1b, 0x94, 0xf3, 0x03, 0x00, 0xaa, 0x1f, 0x00, 0x00, 0x94,
    0xe1, 0x03, 0x00, 0xaa, 0xe0, 0x03, 0x13, 0xaa, 0xf4, 0x03, 0x16, 0xaa,
    0xec, 0xeb, 0x54, 0x94, 0xf4, 0x03, 0x00, 0xaa, 0xfa, 0xeb, 0x54, 0x94,
    0xe0, 0x03, 0x16, 0xaa
};

void *encoreNavOrigUpdate;
void *encoreNavOrigSend;

static void *(*weakLoadStrong)(void *);
static uintptr_t publishReturn;
static int storm;
static int releaseScheduled;
static void *stormHost;
static unsigned long long stormGen;

typedef struct {
    void *host;
    unsigned long long gen;
    int climb;
    uint64_t started;
} NavClimb;
static NavClimb climbs[hostSlots];

static uintptr_t stripCode(const void *address) {
    return (uintptr_t)address & 0x0000ffffffffffffULL;
}

static uint64_t nowNs(void) {
    static mach_timebase_info_data_t scale;
    if (!scale.denom) mach_timebase_info(&scale);
    return mach_absolute_time() * scale.numer / scale.denom;
}

// Load-command vmaddrs stay unslid. The header dyld hands back is the slid
// mapping, so the section is header + (section addr - text vmaddr).
static const uint8_t *swiftUIText(size_t *size) {
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *name = _dyld_get_image_name(i);
        if (!name || !strstr(name, "/SwiftUI.framework/SwiftUI") || strstr(name, "encore27")) continue;
        const struct mach_header_64 *header = (const struct mach_header_64 *)_dyld_get_image_header(i);
        if (!header || header->magic != MH_MAGIC_64) continue;
        const uint8_t *cmd = (const uint8_t *)(header + 1);
        uintptr_t textVm = 0;
        for (uint32_t c = 0; c < header->ncmds; c++) {
            const struct load_command *lc = (const struct load_command *)cmd;
            if (lc->cmd == LC_SEGMENT_64 && !strcmp(((const struct segment_command_64 *)lc)->segname, "__TEXT")) {
                textVm = ((const struct segment_command_64 *)lc)->vmaddr;
                break;
            }
            cmd += lc->cmdsize;
        }
        if (!textVm) continue;
        cmd = (const uint8_t *)(header + 1);
        for (uint32_t c = 0; c < header->ncmds; c++) {
            const struct load_command *lc = (const struct load_command *)cmd;
            if (lc->cmd == LC_SEGMENT_64 && !strcmp(((const struct segment_command_64 *)lc)->segname, "__TEXT")) {
                const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
                const struct section_64 *sec = (const struct section_64 *)(seg + 1);
                for (uint32_t s = 0; s < seg->nsects; s++, sec++) {
                    if (!strcmp(sec->sectname, "__text")) {
                        *size = (size_t)sec->size;
                        return (const uint8_t *)header + (sec->addr - textVm);
                    }
                }
            }
            cmd += lc->cmdsize;
        }
    }
    return NULL;
}

static const uint8_t *findPublishSite(const uint8_t *text, size_t size) {
    const uint8_t *found = NULL;
    if (size < sizeof publishSite) return NULL;
    for (size_t i = 0; i + sizeof publishSite <= size; i++) {
        if (text[i] != publishSite[0] || memcmp(text + i, publishSite, sizeof publishSite)) continue;
        if (found) return NULL;
        found = text + i;
    }
    return found;
}

static NavClimb *climbFor(void *host) {
    NavClimb *freeSlot = NULL;
    for (int i = 0; i < hostSlots; i++) {
        if (climbs[i].host == host) return &climbs[i];
        if (!climbs[i].host && !freeSlot) freeSlot = &climbs[i];
    }
    if (!freeSlot) freeSlot = &climbs[0];
    freeSlot->host = host;
    freeSlot->gen = 0;
    freeSlot->climb = 0;
    freeSlot->started = 0;
    return freeSlot;
}

static void scheduleRelease(void);

static void clearStorm(void) {
    storm = 0;
    if (stormHost) CFRelease(stormHost);
    stormHost = NULL;
    stormGen = 0;
    releaseScheduled = 0;
    for (int i = 0; i < hostSlots; i++) climbs[i].climb = 0;
}

static void checkRelease(void *unused) {
    (void)unused;
    releaseScheduled = 0;
    if (!storm || !stormHost) { clearStorm(); return; }
    unsigned long long gen = 0;
    memcpy(&gen, (char *)stormHost + 0x20, sizeof gen);
    if (gen != stormGen) {
        stormGen = gen;
        scheduleRelease();
        return;
    }
    clearStorm();
}

static void scheduleRelease(void) {
    if (releaseScheduled) return;
    releaseScheduled = 1;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 32 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        checkRelease(NULL);
    });
}

void encoreNavNote(void *context) {
    if (!pthread_main_np() || !context) return;
    if (!weakLoadStrong) weakLoadStrong = dlsym(RTLD_DEFAULT, "swift_weakLoadStrong");
    if (!weakLoadStrong) return;
    void *host = weakLoadStrong(context);
    if (!host || ((uintptr_t)host & 7)) return;
    const char *name = object_getClassName((__bridge id)host);
    if (!name || !strstr(name, "NavigationStateHost")) return;
    unsigned long long gen = 0;
    memcpy(&gen, (char *)host + 0x20, sizeof gen);
    NavClimb *slot = climbFor(host);
    if (slot->gen && gen != slot->gen) {
        unsigned hi = (unsigned)(gen >> 32), lastHi = (unsigned)(slot->gen >> 32);
        uint64_t now = nowNs();
        if (hi == lastHi + 1) {
            if (!slot->climb || now - slot->started > burstNs) {
                slot->climb = 0;
                slot->started = now;
            }
            slot->climb++;
            if (slot->climb >= climbLimit) {
                if (stormHost != host) {
                    if (stormHost) CFRelease(stormHost);
                    stormHost = host;
                    CFRetain(host);
                }
                storm = 1;
                stormGen = gen;
                scheduleRelease();
            }
        } else if (hi != lastHi) {
            slot->climb = 0;
        }
    }
    slot->gen = gen;
    if (storm && stormHost == host) stormGen = gen;
}

int encoreNavDropSend(void *publisher, void *lr) {
    (void)publisher;
    if (!storm || !pthread_main_np()) return 0;
    return stripCode(lr) == publishReturn;
}

__attribute__((naked)) static void encoreNavUpdate(void) {
    __asm__ volatile(
        "stp x29, x30, [sp, #-16]!\n"
        "mov x29, sp\n"
        "stp x0, x1, [sp, #-16]!\n"
        "stp x2, x3, [sp, #-16]!\n"
        "stp x4, x5, [sp, #-16]!\n"
        "stp x6, x7, [sp, #-16]!\n"
        "stp x8, x20, [sp, #-16]!\n"
        "mov x0, x20\n"
        "bl _encoreNavNote\n"
        "ldp x8, x20, [sp], #16\n"
        "ldp x6, x7, [sp], #16\n"
        "ldp x4, x5, [sp], #16\n"
        "ldp x2, x3, [sp], #16\n"
        "ldp x0, x1, [sp], #16\n"
        "ldp x29, x30, [sp], #16\n"
        "adrp x16, _encoreNavOrigUpdate@PAGE\n"
        "ldr x16, [x16, _encoreNavOrigUpdate@PAGEOFF]\n"
        "br x16\n"
    );
}

__attribute__((naked)) static void encoreNavSend(void) {
    __asm__ volatile(
        "stp x29, x30, [sp, #-16]!\n"
        "mov x29, sp\n"
        "stp x0, x1, [sp, #-16]!\n"
        "stp x2, x3, [sp, #-16]!\n"
        "stp x4, x5, [sp, #-16]!\n"
        "stp x6, x7, [sp, #-16]!\n"
        "stp x8, x20, [sp, #-16]!\n"
        "mov x0, x20\n"
        "mov x1, x30\n"
        "bl _encoreNavDropSend\n"
        "mov w9, w0\n"
        "ldp x8, x20, [sp], #16\n"
        "ldp x6, x7, [sp], #16\n"
        "ldp x4, x5, [sp], #16\n"
        "ldp x2, x3, [sp], #16\n"
        "ldp x0, x1, [sp], #16\n"
        "cbnz w9, 1f\n"
        "ldp x29, x30, [sp], #16\n"
        "adrp x16, _encoreNavOrigSend@PAGE\n"
        "ldr x16, [x16, _encoreNavOrigSend@PAGEOFF]\n"
        "br x16\n"
        "1:\n"
        "ldp x29, x30, [sp], #16\n"
        "ret\n"
    );
}

static void installNavigationHost(void) {
    static int installed;
    if (installed) return;
    size_t size = 0;
    const uint8_t *text = swiftUIText(&size);
    const uint8_t *site = text ? findPublishSite(text, size) : NULL;
    if (!site) return;
    const uint8_t *coalescer = site - 0x318;
    uint32_t first = 0, branch = 0;
    memcpy(&first, coalescer, sizeof first);
    memcpy(&branch, site + 0x38, sizeof branch);
    if (first != 0xd503237fu || (branch & 0xfc000000u) != 0x94000000u) return;
    void *combine = dlopen("/usr/lib/swift/libswiftCombine.dylib", RTLD_LAZY);
    void *send = dlsym(combine ? combine : RTLD_DEFAULT, "$s7Combine25ObservableObjectPublisherC4sendyyF");
    if (!send) send = dlsym(RTLD_DEFAULT, "$s7Combine25ObservableObjectPublisherC4sendyyF");
    EncoreHookFunction hook = encoreHookFunction();
    if (!send || !hook) return;
    publishReturn = (uintptr_t)(site + 0x3c);
    hook((void *)coalescer, (void *)encoreNavUpdate, &encoreNavOrigUpdate);
    hook(send, (void *)encoreNavSend, &encoreNavOrigSend);
    installed = encoreNavOrigUpdate && encoreNavOrigSend;
}

static void navigationHostImage(const struct mach_header *header, intptr_t slide) {
    (void)header;
    (void)slide;
    installNavigationHost();
}

__attribute__((constructor)) static void startNavigationHost(void) {
    _dyld_register_func_for_add_image(navigationHostImage);
}
