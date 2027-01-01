#!/usr/bin/env python3
"""iOS 15's Swift writes to a cache that newer compilers leave out: the patcher gives it one. What only looks like a conformance keeps its numbers: in
Epic's MyChart the count of a list, {20, 41}, was written over, and the app ended as it asked for that much memory. The size of a table is 0 where the protocol says it (Claude)."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
PATCHER = ROOT / 'tweak/patcher'
PROGRAM = '''
.text
.globl _make
_make: ret
.section __TEXT,__const
.p2align 2
protocol: .long 3, 0
  .long 1f - .
type: .long 17, 0
  .long 2f - .
real: .long protocol - .
  .long type - .
  .long 0, 1 << 17, 5
  .long _make - .
  .globl _real_cache
_real_cache: .long 0
  .long 0, 0, 0, 0
sizeless: .long protocol - .
  .long type - .
  .long 0, 1 << 17, 1 << 16, 0
  .globl _sizeless_cache
_sizeless_cache: .long 0
  .long 0, 0, 0, 0
looks: .long protocol - .
  .long type - .
  .globl _looks_cache
  .long 0, 1 << 17, 9, 0x14
_looks_cache: .long 0
  .long 0x29, 0, 0, 0, 0, 0, 0, 0
1: .asciz "Proto"
2: .asciz "Type"
.data
.quad 1
'''
HARNESS = '''
#include "rewrite.h"
#include <cstdio>
#include <fstream>
#include <iterator>
int main(int, char **v) {
    std::ifstream in(v[1], std::ios::binary); Bytes d((std::istreambuf_iterator<char>(in)), {});
    size_t n = encore_give_caches(d); std::ofstream(v[2], std::ios::binary).write((const char *)d.data(), (std::streamsize)d.size()); printf("%zu", n);
}
'''


def test(work):
    (work / 'p.s').write_text(PROGRAM)
    (work / 'h.cpp').write_text(HARNESS)
    subprocess.run(['clang', '-target', 'arm64-apple-macos13', '-dynamiclib', work / 'p.s', '-o', work / 'p.dylib'], check=True)
    sources = [PATCHER / n for n in ('metallib.cpp', 'fixups.cpp', 'processor.cpp', 'rewrite.cpp', 'exports.cpp', 'ipa.cpp') if (PATCHER / n).exists()]
    subprocess.run(['clang++', '-std=c++17', '-I', PATCHER, '-I', ROOT / 'tweak', work / 'h.cpp', *sources, '-lz', '-framework', 'Foundation', '-o', work / 'h'], check=True)
    given = subprocess.run([work / 'h', work / 'p.dylib', work / 'out.dylib'], capture_output=True, text=True, check=True).stdout
    places = {l.split()[2]: int(l.split()[0], 16) for l in subprocess.check_output(['nm', '-gU', work / 'p.dylib'], text=True).splitlines()}
    data = (work / 'out.dylib').read_bytes()
    word = {name: int.from_bytes(data[at:at + 4], 'little') for name, at in places.items()}
    assert given == '2' and word['_real_cache'] and word['_sizeless_cache'] and not word['_looks_cache'], (given, word)


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        test(Path(tmp))
    print('Caches of generic types passed')
