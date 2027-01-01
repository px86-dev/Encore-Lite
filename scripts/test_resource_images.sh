#!/bin/bash
# test_resource_images.sh PHONE_HELPER [EncoreApps16.dylib]: UIImage(resource:) and UIColor(resource:) on an iPhone with iOS 16, or iOS 15 with its library.
# PHONE_HELPER runs its argument as a root command on the phone. The catalog is made here: an icon marked as a template, a color with a dark version.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
phone=$1 lib=${2:-$root/build/mobile/EncoreApps16.dylib}
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir -p "$work/A.xcassets/icon.imageset" "$work/A.xcassets/tone.colorset" "$work/R.bundle"
python3 - "$work/A.xcassets/icon.imageset/icon.png" <<'P'
import struct, sys, zlib
row = b'\0' + b'\0\0\0\xff' * 12 + b'\0\0\0\0' * 12
part = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
open(sys.argv[1], 'wb').write(b'\x89PNG\r\n\x1a\n' + part(b'IHDR', struct.pack('>IIBBBBB', 24, 24, 8, 6, 0, 0, 0)) + part(b'IDAT', zlib.compress(row * 24)) + part(b'IEND', b''))
P
echo '{"info":{"author":"xcode","version":1}}' > "$work/A.xcassets/Contents.json"
echo '{"images":[{"idiom":"universal","filename":"icon.png"}],"info":{"author":"xcode","version":1},"properties":{"template-rendering-intent":"template"}}' > "$work/A.xcassets/icon.imageset/Contents.json"
tone() { echo '"idiom":"universal","color":{"color-space":"srgb","components":{"red":"'$1'","green":"'$1'","blue":"'$1'","alpha":"1.000"}}'; }
echo '{"colors":[{'"$(tone 0.1)"'},{"appearances":[{"appearance":"luminosity","value":"dark"}],'"$(tone 0.9)"'}],"info":{"author":"xcode","version":1}}' > "$work/A.xcassets/tone.colorset/Contents.json"
xcrun --sdk iphoneos actool "$work/A.xcassets" --compile "$work/R.bundle" --platform iphoneos --minimum-deployment-target 16.0 --target-device iphone > /dev/null
echo '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>dev.encore.resources</string></dict></plist>' > "$work/R.bundle/Info.plist"

swift=(xcrun --sdk iphoneos swiftc -target arm64-apple-ios15.0 -Xfrontend -disable-availability-checking -parse-as-library -O -Xfrontend -disable-concrete-type-metadata-mangled-name-accessors)
"${swift[@]}" -emit-object "$root/tests/mobile/ResourceImages.swift" -module-name Client -o "$work/client.o"
# The names an adapted app takes from the library, and only those.
names=$(nm -ju "$work/client.o" | grep -E 'DeveloperToolsSupport' | sort -u | paste -sd, - | sed 's/,/, /g')
[ -n "$names" ] || { echo "The client does not use the resource initializers"; exit 1; }
printf -- "--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\ninstall-name: '@loader_path/EncoreApps16.dylib'\nexports:\n  - targets: [ arm64-ios ]\n    symbols: [ %s ]\n...\n" "$names" > "$work/lib.tbd"
"${swift[@]}" "$work/client.o" "$work/lib.tbd" -o "$work/client"
cp "$lib" "$work/EncoreApps16.dylib"
if command -v ldid > /dev/null; then ldid -S "$work/client" "$work/EncoreApps16.dylib"; else codesign -fs - "$work/client" "$work/EncoreApps16.dylib"; fi
dest=$("$phone" 'd=/var/jb/usr/local/bin; [ -d $d ] || d=/usr/local/bin; mktemp -d $d/encore-resources.XXXXXXXX')
case $dest in /usr/local/bin/encore-resources.???????? | /var/jb/usr/local/bin/encore-resources.????????) ;; *) echo "Invalid device path"; exit 1 ;; esac
COPYFILE_DISABLE=1 tar cf - --no-xattrs -C "$work" client EncoreApps16.dylib R.bundle | "$phone" "cd '$dest' && tar xf - 2>/dev/null; ./client '$dest/R.bundle' icon tone 2>&1 | grep -v '^objc'; r=\${pipestatus[1]:-\${PIPESTATUS[0]:-1}}; rm -rf '$dest'; exit \$r"
