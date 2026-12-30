# iOS 15

Encore Lite is one package. On iOS 15.0 to 15.8, with a rootful (`iphoneos-arm`), rootless (`iphoneos-arm64`) or RootHide (`iphoneos-arm64e`) jailbreak, it looks and works as on iOS 16 ([TWEAK.md](TWEAK.md)): apps that require up to iOS 27 are downloaded from the App Store, decrypted and patched as they arrive, and brought up to date with each new version. The phone picks its own part as it runs ([System.h](../tweak/System.h), [Capabilities.h](../tweak/Capabilities.h)):

| | iOS 15 | iOS 16 | iOS 17 |
|---|---|---|---|
| what is different | [ios15/system.h](../tweak/ios15/system.h) | [ios16/system.h](../tweak/ios16/system.h) | [ios17/system.h](../tweak/ios17/system.h) |
| what is packed | [ios15/parts.py](../tweak/ios15/parts.py) | [ios16/parts.py](../tweak/ios16/parts.py) | [ios17/parts.py](../tweak/ios17/parts.py) |
| library | one, `shims/` and [older15](../shims/older15) | one, `shims/` | one for each of 17.0 to 17.3: `shims/` and [ios17/compat](../tweak/ios17/compat) |

The hooks, the patcher and the control app are the same files for all of them. An app gets the library embedded on every jailbreak, also on a rootful one.

It needs ElleKit 1.2 or later, `ldid` and `launchctl`. AppSync Unified is recommended, not needed ([TWEAK.md](TWEAK.md)).

Not there on iOS 15: exporting an IPA, and the higher memory limit for widgets.

## Tested

On an iPhone 6s (A9) with iOS 15.8.8, palera1n rootless, signed in to the App Store with a free account:

- **App Store.** Antigravity, ChatGPT, Claude, Duolingo, Gemini, GitHub, Grok, NYTimes, OpenCode and YouTube were downloaded there. The ring stays at three quarters while the app is decrypted and patched, then fills, and the button reads OPEN. ChatGPT takes about 45 seconds.
- **iOS 26.** Antigravity, NYTimes and OpenCode are decrypted on the phone and open. The first such app takes about eight minutes on an A9, because the account is set up for it once; OpenCode, the second one, took nine seconds in all.
- **These open to their own screens** (nobody was signed in): Airbnb, Antigravity, bitchat, Brave, ChatGPT, Claude, Crunchyroll, DeepL, Dropbox, Duolingo, Gemini, GitHub, Grok, LINUX DO, Lumo, Microsoft Authenticator, NYTimes, OpenCode, Perplexity, Prime Video, Proton Authenticator, Drive, Mail, Pass and VPN, SoundCloud, Todoist, Uber and YouTube.
- **Widgets** of Todoist, SoundCloud, Lumo, Proton VPN and Crunchyroll appear in the gallery and draw.
- Halide and Wise do not open: Halide counts on more of iOS 18 than there are stand-ins for, and Wise has protection of its own against changed apps.

On an iPhone X with iOS 15.6 (19G71, RootHide), with the version this began as: Lightroom reaches its login, SoundCloud plays, AIDA64 and Amazon work, and `encore-patch restore` puts the original files back byte for byte.

iOS 15.0 was not tested on a phone. What the library, the hooks and the patcher take from the system was compared with the files of iOS 15.0 (19A346): all of it is there, except two functions of the Swift runtime that the library brings ([Unique.c](../shims/older15/runtime/Unique.c)). Rootful jailbreaks were not tested on iOS 15 either, nor was buying an app that the account never had: that asks for a fingerprint.

That an app opens does not say that all of it works. What is simpler than on iOS 16:

- Parts of frameworks that iOS 15 does not have at all are there so that an app starts, and do nothing: charts are empty, and App Intents, Live Activities and Shortcuts never run. They are written from Apple's interface files by [inert_module.py](../scripts/inert_module.py).
- Search tokens and suggestions are not shown, the context menu of a list for its chosen rows is missing, and shader effects do nothing.
- Lock Screen widgets do not exist ([WidgetFamily.c](../shims/older15/runtime/WidgetFamily.c)).

## What differs from iOS 16

