#!/usr/bin/env python3
"""What takes the place of instructions that older phones do not have (tweak/patcher/processor.cpp). Every form of each is run on this Mac, which
knows them all, next to its replacement: with the same registers, flags and memory before, they have to be the same after."""
import random
import re
import subprocess
import tempfile
from pathlib import Path

PATCHER = Path(__file__).resolve().parents[1] / 'patcher'
SIZES = [('b', 'w', 1), ('h', 'w', 2), ('', 'w', 4), ('', 'x', 8)]
ORDERS = ['', 'a', 'l', 'al']


def instructions():
    out = []
    # Registers of each kind: apart, the same, the zero register, and high ones that the replacement would like for itself.
    triples = [(0, 1, 2), (17, 16, 15), (3, 3, 2), (31, 4, 2), (4, 31, 2), (9, 10, 'sp'), (16, 16, 'sp'), (17, 2, 14), (28, 27, 13)]
    n = lambda width, r: ('%szr' % width if r == 31 else '%s%s' % (width, r))
    at = lambda r: '[sp]' if r == 'sp' else '[x%d]' % r
    for suffix, width, _ in SIZES:
        for order in ORDERS:
            for s, t, b in triples:
                for op in ('swp', 'ldadd', 'ldclr', 'ldeor', 'ldset', 'ldsmax', 'ldsmin', 'ldumax', 'ldumin'):
                    out.append('%s%s%s %s, %s, %s' % (op, order, suffix, n(width, s), n(width, t), at(b)))
                out.append('cas%s%s %s, %s, %s' % (order, suffix, n(width, s), n(width, t), at(b)))
    for width in 'wx':
        for order in ORDERS:
            for s, t, b in ((0, 2, 4), (16, 14, 12), (6, 6, 5), (10, 8, 'sp')):
                out.append('casp%s %s%d, %s%d, %s%d, %s%d, %s' % (order, width, s, width, s + 1, width, t, width, t + 1, at(b)))
    for kind in ('crc32', 'crc32c'):
        for suffix, width in (('b', 'w'), ('h', 'w'), ('w', 'w'), ('x', 'x')):
            for d, a, m in ((0, 1, 2), (17, 16, 15), (3, 3, 3), (4, 31, 5), (6, 7, 31), (16, 16, 17)):
                out.append('%s%s w%d, %s, %s' % (kind, suffix, d, n('w', a), n(width, m)))
    for name, width, size in (('stlur', 'w', 4), ('stlur', 'x', 8), ('stlurb', 'w', 1), ('stlurh', 'w', 2), ('ldapur', 'w', 4), ('ldapur', 'x', 8), ('ldapurb', 'w', 1), ('ldapurh', 'w', 2),
                              ('ldapursb', 'w', 1), ('ldapursb', 'x', 1), ('ldapursh', 'w', 2), ('ldapursh', 'x', 2), ('ldapursw', 'x', 4)):
        for t, b in ((0, 1), (17, 16), (9, 'sp'), (31, 2)):
            for offset in (0, 8, -8, -16, 24):
                out.append('%s %s, %s' % (name, n(width, t), at(b).replace(']', ', #%d]' % offset)))
    for suffix, width in (('b', 'w'), ('h', 'w'), ('', 'w'), ('', 'x')):
        out += ['ldapr%s %s, %s' % (suffix, n(width, t), at(b)) for t, b in ((0, 1), (17, 16), (9, 'sp'))]
    return out


