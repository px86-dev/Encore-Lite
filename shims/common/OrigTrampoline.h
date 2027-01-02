// ElleKit returns from an orig trampoline by rebuilding the resume address in one register and branching to it.
// That register is x16 unless the stolen instructions already write x16. x16 and x17 are scratch registers for
// calls, but a function may still be holding a value in them: on A12 and later, swift_getGenericMetadata keeps
// an authenticated pointer in x16 and compares it with x17 a few instructions later. Returning through x16
// then fails that compare, and the app ends. The same return is used for every hook, so the repair belongs
// here rather than at one call site: after the hook, if the resume point still needs the register, the tail
// is rewritten to a register that the resumed instructions write before they read it.
#pragma once
#include <libkern/OSCacheControl.h>
#include <mach/mach.h>
#include <stdint.h>
#include <string.h>

enum { encoreRegNone = 0, encoreRegRead = 1, encoreRegWrite = 2 };

static inline void encoreNoteReg(uint32_t *read, uint32_t *write, int reg, int how) {
    if (reg < 0 || reg > 30) return;
    if (how & encoreRegRead) *read |= 1u << reg;
    if (how & encoreRegWrite) *write |= 1u << reg;
}

// Records the general registers an instruction reads and writes. Unknown instructions read every register, so a
// register is treated as free only when the resumed code is understood.
static inline void encoreInstructionRegs(uint32_t insn, uint32_t *read, uint32_t *write) {
    const int rd = (int)(insn & 31u), rn = (int)((insn >> 5) & 31u), ra = (int)((insn >> 10) & 31u);
    const int rm = (int)((insn >> 16) & 31u), rt2 = (int)((insn >> 10) & 31u);
    *read = *write = 0;

    if ((insn & 0x7c000000u) == 0x14000000u) {                         // B, BL. Bits 30-26, so a register branch is not taken for one.
        if (insn & 0x80000000u) encoreNoteReg(read, write, 30, encoreRegWrite);
        return;
    }
    if ((insn & 0x7e000000u) == 0x34000000u || (insn & 0x7e000000u) == 0x36000000u) {  // CBZ/CBNZ, TBZ/TBNZ
        encoreNoteReg(read, write, rd, encoreRegRead);
        return;
    }
    if ((insn & 0xff000010u) == 0x54000000u) return;                   // B.cond
    if ((insn & 0xfe000000u) == 0xd6000000u) {                         // BR, BLR, RET, and the PAC forms
        encoreNoteReg(read, write, rn, encoreRegRead);
        if (insn & 0x01000000u) encoreNoteReg(read, write, rd, encoreRegRead);  // BRAA xN, xM: modifier in Rd
        if ((insn & 0xfffffc1fu) == 0xd63f0000u || (insn & 0xfffffc00u) == 0xd73f0800u)
            encoreNoteReg(read, write, 30, encoreRegWrite);
        return;
    }
    if ((insn & 0xffe00000u) == 0xdac00000u) {                         // 64-bit one-source, including PAC
        if (((insn >> 16) & 31u) == 1u) {                              // PAC, AUT, XPAC: the pointer is Rd
            encoreNoteReg(read, write, rd, encoreRegRead | encoreRegWrite);
            if (rn != 31) encoreNoteReg(read, write, rn, encoreRegRead);
        } else {                                                      // REV, CLZ, RBIT, ...
            encoreNoteReg(read, write, rn, encoreRegRead);
            encoreNoteReg(read, write, rd, encoreRegWrite);
        }
        return;
    }
    if ((insn & 0x1f000000u) == 0x10000000u) {                         // ADR, ADRP
        encoreNoteReg(read, write, rd, encoreRegWrite);
        return;
    }
    if ((insn & 0x1f800000u) == 0x11000000u || (insn & 0x1f800000u) == 0x12000000u) {  // add/sub, logical
        if (rn != 31) encoreNoteReg(read, write, rn, encoreRegRead);
        if (rd != 31 || (insn & 0x1f800000u) == 0x11000000u) encoreNoteReg(read, write, rd, encoreRegWrite);
        return;
    }
    if ((insn & 0x1f800000u) == 0x13000000u) {                         // bitfield
        if (rn != 31) encoreNoteReg(read, write, rn, encoreRegRead);
        if ((insn & 0xff800000u) == 0x33000000u || (insn & 0xff800000u) == 0xb3000000u)
            encoreNoteReg(read, write, rd, encoreRegRead);             // BFM reads the destination
        if (rd != 31) encoreNoteReg(read, write, rd, encoreRegWrite);
        return;
    }
    if ((insn & 0x7fa00000u) == 0x13800000u) {                         // EXTR
        encoreNoteReg(read, write, rn, encoreRegRead);
        encoreNoteReg(read, write, rm, encoreRegRead);
        encoreNoteReg(read, write, rd, encoreRegWrite);
        return;
    }
    if ((insn & 0x1f800000u) == 0x12800000u) {                         // MOVN, MOVZ, MOVK
        if ((insn & 0x60000000u) == 0x60000000u) encoreNoteReg(read, write, rd, encoreRegRead);
        encoreNoteReg(read, write, rd, encoreRegWrite);
        return;
    }
    if ((insn & 0x3b000000u) == 0x18000000u) {                         // LDR literal, LDRSW literal
        encoreNoteReg(read, write, rd, encoreRegWrite);
        return;
    }
    if ((insn & 0x0a000000u) == 0x08000000u) {                         // loads and stores
        const int vector = (insn & 0x04000000u) != 0;
        const int pair = (insn & 0x3a000000u) == 0x28000000u;
        if (rn != 31) encoreNoteReg(read, write, rn, encoreRegRead);
        if ((insn & 0x3fa07c00u) == 0x08a07c00u) {                     // CAS: Rs and Rt are read and written
            encoreNoteReg(read, write, rm, encoreRegRead | encoreRegWrite);
            encoreNoteReg(read, write, rd, encoreRegRead | encoreRegWrite);
            return;
        }
        if ((insn & 0x3fa07c00u) == 0x08207c00u) {                     // CASP
            encoreNoteReg(read, write, rm, encoreRegRead | encoreRegWrite);
            encoreNoteReg(read, write, rm + 1, encoreRegRead | encoreRegWrite);
            encoreNoteReg(read, write, rd, encoreRegRead | encoreRegWrite);
            encoreNoteReg(read, write, rd + 1, encoreRegRead | encoreRegWrite);
            return;
        }
        if ((insn & 0x3b200c00u) == 0x38200000u) {                     // LDADD family, SWP, LDAPR
            if (rm != 31) encoreNoteReg(read, write, rm, encoreRegRead);
            if (rd != 31) encoreNoteReg(read, write, rd, encoreRegWrite);
            return;
        }
        if ((insn & 0x3f000000u) == 0x08000000u) {                     // exclusive, LDAR, STLR
            const int loads = (insn & 0x00400000u) != 0;
            const int wide = (insn & 0x00200000u) != 0;                // pair
            if (loads) {
                encoreNoteReg(read, write, rd, encoreRegWrite);
                if (wide) encoreNoteReg(read, write, rt2, encoreRegWrite);
            } else {
                encoreNoteReg(read, write, rd, encoreRegRead);
                if (wide) encoreNoteReg(read, write, rt2, encoreRegRead);
                if (rm != 31) encoreNoteReg(read, write, rm, encoreRegWrite);
            }
            return;
        }
        if ((insn & 0x3b200c00u) == 0x38200800u || (insn & 0x3b200c00u) == 0x38000800u)
            encoreNoteReg(read, write, rm, encoreRegRead);             // register offset
        if (pair) {                                                   // LDP, STP, LDNP, STNP
            const int loads = (insn & 0x00400000u) != 0;
            if (!vector) {
                encoreNoteReg(read, write, rd, loads ? encoreRegWrite : encoreRegRead);
                encoreNoteReg(read, write, rt2, loads ? encoreRegWrite : encoreRegRead);
            }
            return;
        }
        if (!vector && ((insn >> 30) & 3u) == 3u && ((insn >> 22) & 3u) == 2u) return;  // PRFM
        if (!vector) {
            const int loads = ((insn >> 22) & 3u) != 0;               // LDRSW and the other signed loads
            encoreNoteReg(read, write, rd, loads ? encoreRegWrite : encoreRegRead);
        }
        return;
    }
    if ((insn & 0x1f000000u) == 0x0a000000u || (insn & 0x1f000000u) == 0x0b000000u) {  // logical/add shifted or extended
        if (rn != 31) encoreNoteReg(read, write, rn, encoreRegRead);
        encoreNoteReg(read, write, rm, encoreRegRead);
        if (rd != 31) encoreNoteReg(read, write, rd, encoreRegWrite);
        return;
    }
    if ((insn & 0x1f000000u) == 0x1a000000u || (insn & 0x1f000000u) == 0x1b000000u) {  // conditional, add with carry, 1/2/3 source
        const int compare = (insn & 0x7fe00000u) == 0x3a400000u || (insn & 0x7fe00000u) == 0x7a400000u;
        if ((insn & 0x1f000000u) == 0x1b000000u) {                     // 3-source
            encoreNoteReg(read, write, rn, encoreRegRead);
            encoreNoteReg(read, write, rm, encoreRegRead);
            encoreNoteReg(read, write, ra, encoreRegRead);
        } else if ((insn & 0x1fe00000u) == 0x1a800000u) {              // CSEL family
            encoreNoteReg(read, write, rn, encoreRegRead);
            encoreNoteReg(read, write, rm, encoreRegRead);
        } else if ((insn & 0x1fe00000u) == 0x1ac00000u) {              // 2-source
            encoreNoteReg(read, write, rn, encoreRegRead);
            encoreNoteReg(read, write, rm, encoreRegRead);
        } else {                                                      // ADC, SBC, CCMP, CCMN, one-source
            if (rn != 31) encoreNoteReg(read, write, rn, encoreRegRead);
            if ((insn & 0x1fe00000u) == 0x1a000000u || (compare && (insn & 0x800u) == 0))
                encoreNoteReg(read, write, rm, encoreRegRead);
        }
        if (!compare && rd != 31) encoreNoteReg(read, write, rd, encoreRegWrite);
        return;
    }
    if ((insn & 0xfff00000u) == 0xd5300000u) {                         // MRS
        encoreNoteReg(read, write, rd, encoreRegWrite);
        return;
    }
    if ((insn & 0xfff00000u) == 0xd5100000u) {                         // MSR register
        encoreNoteReg(read, write, rd, encoreRegRead);
        return;
    }
    if ((insn & 0xfffff01fu) == 0xd503201fu) return;                   // hints, including NOP and PACIBSP
    if ((insn & 0xffe0001fu) == 0xd4000001u || (insn & 0xffe0001fu) == 0xd4200000u) return;  // SVC, BRK
    if ((insn & 0x0e000000u) == 0x0e000000u) {                         // SIMD and FP. Most of these name no general register.
        const uint32_t opcode = (insn >> 16) & 31u;
        if ((insn & 0x5f000000u) == 0x1e000000u &&
            (((insn >> 21) & 1u) == 0 || ((insn >> 10) & 63u) == 0)) {  // FP conversion, including the fixed-point forms
            if (opcode == 0x02 || opcode == 0x03 || opcode == 0x07) encoreNoteReg(read, write, rn, encoreRegRead);
            else if (opcode == 0x00 || opcode == 0x01 || opcode == 0x04 || opcode == 0x05 || opcode == 0x06 ||
                     opcode == 0x08 || opcode == 0x09 || opcode == 0x10 || opcode == 0x11 ||
                     opcode == 0x18 || opcode == 0x19 || opcode == 0x1e)
                encoreNoteReg(read, write, rd, encoreRegWrite);
            else *read = 0x7fffffffu;
            return;
        }
        if ((insn & 0x9f200000u) == 0x0e000000u) {                     // copy between a vector and a general register
            const uint32_t imm = (insn >> 10) & 63u;
            if (imm == 0x0f || imm == 0x0b) encoreNoteReg(read, write, rd, encoreRegWrite);  // UMOV, SMOV
            else if (imm == 0x03 || imm == 0x07) encoreNoteReg(read, write, rn, encoreRegRead);  // DUP, INS
            return;
        }
        return;
    }

    *read = 0x7fffffffu;                                              // unknown: every register may be live
}

