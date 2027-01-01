#!/bin/bash
# test_coding_keys.sh SSH: tests/mobile/CodingKeyTypes.swift on a phone, first as iOS 15.0 to 15.3 are, then with CodingKeys15.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
clang -target arm64-apple-ios15.0 -isysroot "$sdk" -O1 -DENCORE_TEST_CODING_KEYS -c shims/older15/runtime/CodingKeys15.c -o "$work/c.o"
xcrun swiftc -sdk "$sdk" -target arm64-apple-ios15.0 -parse-as-library -suppress-warnings -Xfrontend -disable-availability-checking -enable-experimental-feature ModuleSelector \
    -module-name EncoreCodingKeys15 -Xfrontend -module-abi-name -Xfrontend Swift shims/older15/runtime/CodingKeys15.swift tests/mobile/CodingKeyTypes.swift "$work/c.o" -o "$work/t"
ldid -S "$work/t"
"$1" 'P=/usr/local/bin; [ -d /var/jb ] && P=/var/jb/usr/local/bin; cat > $P/encore-keys; chmod 755 $P/encore-keys
echo "-- as iOS 15.0"; touch /private/var/tmp/encore-no-hooks; $P/encore-keys; rm -f /private/var/tmp/encore-no-hooks
echo "-- with CodingKeys15"; $P/encore-keys; r=$?; rm -f $P/encore-keys; exit $r' < "$work/t"