# x0 to x28, the flags and v0 and v1 come from `state` and go back there; the stack pointer becomes the address to work on. A word that a function
# may keep under its stack pointer has to stay.
FRAME = '''
.globl _t{i}
.p2align 2
_t{i}: stp x29, x30, [sp, #-112]!
 stp x19, x20, [sp, #16]
 stp x21, x22, [sp, #32]
 stp x23, x24, [sp, #48]
 stp x25, x26, [sp, #64]
 stp x27, x28, [sp, #80]
 mov x29, sp
 str x0, [sp, #96]
 adrp x30, _kept@PAGE
 str x29, [x30, _kept@PAGEOFF]
 add x30, x30, _kept@PAGEOFF
 str x0, [x30, #8]
 ldr x1, [x0, #232]
 msr nzcv, x1
 ldr x1, [x0, #240]
 mov sp, x1
 ldp q0, q1, [x0, #256]
 mov x30, x0
{load} ldr x30, [x30, #240]
 {code}
 adrp x30, _kept@PAGE
 add x30, x30, _kept@PAGEOFF
 str x28, [x30, #16]
 ldr x28, [x30, #8]
{store} ldr x0, [x30, #16]
 str x0, [x28, #224]
 mrs x1, nzcv
 str x1, [x28, #232]
 mov x1, sp
 str x1, [x28, #240]
 stp q0, q1, [x28, #256]
 ldr x29, [x30]
 mov sp, x29
 ldp x19, x20, [sp, #16]
 ldp x21, x22, [sp, #32]
 ldp x23, x24, [sp, #48]
 ldp x25, x26, [sp, #64]
 ldp x27, x28, [sp, #80]
 ldp x29, x30, [sp], #112
 ret
'''
LOAD = ''.join(' ldp x%d, x%d, [x30, #%d]\n' % (r, r + 1, 8 * r) for r in range(0, 28, 2)) + ' ldr x28, [x30, #224]\n'
STORE = ''.join(' stp x%d, x%d, [x28, #%d]\n' % (r, r + 1, 8 * r) for r in range(0, 28, 2))

RUN = '''#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef struct { uint64_t x[29], flags, sp, pad; unsigned char v[32]; } State;
_Static_assert(__builtin_offsetof(State, v) == 256, "");
static _Alignas(64) unsigned char stack[4096], area[4096];
static uint64_t some(int kind) {
    static const uint64_t values[] = {0, 1, 0xff, 0x7f, 0x80, 0xffff, 0x8000, 0xffffffff, 0x80000000, 0x7fffffff, ~0ull, 1ull << 63, ~0ull >> 1};
    uint64_t r = ((uint64_t)arc4random() << 32) | arc4random();
    return kind ? r : values[arc4random_uniform(13)];
}
int main(int argc, char **argv) {
    void *one = dlopen(argv[1], RTLD_NOW), *two = dlopen(argv[2], RTLD_NOW);
    if (!one || !two) { printf("%s\\n", dlerror()); return 1; }
    int wrong = 0, runs = 0;
    for (int i = 0; i < atoi(argv[3]); i++) {
        char name[16]; snprintf(name, sizeof name, "t%d", i);
        void (*a)(State *) = dlsym(one, name), (*b)(State *) = dlsym(two, name);
        const char *base = argv[4 + 2 * i]; int same = atoi(argv[5 + 2 * i]);        // the address's register, and whether what is compared fits
        for (int k = 0; k < 24; k++) {
            State s[2]; unsigned char memory[2][sizeof stack + sizeof area];
            for (int r = 0; r < 29; r++) s[0].x[r] = some(k & 1);
            s[0].flags = (uint64_t)arc4random_uniform(16) << 28; s[0].pad = 0; arc4random_buf(s[0].v, 32);
            arc4random_buf(stack, sizeof stack); arc4random_buf(area, sizeof area);
            unsigned char *at = *base == 's' ? stack + 2048 : area + 2048;
            s[0].sp = (uint64_t)(stack + 2048);
            for (int j = 0; j < 4; j++) ((uint64_t *)at)[j] = some(k & 1);
            if (same >= 0 && k % 3) for (int j = 0; j < 2; j++) if (same + j < 29) s[0].x[same + j] = ((uint64_t *)at)[j];
            if (same >= 0 && k % 3 == 1 && same + 1 < 29) { s[0].x[same] = ((uint32_t *)at)[0]; s[0].x[same + 1] = ((uint32_t *)at)[1]; }     // pairs of words
            if (*base == 'x') s[0].x[atoi(base + 1)] = (uint64_t)at;
            unsigned char before[2][4096]; memcpy(before[0], stack, 4096); memcpy(before[1], area, 4096);
            s[1] = s[0];
            a(&s[0]); memcpy(memory[0], stack, 4096); memcpy(memory[0] + 4096, area, 4096);
            memcpy(stack, before[0], 4096); memcpy(area, before[1], 4096);
            b(&s[1]); memcpy(memory[1], stack, 4096); memcpy(memory[1] + 4096, area, 4096);
            memset(memory[0] + 2048 - 320, 0, 192); memset(memory[1] + 2048 - 320, 0, 192);      // free: more than 128 bytes under the stack pointer
            s[0].x[18] = s[1].x[18] = 0;        // the kernel's: it is cleared when a page of the program is loaded
            runs++;
            if (memcmp(&s[0], &s[1], sizeof *s) || memcmp(memory[0], memory[1], sizeof *memory)) { printf("t%d ", i); wrong++; break; }
        }
    }
    printf("\\n%d runs, %d instructions wrong\\n", runs, wrong);
    return wrong != 0;
}
'''
FIT = '''#include "processor.h"
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iterator>
int main(int, char **v) {
    std::ifstream in(v[1], std::ios::binary); Bytes d((std::istreambuf_iterator<char>(in)), {});
    const int has = atoi(v[3]); Fitted f = encore_fit_processor(d, {(has & 1) != 0, (has & 2) != 0, (has & 4) != 0, (has & 8) != 0, (has & 16) == 0});
    printf("%zu %zu", f.replaced, f.left);
    std::ofstream(v[2], std::ios::binary).write((const char *)d.data(), (std::streamsize)d.size());
}'''
# A table after a function, whose words look like atomics, and a jump by address over one that does not.
TABLES = '''.globl _f
.p2align 2
_f: cbz x0, 1f
 ldaddal w1, w2, [x0]
1: ret
 .long 0xb8e10002, 0, 0xffffffff, 0x00010203, 0xb8e10002, 0x04050607
.globl _g
.p2align 2
_g: br x0
 mov x0, x1
 swpal x1, x2, [x0]
 mov x0, x1
 mov x0, x1
 mov x0, x1
 mov x0, x1
 mov x0, x1
 mov x0, x1
 mov x0, x1
 ret
'''


