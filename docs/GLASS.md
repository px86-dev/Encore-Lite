# Liquid Glass, painted by an engine

An app for iOS 26 draws its panels with `UIGlassEffect` inside a `UIVisualEffectView`, and asks for buttons with
`UIButton.Configuration.glass()` and its three siblings. iOS 16 has neither class nor function, so such an app either ends at launch or
shows an empty panel. Until now Encore answered with the closest look iOS 16 has: a grey capsule for the buttons (`UIKitMore.swift`), and
nothing where a panel asked for glass.

This fork adds a third answer: the name is stood in, and the glass is painted by a glass engine that is installed on the phone.

## What an app is given

| The app asks for | Encore answers with |
| --- | --- |
| `[[UIGlassEffect alloc] init]`, `+effectWithStyle:` | a class of that name, a `UIVisualEffect` that carries the style, the tint and `isInteractive` |
| `UIGlassContainerEffect` | a class of that name (nothing to compose on iOS 16: each panel gets its own glass) |
| a `UIVisualEffectView` with one of them | the engine's view in the same place: `LGGlassView` (LiquidGlass) or `LGLiveBackdropView` (LiquidAss) |
| `UIButton.Configuration.glass()` | still the capsule Encore draws: a configuration cannot hold a view, so glass under a button is not done yet |
| `#available(iOS 26, *)`, `NSProcessInfo` | the iOS chosen in the settings, or the real one |

The engine's view is not added to the `UIVisualEffectView`: UIKit raises `NSInternalInconsistencyException` for any subview of one. It goes
into that view's superview, right below it, and follows its frame, corner radius, and `autoresizingMask` (`ELHost`, `ELUpdate` in
`glass/GlassEngine.m`). The same rule was checked on an iPhone X with iOS 16.7.16, where a direct `addSubview:` crashed the
app (a `.ips` of `-[UIVisualEffectView _addSubview:positioned:relativeTo:]`).

## The choice, and where it lives

The control app writes one file, `/private/var/tmp/encore-choices/glass.plist`:

```
Engine   auto | liquidglass | liquidass | off
Version  auto | 26.0 | …
```

`encore-patch` copies both into each patched app's `Info.plist` as `EncoreGlassEngine` and `EncoreReportedVersion` (the same place and the
same way as `EncoreMinimumOSVersion`), and `EncoreGlass16.dylib` reads them when the app starts. Nothing is read across a sandbox, and
an app needs nothing but its own bundle to decide.

* **Written with every patch**, so an app patched before the choice was made follows it after its next patch.
* **Written alone by the `glass` request**: changing the setting asks each app that is patched already to rewrite those two keys, without
  decrypting or rewriting anything else. An app that is open keeps the glass it started with.
* **No key, no feature.** An app patched by a version without this fork has neither key, and nothing here runs.

`auto` takes the engine that is there: `LGGlassView` first (LiquidGlass, `com.nya.liquidglass`), then `LGLiveBackdropView` (LiquidAss). A
compat layer that puts LiquidAss's class name on top of `LGGlassView` is taken as LiquidAss, because it answers LiquidAss's own calls.

## The version an app is told

`Version` is not the App Store's gate: `MinimumOSVersion` is still lowered to the phone's iOS so that the app installs and opens
(`lowerMinimum`). It is what the app is told **at run time**:

* `-[NSProcessInfo operatingSystemVersion]` and `-[NSProcessInfo isOperatingSystemAtLeastVersion:]`
* `_availability_version_check`, the dyld function `#available(iOS 26, *)` compiles to, through a `__DATA,__interpose` entry

So an app that checks `#available(iOS 26, *)` before drawing glass takes that path, asks for `UIGlassEffect`, and gets the engine's glass
instead of an empty panel. `auto` leaves all of it alone.

This is the most delicate part of the fork. Interposing a dyld function is a guess about a private ABI (`{platform, version}` pairs, iOS
packed as `major << 16 | minor << 8 | patch`), and a wrong one can end an app at launch. It only runs when `EncoreReportedVersion` is set;
`auto` disables it, and the two `NSProcessInfo` answers keep working without it.

## Limits, said plainly

* **Panels only.** Buttons still get Encore's capsule. Glass under a button needs a view behind a `UIButton`, which is the next step.
* **An engine has to be installed.** `EncoreGlass16` is a tweak, so it is in every app; it finds `LGGlassView` or `LGLiveBackdropView`
  only if LiquidGlass (or LiquidAss) is itself loaded into that app, which that engine's own filter decides. With no engine found, nothing
  is painted and the app keeps the empty panel it had (iOS 16 has no blur to fall back to for a `UIGlassEffect`).
