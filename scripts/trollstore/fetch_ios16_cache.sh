#!/bin/sh
# fetch_ios16_cache.sh — get the iOS 16 dyld shared cache EncoreApps16 needs.
#
# The upstream build uses the arm64 cache from iOS 16.7 (build 20H392,
# the iPhone X / iPhone 8 line; A12+ devices ship arm64e caches instead).
# This downloads that IPSW from Apple with blacktop's ipsw tool and
# extracts dyld_shared_cache_arm64 plus its numbered subcaches into
# build/ios16-cache/, which is mac_collect.sh's default cache location.
#
# Run from anywhere (macOS or Linux), needs ~6 GB free for the IPSW:
#   sh scripts/trollstore/fetch_ios16_cache.sh
# Then, on the Apple Silicon Mac:
#   sh scripts/trollstore/mac_collect.sh
set -eu
cd "$(dirname "$0")/../.."

DEVICE="iPhone10,3"
BUILD="20H392"
DEST="build/ios16-cache"
WORK="build/ios16-cache-download"

# A complete cache is the main file plus a contiguous, non-empty set of
# numbered subcaches (.1, .2, ...).  Anything less -- e.g. an interrupted
# copy that left only the main file and .1 -- must not be treated as done.
cache_complete() {
  dir="$1"
  [ -s "$dir/dyld_shared_cache_arm64" ] || return 1
  n=1
  while [ -e "$dir/dyld_shared_cache_arm64.$n" ]; do
    [ -s "$dir/dyld_shared_cache_arm64.$n" ] || return 1
    n=$((n + 1))
  done
  [ "$n" -gt 1 ]
}

if cache_complete "$DEST"; then
  echo "Cache already present in $DEST:"
  ls -lh "$DEST"/dyld_shared_cache_arm64*
  exit 0
fi
if [ -e "$DEST/dyld_shared_cache_arm64" ]; then
  echo "Existing cache in $DEST is incomplete; fetching it again."
fi

command -v ipsw >/dev/null || {
  echo "ipsw tool not found. Install it first:"
  echo "  brew install blacktop/tap/ipsw"
  exit 1
}

mkdir -p "$WORK" "$DEST"
echo "== download iOS 16.7.16 ($BUILD) IPSW for $DEVICE (~5.7 GiB, from Apple) =="
# ipsw download is a no-op if the file is already in $WORK.
( cd "$WORK" && ipsw download ipsw --device "$DEVICE" --build "$BUILD" )
IPSW=$(ls "$WORK"/*_"$BUILD"_Restore.ipsw | head -1)
[ -n "$IPSW" ] || { echo "FAIL: IPSW not found in $WORK"; exit 1; }
echo "IPSW: $IPSW"

echo "== extract dyld_shared_cache_arm64 =="
ipsw extract --dyld --dyld-arch arm64 -o "$WORK/extracted" "$IPSW"
MAIN=$(find "$WORK/extracted" -name 'dyld_shared_cache_arm64' -type f | head -1)
[ -n "$MAIN" ] || { echo "FAIL: dyld_shared_cache_arm64 not in extraction:"; find "$WORK/extracted" -type f | head -20; exit 1; }
SRC_DIR=$(dirname "$MAIN")
cache_complete "$SRC_DIR" || {
  echo "FAIL: extracted cache in $SRC_DIR is incomplete (main file plus contiguous numbered subcaches expected):"
  ls -lh "$SRC_DIR"/dyld_shared_cache_arm64* 2>/dev/null || true
  exit 1
}
# Stage beside the destination and verify sizes before swapping anything
# in, so an interrupted copy cannot leave a half-written cache in $DEST
# that a later run would mistake for a complete one.
STAGE="$WORK/staged-cache"
rm -rf "$STAGE"; mkdir -p "$STAGE"
for src in "$SRC_DIR"/dyld_shared_cache_arm64 "$SRC_DIR"/dyld_shared_cache_arm64.*; do
  [ -f "$src" ] || continue
  cp "$src" "$STAGE"/
  src_size=$(wc -c < "$src")
  dst_size=$(wc -c < "$STAGE/$(basename "$src")")
  [ "$src_size" = "$dst_size" ] || {
    echo "FAIL: size mismatch copying $(basename "$src") ($src_size != $dst_size)"
    exit 1
  }
done
cache_complete "$STAGE" || { echo "FAIL: staged cache in $STAGE is incomplete"; exit 1; }
rm -f "$DEST"/dyld_shared_cache_arm64 "$DEST"/dyld_shared_cache_arm64.*
mv "$STAGE"/dyld_shared_cache_arm64 "$STAGE"/dyld_shared_cache_arm64.* "$DEST"/
cache_complete "$DEST" || {
  echo "FAIL: cache in $DEST is incomplete after install"
  exit 1
}
echo "== cache ready =="
ls -lh "$DEST"/dyld_shared_cache_arm64*
echo "Next, on the Apple Silicon Mac:"
echo "  sh scripts/trollstore/mac_collect.sh"
echo "(The IPSW in $WORK can be deleted once the cache is extracted.)"
