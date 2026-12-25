#!/bin/bash
# tests/mobile/HealthTypes.m on the phone, with the installed EncoreApps16. With --without: what iOS 16 does by itself.
set -euo pipefail
cd "$(dirname "$0")/.."
T=${ENCORE_IOS16_TBDS:-build/sdk131/ios16_tbds}
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
clang -target arm64-apple-ios16.0 -isysroot "$(xcrun --show-sdk-path)" -Wno-incompatible-sysroot -Wno-undeclared-selector -fobjc-arc -c tests/mobile/HealthTypes.m -o "$work/t.o"
xcrun ld -arch arm64 -platform_version ios 16.0 16.0 -o "$work/t" "$work/t.o" "$T"/{Foundation,CoreFoundation,libobjc.A.dylib,libSystem.B.dylib}.tbd 2>/dev/null
ldid -S "$work/t"
library=/usr/lib/EncoreApps16.dylib; [ "${1:-}" = --without ] && library=
local/takeover/phone "cat > /usr/local/bin/encore-health && chmod 755 /usr/local/bin/encore-health; /usr/local/bin/encore-health $library 2>&1 | grep -v '^objc\['; r=\${pipestatus[1]}; rm -f /usr/local/bin/encore-health; exit \$r" < "$work/t"
