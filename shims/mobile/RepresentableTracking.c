// The parts of shims/subviews/RepresentableTracking.swift that Swift cannot say: where the requirements lie in a
// representable's witness table, and calls to the original functions with every register as it came.
#ifndef ENCORE_MODERN        // the ported SwiftUI does this itself
#include <dlfcn.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

#define VIEW "$s7SwiftUI19UIViewRepresentable"
#define CONTROLLER "$s7SwiftUI29UIViewControllerRepresentable"

__attribute__((visibility("hidden"))) const void *encoreRepresentableTarget;
__attribute__((visibility("hidden"))) const void *encoreRepresentableMake[2];
extern const char encoreTrackedViewUpdate[], encoreTrackedViewDismantle[], encoreFittedViewSize[], encoreTrackedControllerUpdate[],
    encoreTrackedControllerDismantle[];

// Set right before the call that uses it. Representables are updated and dismantled on the main thread only.
void encoreSetRepresentableTarget(const void *function) { encoreRepresentableTarget = function; }

__asm__(".text\n.p2align 2\n"
        ".globl _encoreOriginalViewUpdate, _encoreOriginalViewDismantle, _encoreOriginalViewSize, _encoreOriginalControllerUpdate, _encoreOriginalControllerDismantle\n"
        "_encoreOriginalViewUpdate:\n_encoreOriginalViewDismantle:\n_encoreOriginalViewSize:\n_encoreOriginalControllerUpdate:\n_encoreOriginalControllerDismantle:\n"
        "adrp x16, _encoreRepresentableTarget@PAGE\nldr x16, [x16, _encoreRepresentableTarget@PAGEOFF]\nbr x16\n"
        ".globl _encoreOriginalViewMake, _encoreOriginalControllerMake\n"
        "_encoreOriginalViewMake:\nadrp x16, _encoreRepresentableMake@PAGE\nldr x16, [x16, _encoreRepresentableMake@PAGEOFF]\nbr x16\n"
        "_encoreOriginalControllerMake:\nadrp x16, _encoreRepresentableMake@PAGE+8\nldr x16, [x16, _encoreRepresentableMake@PAGEOFF+8]\nbr x16\n");

static struct { const void *base, *update, *dismantle; } found[2];
static const void *foundSize;

__attribute__((constructor)) static void find(void) {
    void *swiftui = dlopen("/System/Library/Frameworks/SwiftUI.framework/SwiftUI", RTLD_LAZY);   // not this library's own names
    if (!swiftui) return;
    encoreRepresentableMake[0] = dlsym(swiftui, VIEW "PAAE9_makeView4view6inputsAA01_F7OutputsVAA11_GraphValueVyxG_AA01_F6InputsVtFZ");
    encoreRepresentableMake[1] = dlsym(swiftui, CONTROLLER "PAAE9_makeView4view6inputsAA01_G7OutputsVAA11_GraphValueVyxG_AA01_G6InputsVtFZ");
    found[0].base = dlsym(swiftui, VIEW "TL");
    found[0].update = dlsym(swiftui, VIEW "P06updateC0_7contexty0C4TypeQz_AA0cD7ContextVyxGtFTq");
    found[0].dismantle = dlsym(swiftui, VIEW "P09dismantleC0_11coordinatory0C4TypeQz_11CoordinatorQztFZTq");
    foundSize = dlsym(swiftui, VIEW "P12sizeThatFits_6uiView7contextSo6CGSizeVSgAA08ProposedI4SizeV_0C4TypeQzAA0cD7ContextVyxGtFTq");
    found[1].base = dlsym(swiftui, CONTROLLER "TL");
    found[1].update = dlsym(swiftui, CONTROLLER "P06updatecD0_7contexty0cD4TypeQz_AA0cdE7ContextVyxGtFTq");
    found[1].dismantle = dlsym(swiftui, CONTROLLER "P09dismantlecD0_11coordinatory0cD4TypeQz_11CoordinatorQztFZTq");
}

