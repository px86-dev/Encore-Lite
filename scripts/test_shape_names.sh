#!/bin/bash
# test_shape_names.sh [PROGRAM ...]: does iOS 15's library find where the protocols end in the name of a type like `any P<T>`? On the Mac; Swift's demangler
# judges what is cut out. Without programs of apps: a few names from Spotify, ChatGPT and Claude.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
{ printf '#include <stdio.h>\n#include <string.h>\n'; sed -n '/^static int enc_is_lower/,/^\/\/ `any Clock<Duration>.Type`/p' shims/runtime/compat.c
  printf 'int main(void) { static char t[4096]; while (fgets(t, sizeof t, stdin)) { t[strcspn(t, "\\n")] = 0; printf("$s%%.*s\\n", (int)enc_shape_prefix(t), t); } }\n'; } > "$work/t.c"
clang -w "$work/t.c" -o "$work/t"
if [ $# -gt 0 ]; then strings -a "$@" | grep -E '^[0-9sSyA].*(PRts|Rtz)_?X[Plc]$' | sort -u > "$work/names"; else cat > "$work/names" <<'N'
12Element_Core0A12Identifiable_0A6_UIKit05_BaseA0px5PropsAcDPRts_XP
12Element_Core0A12Identifiable_0A6_UIKit0A023ListContent_ResourceKit0G9Declaringpx5PropsAC05_BaseA0PRts_XP
27Kodiak_DataLoaderElementKit0bD0_px5Props0D6_UIKit05_BaseD0PRts_XP
16ClaudeMoneyEntry0B10WindowPort_px8Features0A8NavStack011ChatHostingD0PRts_XP
s5Clock_px8DurationSTRts_XP
N
fi
"$work/t" < "$work/names" | xcrun swift-demangle -compact > "$work/found"
echo "$(wc -l < "$work/found" | tr -d ' ') names"; if grep '^\$s' "$work/found"; then echo "FAIL: not the name of a type"; exit 1; fi; echo ok