- **Capability gates.** [Capabilities.h](../tweak/Capabilities.h) and [ios15/system.h](../tweak/ios15/system.h) enable everything but export and widget memory. All of iOS 15 uses one library, in the folder `15`.
- **Swift overlays and Foundation seam.** Many symbols that iOS 16 moved into `Foundation.framework`, `CoreData`, `CoreGraphics` and `CloudKit` still live in `/usr/lib/swift/libswift*.dylib` on iOS 15.6. [ios15_foundation.py](../scripts/ios15_foundation.py) routes those at link time, and the rewriter's `--prefer-host` mode routes moved symbols to the host's own overlays before `EncoreApps16` (avoiding recursion in `Array._bridgeToObjectiveC`, which [compat.c](../shims/runtime/compat.c) also resolves from `libswiftFoundation.dylib`).
- **iOS 16 runtime and Foundation backports.** [shims/older15](../shims/older15) supplies what iOS 16 added to the standard library and Foundation: `Swift.Duration`, `Clock` / `ContinuousClock`, `_StringProcessing` (`Regex`, from Apple's sources: [ios15_swift.py](../scripts/ios15_swift.py)), `Locale` component types (using `libicucore` for expansion and minimization), `LocalizedStringResource`, `URL` file-path and `DirectoryHint` APIs, `AttributedString` run boundaries and key defaults, `Duration` format styles, `WidgetFamily` accessory fallbacks, and the ARM64 `objc_retain_x*` / `objc_release_x*` / `objc_claimAutoreleasedReturnValue` register thunks ([ObjCRetainThunks.s](../shims/older15/runtime/ObjCRetainThunks.s)).
- **iOS 16+ SwiftUI shims.** [Ios16.swift](../shims/older15/missing/Ios16.swift), [Ios16Conditional.swift](../shims/older15/missing/Ios16Conditional.swift), [Ios15ToolbarBridge.swift](../shims/older15/missing/Ios15ToolbarBridge.swift), [Ios15OverlayPreference.swift](../shims/older15/missing/Ios15OverlayPreference.swift), [Ios15GeometryAction.swift](../shims/older15/missing/Ios15GeometryAction.swift) and [Ios15Presentation.swift](../shims/older15/missing/Ios15Presentation.swift) cover `NavigationStack` / `NavigationPath`, `NavigationSplitView`, `LabeledContent`, `ToolbarPlacement`, `_ConditionalContent: ToolbarContent` forwarding, `UIHostingController.sizingOptions`, `_OverlayPreferenceModifier`, `_GeometryActionModifier`, and presentation/toolbar view modifiers. [forced.txt](../shims/mobile/forced.txt) routes iOS 15.6's private four-parameter `NavigationStack` and `fullScreenCover(item:)` to the compat library.
- **SwiftUI of iOS 16.** [shims/older15/swiftui](../shims/older15/swiftui) has the layouts and grids, navigation, sheets with detents, text, shapes, windows for a value, editable lists and the other public parts, in a module that calls itself SwiftUI. Functions that Apple lets apps compile in have to return exactly Apple's type.
- **UIKit of iOS 16.** [shims/older15/uikit](../shims/older15/uikit) adds edit menus, sheet detents, paste controls, calendars and bar items as real methods and classes.
- **Swift metadata.** Compilers for newer systems leave out the caches that iOS 15's Swift runtime writes to; the patcher adds them (`encore_give_caches`), also in files that need nothing else.
- **Shaders** become Metal 2.4, the newest that iOS 15 compiles (3.0 on iOS 16: [metallib.cpp](../tweak/patcher/metallib.cpp)).
- **Texts.** iOS 15 cannot read `.loctable`: the patcher writes the older files next to it.
- **Companion libraries and probe safety.** [ios15/parts.py](../tweak/ios15/parts.py) packages `EncoreApps16.dylib` and the seven companion libraries (`libswiftObservation`, `libswiftSynchronization`, `libswift_errno`, `libswift_stdio`, `libswift_signal`, `ImagePlayground`, `ContactProvider`) under `/usr/lib/encore-lite/15/`, built for iOS 15.0 and later. `encore-patch probe` reads packaged libraries' exports directly from disk instead of calling `dlopen` on them, so re-exports of `EncoreApps16` cannot deadlock the patcher.
- **Class data on the A12 and later.** Xcode signs the pointer from an Objective-C class to its data in arm64e code, and iOS 15.0 crashes on it while it loads the library. From 0.6.0 to 0.6.2 SpringBoard and the App Store did, on every start (issues 187 and 190). [tweak/build.py](../tweak/build.py) turns it off, and `tweak/tests/packages.py` looks. None of the test phones has such a chip.
- **Device binaries built for iOS 15.0.** [tweak/build.py](../tweak/build.py) compiles the binaries and [build_decrypt_helper.sh](../scripts/build_decrypt_helper.sh) `--ios15` directly against the iPhoneOS SDK with deployment target 15.0 (rather than Catalyst), so ARC does not reference libobjc register thunks absent on iOS 15.
- **Resilient protocol requirements and hooks.** Protocol requirement descriptors added after iOS 15 are weak-linked to NULL ([macho.py](../scripts/macho.py)) or exported as absolute NULL ([AttributedStringKeyDescriptors.s](../shims/older15/foundation/AttributedStringKeyDescriptors.s)) so iOS 15's Swift runtime skips them. Extended-existential runtime entry points in [lookup.cpp](../scripts/modern/swiftrt/proto/lookup.cpp) are resolved with `dlsym`. [ElleKit.h](../shims/common/ElleKit.h) checks that `MSHookFunction` lies in an executable Mach-O segment before calling it.

## Building it

Independent checks run from the repository root with Python 3, NumPy and Clang (no Apple SDK needed):

```
clang -Wall -Werror tests/uikit/Eligibility.c -o /tmp/eligibility && /tmp/eligibility
python3 tests/ios15_baseline.py
python3 tests/ios15_cache.py
python3 tests/ios15_selectors.py
python3 tests/ios15_foundation.py
python3 scripts/build_mobile.py --check-inputs
```

On an Apple silicon Mac with Xcode, `ldid`, `ipsw`, Homebrew Opus (`brew install opus`) and Python 3 with NumPy:

```
bash scripts/ios15_baseline.sh 19G71                         extract iOS 15.6 declarations into build/ios15/19G71/tbds
ipsw download ipsw --device iPhone8,1 --build 19A346 --dyld  the cache of iOS 15.0, for the next line
python3 scripts/build_ios16_tbds.py --cache CACHE --out build/ios15/19A346/tbds
bash scripts/ios15_baseline.sh 20H19                         extract iOS 16.7 declarations used to link the library
python3 scripts/build_lite.py --ios15 --prepared             build build/ios15/19G71/compat/EncoreApps16.dylib (min OS 15.0)
python3 scripts/build_observation.py --ios15                 companion libraries (same --ios15 flag for synchronization,
python3 scripts/build_synchronization.py --ios15               image_playground, contact_provider, and the swift-darwin /
python3 scripts/build_image_playground.py --ios15              swift-signal build.sh scripts)
python3 scripts/build_contact_provider.py --ios15
bash shims/swift-darwin/build.sh build/ios15/19G71/tbds 15.0 build/ios15/19G71/swift-darwin
bash shims/swift-signal/build.sh build/ios15/19G71/tbds 15.0 build/ios15/19G71/swift-signal
python3 scripts/check_lite_ios15.py                          both ends of iOS 15 have what the libraries need
bash scripts/build_decrypt_helper.sh --ios15                 build build/ios15/19G71/decrypt/ipadecrypt-helper-arm64
```

Then assemble the package and run the Mac-side checks:

```
python3 tweak/build.py                                       unified packages (also needs the iOS 16 and 17 inputs)
python3 scripts/build_ios15_test_package.py                  RootHide test package for iOS 15 alone, without iOS 16/17 inputs
python3 tweak/tests/processor.py                             instructions of newer processors and what takes their place
python3 tweak/tests/system15.py                              host selection and capability gates
python3 tweak/tests/fixture_waiting.py                       launch gating
python3 tweak/tests/firmware.py                              package dependencies and preinst/postinst/postrm scripts
python3 tweak/tests/state.py                                 patcher state and isolation cases
```

Device test apps can be built separately when debugging on a phone: `scripts/build_loader_probe.py` (`EncoreLoaderProbe.ipa`), `scripts/build_compat_fixture.py` (`EncoreCompatFixture.ipa`), `scripts/build_patched_fixture.py` (offline-patched fixture via `scripts/patch_app_ios15.py`), and `scripts/build_fixture_lifecycle.py` (install/update/rollback guards).
