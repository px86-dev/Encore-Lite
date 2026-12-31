#!/bin/bash
# Build the Encore Lite control app bundle.
# Normal output (iOS 15): build/app/EncoreLite.app
# Isolated experimental iOS 13 output: build/ios13/17A860/app/EncoreLite.app
set -euo pipefail
cd "$(dirname "$0")/../.."
HERE=tweak/app
MODE=normal
if [[ "${1:-}" == "--ios13" ]]; then
  MODE=ios13
elif [[ $# -gt 0 ]]; then
  echo "usage: $0 [--ios13]" >&2
  exit 2
fi

if [[ "$MODE" == ios13 ]]; then
  OUT=build/ios13/17A860/app
  TARGET=arm64-apple-ios13.1
  PLIST_MIN=13.1
  MINIMUM=0x0d0100
  DEFINE=-DENCORE_EXPERIMENTAL_IOS13=1
  FIXUPS=-Wl,-no_fixup_chains
  UNIFORM="-weak_framework UniformTypeIdentifiers"
else
  OUT=build/app
  TARGET=arm64-apple-ios15.0
  PLIST_MIN=15.0
  MINIMUM=0x0f0000
  DEFINE=
  FIXUPS=
  UNIFORM="-framework UniformTypeIdentifiers"
fi
APP="$OUT/EncoreLite.app"
# Nothing in it needs more than its target: with the SDK of iOS, like the hooks (device() in tweak/build.py).
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
rm -rf "$APP"; mkdir -p "$APP"

SOURCES=("$HERE/EncoreLite.m" "$HERE/DecryptDay.m" "$HERE/Install.m")
if [[ "$MODE" == ios13 ]]; then
  for extra in shims/older13/uikit/*.m; do
    if [[ -f "$extra" ]]; then SOURCES+=("$extra"); fi
  done
fi

clang -target "$TARGET" -isysroot "$SDK" -mcpu=apple-a9 -fobjc-arc -O2 -Wall \
  -Werror=unguarded-availability $DEFINE $FIXUPS \
  -framework UIKit -framework Foundation -framework CoreGraphics -framework UserNotifications -framework WebKit $UNIFORM -lz \
  "${SOURCES[@]}" -o "$APP/EncoreLite"
python3 -I -c "import sys; from pathlib import Path; sys.path.insert(0,'scripts'); from apple_platform import target_platform; target_platform(Path('$APP/EncoreLite'), device=True, minimum=$MINIMUM)"

cp "$HERE/Info.plist" "$APP/Info.plist"
if [[ "$MODE" == ios13 ]]; then
  plutil -replace MinimumOSVersion -string "$PLIST_MIN" "$APP/Info.plist"
  # iOS 13 ignores UILaunchScreen; without a launch storyboard it runs apps letterboxed.
  plutil -remove UILaunchScreen "$APP/Info.plist" 2>/dev/null || true
  plutil -insert UILaunchStoryboardName -string LaunchScreen "$APP/Info.plist"
  xcrun ibtool --compile "$APP/LaunchScreen.storyboardc" "$HERE/LaunchScreen.storyboard"
  # The app uses the legacy AppDelegate window on iOS 13, not scenes.
  plutil -remove UIApplicationSceneManifest "$APP/Info.plist" 2>/dev/null || true
fi
for table in "$HERE"/*.lproj/Localizable.strings; do
  lang=$(basename "$(dirname "$table")")
  mkdir -p "$APP/$lang"
  plutil -convert binary1 -o "$APP/$lang/Localizable.strings" "$table"
done
for f in AppIcon60x60@2x AppIcon60x60@3x mark@2x mark@3x; do cp "$HERE/icons/$f.png" "$APP/$f.png"; done

# The same name as in Info.plist: iOS gives the process the folder of this one, and puts files that are opened with the app in the folder of that one.
ID=$(plutil -extract CFBundleIdentifier raw "$HERE/Info.plist")
ldid -Cadhoc "-I$ID" -S"$HERE/entitlements.plist" "$APP/EncoreLite" 2>/dev/null \
  || ldid "-I$ID" -S"$HERE/entitlements.plist" "$APP/EncoreLite"
echo "built $APP"
ls -la "$APP"
