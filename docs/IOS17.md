# iOS 17

Encore Lite is one package. On iOS 17.0 to 17.3.1, with a rootless (`iphoneos-arm64`) or RootHide (`iphoneos-arm64e`) jailbreak, it looks and
works as on iOS 16 ([TWEAK.md](TWEAK.md)): apps that require up to iOS 18 are patched as they arrive and brought up to date with each new
version. Inside there are two halves, and the phone picks its own as it runs ([System.h](../tweak/System.h)):

| | iOS 16 | iOS 17 |
|---|---|---|
| what is different | [ios16/system.h](../tweak/ios16/system.h) | [ios17/system.h](../tweak/ios17/system.h) |
| what is packed | [ios16/parts.py](../tweak/ios16/parts.py) | [ios17/parts.py](../tweak/ios17/parts.py) |
| library | one, `shims/` | one for each of 17.0, 17.1, 17.2 and 17.3: `shims/` and [ios17/compat](../tweak/ios17/compat) |

The hooks, the patcher and the control app are the same files for both. The rootful package has no half for iOS 17 and refuses to install there.

It needs ElleKit 1.2 or later, ldid and launchctl. AppSync Unified is recommended, not needed ([TWEAK.md](TWEAK.md)).
It takes the place of `dev.px86.encore-lite17`, the package there was for iOS 17 alone.

## Tested

With 0.5.0, the package described here, on a virtual iPhone 15 with iOS 17.3 (RootHide):

- Apps are patched by themselves after an install through `installd`, and all of them again after an update of the package. The control app
  reinstalls, restores, patches and exports; "Is Not Ready Yet" comes up and goes away; it all survives a restart. Removing the package gave five
  apps back their 8888 files byte for byte.
- These open and stay open: Brave, Buffer, ChatGPT, Claude, Dropbox, Gemini, Grok Bot, Halide, Lumo, Perplexity, SoundCloud, Uber, Waypoint and
  Yours. Without the patch Claude, Dropbox and SoundCloud end at launch (`libswiftSynchronization.dylib` is missing). Nobody was signed in.
- Of 19 open source apps that require iOS 26 or 27, SoundOne, Tsumigeya and Magpie Remote open. The others count on Liquid Glass and other parts of
  iOS 26, which the library for iOS 16 does not have either. Since 0.5.6 the one for iOS 17 has the most used of them: see "Apps from an IPA file" in
  [TWEAK.md](TWEAK.md). Those apps were not tried again with it.
- An exported Claude opens after it was signed again.
- "Previous Versions" notes an update, an app that needs no patch is listed as such, and widgets get 100 MB instead of 30.
- The virtual iPhone does not tell launchd of changed folders. A script did that part; the job itself is the one that phones run.

Two versions of it were made at the same time and then merged. The other one ran on phones, with the same patcher and nearly the same libraries, as did
the separate package before them:

| System | Device | |
|---|---|---|
| iOS 17.0 | iPhone 12 mini, Dopamine | the other 0.5.0 patched 21 apps by itself; ACS Pro, ChatGPT, Chrome, Claude, Dropbox, eBay, FlashScore, Gemini, Gmail, Google Calendar, Google Meet, Google Translate, Jira, Life Time, LinkedIn, Mastodon, Muse, Perplexity and Slack open |
| iOS 17.1.1 | iPhone 15 Pro, Dopamine | 0.4.11 installs and patches ChatGPT, Claude, FlashScore, Google Calendar, Grok, Mastodon, Muse, Perplexity and Shazam; what 0.4.11 fixes was tested on 17.0 only |
| iOS 17.2.1 | iPhone 15 Pro Max, RootHide | Claude opens with 0.4.12; nothing else was reported |

0.5.0 also runs on an iPhone X with iOS 16.7. Not tested with it: any real iPhone with iOS 17, decrypting what the App Store delivers (a virtual iPhone cannot), decrypt.day downloads, TestFlight, and the
App Store's pages without their "Requires iOS" banner. The last three ran on iOS 16 only so far.

That an app opens does not say that all of it works. Known problems: Airalo ends itself in its payment library, PayPal in its own security code, ChatGPT's widget exceeds
the memory limit, Buffer's widget ends in SwiftUI, and features that need a whole framework of iOS 18, such as Vision's new requests, are not there.

## What differs from iOS 16

- **Crash reporters are refused from 17.2 on.** Since iOS 17.2 the kernel can end an app whose crash reporter asks for its exceptions the usual
  way; Claude was gone at launch. `compat/ExceptionPorts17.c` does nothing for such a request and says it worked, only in the libraries for 17.2 and 17.3.
  An error made Microsoft Teams give back ports it never had, which ends an app too.
