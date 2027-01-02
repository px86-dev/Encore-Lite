# Encore-Lite

Run App Store apps that require up to iOS 27 on a jailbroken iPhone or iPad with iOS 15, iOS 16, or iOS 17.0 to 17.3.1. iOS 17.7 is experimental.

An app's binaries are rewritten so that the APIs iOS 16 lacks come from shared compatibility libraries. Drivers, the
keybag, media and network services stay iOS 16's own. Newer SwiftUI apps can use iOS 27's SwiftUI, relinked from the shared
cache as ordinary libraries.

There is a package for Sileo at <https://repo.px86.dev>. It adapts apps on the phone, right after the App Store installs them, and
covers apps that work with iOS 16's own SwiftUI. It comes for rootful, rootless and RootHide jailbreaks, for any chip.
It can also export an adapted app as an IPA that runs without the package, and install and adapt apps from decrypted IPA files.
See [docs/TWEAK.md](docs/TWEAK.md).

The same package is for iOS 17.0 to 17.3.1 with a rootless or RootHide jailbreak ([docs/IOS17.md](docs/IOS17.md)) and for iOS 15 with any
([docs/IOS15.md](docs/IOS15.md)).

This is a research project tested on two devices (iPhone X with iOS 16.7, iPhone 6s with iOS 15.8.8). You can [build the Lite compatibility library](#build-encoreapps16)
from a fresh checkout. Other workflows still require additional inputs.

Apps that require iOS 26 or 27 have Liquid Glass, and the bars and controls of iOS 27, on all of these ([docs/GLASS.md](docs/GLASS.md)).

## Going back to an app's original version

When a patch does not work well for an app, turn "App Store compatibility" off in "Settings", choose "Offload App" on that app (iOS removes
the app itself but keeps its documents and data), and download it again from the App Store: the phone then reports its own iOS, so the store
offers the last version for it. Apps that are patched already keep working; turn compatibility back on to patch new ones. See
[docs/TWEAK.md](docs/TWEAK.md).

## Limits

Apps that require iOS 26 or 27 have an encryption that these systems cannot open. The package decrypts them itself, on the phone and with the
account that is signed in to the App Store. Only some of them open: many count on parts of iOS 26 that the library does not have.

Known problems: menus with an app's own button style are not drawn in apps listed in `shims/modern/linked-on.txt`, Perplexity's
widget crashes, and widgets can exceed iOS 16's memory limit.

## How it works

1. `scripts/rewrite_installed.py` takes an app installed from the App Store, decrypts it on the phone, finds what iOS 16 lacks,
   points those imports at the compatibility library, signs it again and replaces the files after a backup.
   See [docs/REWRITE-IOS16.md](docs/REWRITE-IOS16.md).
2. `shims/` holds the libraries: `EncoreApps16` for apps on iOS 16's SwiftUI, `EncoreModern16` for apps on the ported one.
3. `tweak/` does step 1 on the phone itself, for apps on iOS 16's SwiftUI.
4. `scripts/modern/` relinks the iOS 27 SwiftUI family. [docs/modern](docs/modern) describes the parts it needs from UIKit,
   Foundation, the Swift runtime and the graphics stack.

[docs/RUNTIME.md](docs/RUNTIME.md) explains the individual fixes.

## Build EncoreApps16

The on-device Lite library builds from source, including the [original shims](shims/baseline).
You do not need a connected phone, precompiled objects from `local/takeover/base`, or an iOS 27 shared cache.

Use an Apple silicon Mac with Git, Apple command line tools (tested with Swift 6.4 and the macOS 27 SDK),
Python 3.10 or later with NumPy, and arm64 Opus headers and static library (`brew install opus`).
For a custom Opus install, set `ENCORE_OPUS_PREFIX` to the directory containing `include/` and `lib/libopus.a`.

Supply the main **iOS 16** dyld shared cache file from the OS cryptex or firmware, with its numbered subcaches
beside it. Use the iOS 16 baseline even if your test phone runs iOS 17. From the repository root run

```sh
python3 scripts/build_lite.py --cache /path/to/dyld_shared_cache_arm64
```

The first build fetches the Swift and swift-foundation sources from GitHub, generates missing iOS 16 linker
declarations, then compiles, signs and checks `build/mobile/EncoreApps16.dylib`. Existing declarations under
`build/sdk131/ios16_tbds` are reused. Use a fresh checkout when changing the cache version.
For subsequent source edits, run `python3 scripts/build_mobile.py`.

This command builds the library only. [Package assembly](docs/TWEAK.md#building-it) also needs the companion
libraries and helpers. Building the library does not enable iOS 17 host support.

## Inputs you have to supply

The full research and deployment workflows use additional inputs depending on the component.

- A jailbroken phone reachable over USB, and `local/takeover/phone`, a script that runs a command on it as root
  ([example](scripts/phone.example.sh)).
- The iOS 27 shared cache from an IPSW, in `local/ios27` or named by `ENCORE_IOS27_CACHE`.
- iOS 16 export lists (`scripts/build_ios16_tbds.py`). The legacy local and modern builds still use unpublished objects in `local/takeover/base`.
- `shims/modern/swift/SFSymbols/SymbolOrderData.swift`: the symbol order tables of iOS 27's SFSymbols, as the string constants
  `SymbolOrder.swift` reads. They are Apple's data and are not included.
- macOS with Apple's command line tools, `ldid`, `ipsw`, `libimobiledevice` and Python 3 with NumPy.

## License

[GPL-3.0](LICENSE). Some files come from other projects under their own terms: see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Not affiliated with Apple or any app developer. App names belong to their owners.
