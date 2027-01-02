// The orig trampoline must return without changing a register the resumed function still reads.
// The bodies are assembly so the stolen prologue and the later compare stay at known offsets.
#include "../../shims/common/ElleKit.h"
#include <stdint.h>
#include <stdio.h>

__asm__(
    ".globl _keepsScratch\n"
    ".p2align 2\n"
    "_keepsScratch:\n"
    "mov x16, #0x111\n"
    "nop\n"
    "nop\n"
    "nop\n"
    "nop\n"
    "nop\n"
    "cmp x16, #0x111\n"
    "b.ne 1f\n"
    "add w0, w0, #1\n"
    "ret\n"
    "1:\n"
    "mov w0, #-1\n"
    "ret\n"
);

__asm__(
    ".globl _ordinary\n"
    ".p2align 2\n"
    "_ordinary:\n"
    "mov w8, w0\n"
    "nop\n"
    "nop\n"
    "nop\n"
    "nop\n"
    "nop\n"
    "add w0, w8, #2\n"
    "ret\n"
);

extern int keepsScratch(int x);
extern int ordinary(int x);

static int (*keptScratch)(int);
static int (*keptOrdinary)(int);
static int replaceScratch(int x) { return keptScratch(x); }
static int replaceOrdinary(int x) { return keptOrdinary(x); }

static int tailReg(void *original) {
    const uint32_t *code = (const uint32_t *)original;
    for (int i = 0; i < 24; i++) {
        const int rd = (int)(code[i] & 31u);
        if ((code[i] & 0xffe0001fu) == (0xf2800000u | (uint32_t)rd) &&
            code[i + 5] == (0xd61f0000u | ((uint32_t)rd << 5)))
            return rd;
    }
    return -1;
}

int main(void) {
    EncoreHookFunction hook = encoreHookFunction();
    if (!hook) { puts("no hook library"); return 2; }
    hook((void *)keepsScratch, (void *)replaceScratch, (void **)&keptScratch);
    hook((void *)ordinary, (void *)replaceOrdinary, (void **)&keptOrdinary);
    if (!keptScratch || !keptOrdinary) { puts("hook failed"); return 2; }

    const int scratch = keepsScratch(40);
    const int plain = ordinary(40);
    const int scratchReg = tailReg((void *)keptScratch);
    const int plainReg = tailReg((void *)keptOrdinary);
    printf("scratch=%d plain=%d scratchReg=x%d plainReg=x%d\n", scratch, plain, scratchReg, plainReg);
    if (scratch != 41 || plain != 42) return 1;
    if (scratchReg < 0 || scratchReg == 16) return 1;
    if (plainReg != 16) return 1;
    return 0;
}
