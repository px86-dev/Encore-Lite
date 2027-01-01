#!/usr/bin/env python3
"""A program without the names of its fields (-disable-reflection-names) gets empty ones, for runtimes before Swift 6 (bitchat, LINUX DO; issue 173). Fields that
have a name keep it, the program still runs and says the same but for its labels, and doing it again changes nothing."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
PATCHER = ROOT / 'tweak/patcher'
PROGRAM = '''
struct Point { var x = 1, y = "two" }
final class Shape { var corners = [Point()], name: String? = nil }
enum Kind { case plain, with(Point) }
for value in [Point(), Shape(), Kind.with(Point())] as [Any] { print(Mirror(reflecting: value).children.map { ($0.label ?? "-", type(of: $0.value)) }) }
'''
HARNESS = '''
#include "rewrite.h"
#include <cstdio>
#include <fstream>
#include <iterator>
int main(int, char **v) {
    std::ifstream in(v[1], std::ios::binary); Bytes d((std::istreambuf_iterator<char>(in)), {});
    size_t n = encore_name_fields(d), again = encore_name_fields(d); std::ofstream(v[2], std::ios::binary).write((const char *)d.data(), (std::streamsize)d.size()); printf("%zu %zu", n, again);
}
'''


def test(work):
    (work / 'main.swift').write_text(PROGRAM)
    (work / 'h.cpp').write_text(HARNESS)
    sources = [PATCHER / n for n in ('metallib.cpp', 'fixups.cpp', 'processor.cpp', 'rewrite.cpp', 'exports.cpp', 'ipa.cpp') if (PATCHER / n).exists()]
    subprocess.run(['clang++', '-std=c++17', '-I', PATCHER, '-I', ROOT / 'tweak', work / 'h.cpp', *sources, '-lz', '-framework', 'Foundation', '-o', work / 'h'], check=True)
    for flags, wanted in ((['-Xfrontend', '-disable-reflection-names'], 6), ([], 0)):
        subprocess.run(['swiftc', '-target', 'arm64-apple-macos13', *flags, work / 'main.swift', '-o', work / 'p'], check=True, capture_output=True)
        said = subprocess.run([work / 'p'], capture_output=True, text=True, check=True).stdout
        given = subprocess.run([work / 'h', work / 'p', work / 'out'], capture_output=True, text=True, check=True).stdout
        assert given == '%d 0' % wanted, (flags, given)
        (work / 'out').chmod(0o755)
        subprocess.run(['codesign', '-f', '-s', '-', work / 'out'], check=True, capture_output=True)
        now = subprocess.run([work / 'out'], capture_output=True, text=True, check=True).stdout
        assert now == said.replace('"-"', '""'), (flags, said, now)
        assert ('"corners"' in said) == (not flags), said


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        test(Path(tmp))
    print('Fields without a name passed')
