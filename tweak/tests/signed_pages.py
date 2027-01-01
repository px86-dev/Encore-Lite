"""Check the on-device signer's output contract on a Linux or macOS host."""
import hashlib
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
CHECK = '''
#include "codepages.h"
int main(int argc, char **argv) {
    return argc == 2 && encore::signedPagesMatch(argv[1]) ? 0 : 1;
}
'''


def sample(algorithms=(2,), shift=12, flags=2):
    limit = (1 << shift) + 128
    slots = []
    offset = 12 + 8 * len(algorithms)
    for index, algorithm in enumerate(algorithms):
        width = (0, 20, 32, 20, 48)[algorithm]
        size = 96 + 2 * width
        slots.append((0 if not index else 0xfff + index, offset, algorithm, size, width))
        offset += size
    image = bytearray(struct.pack('<12I', 0xfeedfacf, 0x100000c, 0, 6, 1, 16, 0, 0, 0x1d, 16, limit, offset))
    image.extend(b'\x35' * (limit - len(image)))
    image.extend(struct.pack('>III', 0xfade0cc0, offset, len(slots)))
    for slot, start, *_ in slots:
        image.extend(struct.pack('>II', slot, start))
    for _, _, algorithm, size, width in slots:
        header = struct.pack('>9I4B', 0xfade0c02, size, 0x20400, flags, 96, 88, 0, 2, limit, width, algorithm, 0, shift)
        image.extend(header.ljust(88, b'\0') + b'Example\0')
        digest = (None, hashlib.sha1, hashlib.sha256, hashlib.sha256, hashlib.sha384)[algorithm]
        for start in range(0, limit, 1 << shift):
            image.extend(digest(image[start:min(start + (1 << shift), limit)]).digest()[:width])
    return image


def test(work):
    executable, binary = work / 'verify', work / 'fixture'
    libraries = [] if sys.platform == 'darwin' else ['-lcrypto']
    subprocess.run(['c++', '-std=c++17', '-Wall', '-Werror', '-I', HERE.parent / 'patcher', '-x', 'c++', '-',
                    *libraries, '-o', executable], input=CHECK, text=True, check=True)

    def check(name, image, expected=False):
        binary.write_bytes(image)
        result = subprocess.run([executable, binary], timeout=5)
        assert result.returncode == (0 if expected else 1), name

    for algorithms in ((1,), (2,), (3,), (4,), (1, 2)):
        check(algorithms, sample(algorithms), True)
    check('16K pages', sample(shift=14), True)
    check('unchanged non-adhoc signature', sample(flags=0))
    check('missing signature', sample()[:32])
    check('short last page', sample()[:-1])
    check('extra unsigned data', sample() + b'extra')
    for offset in (0, 256, 4096, 4223, 4224, 4235, 4243, 4244, -1):
        damaged = sample()
        damaged[offset] ^= 1
        check(('modified byte', offset), damaged)
    for offset in (-1, -200):
        damaged = sample((1, 2))
        damaged[offset] ^= 1
        check(('only one directory agrees', offset), damaged)
    for offset, value in ((4, 0xffffffff), (16, 0xfffffff0), (24, 0xffffffff), (28, 0), (32, 10),
                          (36, 0x2011000c), (36, 0x2002001f), (44, 1), (60, 1)):
        damaged = sample()
        struct.pack_into('>I', damaged, 4224 + 20 + offset, value)
        check(('invalid directory field', offset), damaged)
    link = work / 'link'
    binary.write_bytes(sample())
    link.symlink_to(binary)
    assert subprocess.run([executable, link], timeout=5).returncode == 1


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as temporary:
        test(Path(temporary))
    print('Signed code page checks passed')
