#!/bin/bash
# test_pack_conformances.sh SSH LIBRARY: tests/mobile/PackConformances.swift on a phone with iOS 15, with the EncoreApps16.dylib LIBRARY.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
cp "$2" "$work/EncoreApps16.dylib"; install_name_tool -id @executable_path/encore-packs.dylib "$work/EncoreApps16.dylib" 2>/dev/null
# The library first: the runtime functions that know packs are taken from it, as the patcher does for an app.
xcrun swiftc -sdk "$sdk" -target arm64-apple-ios18.0 -parse-as-library -suppress-warnings -Onone -Xfrontend -disable-availability-checking \
    tests/mobile/PackConformances.swift "$work/EncoreApps16.dylib" -o "$work/t"
# What the compiler of Xcode 27.2 leaves out, and that of the command line tools does not.
python3 - "$work/t" <<'P'
import struct, sys
d = bytearray(open(sys.argv[1], 'rb').read()); at = 32
for _ in range(struct.unpack_from('<I', d, 16)[0]):
    command, length = struct.unpack_from('<II', d, at)
    for k in range(struct.unpack_from('<I', d, at + 64)[0] if command == 0x19 else 0):
        s = at + 72 + 80 * k
        if d[s:s + 16].rstrip(b'\0') != b'__swift5_proto': continue
        _, size, records = struct.unpack_from('<QQI', d, s + 32)
        for p in range(records, records + size, 4):
            q = p + struct.unpack_from('<i', d, p)[0]; flags = struct.unpack_from('<I', d, q + 12)[0]
            if not flags >> 24 or not flags >> 17 & 1: continue
            x = q + 16 + 4 * (flags >> 6 & 1) + 12 * (flags >> 8 & 255) + 8 * (flags >> 24)
            if flags >> 16 & 1: x += 4 + 8 * struct.unpack_from('<I', d, x)[0]
            struct.pack_into('<i', d, x + 8, 0); print('without room for notes:', hex(q))
    at += length
open(sys.argv[1], 'wb').write(d)
P
xcrun vtool -set-build-version ios 15.0 18.0 -replace -output "$work/t" "$work/t" 2>/dev/null
for l in stdio errno signal; do install_name_tool -change /usr/lib/swift/libswift_$l.dylib /usr/lib/swift/libswiftDarwin.dylib "$work/t" 2>/dev/null; done
otool -l "$work/t" | grep -A2 "LC_LOAD.*DYLIB" | grep name | head -2
ldid -S "$work/EncoreApps16.dylib"; ldid -S "$work/t"
COPYFILE_DISABLE=1 tar --no-xattrs -C "$work" -cf - t EncoreApps16.dylib | "$1" 'D=/usr/local/bin; [ -d /var/jb ] && D=/var/jb/usr/local/bin; W=/private/var/tmp/encore-packs.d; mkdir -p $W; tar -C $W -xf -
cp $W/t $D/encore-packs; cp $W/EncoreApps16.dylib $D/encore-packs.dylib; chmod 755 $D/encore-packs $D/encore-packs.dylib; $D/encore-packs 2>&1 | grep -v "^objc\["; r=${PIPESTATUS[0]:-0}
rm -f $D/encore-packs $D/encore-packs.dylib $W/t $W/EncoreApps16.dylib; rmdir $W'