static inline int encoreReadable(const void *address, size_t size);

static inline int64_t encoreSigned(uint32_t value, int bits) {
    const uint32_t sign = 1u << (bits - 1);
    return (int64_t)(value ^ sign) - (int64_t)sign;
}

// A register is free only when every path from `pc` writes it, or leaves the function, before reading it.
// Conditional branches are followed on both sides: swift_getGenericMetadata compares x16 a few instructions
// after the resume point, and that compare sits on the fallthrough of an earlier check.
static inline int encoreRegDeadAt(uintptr_t pc, int reg, int depth, uintptr_t *seen, int *seenCount) {
    if (depth > 48 || !encoreReadable((const void *)pc, 4)) return 0;
    for (int i = 0; i < *seenCount; i++) if (seen[i] == pc) return 1;
    if (*seenCount < 64) seen[(*seenCount)++] = pc;
    const uint32_t insn = *(const uint32_t *)pc;
    uint32_t read = 0, write = 0;
    encoreInstructionRegs(insn, &read, &write);
    if (read & (1u << reg)) return 0;
    if (write & (1u << reg)) return 1;
    if ((insn & 0xfc000000u) == 0x14000000u)                              // B
        return encoreRegDeadAt((uintptr_t)((intptr_t)pc + encoreSigned(insn & 0x03ffffffu, 26) * 4), reg, depth + 1, seen, seenCount);
    if ((insn & 0xfc000000u) == 0x94000000u) return 1;                     // BL
    if ((insn & 0xfe000000u) == 0xd6000000u) return 1;                     // BR, BLR, RET. The instruction's own reads were checked above.
    if ((insn & 0xff000010u) == 0x54000000u) {                            // B.cond
        const uintptr_t target = (uintptr_t)((intptr_t)pc + encoreSigned((insn >> 5) & 0x7ffffu, 19) * 4);
        return encoreRegDeadAt(pc + 4, reg, depth + 1, seen, seenCount) &&
               encoreRegDeadAt(target, reg, depth + 1, seen, seenCount);
    }
    if ((insn & 0x7e000000u) == 0x34000000u || (insn & 0x7e000000u) == 0x36000000u) {  // CBZ, TBZ
        const int bits = (insn & 0x7e000000u) == 0x34000000u ? 19 : 14;
        const uint32_t imm = bits == 19 ? ((insn >> 5) & 0x7ffffu) : ((insn >> 5) & 0x3fffu);
        const uintptr_t target = (uintptr_t)((intptr_t)pc + encoreSigned(imm, bits) * 4);
        return encoreRegDeadAt(pc + 4, reg, depth + 1, seen, seenCount) &&
               encoreRegDeadAt(target, reg, depth + 1, seen, seenCount);
    }
    return encoreRegDeadAt(pc + 4, reg, depth + 1, seen, seenCount);
}