// A requirement's place in the witness table is its place among the protocol's requirement records, which take 8 bytes.
bool encoreRepresentableSlots(bool controller, intptr_t *update, intptr_t *dismantle, const void **tracked) {
    typeof(found[0]) *f = &found[controller];
    if (!f->base || !f->update || !f->dismantle) return false;
    *update = ((const char *)f->update - (const char *)f->base) / 8;
    *dismantle = ((const char *)f->dismantle - (const char *)f->base) / 8;
    tracked[0] = controller ? encoreTrackedControllerUpdate : encoreTrackedViewUpdate;
    tracked[1] = controller ? encoreTrackedControllerDismantle : encoreTrackedViewDismantle;
    return true;
}

// Whether a type is the struct `name` of `module`, whatever its type parameters are. Asking Swift for the name of the type spells out the
// parameters as well, and iOS 16 ends in a bad pointer at some that newer compilers make (Shop, issue 286).
bool encoreIsStruct(const uintptr_t *type, const char *module, const char *name) {
    if (type[0] != 0x200) return false;
    const int32_t *descriptor = (const int32_t *)type[1];
    if (strcmp((const char *)(descriptor + 2) + descriptor[2], name)) return false;
    const char *parent = (const char *)(descriptor + 1) + (descriptor[1] & ~1);
    descriptor = descriptor[1] & 1 ? *(const int32_t *const *)parent : (const int32_t *)parent;
    return descriptor && !(descriptor[0] & 0x1f) && !strcmp((const char *)(descriptor + 2) + descriptor[2], module);
}

#ifdef ENCORE_IOS15
// sizeThatFits(_:uiView:context:) came with iOS 16: iOS 15's protocol has no place for it, and its runtime leaves the program's out of
// the table. The conformance still has it, as the first of its functions that is for a requirement iOS 15 does not know (the other is
// _layoutOptions). What iOS 15 asks instead is _overrideSizeThatFits, whose place in the table this also gives.
extern const char encoreTrackedViewOverride[];
__asm__(".text\n.p2align 2\n.globl _encoreOriginalViewOverride\n_encoreOriginalViewOverride:\n"
        "adrp x16, _encoreRepresentableTarget@PAGE\nldr x16, [x16, _encoreRepresentableTarget@PAGEOFF]\nbr x16\n");
static const void *sizeOf(const int32_t *conformance) {
    const uint32_t flags = (uint32_t)conformance[3];
    if (!(flags >> 16 & 1)) return 0;                       // no functions listed by requirement
    const int32_t *next = conformance + 4;
    if (flags >> 6 & 1) next++;                             // the context of a retroactive conformance
    next += (flags >> 8 & 0xff) * 3;                        // conditional requirements
    const uint32_t count = (uint32_t)*next++;
    for (uint32_t i = 0; i < count && count < 64; i++, next += 2) {
        const char *where = (const char *)next + (next[0] & ~1);
        const void *requirement = next[0] & 1 ? *(const void *const *)where : where;
        if (!requirement && next[1]) return (const char *)(next + 1) + next[1];
    }
    return 0;
}
bool encoreRepresentableOverride(const void *const *table, intptr_t *slot, const void **size, const void **tracked) {
    static const void *requirement;
    if (!requirement) requirement = dlsym(dlopen("/System/Library/Frameworks/SwiftUI.framework/SwiftUI", RTLD_LAZY | RTLD_NOLOAD),
                                          VIEW "P21_overrideSizeThatFits_2in6uiViewySo6CGSizeVz_AA09_ProposedF0V0C4TypeQztFTq");
    if (!requirement || !found[0].base || !(*size = sizeOf(table[0]))) return false;
    *slot = ((const char *)requirement - (const char *)found[0].base) / 8;
    *tracked = encoreTrackedViewOverride;
    return true;
}
#endif

bool encoreRepresentableSizeSlot(intptr_t *size, const void **fitted) {
    if (!found[0].base || !foundSize) return false;
    *size = ((const char *)foundSize - (const char *)found[0].base) / 8;
    *fitted = encoreFittedViewSize;
    return true;
}
#endif
