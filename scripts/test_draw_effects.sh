#!/bin/bash
# Exercise the iOS 26 drawing effects with the Mac SDK's client ABI and our Symbols implementation.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
swift=(xcrun swiftc -parse-as-library -O -whole-module-optimization -Xfrontend -disable-autolink-frameworks)
"${swift[@]}" -module-name Symbols -enable-library-evolution -emit-object "$root/shims/missing/frameworks/Symbols.swift" -o symbols.o
"${swift[@]}" -Xfrontend -disable-availability-checking -emit-object "$root/tests/mobile/DrawEffects.swift" -o client.o
# Include every drawing entry point used by apps, even if the SDK inlines a call in the test.
export LC_ALL=C
grep -E 'Draw(On|Off)SymbolEffectV' "$root/shims/missing/wanted.txt" | sort -u > wanted
xcrun nm -gjU symbols.o | sort -u > exported
comm -23 wanted exported > missing
if [[ -s missing ]]; then
    cat missing >&2
    exit 1
fi
xcrun swiftc client.o symbols.o -o client
otool -L client > libraries
if grep -Fq 'Symbols.framework' libraries; then
    echo 'Unexpected link to the system Symbols framework' >&2
    exit 1
fi
./client