static inline int encoreRegDead(const uint32_t *code, int count, int reg) {
    uintptr_t seen[64];
    int seenCount = 0;
    (void)count;
    return encoreRegDeadAt((uintptr_t)code, reg, 0, seen, &seenCount);
}

static inline int encoreMovk(uint32_t insn, int rd, int hw) {
    return (insn & 0xffe0001fu) == (0xf2800000u | ((uint32_t)hw << 21) | (uint32_t)rd);
}

static inline int encoreReadable(const void *address, size_t size) {
    vm_address_t at = (vm_address_t)address; vm_size_t region = 0; natural_t depth = 64;
    vm_region_submap_info_data_64_t info; mach_msg_type_number_t count = VM_REGION_SUBMAP_INFO_COUNT_64;
    if (vm_region_recurse_64(mach_task_self(), &at, &region, &depth, (vm_region_recurse_info_t)&info, &count)) return 0;
    return at <= (vm_address_t)address && (vm_address_t)address + size <= at + region && (info.protection & VM_PROT_READ);
}

static inline int encoreMakeWritable(void *address, size_t size) {
    const vm_address_t page = (vm_address_t)vm_page_size;
    vm_address_t start = (vm_address_t)address & ~(page - 1);
    vm_address_t end = ((vm_address_t)address + size + page - 1) & ~(page - 1);
    kern_return_t kr = vm_protect(mach_task_self(), start, end - start, FALSE, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
    if (kr != KERN_SUCCESS) kr = vm_protect(mach_task_self(), start, end - start, FALSE, VM_PROT_READ | VM_PROT_WRITE);
    return kr == KERN_SUCCESS ? 0 : -1;
}

static inline void encoreMakeExecutable(void *address, size_t size) {
    const vm_address_t page = (vm_address_t)vm_page_size;
    vm_address_t start = (vm_address_t)address & ~(page - 1);
    vm_address_t end = ((vm_address_t)address + size + page - 1) & ~(page - 1);
    vm_protect(mach_task_self(), start, end - start, FALSE, VM_PROT_READ | VM_PROT_EXECUTE);
    sys_icache_invalidate(address, size);
}

// Rewrites the register of a movk/add/br tail, or of an ldr/br tail. Returns the register now used, or -1.
static inline int encoreRetargetTail(uint32_t *tail, int words, int from, int to) {
    if (from == to) return from;
    if (encoreMakeWritable(tail, (size_t)words * sizeof *tail)) return -1;
    if (words == 6) {
        for (int i = 0; i < 4; i++) tail[i] = (tail[i] & ~31u) | (uint32_t)to;
        tail[4] = (tail[4] & ~0x3ffu) | ((uint32_t)to << 5) | (uint32_t)to;
        tail[5] = 0xd61f0000u | ((uint32_t)to << 5);
    } else {
        tail[0] = (tail[0] & ~31u) | (uint32_t)to;
        tail[1] = 0xd61f0000u | ((uint32_t)to << 5);
    }
    encoreMakeExecutable(tail, (size_t)words * sizeof *tail);
    return to;
}

static inline int encoreChooseReg(const uint32_t *resume, int count, int current) {
    static const int order[] = {16, 17, 15, 14, 13, 12, 11, 10, 9};
    if (encoreRegDead(resume, count, current)) return current;
    for (unsigned i = 0; i < sizeof order / sizeof order[0]; i++)
        if (order[i] != current && encoreRegDead(resume, count, order[i])) return order[i];
    return -1;
}

// `original` is the pointer ElleKit stored for MSHookFunction. The trampoline stays where it is; only the
// branch back to the hooked function changes, and only when that branch would overwrite a live register.
static inline void encoreRepairOrigTrampoline(void *original) {
    if (!original || !encoreReadable(original, 64 * sizeof(uint32_t))) return;
    uint32_t *code = (uint32_t *)original;
    for (int i = 0; i < 48; i++) {
        const int rd = (int)(code[i] & 31u);
        uint64_t resume = 0;
        int words = 0;
        uint32_t *tail = NULL;
        if (encoreMovk(code[i], rd, 0) && encoreMovk(code[i + 1], rd, 1) && encoreMovk(code[i + 2], rd, 2) &&
            encoreMovk(code[i + 3], rd, 3) &&
            (code[i + 4] & 0xffc003ffu) == (0x91000000u | ((uint32_t)rd << 5) | (uint32_t)rd) &&
            code[i + 5] == (0xd61f0000u | ((uint32_t)rd << 5))) {
            for (int hw = 0; hw < 4; hw++) resume |= (uint64_t)((code[i + hw] >> 5) & 0xffffu) << (16 * hw);
            resume += (code[i + 4] >> 10) & 0xfffu;
            tail = code + i;
            words = 6;
        } else if ((code[i] & 0xff00001fu) == (0x58000000u | (uint32_t)rd) &&
                   ((code[i] >> 5) & 0x7ffffu) == 2 &&
                   code[i + 1] == (0xd61f0000u | ((uint32_t)rd << 5))) {
            uint64_t literal = 0;
            memcpy(&literal, code + i + 2, sizeof literal);
            resume = literal;
            tail = code + i;
            words = 2;
        } else {
            continue;
        }
        resume &= 0x0000ffffffffffffull;
        // Relocated instructions can look like a tail. A real return lands outside this trampoline.
        if (resume >= (uintptr_t)code && resume < (uintptr_t)(code + 64)) continue;
        if (!encoreReadable((const void *)(uintptr_t)resume, sizeof(uint32_t))) continue;
        const int chosen = encoreChooseReg((const uint32_t *)(uintptr_t)resume, 64, rd);
        if (chosen >= 0 && chosen != rd) encoreRetargetTail(tail, words, rd, chosen);
        i += words - 1;
    }
}
