#!/usr/bin/env python3
"""A protected library has no symbols, and its exports behind the place where their names would be. ldid puts the signature there: the exports have to be
there still when the library is patched and signed (VRChat's libloader, issue 119)."""
from pathlib import Path
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
TOOL = ROOT / 'build/tweak/host/encore-patch'


def protect(data):
    """Without a signature and symbols: their names begin, and end, before the exports."""
    data = bytearray(data)
    count, at = struct.unpack_from('<I', data, 16)[0], 32
    places, link = {}, 0
    for _ in range(count):
        command, size = struct.unpack_from('<II', data, at)
        places[command] = at
        if command == 0x19 and data[at + 8:at + 18] == b'__LINKEDIT':
            link = at
        at += size
    exports, length = struct.unpack_from('<2I', data, places[0x80000033] + 8)
    struct.pack_into('<4I', data, places[2] + 8, exports, 0, exports, 0)
    struct.pack_into('<18I', data, places[0xb] + 8, *[0] * 18)
    for command in (0x26, 0x29):                    # where functions start, and data in code
        struct.pack_into('<2I', data, places[command] + 8, 0, 0)
    end = (exports + length + 15) & ~15
    struct.pack_into('<Q', data, link + 48, end - struct.unpack_from('<Q', data, link + 40)[0])
    return bytes(data[:end].ljust(end, b'\0'))


def exports(path):
    return subprocess.run(['xcrun', 'dyld_info', '-exports', path], capture_output=True, text=True).stdout


def test(work):
    app = work / 'app'
    library = app / 'Frameworks/a.framework/a'
    library.parent.mkdir(parents=True)
    subprocess.run(['clang', '-target', 'arm64-apple-macos13', '-dynamiclib', '-Wl,-fixup_chains,-headerpad,0x400,-no_adhoc_codesign,-no_data_const', '-install_name', '@rpath/a.framework/a',
                    '-x', 'c', '-', '-o', library], input='#include <stdio.h>\nint b0(void) { return puts("b0"); }', text=True, check=True)
    library.write_bytes(protect(library.read_bytes()))
    assert '_b0' in exports(library), exports(library)
    subprocess.run(['clang', '-target', 'arm64-apple-macos13', '-dynamiclib', '-install_name', '/usr/lib/EncoreApps16.dylib', '-x', 'c', '-', '-o', work / 'compat.dylib'],
                   input='int compat;', text=True, check=True)
    for name in ('forced.txt', 'catalog.tsv', 'split-overlays.txt', 'findings.tsv'):
        (work / name).write_text('')
    subprocess.run([TOOL, 'rewrite', app, work / 'out', work, work / 'compat.dylib', '--findings', work / 'findings.tsv'], check=True, capture_output=True)
    new = work / 'out/Frameworks/a.framework/a'
    subprocess.run(['ldid', '-S', new], check=True)
    assert '_b0' in exports(new), exports(new)


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        test(Path(tmp))
    print('A library without symbols passed')
