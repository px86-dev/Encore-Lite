#!/bin/bash
# test_system_gaps.sh SSH [LIBRARY]: tests/mobile/SystemGaps.m on a phone. SSH is a script that runs a command there as root (scripts/phone.example.sh),
# LIBRARY the path of an EncoreApps16.dylib on the phone; without it: what the system does by itself.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
clang -target arm64-apple-ios15.0 -isysroot "$(xcrun --sdk iphoneos --show-sdk-path)" -fobjc-arc -O1 tests/mobile/SystemGaps.m -o "$work/t" \
    -framework Foundation -framework AVFAudio -framework CoreImage -framework ImageIO -framework CoreGraphics
ldid -S "$work/t"
"$1" "P=/usr/local/bin; [ -d /var/jb ] && P=/var/jb/usr/local/bin; cat > \$P/encore-gaps; chmod 755 \$P/encore-gaps; \$P/encore-gaps ${2:-} 2>&1 | grep -v '^objc\['; rm -f \$P/encore-gaps" < "$work/t"
