#!/bin/bash
# build_avif.sh: libavif and dav1d as static libraries in build/avif, for the iOS 15 library (shims/older15/photos/Avif15.m). iOS reads AVIF since version 16.
# Decoding only. Built like the rest of the library: for macOS on arm64, and for the processor of an iPhone 6s; dav1d looks for newer instructions itself.
set -euo pipefail
cd "$(dirname "$0")/.."; root=$PWD/build/avif; mkdir -p "$root/src"; cd "$root/src"
get() { [ -d "$1" ] || git clone -q --depth 1 --branch "$2" "$3" "$1"; [ "$(git -C "$1" rev-parse HEAD)" = "$4" ] || { echo "$1 is not the version this was tried with: $(git -C "$1" rev-parse HEAD)"; exit 1; }; }
get libavif v1.4.2 https://github.com/AOMediaCodec/libavif.git c5240fc79fe5c2407e10afd35f5505ef6333ea49
get dav1d 1.5.4 https://github.com/videolan/dav1d.git 54706fc6bc0cdecab7e9593974a4039cc038fca7
flags="-mcpu=apple-a9 -mmacosx-version-min=14.0 -O2 -fvisibility=hidden"
rm -rf "$root/dav1d" "$root/libavif"
CFLAGS="$flags" meson setup "$root/dav1d" dav1d --buildtype=release --default-library=static --prefix "$root/out" --libdir lib -Denable_tools=false -Denable_tests=false -Denable_examples=false -Dlogging=false > "$root/dav1d.log"
ninja -C "$root/dav1d" install >> "$root/dav1d.log"
PKG_CONFIG_PATH="$root/out/lib/pkgconfig" cmake -S libavif -B "$root/libavif" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 "-DCMAKE_C_FLAGS=$flags" \
    -DCMAKE_INSTALL_PREFIX="$root/out" -DBUILD_SHARED_LIBS=OFF -DAVIF_CODEC_DAV1D=SYSTEM -DAVIF_LIBYUV=OFF -DAVIF_LIBSHARPYUV=OFF -DAVIF_LIBXML2=OFF -DAVIF_BUILD_APPS=OFF -DAVIF_BUILD_TESTS=OFF > "$root/libavif.log"
ninja -C "$root/libavif" install >> "$root/libavif.log"
ls -la "$root"/out/lib/*.a
