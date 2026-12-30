#!/bin/sh
# mac_collect.sh — one-command Mac handoff for Encore-Lite TrollStore Edition.
#
# Run on the Apple Silicon Mac, from the repo root:
#   sh scripts/trollstore/mac_collect.sh /path/to/dyld_shared_cache_arm64
#
# It checks the environment, builds EncoreApps16 (scripts/build_lite.py),
# runs the offline pipeline tests, then packs the build outputs, symbol
# sources, logs and a sha256 manifest into trollstore-mac-handoff.tar.gz
# so they can be sent back in one file. It never touches any IPA.
set -eu
cd "$(dirname "$0")/../.."

CACHE="${1:-build/ios16-cache/dyld_shared_cache_arm64}"
OUT="trollstore-mac-handoff"
LOG="$OUT/collect.log"
mkdir -p "$OUT"
: > "$LOG"
log() { echo "$*" | tee -a "$LOG"; }
fail() { log "FAIL: $*"; log "Handoff log kept at $LOG — send it back as-is."; exit 1; }

log "== environment =="
[ "$(uname -s)" = "Darwin" ] || fail "not macOS (uname=$(uname -s)); run this on the Apple Silicon Mac"
[ "$(uname -m)" = "arm64" ] || fail "not arm64 (uname -m=$(uname -m))"
sw_vers | tee -a "$LOG"
xcode-select -p >>"$LOG" 2>&1 || fail "Command Line Tools not found: xcode-select --install"
command -v python3 >/dev/null || fail "python3 not found"
python3 -c 'import numpy' 2>/dev/null || fail "NumPy missing: python3 -m pip install numpy"
if command -v brew >/dev/null; then
  brew list opus >/dev/null 2>&1 || fail "Opus missing: brew install opus"
else
  log "WARN: brew not found; build will fail if arm64 Opus is absent"
fi
[ -f "$CACHE" ] || fail "dyld cache not found at: $CACHE (pass its path as \$1)"
ls "$CACHE".* >/dev/null 2>&1 || log "WARN: no numbered subcaches beside $CACHE — build may fail"
log "cache: $CACHE"

log "== build EncoreApps16 =="
# Remove every output this script packages, so a failed or partial build
# can never ship stale artifacts from a previous run as if they were new.
rm -rf build/mobile build/sdk131/ios16_tbds build/observation \
       build/synchronization build/uikit build/image-playground \
       build/contacts build/swift-darwin build/swift-signal
rm -f build/sdk/SDK16.tsv
python3 scripts/build_lite.py --cache "$CACHE" >>"$LOG" 2>&1 \
  || fail "build_lite.py failed; see $LOG"
[ -f build/mobile/EncoreApps16.dylib ] || fail "build/mobile/EncoreApps16.dylib not produced"
file build/mobile/EncoreApps16.dylib | tee -a "$LOG"

log "== symbol catalog + provided libraries =="
# Required artifacts: without EncoreApps16 (checked above), the .tbd set or
# the catalog, the handoff is useless to the pipeline -- fail, don't warn.
ls build/sdk131/ios16_tbds/*.tbd >/dev/null 2>&1 \
  || fail "no iOS 16 .tbd files in build/sdk131/ios16_tbds (build_lite.py should produce them); see $LOG"
# build_lite.py does not produce these; the TrollStore pipeline needs them.
python3 scripts/build_sdk_catalog.py >>"$LOG" 2>&1 \
  || fail "build_sdk_catalog.py failed; see $LOG"
[ -s build/sdk/SDK16.tsv ] \
  || fail "build/sdk/SDK16.tsv missing or empty after build_sdk_catalog.py; see $LOG"
# build_ios16_tbds.py does not emit libSystem.B.dylib.tbd, but the
# Observation / swift-darwin / swift-signal links reference it. A minimal
# stub is enough: those links only need the install name present.
if [ ! -f build/sdk131/ios16_tbds/libSystem.B.dylib.tbd ]; then
  cat > build/sdk131/ios16_tbds/libSystem.B.dylib.tbd <<'TBDEOF'
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-ios ]
install-name: '/usr/lib/libSystem.B.dylib'
exports:
  - targets: [ arm64-ios ]
    symbols: [ _malloc, _free, _abort ]
...
TBDEOF
  log "wrote minimal libSystem.B.dylib.tbd stub"
fi
for extra in build_observation build_synchronization build_uikit \
             build_image_playground build_contact_provider; do
  python3 "scripts/$extra.py" >>"$LOG" 2>&1 \
    || log "WARN: $extra.py failed; see $LOG (continuing without it)"
done
bash shims/swift-darwin/build.sh "$PWD/build/sdk131/ios16_tbds" >>"$LOG" 2>&1 \
  || log "WARN: swift-darwin build failed; see $LOG (continuing without it)"
bash shims/swift-signal/build.sh "$PWD/build/sdk131/ios16_tbds" >>"$LOG" 2>&1 \
  || log "WARN: swift-signal build failed; see $LOG (continuing without it)"
# _cache_images.txt: every cache image path, from the .tbd install names.
python3 - <<'PYEOF' >>"$LOG" 2>&1 || fail "_cache_images.txt generation failed; see $LOG"
import pathlib, re
tbds = pathlib.Path('build/sdk131/ios16_tbds')
names = []
for p in tbds.glob('*.tbd'):
    m = re.search(r"install-name:\s*'([^']+)'", p.read_text(errors='ignore'))
    if m:
        names.append(m.group(1))
(tbds / '_cache_images.txt').write_text('\n'.join(sorted(names)) + '\n')
print(f'_cache_images.txt: {len(names)} images')
PYEOF
[ -s build/sdk131/ios16_tbds/_cache_images.txt ] \
  || fail "build/sdk131/ios16_tbds/_cache_images.txt missing or empty; see $LOG"

log "== offline pipeline tests =="
python3 -m unittest discover -s tests/trollstore >>"$LOG" 2>&1 \
  || fail "tests/trollstore failed; see $LOG"
log "tests: OK"

log "== pack handoff =="
rm -rf "$OUT/artifacts"; mkdir -p "$OUT/artifacts"
cp -R build/mobile "$OUT/artifacts/mobile"
cp build/sdk/SDK16.tsv "$OUT/artifacts/" \
  || fail "cannot pack build/sdk/SDK16.tsv"
cp -R build/sdk131/ios16_tbds "$OUT/artifacts/" \
  || fail "cannot pack build/sdk131/ios16_tbds"
for dir in observation synchronization uikit image-playground contacts \
           swift-darwin swift-signal; do
  [ -d "build/$dir" ] && cp -R "build/$dir" "$OUT/artifacts/" \
    || log "WARN: build/$dir missing"
done
git rev-parse HEAD > "$OUT/artifacts/commit.txt" 2>/dev/null || true
( cd "$OUT" && find artifacts -type f -exec shasum -a 256 {} + > manifest.sha256 )
tar -czf trollstore-mac-handoff.tar.gz "$OUT"
log "DONE: trollstore-mac-handoff.tar.gz ($(du -h trollstore-mac-handoff.tar.gz | cut -f1))"
log "Send that one file back; a real decrypted IPA can follow separately."