* **40 panels per app** (`kMaxGlass`); lists of glass would take the GPU down with them.
* **One style, two looks.** `regular` and `clear` are told apart; the tint is applied as a thin overlay, not as the engine's own material.
* **iOS 26 itself is left alone**: both classes are registered only when the system does not have them.

## Building

Only the files this fork adds or changes:

```
glass/GlassEngine.m                      the stand-in itself (com.lgyz.encoreglass, EncoreGlass16.dylib)
glass/{Makefile,control,EncoreGlass16.plist}   its own Theos tweak, installed into every app
tweak/GlassChoice.h                      the two names, shared by the app and encore-patch
tweak/patcher/main.mm                    writeGlassKeys, lowerMinimum, the `glass` request
tweak/app/EncoreLite.m                   the two rows in Settings
tweak/app/{en,zh-Hans}.lproj             their texts
```

`glass/` builds on its own, with any iPhoneOS SDK and Theos, and no dyld shared cache (`cd glass && make package FINALPACKAGE=1`); see
"Where the code lives" above for why it is not part of `EncoreUIKit16`. The package is built the way upstream builds it (macOS, Xcode 26,
`tweak/package`), and `tweak/app` compiles against the choice in `tweak/GlassChoice.h` unchanged.

## Checking it on the phone

1. Install the package, patch an app with iOS 26 panels (Midori, 6uo, or an Office app: all three ask for iOS 26.0 in the cn store).
2. Settings → Liquid Glass → Engine: **Automatic**. The app's `Info.plist` gets `EncoreGlassEngine = auto` after its patch.
3. Open the app. A panel that was empty is now the engine's glass. If it is glass but does not refract what is behind it, the engine was
   sampled once and cannot follow a moving scene: that is the engine, not this bridge.
4. Settings → iOS the app is told: `26.0`, then reopen the app. The app now takes its iOS 26 path: more panels, and buttons still capsules.
   If it ends at launch instead, set it back to Automatic: the interposed availability check is the first suspect.
5. `log stream --predicate 'process == "encore-patch"'` shows `glass engine …, told iOS …` when a choice is written into an app.

## Where the code lives, and why it is its own tweak

`glass/` is a Theos tweak of its own (`com.lgyz.encoreglass`, `EncoreGlass16.dylib`, one file `GlassEngine.m`). It is deliberately not
part of `EncoreUIKit16` and not linked into the apps the patcher rewrites:

* it needs nothing from the compatibility library — only UIKit, Foundation and the engine's own classes looked up by name — so it builds
  with any iPhoneOS SDK and Theos, without the iOS 16 (or 27) dyld shared cache the rest of Encore needs
* the jailbreak's loader (ElleKit in this fork's target) already puts a dylib with `Filter = { };` into every app, so the patcher has no
  `LC_LOAD_DYLIB` to add, no `Frameworks/e/` file to embed, and an app that is patched again does not lose it
* it runs only where the choice says so: no `EncoreGlassEngine` in the app's own `Info.plist` means the constructor returns before it
  registers a class or hooks a method, so SpringBoard, daemons and unpatched apps are untouched

```bash
export THEOS=/path/to/theos
cd glass && make package FINALPACKAGE=1
```

The package Theos makes signs the dylib with its own ldid, which writes no DER entitlements; iOS 15 and 16 refuse such an image with no
log at all. Sign it again after unpacking (`ldid-proc -S<empty.plist> EncoreGlass16.dylib`, `-S` joined to the path) and check for
`[0, 2, 5, 7]` before installing.

The deb installs into `/var/jb/Library/MobileSubstrate/DynamicLibraries/` on a rootless jailbreak, `/Library/MobileSubstrate/…` otherwise.

## Trying it before encore-patch knows the keys

The patch side of this fork writes `EncoreGlassEngine` and `EncoreReportedVersion` into each app it patches. Until that patcher is built
and installed, the two keys can be put into a single app by hand — that is all the dylib looks at:

```bash
APP=/var/jb/Applications/<Name>.app/Info.plist
plutil -insert EncoreGlassEngine -string auto "$APP"
plutil -insert EncoreReportedVersion -string 26.0 "$APP"
```

`auto` takes LiquidGlass if `LGGlassView` is there and LiquidAss otherwise; `liquidglass`, `liquidass` and `off` say it outright.
`26.0` is the iOS the app is told it runs on — what makes an app take its own iOS 26 glass path at all.
