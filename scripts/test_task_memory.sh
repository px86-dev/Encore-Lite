#!/bin/bash
# test_task_memory.sh SSH: tests/mobile/TaskMemory.swift on a phone with iOS 15. Every mode has to end with rc 0. The crash itself
# cannot be shown there: the library places the tasks, and since iOS 15.4 it does that right (modes 1 and 2 move only what the program asks for).
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
cat > "$work/set.c" <<'C'
#include <stdint.h>
extern int encoreTestMode, encoreTestFillers, encoreTestEnded;
void encoreTestSet(int mode) { encoreTestMode = mode; }
int64_t encoreTestCounts(void) { return (int64_t)encoreTestFillers << 32 | encoreTestEnded; }
C
for f in shims/older15/runtime/TaskMemory15.c "$work/set.c"; do clang -w -target arm64-apple-ios15.0 -isysroot "$sdk" -O2 -DENCORE_TEST_TASK_MEMORY -c "$f" -o "$work/$(basename "$f").o"; done
xcrun swiftc -O -sdk "$sdk" -target arm64-apple-ios15.0 -parse-as-library -suppress-warnings tests/mobile/TaskMemory.swift "$work"/*.o -o "$work/t"
ldid -S "$work/t"
"$1" 'P=/usr/local/bin; [ -d /var/jb ] && P=/var/jb/usr/local/bin; cat > $P/encore-tasks; chmod 755 $P/encore-tasks
for m in 0 1 2 3; do echo "-- mode $m"; $P/encore-tasks $m; echo "rc $?"; done; rm -f $P/encore-tasks' < "$work/t"
