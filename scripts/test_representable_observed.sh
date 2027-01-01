#!/bin/bash
# test_representable_observed.sh PHONE_HELPER [EncoreApps16.dylib]: how often a model read by a UIKit representable refreshes (iOS 16, or iOS 15 with its library).
# PHONE_HELPER runs its argument as a root command on the phone.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
phone=$1 lib=${2:-$root/build/mobile/EncoreApps16.dylib}
forced=("$root/shims/mobile/forced.txt")
[[ $lib != *ios15* ]] || forced+=("$root/shims/older15/forced.txt")
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
swift=(xcrun --sdk iphoneos swiftc -target arm64-apple-ios15.0 -parse-as-library -O -Xfrontend -disable-availability-checking -Xfrontend -disable-concrete-type-metadata-mangled-name-accessors)
"${swift[@]}" -emit-object "$root/tests/mobile/RepresentableObserved.swift" -module-name Client -o "$work/client.o"
nm -ju "$work/client.o" | sort -u > "$work/imports"
# What an adapted app takes from the library: Observation, and the names of forced.txt.
{ grep -E '^_\$s11Observation' "$work/imports"; cat "${forced[@]}" | sort -u | comm -12 - "$work/imports"
  # and what the system does not have, such as sizeThatFits on iOS 15 (without it the client calls address 0)
  nm -gjU "$lib" | sort -u | comm -12 - "$work/imports" | grep -E 'RepresentableP.*(12sizeThatFits|14_layoutOptions)' || true; } | sort -u > "$work/names"
grep -q UIViewControllerRepresentablePAAE9_makeView "$work/names" || { echo "The client does not use the representable's entry"; exit 1; }
printf -- "--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\ninstall-name: '@loader_path/EncoreApps16.dylib'\nexports:\n  - targets: [ arm64-ios ]\n    symbols: [ %s ]\n...\n" "$(paste -sd, - < "$work/names" | sed 's/,/, /g')" > "$work/lib.tbd"
"${swift[@]}" "$work/client.o" "$work/lib.tbd" -o "$work/client"
cp "$lib" "$work/EncoreApps16.dylib"
if command -v ldid > /dev/null; then ldid -S "$work/client" "$work/EncoreApps16.dylib"; else codesign -fs - "$work/client" "$work/EncoreApps16.dylib"; fi
dest=$("$phone" 'd=/var/jb/usr/local/bin; [ -d $d ] || d=/usr/local/bin; mktemp -d $d/encore-observed.XXXXXXXX')
case $dest in /usr/local/bin/encore-observed.???????? | /var/jb/usr/local/bin/encore-observed.????????) ;; *) echo "Invalid device path"; exit 1 ;; esac
COPYFILE_DISABLE=1 tar cf - --no-xattrs -C "$work" client EncoreApps16.dylib | "$phone" "cd '$dest' && tar xf - 2>/dev/null; L=/private/var/tmp/encore-log-observation; rm -f /private/var/tmp/encore-observation.txt; touch \$L; ./client > out 2>&1; r=\$?; rm -f \$L; cp /private/var/tmp/encore-observation.txt /private/var/tmp/observed-last.txt 2>/dev/null; rm -f /private/var/tmp/encore-observation.txt; grep -v '^objc' out; cd /; rm -rf '$dest'; exit \$r"
