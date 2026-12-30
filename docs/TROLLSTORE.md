# Encore-Lite TrollStore Edition

Offline pipeline that turns an already-decrypted IPA whose
`MinimumOSVersion` is above iOS 16 into an IPA with the EncoreApps16
compatibility libraries embedded in `Frameworks/e`, for installation with
TrollStore on iOS 16.6.1 (A12–A16). No jailbreak is used at patch or run
time. The Mach-O rewriting core is the existing `scripts/rewrite_app.py`.

> Status: verified end-to-end on iPhone 12 Pro / iOS 16.6.1: PasteNow 2.47
> (MinimumOSVersion 17.6) patched with this pipeline installs via TrollStore
> and launches. Apps that need tweak-injection hooks for Swift runtime
> repairs (Muse, Claude, VirPulse) still require a jailbreak; inline
> patching, GOT rebinding, dynamic-codesigning entitlements and static
> redirection were all tested and cannot cover those repairs without one.

## Requirements

- Apple Silicon Mac, Apple Command Line Tools, Python 3.10+ with NumPy.
- arm64 Opus headers/static library (`brew install opus`) to build
  EncoreApps16.
- The iOS 16 dyld shared cache (`dyld_shared_cache_arm64`) with its numbered
  subcaches beside it, from the OS cryptex or firmware.
  `scripts/trollstore/fetch_ios16_cache.sh` downloads the iPhone X
  iOS 16.7.16 IPSW from Apple (via blacktop's `ipsw` tool,
  `brew install blacktop/tap/ipsw`) and extracts the arm64 cache into
  `build/ios16-cache/`. Do not download system binaries from untrusted
  sources.
- An already-decrypted IPA. Encrypted (FairPlay, `cryptid != 0`) input is
  rejected; this tool does not decrypt.
- `codesign` (macOS) or `ldid` for ad-hoc signing, or `--signer none`:
  TrollStore re-signs on install and accepts unsigned output (verified
  with PasteNow on iOS 16.6.1).

## Build the compatibility libraries

```sh
sh scripts/trollstore/fetch_ios16_cache.sh   # once: cache into build/ios16-cache/
sh scripts/trollstore/mac_collect.sh         # build everything, pack a handoff
```

`mac_collect.sh` runs `scripts/build_lite.py` (producing
`build/mobile/EncoreApps16.dylib`), builds the symbol catalog and the
provided libraries, runs the pipeline tests, and packs the outputs with a
sha256 manifest into `trollstore-mac-handoff.tar.gz`. It fails rather than
packing an incomplete or stale set: EncoreApps16, `build/sdk/SDK16.tsv`
and the iOS 16 `.tbd` set are required. Building by hand also works:

```sh
python3 scripts/build_lite.py --cache /path/to/dyld_shared_cache_arm64
```

The patch step also needs the other provided libraries an app references
(libswiftObservation, libswiftSynchronization, libswift_errno/_stdio/_signal,
ImagePlayground, ContactProvider, and EncoreUIKit16) in one directory —
the same set the on-device package embeds. Assemble that directory (for
example `build/provided-libs/`) from the `mac_collect.sh` outputs and pass
it with `--libraries`. If a referenced provided library is missing,
patching fails with the file name instead of producing an IPA that cannot
launch; the one exception is EncoreUIKit16, which is embedded when
supplied and only warned about when absent.

Optionally build the GOT-rebinding hook library into the same directory:

```sh
sh scripts/trollstore/build_gothook.sh build/provided-libs
# produces build/provided-libs/libEncoreGOTHook.dylib
```

When `libEncoreGOTHook.dylib` is present in the `--libraries` directory,
patching embeds it in `Frameworks/e` and adds an `LC_LOAD_DYLIB` for it to
the embedded EncoreApps16, so its `MSHookFunction` is loaded before
Encore's constructors look it up via `dlsym(RTLD_DEFAULT)`. It rebinds
`__got`/`__la_symbol_ptr` slots in the app's own images (inline patching
of dyld-cache code is refused in a TrollStore process), which covers the
jailbreak-hiding hooks but not Swift-runtime-internal callers. When the
file is absent, no hook library is embedded.

Static symbol sources (at least one is required, both preferred):

- `build/sdk/SDK16.tsv` — provider-exact backport catalog
  (`scripts/build_sdk_catalog.py`).