def main():
    random.seed(1)
    with tempfile.TemporaryDirectory() as folder:
        work = Path(folder)
        run = lambda *a, **k: subprocess.run([str(x) for x in a], check=True, capture_output=True, text=True, **k).stdout
        (work / 'fit.cpp').write_text(FIT)
        run('clang++', '-std=c++17', '-Wall', '-Werror', '-fsanitize=address,undefined', '-I', PATCHER, work / 'fit.cpp', PATCHER / 'processor.cpp', '-o', work / 'fit')
        code = instructions()
        text = '.zerofill __DATA,__bss,_kept,32,3\n' + ''.join(FRAME.format(i=i, code=c, load=LOAD, store=STORE) for i, c in enumerate(code))
        (work / 'code.s').write_text(text)
        for name, more in (('chained', ()), ('classic', ('-Wl,-no_fixup_chains',))):
            run('clang', '-target', 'arm64-apple-macosx12.0', '-march=armv8.5-a+lse+crc+rcpc', '-dynamiclib', '-Wl,-headerpad,0x400', *more, work / 'code.s', '-o', work / 'before')
            assert run(work / 'fit', work / 'before', work / 'same', 15) == '0 0' and (work / 'same').read_bytes() == (work / 'before').read_bytes()
            result = run(work / 'fit', work / 'before', work / 'after', 0)
            assert result == '%d 0' % len(code), (result, len(code))
            again = run(work / 'fit', work / 'after', work / 'twice', 0)
            assert again == '0 0', again
            run('codesign', '-f', '-s', '-', work / 'after')
            (work / 'run.c').write_text(RUN)
            run('clang', '-O1', '-Wno-everything', work / 'run.c', '-o', work / 'run')
            words = []
            for c in code:
                base = re.search(r'\[(sp|x\d+)', c); first = re.match(r'cas\w* [wx](\d+)', c)
                words += [base[1] if base else '-', first[1] if first else '-1']
            done = subprocess.run([str(x) for x in (work / 'run', work / 'before', work / 'after', len(code), *words)], capture_output=True, text=True)
            assert done.returncode == 0, (name, done.returncode, done.stdout[-600:], [code[int(m)] for m in re.findall(r't(\d+) ', done.stdout)][:20])
            print(name, len(code), 'instructions,', done.stdout.strip())
            # As for an A12: in the free space of __TEXT, without a segment more. With little space the rest is left as it was.
            for pad, all_fit in ((0x40000, True), (0x1000, False)):
                run('clang', '-target', 'arm64-apple-macosx12.0', '-march=armv8.5-a+lse+crc+rcpc', '-dynamiclib', '-Wl,-headerpad,%#x' % pad, *more, work / 'code.s', '-o', work / 'before')
                replaced, left = map(int, run(work / 'fit', work / 'before', work / 'after', 16).split())
                assert replaced + left == len(code) and replaced and (left == 0) == all_fit, (pad, replaced, left)
                assert '__ENCORE' not in run('otool', '-l', work / 'after') and (work / 'after').stat().st_size == (work / 'before').stat().st_size
                run('codesign', '-f', '-s', '-', work / 'after')
                done = subprocess.run([str(x) for x in (work / 'run', work / 'before', work / 'after', len(code), *words)], capture_output=True, text=True)
                assert done.returncode == 0, (name, pad, done.returncode, done.stdout[-600:])
                print(name, 'inside __TEXT:', replaced, 'replaced,', left, 'left,', done.stdout.strip())
        # The same with more than 128 MB in between, and calls that do not come back on the way.
        far = '.text\n.p2align 2\n_gap: .space %d\n' % (60 << 20)
        ends = ''.join('.globl _never%d\n.p2align 2\n_never%d: bl _abort\n brk #1\n' % (i, i) for i in range(2 * 40))
        some = random.sample(range(len(code)), 40)
        (work / 'far.s').write_text('.zerofill __DATA,__bss,_kept,32,3\n' + ''.join(FRAME.format(i=i, code=code[n], load=LOAD, store=STORE) for i, n in enumerate(some)) + far + far.replace('_gap', '_gap2') + ends + far.replace('_gap', '_gap3'))
        run('clang', '-target', 'arm64-apple-macosx12.0', '-march=armv8.5-a+lse+crc+rcpc', '-dynamiclib', '-Wl,-headerpad,0x400', work / 'far.s', '-o', work / 'before')
        assert run(work / 'fit', work / 'before', work / 'after', 0) == '%d 0' % len(some)
        run('codesign', '-f', '-s', '-', work / 'after')
        words = []
        for n in some:
            base = re.search(r'\[(sp|x\d+)', code[n]); first = re.match(r'cas\w* [wx](\d+)', code[n])
            words += [base[1] if base else '-', first[1] if first else '-1']
        done = subprocess.run([str(x) for x in (work / 'run', work / 'before', work / 'after', len(some), *words)], capture_output=True, text=True)
        assert done.returncode == 0, (done.returncode, done.stdout[-600:], [code[some[int(m)]] for m in re.findall(r't(\d+) ', done.stdout)])
        print('far away', len(some), 'instructions,', done.stdout.strip())
        (work / 'tables.s').write_text(TABLES)
        run('clang', '-target', 'arm64-apple-macosx12.0', '-march=armv8.5-a+lse', '-dynamiclib', '-Wl,-headerpad,0x400', work / 'tables.s', '-o', work / 'tables')
        assert run(work / 'fit', work / 'tables', work / 'fitted', 0) == '2 0'
        shown = run('xcrun', 'llvm-objdump', '-d', '--no-leading-addr', work / 'fitted')
        assert shown.count('b8e10002') == 2, shown       # the table is as it was
        assert run(work / 'fit', work / 'tables', work / 'fitted', 2) == '0 0'


if __name__ == '__main__':
    main()
