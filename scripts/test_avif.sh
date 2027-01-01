#!/bin/bash
# test_avif.sh [SSH]: Avif15.m with pictures from avifenc (brew install libavif), on this Mac and then on a phone with iOS 15
set -euo pipefail
cd "$(dirname "$0")/.."; work=$(mktemp -d); trap 'rm -rf "$work"' EXIT; mkdir "$work/p"
python3 - "$work" <<'P'
import sys
from PIL import Image, ImageDraw
w = sys.argv[1]; im = Image.new('RGB', (361, 203))          # odd sizes; no two corners are alike
im.putdata([(x * 255 // 360, y * 255 // 202, (x + y) * 255 // 562) for y in range(203) for x in range(361)])
d = ImageDraw.Draw(im); d.rectangle((0, 0, 60, 40), fill=(255, 0, 0)); d.rectangle((300, 0, 360, 40), fill=(0, 255, 0)); d.rectangle((0, 160, 60, 202), fill=(255, 255, 0)); im.save(w + '/a.png')
al = im.convert('RGBA'); al.putalpha(Image.linear_gradient('L').resize(im.size)); al.save(w + '/alpha.png'); im.resize((1280, 720)).save(w + '/big.png')
P
enc() { avifenc -q 90 -s 8 "$@" > /dev/null; }
enc "$work/a.png" "$work/p/plain.avif"; enc -y 420 "$work/a.png" "$work/p/420.avif"; enc -d 10 "$work/a.png" "$work/p/10bit.avif"; enc "$work/alpha.png" "$work/p/alpha.avif"; enc -y 400 "$work/a.png" "$work/p/gray.avif"; avifenc -l -s 8 "$work/a.png" "$work/p/lossless.avif" > /dev/null
enc --cicp 12/13/6 "$work/a.png" "$work/p/p3.avif"; enc -y 420 "$work/big.png" "$work/p/preview-720p.avif"
for r in 1 2 3; do enc --irot $r "$work/a.png" "$work/p/turned$r.avif"; done; for m in 0 1; do enc --imir $m "$work/a.png" "$work/p/mirror$m.avif"; for r in 1 2 3; do enc --irot $r --imir $m "$work/a.png" "$work/p/mirror$m-turned$r.avif"; done; done
inc=build/avif/out/include; libs="build/avif/out/lib/libavif.a build/avif/out/lib/libdav1d.a"; fw="-framework Foundation -framework ImageIO -framework CoreGraphics"
clang -w -fobjc-arc -O2 -I$inc tests/mobile/AvifPictures.m shims/runtime/CrashNote.c $libs $fw -o "$work/mac"; echo "-- this Mac"; "$work/mac" "$work"/p/*.avif
[ $# = 0 ] && exit
# The static libraries say macOS, as the rest of what goes into the library does: here each object in them is marked for iOS.
sdk=$(DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun --sdk iphoneos --show-sdk-path); mkdir "$work/o"
python3 - build/avif/out/lib "$work/o" <<'P'
import struct, sys
for name in ('libavif.a', 'libdav1d.a'):                    # in the archive: dav1d has two objects of each name, for 8 and for 16 bits
    d = bytearray(open(sys.argv[1] + '/' + name, 'rb').read()); at = 8
    while at < len(d):
        size = int(d[at + 48:at + 58]); start = at + 60
        if d[at:at + 3] == b'#1/': start += int(d[at + 3:at + 16])
        if d[start:start + 4] == b'\xcf\xfa\xed\xfe':
            c = start + 32
            for _ in range(struct.unpack_from('<I', d, start + 16)[0]):
                command, length = struct.unpack_from('<II', d, c)
                if command == 0x32: struct.pack_into('<III', d, c + 8, 2, 15 << 16, 15 << 16)      # LC_BUILD_VERSION: iOS 15.0
                c += length
        at += 60 + size + size % 2
    open(sys.argv[2] + '/' + name, 'wb').write(d)
P
clang -w -fobjc-arc -O2 -target arm64-apple-ios15.0 -isysroot "$sdk" -I$inc tests/mobile/AvifPictures.m shims/runtime/CrashNote.c "$work/o/libavif.a" "$work/o/libdav1d.a" $fw -o "$work/p/encore-avif"
ldid -S "$work/p/encore-avif"
echo "-- phone"; COPYFILE_DISABLE=1 tar --no-xattrs -C "$work" -cf - p 2>/dev/null | "$1" 'd=$(mktemp -d /var/root/avif.XXXXXX) && cd $d && tar xf - && B=/usr/local/bin; [ -d /var/jb ] && B=/var/jb/usr/local/bin; mv p/encore-avif $B/ && $B/encore-avif p/*.avif; r=$?; rm -f $B/encore-avif; case "$d" in /var/root/avif.??????) rm -rf "$d";; esac; exit $r'