- `build/sdk131/ios16_tbds/` — iOS 16 `.tbd` export lists
  (`scripts/build_ios16_tbds.py`), including `_cache_images.txt`.

Without either, patching refuses to guess which imports iOS 16 lacks;
`--allow-unknown` overrides that at your own risk.

## Commands

Analyze (structure, encryption, Mach-O inventory, static missing-API counts):

```sh
python3 -m scripts.trollstore.cli analyze --ipa ./Input.ipa \
    --compat-lib build/mobile/EncoreApps16.dylib
```

Detailed JSON report:

```sh
python3 -m scripts.trollstore.cli report --ipa ./Input.ipa \
    --output ./report.json --compat-lib build/mobile/EncoreApps16.dylib
```

Patch:

```sh
python3 -m scripts.trollstore.cli patch \
    --ipa ./Input.ipa --output ./Output.ipa \
    --libraries build/provided-libs --report ./patch-report.json
```

Options: `--target-ios 16.6.1` (default; the `MinimumOSVersion` written
into the output), `--signer auto|codesign|ldid|none`,
`--drop-unknown-extensions` (remove extensions whose point iOS 16 does not
know; otherwise they are kept with a warning and installd may refuse the
app), `--allow-skipped` (leave unrewritable Mach-O images as they are),
`--allow-unknown` (patch even without a catalog/.tbd symbol source),
`--report PATH` (write the patch report JSON). Symbol-source options,
accepted by `analyze`, `report` and `patch`: `--catalog PATH`
(SDK16.tsv, default `build/sdk/SDK16.tsv`), `--tbds DIR` (iOS 16 `.tbd`
directory, default `build/sdk131/ios16_tbds`), `--compat-lib PATH`
(EncoreApps16.dylib for export detection; default: the one in
`--libraries`), `--forced PATH` (forced.txt, default
`shims/mobile/forced.txt`).

Verify the output structurally:

```sh
python3 -m scripts.trollstore.cli verify --ipa ./Output.ipa
```

Exit codes: 0 success, 2 input/patch error, 3 verification failed. The input
IPA is never modified, and patching is idempotent: re-patching an output IPA
does not duplicate the compat load command.

## What patching does

1. Extracts and validates the IPA; rejects encrypted or non-arm64 Mach-O
   images with a named list instead of skipping them silently.
2. Classifies system imports statically: available on iOS 16, implemented by
   EncoreApps16, overlay-only, missing/unimplemented, unknown.
3. Rewrites every thin arm64 chained-fixup Mach-O (main executable,
   frameworks, extensions) with `scripts/rewrite_app.py`: missing imports
   that EncoreApps16 exports are redirected to it, unimplemented ones are
   weak-linked, `__DATA_CONST` is made writable for the runtime.
4. Relocates the provided libraries to `Frameworks/e` inside the app and
   points each binary at them with `@loader_path` (short `@rpath/e` form
   when the header would exceed the room iOS 16 accepts).
5. Removes `SC_Info`, the Watch app and stale `_CodeSignature` seals;
   lowers `MinimumOSVersion` to the target (original kept in
   `EncoreMinimumOSVersion`) for the app and its extensions.
6. Ad-hoc signs every Mach-O and nested bundle bottom-up with the app's own
   entitlements minus jailbreak-only keys. TrollStore re-signs on install.

## Known limitations

- Thin arm64 + `LC_DYLD_CHAINED_FIXUPS` only. FAT/arm64e and classic-fixup
  images that need rewriting fail the patch (reported by name).
- Weak-linked unimplemented APIs let the app launch but crash if actually
  called. Zero-returning stand-ins cover only stub-only functions from core
  frameworks.
- Without a jailbreak there are no function hooks; some apps that work with
  the package will still fail as exported/TrollStore apps.
- Static detection is only as good as the catalog/.tbd inputs; `unknown`
  imports are left pointing at the system library.
- Widgets can exceed iOS 16's extension memory limit; the widget-memory
  raise needs the jailbreak package.
- Install and launch are verified for PasteNow 2.47 on iPhone 12 Pro /
  iOS 16.6.1 (see Status above); other apps and other iOS 16 versions are
  not verified. If install or launch fails, keep the patch report JSON
  and the device crash log (dyld missing-symbol lines name the next shim
  to implement).

## Tests

```sh
python3 -m unittest discover -s tests/trollstore -v
```
