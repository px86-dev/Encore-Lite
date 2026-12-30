#!/bin/sh
# Build libEncoreGOTHook.dylib (arm64) into the given libraries dir.
# macOS: uses clang + ld. Linux: clang + ld64.lld if available.
set -e
out="${1:-.}"
src="$(dirname "$0")/gothook.c"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
clang -target arm64-apple-ios16.0 -O2 -fno-stack-protector -c "$src" -o "$tmp/gothook.o" 2>/dev/null || \
clang -target arm64-apple-ios16.0 -O2 -nostdinc -fno-stack-protector -c "$src" -o "$tmp/gothook.o"
if [ "$(uname)" = Darwin ]; then
  ld -arch arm64 -dylib -platform_version ios 16.0 16.0 \
     -syslibroot "$(xcrun --sdk iphoneos --show-sdk-path)" -lSystem \
     -install_name @rpath/libEncoreGOTHook.dylib \
     -flat_namespace -undefined dynamic_lookup \
     "$tmp/gothook.o" -o "$out/libEncoreGOTHook.dylib"
else
  ld64.lld -arch arm64 -dylib -platform_version ios 16.0 16.0 \
     -install_name @rpath/libEncoreGOTHook.dylib \
     -flat_namespace -undefined dynamic_lookup \
     "$tmp/gothook.o" -o "$out/libEncoreGOTHook.dylib"
fi
echo "built $out/libEncoreGOTHook.dylib"