- **A library for each system.** 17.0, 17.1, 17.2 and 17.3 each have their own `EncoreApps16.dylib` (the name the shims look for). iOS 17
  already has much of what iOS 16 lacks, such as Observation and SwiftData, and a type that exists twice breaks apps, so a library
  never has a type its system has.
- **Swift's hook sections are renamed.** An app can bring its own conformance lookups in a section named after the Swift runtime,
  `__swift60_hooks` or later. iOS 17's runtime reads `__swift59_hooks`, so the patcher gives the section that name (Claude).
- **Names with a pack of conformances are rewritten.** iOS 17's Swift cannot read `HX` in a mangled type name.
  [PackNames17.cpp](../tweak/ios17/compat/PackNames17.cpp) finds where the list starts, and `compat.c` writes it the older way.
- **Names are read without a hook too.** RootHide does not load ElleKit into apps by itself. `enc_set_override` in `compat.c` then puts our reader into a place
  Swift has for that, but in iOS 17.1 for the A12 and later the instructions it looks for have another one between them, and it gave up: Duolingo ended in
  `swift_getKeyPath` (iPhone 15 Pro, 17.1.1). And iOS 17 has `swift_getTypeByMangledNameInContext2`, which iOS 16 lacks, so apps got the system's, which cannot
  read the newer names: Muse's widget. Both are in the list of what is replaced.
- **Files arrive late.** launchd only tells of new folders, not of what lands in one later, so the patcher waits for an app that is still arriving, up to
  15 minutes. One whose Info.plist asks for a newer iOS than its program does is listed too, as one that needs no patch.
- **An update starts from the App Store's files.** A patched app no longer says which names nothing had. The next version of the library may have them.
- **`CameraCaptureIntent` is there without its `AppContext`,** which iOS 18 added. [AssociatedWitness17.c](../tweak/ios17/compat/AssociatedWitness17.c) finds
  the type in the app's own conformance (Halide).
- **Parameter packs work.** Exported apps call Swift's own functions for them, and those for iOS 16 the library's.
- **UIKit gives up earlier on icon names it does not list**, before it asks the catalog, so `SymbolNames.m` also answers in `_UIAssetManager`.
- **Not every fix for iOS 16 belongs here.** `SymbolTransforms.m` must stay out: iOS 17 applies the transform itself, and icons come out moved
  or blank with it. `OpusAudio.m`, `SceneIdentifier.m`, `DataSourceInvalidation.m`, `WeakReferences.c` and `missing/runtime/ClassNames.cpp`
  repair what iOS 17.0 does right by itself.

## Building it

On an Apple silicon Mac with Apple's command line tools, `ldid`, `ipsw` and Python 3 with NumPy, as for iOS 16. Xcode is not needed:

```
scripts/modern/swiftrt/fetch_sources.sh                          Swift's sources, for RangeSet
ipsw extract --dyld --dyld-arch arm64e --remote <url of .ipsw>   the shared cache of iOS 17.0, 17.1, 17.2, 17.3 and 18.6
python3 tweak/ios17/reference.py 17.0 <folder of the cache>      once for each of them: what that system exports
python3 tweak/ios17/build_compat.py 17.0                         once for each of 17.0 to 17.3: its library
python3 tweak/build.py                                           the packages, with both halves
python3 tweak/tests/system17.py                                  what patched and exported apps take from the library is in it
```

The command line tools have no SDK of iOS. [mac_sdk.py](../tweak/ios17/mac_sdk.py) compiles against the Mac's, for Catalyst, marks the result as iOS and links it with
what `reference.py` read from the systems. `sdk-names.txt` has the few names that only the SDK of iOS lists. `reference.py` keeps what it reads, so a cache can be
deleted afterwards.

`build_compat.py` compiles the shims this repository has for iOS 16 together with [tweak/ios17/compat](../tweak/ios17/compat), and exports
what the SDK or iOS 18.6 has and the system lacks. `salvage.py` and `without_dups.py` leave out declarations the system has.

## Finding what is missing

```
encore-patch needs > needs.tsv                      on the phone: every name the installed apps for a newer iOS count on
python3 tweak/ios17/needs.py needs.tsv 17.0 17.1    those that neither the system nor the library has, most wanted first
python3 tweak/ios17/coverage.py 17.0                how much of shims/missing/wanted.txt is covered
```
