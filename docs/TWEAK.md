# The Sileo package

`dev.px86.encore-lite` does on the phone what `scripts/rewrite_installed.py` does from a Mac, for apps on iOS 16's SwiftUI.
It is published at <https://repo.px86.dev>. The iOS 27 SwiftUI family is Apple's code, so it is not part of the package: apps
that need it are adapted for iOS 16's SwiftUI, and may not work.

It needs iOS 16.0 to 16.7 on any chip (or iOS 17.0 to 17.3.1, rootless or RootHide: [IOS17.md](IOS17.md); or iOS 15, any jailbreak: [IOS15.md](IOS15.md)), a rootful (`iphoneos-arm`), rootless (`iphoneos-arm64`) or RootHide (`iphoneos-arm64e`) jailbreak,
ElleKit 1.2 or later, and AppSync Unified. Older ElleKit breaks a system function on iOS 16 with an A12 or later, and adapted apps end at launch.
The names of the packages say which jailbreak they are for, not which chip. Only the iPhone X with iOS 16.7
has been tested; for the others it was checked that the code uses nothing they lack (`tweak/tests/instructions.py`, and the exports of iOS 16.0.3 and 16.1).
The repository also carries ElleKit, so that Sileo can install it as a dependency: the author's official release, unmodified,
with its license. It carried AppSync Unified too until 0.2.0. Other repositories have the same files under another package name
(CyPwn's is `xyz.cypwn.appsyncunified`), and dpkg refuses to install ours over them. The package accepts any of those names.

## Checking the iOS version

If Sileo reports an unmet `firmware (<< 17.0)` dependency with 0.4.13, check the iOS version in Settings → General → About
and compare it with `dpkg-query -W firmware`. Include both versions and the Sileo version in a report.
The dependency error alone does not establish which iOS version is running.

The full package asks Sileo for `firmware (>= 15.0)`. The [pre-install script](../tweak/package/preinst) checks the running kernel
before unpacking and only accepts Darwin 21 (iOS 15), Darwin 22 (iOS 16), and Darwin 23.0 to 23.3 (iOS 17.0 to 17.3.1) and iOS 17.7 on rootless and RootHide. This lets a device
with a higher reported firmware version reach the check. On another iOS Sileo may download the package, but installation will still fail.

## What happens on iOS 16

1. `EncoreInstaller` ([source](../tweak/installer/EncoreInstaller.m)) lets the App Store deliver, and the installer accept, apps
   whose minimum is iOS 17 or 18. It reports iOS 27.2 to the store. The switch in the control app turns it off. What is off has a file in
   `/usr/share/encore-lite/settings` of the jailbreak ([Settings.h](../tweak/Settings.h)). Until 0.6.14 that was `/private/var/tmp/encore-installer.off`, which still works by hand, but
   iOS empties that folder at each start, also after a userspace reboot: compatibility was on again.
   Under Dopamine the sandbox of the control app refuses the new folder. What it wants is then left in the older one (`encore-installer.off` or `.on`), which
   counts at once, and `encore-patch` takes it over (`settleSwitches`).
   `appstored` keeps the updates it was offered and tells Apple they are installed, so Apple never takes one back. When the reported version has
   changed, the hook deletes the ones that wait from its database before the next list is asked for, which `EncoreStore` does when the App Store opens.
   Only patched apps are updated to versions for a newer iOS. `appstored` asks for the updates of all apps in one request, which names one iOS. The
   hook has `-[UpdatesTask main]` send two: as iOS 27.2 for the apps that `encore-patch` patches by itself (`patched.plist`
   next to `forced.txt`, where the sandbox of `appstored` lets it look), as the phone's own iOS for all others, and puts the answers together. So those keep the updates that run
   here, with nobody else asked. Buying does the same for an app that is on the phone and not patched; a new one is bought as iOS 27.2. A purchase
   that iOS sends again after the payment sheet is composed anew and passes the same place (`hookRetry`, 0.6.3). The waiting
   updates are also deleted when an app is not patched any more, and by `encore-patch restore-all` when the package is removed, because nothing takes them back after that. `appstored` of iOS 15 and 16 works like this.
   iOS 17's has the same classes (read from 17.2.1), with two differences that were missed until 0.6.14: whether the newer kind of request is used, which cannot be split,
   is asked of an object and kept, so the hook answers no for good; and the App Store asks for a new list through `LibraryService`. Its AppleMediaServices sends requests through
   methods with an `activity:` (`hookActivity`, 0.6.15); before that the mark of the second request was not looked at, and all apps were asked for as iOS 27.2 there. If the classes are missing, the log says "the list of updates cannot be asked for in two parts".
   The same switch makes TestFlight report iOS 27.2 (24B156) for beta compatibility checks. On RootHide, enable
   tweak injection for TestFlight and reopen it after changing the switch. A beta may still need APIs missing on iOS 16.
2. launchd starts `encore-patch auto` when the folder of installed apps changes. It takes apps that were installed
   since Encore Lite, are as the App Store delivered them and require iOS 17 to 27, and updates of patched apps, and for each: decrypts a copy, asks this system which imports it lacks, rewrites the
   binaries and shader libraries, signs them, keeps the originals and replaces the files. A failure is tried three times.
3. `EncoreCellular` ([source](../tweak/cellular/EncoreCellular.m)), in CommCenter, keeps apps with extensions of kinds iOS 16 does not know from
   ending the service that runs the modem. On RootHide, tweak injection has to be on for CommCenter. iOS 15 and 17 do not need it: `postinst` removes
   it there, so nothing of the package is loaded into CommCenter. It removes `EncoreUIKit16` as well, which does nothing there but was loaded into every app.
4. `EncoreApps16` and the smaller libraries provide what the apps ask for. `widget-memory` raises the widgets' memory limit. iOS sets its own again
   whenever it wakes a widget, so the limits are read every 50 ms; processes are listed only after one was started (issue 136). On RootHide it is signed
   with entitlements of its own ([widget-memory.plist](../tweak/package/widget-memory.plist)): without them it runs in an app's sandbox and sees no widget.

The app does not open until step 2 has finished, about 20 to 60 seconds after the download, or longer when others are in line before it.
`EncoreLaunch` ([source](../tweak/launch/EncoreLaunch.m)), in SpringBoard, shows an alert when it is opened before that, instead of
letting it crash. Apps that were restored, or could not be adapted, are not held back: `encore-patch` lists those in
`/private/var/tmp/encore-launch.plist`. SpringBoard has to be restarted once after installing the package for this.

SpringBoard also refuses to open an app whose signature iOS does not trust, and a patched app has one that was made on the phone. AppSync
Unified has it trust every app. `EncoreLaunch` does so for the apps that `encore-patch` signed, which are in the same file, so those open
even where that part of AppSync Unified does not work.

```
encore-patch list                  what is installed, and its state
encore-patch patch <bundle id>     adapt one app now
encore-patch restore <bundle id>   put the App Store files back and leave the app alone
```

Apps that were here already are not patched by themselves: those on the phone when a version with this list first runs (also after an update from
0.5.7, or when the package was removed and installed again), and those installed later that run without a patch. `encore-patch` keeps them in
`here.plist` in its state folder (`look` in `main.mm`). One leaves the list when it is patched by hand ("Patch", or "Patch Anyway"), or
when it is gone for some seconds: an app that is deleted or offloaded and installed again is new. That it was left alone ("Don't Patch This App") and the
tries that failed are forgotten with it. A new app stays new until it is patched, so a patch that was cut off or failed is tried again.

"Apps You Can Patch" in the control app's list of updates has those that are not patched and whose latest version needs a newer iOS, up to the one the App Store
is told. Whether an app runs here without a patch is noted by `encore-patch` (`runs` in `versions.plist`), with each look: the iOS that its Info.plist asks for is
no answer, and can be another one for the same version. One that does not run here is patched from then on when it is picked. With App Store compatibility off
there is no list. `tweak/tests/newer_list.py` runs the list itself with a made-up App Store. The daemon does not know
of these versions, so the app looks all of them up in Apple's public list, in the App Store that each is from (`front` in `versions.plist`). Picking
one asks for `want`: it is marked in `here.plist` and is in `patched.plist` from then on, so the App Store delivers the version for the newer iOS, and it
is patched when it is there. `unwant` takes that back. If an unpatched app that was not picked is updated to a version for a newer iOS after all, by an update that was under way or on an iOS
where the list cannot be split, it is left alone, a notification says once that it needs a patch now, and the control app offers it. Apps from an
IPA file or decrypt.day are patched as before.

The control app does the same: tap an app in its list to patch it, to update its patch, to put its App Store files back, or to have it left
alone ("Don't Patch This App", for one that works on iOS 16 although it asks for a newer version). It leaves a file named after the app in
`/private/var/tmp/encore-choices`, with `adapt`, `leave`, `discard` or `libraries` in it (or `clean`, `clear-logs`), and launchd starts
`encore-patch auto`. That says what there is in `status.plist`, what it is doing in `working.plist` and how a request ended in `result.plist`,
all in its state folder. While `patches.manual` is in the folder of settings, patched apps are only updated when that is asked for.

The log names, for each program, the functions that got a stand-in which returns zero (`stand-in:`) and what nothing provides (`nothing provides:`). The
second kind is NULL in the app: when one ends at address 0, look there first. Strava's crash (issue 128) was in that list.
`(optional)` behind a name says that the program imports it weakly: it asks whether it is there, or was built for older systems too.

The log is `/var/log/encore-patch.log`; originals are in `/var/lib/encore-lite` (rootless: `/var/jb/var/log/encore-patch.log` and
`/var/root/Library/encore-lite`). Removing the package restores every app it
adapted.

launchd starts `encore-patch auto` for whatever is written anywhere below `/var/containers/Bundle/Application`, not only for a new app. RootHide's
folder is in there, with this log and the state folder, and whatever other tweaks write. So a run compares the installed apps with what the last whole
run saw (`seen` in the state folder) and ends without writing anything when nothing is new. What failed is tried again after half an hour. Before
0.5.3, a run that could not begin started the next one by logging that, every ten seconds. A state folder that is a link to nowhere, or a file, is
renamed to `encore-lite.broken` and made anew; the log says where the link led (issue 110). `tweak/tests/state.py` checks both.

Which apps need a patch does not only depend on the iOS they ask for. The App Store tailors an app to the iOS that the phone reports and writes that into
its Info.plist, although the program may have been built for an older one and run as it is. But a program can say iOS 16 while libraries in the app were built
for iOS 17 and cannot start without it: HEPIQ ends as it is opened, on any iPhone with iOS 16. Since 0.5.5 an app whose program is for this iOS, or an
older one, is patched if a library in it was built for a newer one and needs a name this iOS lacks (`librariesNeed` in `main.mm`). Others are listed as
"needs no patch", with "Patch Anyway" in their menu. An app that has a record was patched before and stays patched, through updates of the app and of
the package. Before 0.5.5 updating the package on iOS 17 put the App Store's files of such an app back and then refused to patch it.

iOS keeps for each app whether it may use Wi-Fi and mobile data, in `/var/preferences/com.apple.networkextension.plist` (`WiFiBehavior` and
`CellularBehavior`: 1 is no, 2 is yes). iPhones made for mainland China, and perhaps others, start with no and ask when an app is opened, but not
for one a jailbreak installed: the control app could not reach the App Store. iOS also forgets the answer whenever the app is registered again, as
every update of the package does. Since 0.5.4 the control app allows itself both when it is first opened after that, on every iPhone. What is chosen
in Settings later stays. Export Logs says what is allowed. Tried by blocking mobile data on an iPhone X with iOS 16.7; an iPhone that starts with no
was not at hand.

When the package is updated, `encore-patch auto` also brings the apps up to date that an older version adapted. A name the older library
lacked was bound to nothing in them, so they would never see what the new one adds. They are rewritten from the files on the phone,
without decrypting them again, in a few seconds each, and stay as they were if anything fails. There is one
exception: an asynchronous function that was missing got a stand-in under another name, and the patched file does not say any more which one. When the
new library has it, as `Observations` of iOS 26 in 0.6.0, the app is patched again from the App Store's files (`gainsFromOriginals` in `main.mm`). An app that was adapted from a Mac against `EncoreApps16` stops working then, because the library belongs to the package.

A library that stays encrypted only stops an app that loads it at launch. One that is loaded when the app asks for it is left as it is, and what needs it
does not work (`loadedAtLaunch` in `main.mm`, issue 154: one of ChatGPT's, on an iPhone 8). The same goes for one that only an
extension loads: Google's for sharing stopped the whole app (issue 350).

On a rootless jailbreak the state folder is in root's home folder, and on some phones the control app is not let in there: it said "Looking for apps" and
nothing else (issue 143). The lists are in `/var/jb/var/lib/encore-lite` as well since 0.5.6, and the app reads them there if it has to. Export Logs says what
is in the way. No such phone was at hand: `tweak/tests/state.py` checks that the lists are there.

The jailbreak is hidden from the app, not from tweaks in it (`JailbreakHiding.m`). Until 0.5.5 a tweak that looked for its files once the app was running
found nothing. Tried with FLEX, injected by ElleKit into Todoist and put into Strava itself.

On a rootful jailbreak the libraries are at the paths apps name, except `ImagePlayground` and `ContactProvider`. `/System` is read-only on
some of these jailbreaks, so they are in `/usr/lib/encore-lite`, and the apps' load commands are changed to that (0.3.2; before it, dpkg failed there).

## iOS 16.0 to 16.3

What iOS 16.1 to 16.4 added is in `shims/older16`, and used only where the system lacks it.

ActivityKit became a public framework in iOS 16.1. iOS 16.0 has the same library as a private one, so an app's calls to it went to
address 0: Muse stopped after signing in and Grok at launch. `encore-patch` gives the apps the path that exists
(`encore_present_path` in `rewrite.cpp`; the Mac's `rewrite_app.py` does not, it is for phones on 16.7), and `EncoreApps16` takes ActivityKit's names from the one the app loaded. The content of
an activity (16.2), the Dynamic Island (16.1) and widgets inside `if #available` (16.1) have stand-ins.

`scripts/older_gaps.py` lists what an app would still miss there; it needs the app itself, so run it on every app somebody reports.

No phone with iOS 16.0 was at hand. The stand-ins ran on iOS 16.7 in place of the system's own: a Live Activity from start to end, and the
widgets of Muse, Todoist and Duolingo, which gave the same descriptions as with the system's. The path was checked with the shared cache of 16.0.3.

## Apps from TrollStore (0.4.7)

An app for iOS 17 or 18 that something else than the App Store installed is not encrypted and has another signature. It used to be left
alone (issue 21) and ended at launch. It is adapted now like one from decrypt.day, without the mark: every program is signed again, and
"Don't Adapt This App" puts the files back as they were installed.

## Decrypting without a launch

Since 0.4.6 the helper (`direct.c`) maps each program of the app as iOS's loader does, asks the kernel to decrypt the mapping
(`mremap_encrypted`) and writes down what it reads. The app does not run, so nothing depends on catching it. For GitHub's 67 programs the
result is the same as from a launch, byte for byte. Launching, described next, is only for what is left after that.
On RootHide the kernel does not allow the mapping (issue 16: "map"). If launching the app does not give its own program either, it is started and
stopped before its first instruction, as its extensions are.

## Decrypting an app that does not stay suspended

The decryption has SpringBoard launch the app suspended. On RootHide (iPhone 14 Pro Max, iOS 16.6 beta) the app ran all the same, missed a
library iOS 16 lacks and was gone after 45 ms, before the helper, which looked every 50 ms, had seen it: no app was ever adapted there.
Since 0.4.2 the helper watches while SpringBoard starts the app, freezes it at once, and finds dyld in its memory by itself. That is inferred from
crash reports; it has not run on such a phone. On the iPhone X it gives the same files as before, in a tenth of the time.

The helper leaves out the Apple Watch app inside an app since 0.4.5, and each launch begins with another framework. Some phones give it only
one or two threads for each launch, and the watch app used them up: Claude, Alexa and Authenticator stayed "still encrypted".

## Large apps

Since 0.4.5 `encore-patch auto` adapts each app in a process of its own and writes every program to disk as soon as it is rewritten. Before,
it kept all of them in memory (860 MB for Gmail, 290 MB now), and iOS ended it. It began with the same app each time, so that one showed
"adapting" forever and those after it never got their turn. A run that iOS ends counts as a failed attempt now, and that app goes last.

An app that was updated by a version from 0.3.2 to 0.4.4 on a rootless phone could have our own libraries in its record as files of the app. Once the
App Store's files were back it could not be adapted again ("cannot write ... encore-lite"). Such entries are ignored now.

## Changing an app's own pages

Swift 5.7 has to be told about types with parameter packs by changing flags in the app's read-only pages (`writeImage` in `packs.cpp`). Until
0.4.1 another page was mapped over them. A12 and later refuse that for signed code and take every permission from the page in the process:
Claude crashed on an M1 iPad, which looked like a shortage of memory first. The pages are changed in place now, with the other threads
paused. It has run on the iPhone X only, where the old way worked too.

## Opened before it is ready

`EncoreLaunch` holds an app back until it is adapted. An app that could not be adapted opens, says why, and most likely closes at once with
"Library missing" in its crash report. Until SpringBoard has been restarted after the first installation nothing is held back.

## Rootless

iOS's own `/usr/lib` and `/System` are read-only there, so the libraries cannot be where a rewritten app looks for them. They are in
`/var/jb/usr/lib/encore-lite`, and `encore-patch` copies those an app needs into its `Frameworks/encore-lite`, where the app's sandbox
always allows loading them, before any part of the jailbreak runs in the process. The rewriting is the same as on a rootful jailbreak;
afterwards the load commands of these libraries are changed to `@loader_path/...`. This costs about 4 MB for each app.

When the package is updated, the next `encore-patch auto` copies the new libraries into the apps. Restoring an app removes them.

On Dopamine the re-signed programs count as platform binaries, and iOS does not let those load libraries with the App Store's signature.
So the libraries that need no rewriting are signed again too, decrypted first if need be (0.3.2; before it, ChatGPT stopped at launch). If one cannot be
decrypted, the third attempt leaves it as it is.
Of a universal library only the arm64 part is kept, which is the one apps load (0.3.3; before it, Grok stopped at launch).

A program whose header would grow beyond 16 KB loads the libraries through `Frameworks/e`, a link to that folder: iOS 16 refuses longer headers on
some phones with `EBADEXEC` (issue 7). On RootHide a file `_TrollStoreLite` is put beside the app, without which Dopamine's RootHide does not trust
our signature and the app does not open (issue 10). Both are by yxm9264 (pull request 8), tested by them on an iPhone SE with iOS 16.3.1.

RootHide is the same with the package's files in a folder whose name changes with each jailbreak. The apps note that name beside the
libraries, and it is written again when it has changed.

Tested on one phone (iPhone X, iOS 16.7, palera1n rootless) with one app of 416 binaries: the download from the App Store, adapting it,
running it and its Live Activity extension, updating the package, and restoring. Not tested: installing through Sileo, removing the
package, and other rootless jailbreaks.

- SpringBoard has to be restarted once after AppSync Unified is installed, or it refuses adapted apps because of their signature.
- Apps adapted on a rootful jailbreak do not open after the same phone is started rootless, because their library is not there. iOS may
  show them with a cloud. They are not gone: they need the rootful jailbreak again.

## Building it

```
python3 tweak/build.py             build/tweak/dev.px86.encore-lite_<version>_{iphoneos-arm,iphoneos-arm64,iphoneos-arm64e}.deb
python3 tweak/repo.py              build/tweak/repo, to copy to the web server
```

This packs components that the other build scripts left in `build/`; the version is in `tweak/package/control`.

## Same result as the Mac

The rewriter is a C++ port of `scripts/rewrite_app.py` and `scripts/modern/retarget_metallib.py`. A change to one has to be made in
the other, and these have to pass:

- `tweak/tests/run_all.py --old PACKAGE.deb`: all of these at once.
- `tweak/tests/classic_fixups.py FOLDER`: programs in the older `LC_DYLD_INFO` format have the same pointers after the conversion, as Apple's
  `dyld_info` reads them.
- `tweak/tests/relocate.py`: the paths of the libraries that are not in `/System` on rootful jailbreaks.
- `tweak/tests/waiting.py`: which apps `EncoreLaunch` holds back, and which ones it says are trusted.
- `tweak/tests/system17.py`: whatever patched and exported apps take from the libraries for iOS 17.0 to 17.3 is in them.
- `tweak/tests/parity_metallib.py`: every shader library, byte for byte, and that those marked iOS 16.7 until 0.5.5 come out right when they are done again.
- `tweak/tests/parity_macho.py`: every binary of twelve apps, byte for byte before signing.
- `tweak/tests/parity_device.py`: the same apps on the phone, with its own probe and system libraries. Some imports are bound
  differently there, because the Mac's symbol stubs are incomplete; the test checks that each resolves to the same thing.
- `tweak/tests/embed_macho.py`: the rootless form of the same apps differs from the rootful one only in the libraries' paths, and
  every library is where the binaries look for it.

- `tweak/tests/update.py --old PACKAGE.deb`: adapting an app with an older package and updating it gives every import the same source
  as adapting it fresh. Also with `--embed`, the rootless way.
- `tweak/tests/instructions.py`: the programs for iOS's own processes use no instruction the oldest chip lacks.
- `scripts/compat_check.py lost OLD.dylib`: no name an earlier release gave apps is gone.

An Apple Watch app inside an app is left alone by both.

## Apps for iOS 26 and 27 (0.6.0)

iOS's own kernel cannot open the encryption of these apps. The package decrypts them on the phone without it: `encore-decrypt`
([encore-decrypt.go](../tweak/decrypt/encore-decrypt.go)) runs [hermes](../third_party/hermes), which carries out Apple's code for it in an emulator, with the account that is signed in
to the App Store. hermes is not in the package: `encore-decrypt` fetches it from repo.px86.dev the first time an app needs it, and checks its SHA-256. A version of the package
that wants another build replaces it, so a new build gets a new name on the server: packages that are out there accept only theirs.
hermes itself takes three files from an iPhone's restore image, straight from Apple. Some networks refuse that server (issue 201, 403), so since 0.6.4 it asks Apple's
other one too, `updates-http.cdn-apple.com`; the files are compared with known digests. The failure in the control app says what went wrong, not only "decryption failed (1)".
For the first app it also sets the account up, which takes minutes (about eight on an A9) and is kept in `/var/root/Library/Application Support/hermes`. After that an app takes
seconds. Nothing of the account leaves the phone, except to Apple.

The App Store is told iOS 27.2, so it delivers these apps by itself. While one is downloaded, decrypted and patched there is one ring, in the App
Store and on the Home Screen: it stops at three quarters until the patch is done.

## Newer instructions (0.6.0)

Apps are built for the oldest phone that runs the iOS they ask for, and use its instructions without looking whether they are there: CRC32 since the A10, atomic
operations (`CAS`, `LDADD`) since the A11, `LDAPR` since the A12 and `STLUR` since the A13. On an older phone the app ends at the first one; Antigravity has more than
10000 of them. `encore-patch` asks the processor what it knows and replaces the others ([processor.cpp](../tweak/patcher/processor.cpp)): each becomes a branch to a few
instructions that do the same, in a segment `__ENCORE` before `__LINKEDIT`. Only code is touched: a word has to be reached from the start of a function, or
look like an instruction among instructions. `tweak/tests/processor.py` runs 1792 forms of them on a Mac next to what takes their place.

## Apps from decrypt.day (0.4.0)

Switched off for everyone since 0.6.2 (`EL_DECRYPT_DAY_AVAILABLE` in `tweak/DecryptDayMode.h`); the code is kept, and this is how it works when it is on.

iOS 16's kernel cannot open the encryption of apps that need iOS 26 or 27 (`fairplayOpen` fails with -42028, also when the app is caught at its
start as TrollDecryptJB does). Before 0.6.0 they had to come decrypted, and decrypt.day still
offers all apps that way. The control app has one switch for it, off at first, kept in `/private/var/tmp/encore-decryptday.on` ([DecryptDayMode.h](../tweak/DecryptDayMode.h)): with it, every button
in the App Store reads `GET*`.

The App Store's `GET*` buttons open the control app, which
downloads the app from decrypt.day and installs it with iOS's own installer (`tweak/app/Install.m`). It passes the App Store id and name on,
so the App Store shows OPEN by itself. Such an app is not encrypted, and its signatures do not fit the decrypted code. The control app
therefore leaves a mark in `/private/var/tmp/encore-decrypted`, named after the bundle identifier; encore-patch signs the marked app again,
adapts it if it needs iOS 17 or 18, and removes the mark. Until then EncoreLaunch holds the app back.

EncoreStore also corrects buttons with both switches off: an app installed without App Store metadata has a download button there, though it
is on the phone. It is recognized by its bundle identifier, whose current App Store name comes from Apple's lookup service.

## The control app

It has three tabs. "Apps" has the import of IPA files, the App Store's newer versions and the list: what is being patched first, then what failed or
waits for an update, then the rest. Apps that run on this iOS without a patch (`runs`) are left out unless "Hide natively supported apps" is
turned off in "Settings"; how many is said under the list. "Settings" has the switches, "Troubleshooting" the stored files, the previous versions and the logs.

What is being done with an app can be stopped by tapping it (`stop` in `encore-choices`). `encore-patch one`, which works on that app alone, ends
its helper, the app that was started for it and itself. That is possible until the first file of the app is changed (`finishing()`): a request that
comes later finds the app patched and changes nothing. A stopped app is left alone until it is asked for again. An update on iOS 17 starts by
putting the App Store's files back, so an app stopped then has those; an export or an update on iOS 16 leaves it as it was.

"Delete App" has iOS uninstall the app with its data. `encore-patch` then forgets the files it kept.

## Apps from an IPA file

"Import External Decrypted IPA…" in the control app, or opening an IPA with Encore Lite in Files or another app, installs an app that is not from the App Store the way one from
decrypt.day is installed: iOS's own installer, a mark, then encore-patch signs and adapts it. The choice of decrypt.day downloads does not matter for it.
The app is in the list from the start and says there what is being done with it. It is patched before apps that wait for an update. The
control app always asks first, and says so when the file would replace an installed app.

Before it installs, it reads the IPA (`EncoreReadIPA` in `tweak/app/Install.m`) and refuses:

- one that needs iOS 26 or later and is still encrypted. An encrypted one for an older iOS is patched like an app from the App Store, which works
  only if this phone may open it;
- Apple's own apps, and one whose program is missing, damaged, universal or 32-bit;
- one for which there is too little space: twice its size and 300 MB.

It works on a copy, which is deleted afterwards. What another app hands over is in the control app's `Documents/Inbox`; iOS lets it read that only
if its program is signed with the bundle identifier (`tweak/app/build_app.sh`). An app that was left alone before is patched again. That an app installs does not mean
that it opens: apps for iOS 26 count on parts of SwiftUI that the library for iOS 16 does not have. The one for iOS 17 has the most used
of them (`tweak/ios17/compat/Glass17.swift` and the files ending in `26`). Liquid Glass and the bars of iOS 27 are in [GLASS.md](GLASS.md). `tweak/tests/ipa_files.py` checks the reading.

## Keeping IPAs in Documents/Encore-Lite

Two folders in `/var/mobile/Documents/Encore-Lite`, where Filza, TrollStore and the control app can reach them. Files stay for a day; the
control app on launch and `encore-patch auto` remove what is older.

### The decrypted original (`Decrypted`)

While `patchApp` decrypts an App Store app — and before anything is rewritten, thinned or signed — it packs the plain files into
`Documents/Encore-Lite/Decrypted/<Name>_<Version>-Decrypted.ipa`. `MinimumOSVersion`, `Info.plist`, the App Store's signature and every file are as
they came, no library of Encore Lite is added. This is the only time the plain files exist: later the patched app holds them, and "Restore App
Store Original" puts the encrypted ones back.

"Keep decrypted original IPA" in "Settings" is off by default; turned on, `/private/var/tmp/encore-keep-decrypted.on`
([KeepDecrypted.h](../tweak/KeepDecrypted.h)) is there and `patchApp` packs the decrypted original, making the folder if needed.

- Only for apps this run decrypted: not for one installed from a decrypted IPA or decrypt.day (it had no plaintext to reveal), and not for
  an update of a patched app (`updateApp`, which rewrites without decrypting).
- One per app and version: if that file is there already, nothing is packed again.
- Not fatal: without room (`size * 2 + 300 MB`) or when packing fails, the log says so and patching goes on.
- Works on iOS 15 too: it does not go through `ELCapExport`.

In "Settings", right below the switch, "Original Decrypted IPAs" opens the list of the `.ipa` files in that folder: each row is a file
with its size, a tap opens the share sheet (Save to Files, for example), a left swipe deletes the file, and the folder is shown below
the list. It is there also while the switch is off, for the files that were saved before.

### Exporting a patched IPA (`Patched`)

"Export Patched IPA" in the control app, or `encore-patch export <bundle id>`, makes an IPA that runs without the package, and the control app opens the
share sheet with it. It works from an app that is patched already or not yet; the installed app stays as it is. The file is in
`/var/mobile/Documents/Encore-Lite/Patched/<Name>_<Version>-Patched.ipa` and stays for a day, also after sharing, so it can be shared again from the app's
menu ("Share Exported IPA"). Files from versions before 0.7 in `/private/var/tmp/encore-exports` are removed the same way. On iOS 15 this export is
available since upstream 0.6.9 (`ELCapExport`), so the menu item is shown there too.

- What is still encrypted is decrypted. `EncoreApps16`, the libraries it needs and `EncoreUIKit16` are in `Frameworks/e`, a real folder.
- `MinimumOSVersion` becomes the iOS version it was exported on, because an older one may lack more. What it was is in `EncoreMinimumOSVersion`.
- Extensions of kinds iOS 16 does not know, the Apple Watch app and the App Store's signatures are left out.
- It is signed ad hoc with the app's own entitlements, without those for jailbreaks. TrollStore or a signing tool signs it again.

Without a jailbreak no function can be hooked. The Swift runtime has a place for a replacement of the function that reads type names
(`enc_set_override` in [compat.c](../shims/runtime/compat.c)), and the calls that parameter packs need lead to `EncoreApps16` by the app's imports
(`encore_redirect_runtime`). Some smaller repairs still need hooks: field names that were left out of reflection, some SVG symbols, and hiding the jailbreak.
Nor does an exported app get what works outside of it: `EncoreCellular` and the higher memory limit of widgets.

This was tested on the iPhone X with the package's files taken away and `/private/var/tmp/encore-no-hooks` in place. It has not run on a phone without a
jailbreak, nor with TrollStore or a certificate.

## Point releases

On iOS 16.3.1 the app list, launch check and UIKit plug-in compare the full
deployment target, including 16.3.2 and 16.4. If the executable already runs
on the device, a higher minimum in the store metadata alone does not queue
a rewrite. Missing frameworks and APIs can still prevent an app from running.
