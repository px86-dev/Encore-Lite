#!/bin/bash
# Read an iPhone restore image on macOS. Only generated declarations survive.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
mount="$work/system"
cleanup() {
    if [[ -d "$mount" ]]; then
        hdiutil detach "$mount" || return 1
    fi
    rm -rf "$work"
}
trap cleanup EXIT
case "${1:-19G71}" in
19G71)
build=19G71
component=OS
out=build/ios15/19G71/tbds
digest=f0fa6786f161cce1ae18388c2e54d8c8491d5c752a834dd32552bface50700f3
url='https://updates.cdn-apple.com/2022SummerFCS/fullrestores/012-41672/846D04AF-17E5-4EE5-97D5-143CF58C74DB/iPhone10,3,iPhone10,6_15.6_19G71_Restore.ipsw'
;;
17A860)
build=17A860
component=OS
out=build/ios13/17A860/tbds
digest=943678018156f358336eefb708ad0522c80f7634328db96fcb6f7f4a00c1e847
url='https://updates.cdn-apple.com/2019FallFCS/fullrestores/061-22597/37272F4C-E18B-11E9-9F72-B96496A9EC6E/iPhone_4.7_13.1.2_17A860_Restore.ipsw'
;;
20H19)
build=20H19
component=Cryptex1,SystemOS
out=build/sdk131/ios16_tbds
digest=2517062048f0f6a39ee583271e5f2f2cb5e4c40c7cb32bf2e92909e727bb984b
url='https://updates.cdn-apple.com/2023FallFCS/fullrestores/042-55954/2E3BA2A8-D348-4DBD-97D2-D06AE513AAC0/iPhone10,3,iPhone10,6_16.7_20H19_Restore.ipsw'
;;
*) echo "Expected 19G71, 20H19 or 17A860 (15.0: ipsw download ipsw --device iPhone8,1 --build 19A346 --dyld, then build_ios16_tbds.py --cache ... --out build/ios15/19A346/tbds)" >&2; exit 2 ;;
esac
curl --fail --location --retry 3 --silent --show-error "$url" -o "$work/os.ipsw"
echo "$digest  $work/os.ipsw" | shasum -a 256 -c -
python3 - "$work" "$build" "$component" <<'PY'
import pathlib, plistlib, shutil, sys, zipfile
work = pathlib.Path(sys.argv[1])
with zipfile.ZipFile(work / 'os.ipsw') as archive:
    manifest = plistlib.loads(archive.read('BuildManifest.plist'))
    paths = {i['Manifest'][sys.argv[3]]['Info']['Path'] for i in manifest['BuildIdentities']}
    if manifest['ProductBuildVersion'] != sys.argv[2] or len(paths) != 1:
        raise ValueError('Unexpected iPhone restore manifest')
    with archive.open(paths.pop()) as src, (work / 'root.dmg').open('wb') as dst:
        shutil.copyfileobj(src, dst, 1024 * 1024)
PY
rm "$work/os.ipsw"
hdiutil attach -readonly -nobrowse -mountpoint "$mount" "$work/root.dmg"
cache="$mount/System/Library/Caches/com.apple.dyld/dyld_shared_cache_arm64"
python3 scripts/build_ios16_tbds.py --cache "$cache" --out "$work/tbds"
for lib in UIKit Foundation SwiftUI libswiftCore.dylib; do
    test -s "$work/tbds/$lib.tbd"
    wc -c "$work/tbds/$lib.tbd"
done
mkdir -p "$out"
cp "$work/tbds/"*.tbd "$out/"
