// encore-patch: make installed App Store apps that require iOS 17 or 18 run on iOS 16, on the phone itself.
//
//   encore-patch list                  apps that need patching and those patched
//   encore-patch patch <bundle id>     decrypt, rewrite, sign and replace an installed app (its originals are kept)
//   encore-patch restore <bundle id>   put the App Store files back, and leave the app alone until it is patched by hand
//   encore-patch restore-all           the same for every patched app, without the second part (package removal)
//   encore-patch forget-updates        take the updates that wait out of the App Store's list (restore-all does it too)
//   encore-patch auto                  patch the apps that were installed since this package and need it, and those that lost their patch in
//                                      an update, and bring the ones an older version of this package patched up to date
//
// For tests (tweak/tests):
//   encore-patch rewrite <app> <out> <data folder> <compat library> [--tbds <folder> --findings <tsv> --embed <libraries folder>
//                        --again yes: <app> was patched before, --relocate yes: as on a rootful jailbreak]
//   encore-patch metallib <in> <out>
//
// Started by itself:
//   encore-patch notify <id> <title> <text>   a notification of the control app
//   encore-patch probe <app>           findings for the app's binaries, as tab-separated lines
#import <Foundation/Foundation.h>
#import "../Localization.h"
#import "../AppleApps.h"
#import "../Capabilities.h"
#import "../KeepDecrypted.h"
#import "../PatchedApps.h"
#import "../Settings.h"
#import "../../shims/common/SystemVersion.h"
#import <CommonCrypto/CommonDigest.h>
#import <UserNotifications/UserNotifications.h>
#import <Security/Security.h>
#include <notify.h>
#include <pwd.h>
#include <TargetConditionals.h>
#include <copyfile.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <objc/runtime.h>
#include <signal.h>
#include <spawn.h>
#include <sqlite3.h>
#include <sys/file.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <cstdio>
#include <fstream>
#include <mutex>
#include <sstream>
#include <stdexcept>
#include <thread>

#include "codepages.h"
#include "ipa.h"
#include "metallib.h"
#include "processor.h"
#include "rewrite.h"

extern char **environ;
extern "C" int memorystatus_control(uint32_t command, int32_t pid, uint32_t flags, void *buffer, size_t size);
extern "C" int proc_listallpids(void *, int);
extern "C" int proc_pidpath(int, void *, uint32_t);

// The kinds of jailbreak a package is made for (tweak/build.py), which differ in where their files are:
//   rootful    in iOS's own folders
//   rootless   below /var/jb (Dopamine, palera1n)
//   RootHide   below a folder with another random name after each jailbreak. This program is in it, so it knows the name. The
//              tools that come with it take paths inside that folder, and the phone's own files as /rootfs/...
// iOS's own /usr/lib and /System are read-only on the last two, so the libraries an app needs are copied into the app, where its
// sandbox always lets it load them.
#define ENCORE_ROOTFUL 0
#define ENCORE_ROOTLESS 1
#define ENCORE_ROOTHIDE 2
#ifndef ENCORE_JAILBREAK
#define ENCORE_JAILBREAK ENCORE_ROOTFUL
#endif

// iOS's own folders. The tests on a Mac have theirs elsewhere (tweak/tests/state.py).
static NSString *onPhone(NSString *path) {
#if TARGET_OS_OSX
    if (const char *root = getenv("ENCORE_TEST_ROOT")) return [@(root) stringByAppendingString:path];
#endif
    return path;
}
static uint32_t hostVersion() {
#if TARGET_OS_OSX
    if (const char *version = getenv("ENCORE_TEST_IOS")) return encore_target_version(version);
#endif
    return ELHostVersion();
}
static NSString *jailbreakRoot() {
    if (ENCORE_JAILBREAK == ENCORE_ROOTFUL) return onPhone(@"");
    if (ENCORE_JAILBREAK == ENCORE_ROOTLESS) return onPhone(@"/var/jb");
    static NSString *root = [] {
        char path[4096] = {0}; NSString *own = proc_pidpath(getpid(), path, sizeof path) > 0 ? @(path) : @"", *below = @"/usr/bin/encore-patch";
        return [own hasSuffix:below] ? [own substringToIndex:own.length - below.length] : @"/var/jb";
    }();
    return root;
}
static NSString *jailbreakPath(NSString *path) { return [jailbreakRoot() stringByAppendingString:path]; }

// Backups and what was patched. On the volume of the apps, so that the kept files share their storage.
static NSString *const kState = ENCORE_JAILBREAK == ENCORE_ROOTLESS ? onPhone(@"/var/root/Library/encore-lite") : jailbreakPath(@"/var/lib/encore-lite");
// Where the half for this iOS has its files.
static const ELSystem *const kSystem = ELSystemHere() ?: &kSystem16;       // needsSystem() refuses an iOS that is neither
// iOS 15 works the same everywhere: a rootful package has iOS 16's library in /usr/lib.
static const bool kEmbeds = ENCORE_JAILBREAK != ENCORE_ROOTFUL || kSystem->major == 15;
static NSString *forSystem(NSString *path) {
    if (!kSystem->byMinor) return jailbreakPath(path);
    return [jailbreakPath(path) stringByAppendingFormat:@"/%@", ELSystemFolder()];
}
static NSString *const kData = forSystem(@"/usr/share/encore-lite");                // catalog.tsv, forced.txt, split-overlays.txt
static NSString *const kHelper = jailbreakPath(@"/usr/libexec/encore-lite/decrypt");
// v5 (iOS 26/27) decryptor: the encore-decrypt wrapper around hermes. hermes itself is
// fetched on demand (not bundled) and cached beside it.
static NSString *const kDecryptV5 = jailbreakPath(@"/usr/libexec/encore-lite/encore-decrypt");
static NSString *const kHermesBin = jailbreakPath(@"/usr/libexec/encore-lite/hermes");
static const char *const kHermesURL = "https://repo.px86.dev/encore-lite/hermes-arm64-3";
// It runs as root, so only this one build of it is accepted. Change it together with the file on the server.
static const char *const kHermesSHA256 = "a06ec2cd4f461cfaca462542a2c9094f7c62883a4a3960b97b351de233727d82";
static NSString *const kDecryptLog = jailbreakPath(@"/var/log/encore-decrypt.log");
#if TARGET_OS_OSX
static NSString *const kSigner = @"/opt/homebrew/bin/ldid";                // tests
#else
static NSString *const kSigner = jailbreakPath(@"/usr/bin/ldid");
#endif
static NSString *const kLibraries = kEmbeds ? forSystem(@"/usr/lib/encore-lite") : @"/usr/lib";     // when embedding: all of kProvided, side by side
static NSString *const kCompatName = @"/usr/lib/EncoreApps16.dylib";       // as the rewriter names it, wherever the file is
static NSString *const kCompat = kEmbeds ? [forSystem(@"/usr/lib/encore-lite") stringByAppendingPathComponent:@"EncoreApps16.dylib"] : kCompatName;
static NSString *const kRootNote = @"jailbreak-root";                      // next to EncoreApps16 in an app: see shims/common/ElleKit.h
static NSString *const kEmbedded = @"Frameworks/encore-lite";              // in an app; shims/mobile/CompatLibrary.h knows this name
static NSString *const kEmbeddedShort = @"Frameworks/e";                   // a link to encore-lite, for programs whose header has to stay short
static const uint64_t kHeaderLimit = 16384;                                // of a program: iOS 16 refuses longer ones with EBADEXEC on some phones
static NSString *sEmbedded = kEmbedded;                                    // where rewriteApp has apps load them from; exportApp uses the short folder
static NSString *const kMarkers = @"encore27/show-jailbreak";              // next to EncoreApps16 (shims/mobile/JailbreakHiding.m)
static NSString *const kWork = onPhone(@"/private/var/tmp");
static NSString *const kKeepDecryptedOn = onPhone([NSString stringWithUTF8String:EL_KEEP_DECRYPTED_ON_FILE]);     // while there: keep the decrypted original (KeepDecrypted.h)
static NSString *const kApps = onPhone(@"/var/containers/Bundle/Application");
static NSString *const kPatchedList = jailbreakPath(EL_PATCHED_FILE);      // read by EncoreInstaller in appstored, and others: PatchedApps.h
static NSString *const kLaunchState = onPhone(@"/private/var/tmp/encore-launch.plist");    // read by EncoreLaunch in SpringBoard: launch/Waiting.h
// The control app (tweak/app/EncoreLite.m) asks for something by leaving a file here, named after the app (serveRequests). launchd
// starts this program when one appears.
static NSString *const kChoices = onPhone(@"/private/var/tmp/encore-choices");
static NSString *const kLog = jailbreakPath(@"/var/log/encore-patch.log");              // where launchd puts what `auto` says
static bool sAuto = false;

[[noreturn]] static void fail(NSString *format, ...) {
    va_list args; va_start(args, format);
    NSString *s = [[NSString alloc] initWithFormat:format arguments:args]; va_end(args);
    throw std::runtime_error(s.UTF8String);
}
static void say(NSString *format, ...) {
    va_list args; va_start(args, format);
    NSString *s = [[NSString alloc] initWithFormat:format arguments:args]; va_end(args);
    time_t now = time(nullptr); struct tm at; char stamp[16];
    localtime_r(&now, &at); strftime(stamp, sizeof stamp, "[%H:%M:%S] ", &at);
    printf("%s%s\n", stamp, s.UTF8String); fflush(stdout);
}

// ---------------------------------------------------------------------------------------------------- files

static Bytes readFile(NSString *path) {
    std::ifstream input(path.fileSystemRepresentation, std::ios::binary | std::ios::ate);
    const std::streamoff length = input.tellg();
    if (length < 0) fail(@"cannot read %@", path);
    Bytes data((size_t)length);
    if (length && !input.seekg(0).read((char *)data.data(), length)) fail(@"cannot read %@", path);
    return data;
}
static MetallibResult retarget(NSString *path) { Bytes b = readFile(path); return encore_retarget_metallib({b.begin(), b.end()}, kSystem->major); }
static bool looksLikeMacho(NSString *path) {
    uint32_t magic = 0; int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW);
    if (fd < 0) return false;
    bool yes = read(fd, &magic, 4) == 4 && magic == 0xFEEDFACF; close(fd); return yes;
}
// Writes next to the target and renames, so a reader sees the old file or the new one. Keeps owner and mode.
static void writeFile(NSString *path, const void *bytes, size_t size, const struct stat *like) {
    NSString *temporary = [path stringByAppendingString:@".encore-new"];
    int fd = open(temporary.fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC, 0755);
    if (fd < 0) fail(@"cannot write %@: %s", path, strerror(errno));
    bool ok = true;
    for (size_t done = 0; ok && done < size;) { ssize_t n = write(fd, (const char *)bytes + done, size - done); if (n <= 0) ok = false; else done += (size_t)n; }
    if (like) ok = ok && !fchmod(fd, like->st_mode & 07777) && (geteuid() || !fchown(fd, like->st_uid, like->st_gid));
    ok = !close(fd) && ok;
    if (!ok || rename(temporary.fileSystemRepresentation, path.fileSystemRepresentation)) { int e = errno; unlink(temporary.fileSystemRepresentation); fail(@"cannot write %@: %s", path, strerror(e)); }
}
// Every regular file of an app, as sorted relative paths. Links are not followed, and the Apple Watch app inside is not ours.
// A file for several kinds of processor.
static bool isUniversal(NSString *path) {
    uint32_t magic = 0; int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW);
    if (fd < 0) return false;
    bool yes = read(fd, &magic, 4) == 4 && ntohl(magic) == 0xCAFEBABE; close(fd); return yes;
}

// The part of a universal file that apps load, or nothing. Java classes begin with the same four bytes, so it has to be a program.
static Bytes arm64Part(const Bytes &d) {
    auto u32 = [&](size_t at) -> uint32_t { if (at + 4 > d.size()) return 0; uint32_t v; memcpy(&v, d.data() + at, 4); return ntohl(v); };
    for (uint32_t i = 0, n = std::min(u32(4), 16u); i < n; i++) {
        size_t entry = 8 + i * 20, offset = u32(entry + 8), size = u32(entry + 12);
        if (u32(entry) != 0x0100000c || (u32(entry + 4) & 0xffffff) == 2 /* arm64e */ || size < 32 || offset + size > d.size()) continue;
        if (u32(offset) == 0xCFFAEDFE) return Bytes(d.begin() + offset, d.begin() + offset + size);
    }
    return {};
}

// What RootHide and its Bootstrap keep in the folder of an app: a link to the jailbreak, and the programs as they were before it changed them. Not the app's:
// the first program in there that was still encrypted ended the patch (issue 160).
static bool isRootHides(NSString *rel) {
    static NSSet *const names = [NSSet setWithObjects:@".jbroot", @".original", @".tweaked", @".prelib", @".rebuild", nil];
    return [names containsObject:rel.lastPathComponent];
}
static NSArray<NSString *> *filesBelow(NSString *root) {
    NSMutableArray *out = [NSMutableArray array];
    NSDirectoryEnumerator *e = [NSFileManager.defaultManager enumeratorAtPath:root];
    for (NSString *rel in e) if ([rel isEqual:@"Watch"] || [rel isEqual:@"WatchKitSupport2"] || isRootHides(rel)) [e skipDescendants];
    else if ([e.fileAttributes.fileType isEqual:NSFileTypeRegular]) [out addObject:rel];
    return [out sortedArrayUsingSelector:@selector(compare:)];
}
static NSDictionary *infoOf(NSString *bundle) {
    return [NSDictionary dictionaryWithContentsOfFile:[bundle stringByAppendingPathComponent:@"Info.plist"]];
}
static NSString *text(id v) { return [v isKindOfClass:NSString.class] ? v : @""; }

static NSString *sha256(NSString *path) {
    Bytes b = readFile(path); unsigned char h[32]; CC_SHA256(b.data(), (CC_LONG)b.size(), h);
    NSMutableString *s = [NSMutableString string]; for (unsigned char c : h) [s appendFormat:@"%02x", c]; return s;
}

// launchd's jobs and their children are killed at a few megabytes.
static void raiseMemoryLimit(pid_t pid) {
#if !TARGET_OS_OSX
    memorystatus_control(6 /* set task limit */, pid, 1200, nullptr, 0);
#else
    (void)pid;
#endif
}

// Says that work is under way. Otherwise iOS takes a launchd job for idle, and when memory is short ends it in the middle of an app
// (JETSAM_REASON_MEMORY_IDLE_EXIT). It started over with the same app each time, and those after it were never reached (Gmail, Instagram).
extern "C" void *os_transaction_create(const char *name);
static void stayAlive() {
#if !TARGET_OS_OSX
    static void *transaction = os_transaction_create("dev.encore.patch"); (void)transaction;
#endif
}

// The user can stop what is done with an app until its files are changed. Only `one` listens for that (StopWatch): it is a process of its own, and
// ends at once. Whichever comes first wins, the request or finishing(), so no app is left with some of its files replaced.
enum { NotStoppable, Stoppable, Finishing, Stopping };
static std::atomic<int> sStop{NotStoppable};
static bool sKeeps = false;                 // stopped, the app stays the way it was before
static std::mutex sChildLock; static pid_t sChild = 0; static bool sChildDecrypts = false;
static const int kStopCode = 75;
struct Stopped {};                          // thrown by separately(); not a failure
static void waitForTheEnd() { if (sStop == Stopping) for (;;) pause(); }
static void stoppable(bool keeps) { int was = NotStoppable; sKeeps = keeps; sStop.compare_exchange_strong(was, Stoppable); }
static void finishing() { int was = Stoppable; sStop.compare_exchange_strong(was, Finishing); waitForTheEnd(); }

static int run(NSArray<NSString *> *args, NSString *stdoutPath = nil, NSString *stdinPath = nil) {
    std::vector<char *> argv; for (NSString *a in args) argv.push_back((char *)a.fileSystemRepresentation); argv.push_back(nullptr);
    posix_spawn_file_actions_t actions; posix_spawn_file_actions_init(&actions);
    if (stdoutPath) posix_spawn_file_actions_addopen(&actions, 1, stdoutPath.fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (stdinPath) posix_spawn_file_actions_addopen(&actions, 0, stdinPath.fileSystemRepresentation, O_RDONLY, 0);
    pid_t pid; int e, status = 0;
    {
        std::unique_lock<std::mutex> lock(sChildLock);
        if (sStop == Stopping) { lock.unlock(); waitForTheEnd(); }          // not with the lock: watchForStop needs it before it ends this process
        e = posix_spawn(&pid, argv[0], &actions, nullptr, argv.data(), environ);
        if (!e) { sChild = pid; sChildDecrypts = [args[0] isEqual:kHelper]; }
    }
    posix_spawn_file_actions_destroy(&actions);
    if (e) return 127;
    raiseMemoryLimit(pid);
    siginfo_t ended; while (waitid(P_PID, (id_t)pid, &ended, WEXITED | WNOWAIT) < 0 && errno == EINTR) {}
    {                                       // until then its number belongs to nobody else
        std::lock_guard<std::mutex> lock(sChildLock);
        while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
        sChild = 0;
    }
    waitForTheEnd();
    return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
}

// --------------------------------------------------------------------------------------------- notifications

@interface UNUserNotificationCenter (Private)
- (instancetype)initWithBundleIdentifier:(NSString *)identifier;        // needs an entitlement that names it
@end
// A process of its own, so that nothing that goes wrong here reaches the patching. iOS shows it if the user allowed the control app to.
static int postNotification(NSString *identifier, NSString *title, NSString *body) {
#if TARGET_OS_OSX
    say(@"  notification %@: %@ | %@", identifier, title, body); return 0;
#else
    alarm(10);
    dlopen("/System/Library/Frameworks/UserNotifications.framework/UserNotifications", RTLD_NOW);
    UNUserNotificationCenter *center = [[NSClassFromString(@"UNUserNotificationCenter") alloc] initWithBundleIdentifier:@"dev.px86.encorelite"];
    UNMutableNotificationContent *content = [NSClassFromString(@"UNMutableNotificationContent") new];
    // They came as file names do, with the accents apart.
    content.title = title.precomposedStringWithCanonicalMapping; content.body = body.precomposedStringWithCanonicalMapping;
    UNNotificationRequest *request = [NSClassFromString(@"UNNotificationRequest") requestWithIdentifier:identifier content:content trigger:nil];
    dispatch_semaphore_t done = dispatch_semaphore_create(0); __block NSError *failure = nil;
    [center addNotificationRequest:request withCompletionHandler:^(NSError *error) { failure = error; dispatch_semaphore_signal(done); }];
    const bool late = dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
    if (failure && !([failure.domain isEqual:@"UNErrorDomain"] && failure.code == 1 /* not allowed */)) say(@"  no notification: %@", failure.localizedDescription);
    if (late || !center) say(@"  no notification: iOS did not answer");
    return late || failure || !center;
#endif
}
static void notify(NSString *identifier, NSString *title, NSString *body) {
    if (!sAuto) return;                     // somebody types the commands, and sees what comes of them
    if (body.length > 200) body = [[body substringToIndex:200] stringByAppendingString:@"…"];
    run(@[NSBundle.mainBundle.executablePath, @"notify", identifier, title, body]);
}

// ------------------------------------------------------------------------------------------------- embedding

// The libraries of this package that take the place of system ones, by install name.
static const std::vector<const char *> kProvided(kSystem->provided, kSystem->provided + kSystem->providedCount);
static std::string fileName(const std::string &path) { return path.substr(path.rfind('/') + 1); }

// Install name -> path to load from the app's binary at `rel`.
static std::map<std::string, std::string> embeddedPaths(NSString *rel, NSString *folder = sEmbedded) {
    std::string up = "@loader_path/"; for (size_t i = 1; i < rel.pathComponents.count; i++) up += "../";
    std::map<std::string, std::string> out;
    for (const char *p : kProvided) out[p] = up + folder.UTF8String + "/" + fileName(p);
    return out;
}
// The same with short paths. Claude's header has 16256 bytes, and the usual paths made it longer than iOS 16 takes on an A15 (issue 7).
static std::map<std::string, std::string> shortEmbeddedPaths(NSString *rel, const Bytes &image) {
    std::string up; for (size_t i = 1; i < rel.pathComponents.count; i++) up += "../";
    const bool rpath = encore_has_rpath(image, "@loader_path/" + up + "Frameworks")
        || (encore_is_executable(image) && encore_has_rpath(image, "@executable_path/" + up + "Frameworks"));
    const std::string prefix = rpath ? "@rpath/e/" : "@loader_path/" + up + kEmbeddedShort.UTF8String + "/";
    std::map<std::string, std::string> out;
    for (const char *p : kProvided) out[p] = prefix + fileName(p);
    return out;
}
static Bytes moveEmbedded(Bytes image, NSString *rel, std::set<std::string> &moved) {
    auto paths = embeddedPaths(rel);
    const bool program = encore_is_executable(image);
    if (encore_header_size(image, paths) > std::min(encore_header_room(image), program ? kHeaderLimit : UINT64_MAX)) {
        paths = shortEmbeddedPaths(rel, image);
        if (const uint64_t size = encore_header_size(image, paths); program && size > kHeaderLimit) image = encore_shorten_header(std::move(image), size - kHeaderLimit);
        if (const uint64_t size = encore_header_size(image, paths); program && size > kHeaderLimit)
            say(@"  %@: its header has %llu bytes, which %@ refuses on some phones", rel, size, ELSystemName());
    }
    return encore_move_libraries(std::move(image), paths, moved);
}
// On a rootful jailbreak the libraries are where apps look for them, except those of /System: it is read-only on some (palera1n's
// bindfs). Those are in a folder of ours, and the apps are told so. Install name -> path.
static const std::map<std::string, std::string> &relocatedPaths() {
    static const std::map<std::string, std::string> paths = [] {
        std::map<std::string, std::string> out;
        for (const char *p : kProvided) if (!strncmp(p, "/System/", 8)) out[p] = "/usr/lib/encore-lite/" + fileName(p);
        return out;
    }();
    return paths;
}
// The file to open on this system for a library an app names.
static std::string openPath(const std::string &library) {
    if (kEmbeds) for (const char *p : kProvided) if (library == p) return std::string(kLibraries.UTF8String) + "/" + fileName(p);
    auto it = relocatedPaths().find(library);
    return !kEmbeds && it != relocatedPaths().end() ? it->second : library;
}
// The app's entries in the list of apps that see the phone as it is; an entry covers the identifiers below it.
static NSArray<NSString *> *markersOf(NSString *identifier) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *part = identifier; part.length;) {
        NSString *marker = [kMarkers stringByAppendingPathComponent:part];
        if (access([kLibraries stringByAppendingPathComponent:marker].fileSystemRepresentation, F_OK) == 0) [out addObject:marker];
        NSRange dot = [part rangeOfString:@"." options:NSBackwardsSearch];
        part = dot.location == NSNotFound ? nil : [part substringToIndex:dot.location];
    }
    return out;
}

// ------------------------------------------------------------------------------------------------ rewriting

static std::unordered_set<std::string> readLines(NSString *path, bool firstWord) {
    std::unordered_set<std::string> out; std::ifstream in(path.fileSystemRepresentation); std::string line;
    if (!in) fail(@"missing %@", path);
    while (std::getline(in, line)) {
        if (firstWord) { std::istringstream words(line); std::string w; if (words >> w) out.insert(w); }
        else if (!line.empty()) {
            size_t tab = line.find('\t');       // provider path -> leaf name
            out.insert(encore_library_leaf(line.substr(0, tab)) + line.substr(tab));
        }
    }
    return out;
}

static RewriteSettings settingsFrom(NSString *data, NSString *compatLibrary) {
    RewriteSettings s; s.compatPath = kCompatName.UTF8String;
    s.runtimeHooks = kSystem->runtimeHooks;
    s.preferHostProviders = kSystem->major == 15;
    s.catalog = readLines([data stringByAppendingPathComponent:@"catalog.tsv"], false);
    s.forced = readLines([data stringByAppendingPathComponent:@"forced.txt"], true);
    s.splitOverlaySymbols = readLines([data stringByAppendingPathComponent:@"split-overlays.txt"], true);
    encore_read_library(readFile(compatLibrary), s.compatExports, s.reexportedLibraries);
    if (s.compatExports.empty()) fail(@"%@ exports nothing", compatLibrary);
    return s;
}

// Identifies what decides how a program is rewritten. A name an older library lacked is NULL in the apps patched with it, so they
// have to be rewritten when the library learns more.
static NSString *adapterOf(const RewriteSettings &s) {
    CC_SHA256_CTX c; CC_SHA256_Init(&c);
    auto add = [&](const std::string &t) { CC_SHA256_Update(&c, t.c_str(), (CC_LONG)t.size() + 1); };
    add(kEmbeds ? "21" : "19");               // the rules in rewrite.cpp: count up when they change
    for (auto *names : {&s.compatExports, &s.forced, &s.splitOverlaySymbols, &s.catalog}) {
        for (auto &n : std::set<std::string>(names->begin(), names->end())) add(n);
        add("");
    }
    for (auto &l : s.reexportedLibraries) add(l);
    if (!s.runtimeHooks.empty()) add(s.runtimeHooks);
    if (s.preferHostProviders) add("prefer-host 2");
    unsigned char h[32]; CC_SHA256_Final(h, &c);
    NSMutableString *hex = [NSMutableString string]; for (unsigned char b : h) [hex appendFormat:@"%02x", b]; return hex;
}

static void addFindings(Findings &f, std::istream &in) {
    std::string line;
    while (std::getline(in, line)) {
        size_t a = line.find('\t'), b = line.find('\t', a + 1);
        if (a == std::string::npos || b == std::string::npos) continue;
        std::string kind = line.substr(0, a), leaf = line.substr(a + 1, b - a - 1), name = line.substr(b + 1);
        if (kind == "unresolved" || kind == "unavailable") f.missing[leaf].insert(name);
        if (kind == "unavailable") f.unavailable.insert(leaf);
        if (kind == "overlay") f.overlay[leaf].insert(name);
    }
}

// Asks this system about every symbol the app's binaries require from it. Loading libraries runs their initializers, so
// this happens in a process of its own.
static int probe(NSString *app) {
    auto exports = encore_cache_exports();
    struct Library { void *handle, *overlay; };
    std::map<std::string, Library> libraries;
    std::set<std::string> printed;
    auto line = [&](const char *kind, const std::string &leaf, const std::string &name) {
        std::string s = std::string(kind) + "\t" + leaf + "\t" + name;
        if (printed.insert(s).second) puts(s.c_str());
    };
    // Our companion libraries may re-export EncoreApps16, which must not be dlopen'd into this process. Read their
    // exported symbols straight from the files instead.
    auto packaged = [](const std::string &lib) {
        for (const char *p : kProvided) if (lib == p) return true;
        return false;
    };
    std::map<std::string, std::pair<std::unordered_set<std::string>, std::vector<std::string>>> packaged_exports;
    std::function<bool(const std::string &, const std::string &)> packagedHas;
    packagedHas = [&](const std::string &lib, const std::string &name) -> bool {
        auto it = packaged_exports.find(lib);
        if (it == packaged_exports.end()) {
            std::unordered_set<std::string> symbols; std::vector<std::string> reexports;
            try { encore_read_library(readFile(@(openPath(lib).c_str())), symbols, reexports); } catch (...) {}
            it = packaged_exports.emplace(lib, std::make_pair(std::move(symbols), std::move(reexports))).first;
        }
        if (it->second.first.count(name)) return true;
        for (const auto &r : it->second.second) {
            std::string target = r;
            if (!target.compare(0, 13, "@loader_path/")) target = "/usr/lib/" + target.substr(13);
            if (packaged(target) || !target.compare(0, 15, "/usr/lib/encore")) { if (packagedHas(target, name)) return true; }
            else if (exports->has(target, name)) return true;
        }
        return false;
    };
    for (NSString *rel in filesBelow(app)) @autoreleasepool {
        NSString *path = [app stringByAppendingPathComponent:rel];
        if (!looksLikeMacho(path)) continue;
        ImportTable t;
        try {
            const Bytes program = readFile(path); t = encore_parse_imports(program);
            try { for (auto &e : encore_parse_reexports(program)) t.entries.push_back(std::move(e)); } catch (const std::runtime_error &) {}
        } catch (const std::runtime_error &) { continue; }
        for (auto &e : t.entries) {
            const std::string lib = encore_present_path(e.library, *exports);
            if (lib.compare(0, 16, "/System/Library/") && lib.compare(0, 9, "/usr/lib/")) continue;
            if (lib.find("EncoreApps16") != std::string::npos || !lib.compare(0, 15, "/usr/lib/encore")) continue;
            bool unlisted = !exports->listed(lib);
            if (e.weak && !unlisted) continue;
            if (packaged(lib)) {
                if (!packagedHas(lib, e.name)) line("unresolved", encore_library_leaf(lib), e.name);
                continue;
            }
            auto it = libraries.find(lib);
            if (it == libraries.end()) {
                Library l = {dlopen(openPath(lib).c_str(), RTLD_LAZY | RTLD_LOCAL), nullptr};
                if (!lib.compare(0, 8, "/System/")) l.overlay = dlopen(("/usr/lib/swift/libswift" + lib.substr(lib.rfind('/') + 1) + ".dylib").c_str(), RTLD_LAZY | RTLD_LOCAL);
                it = libraries.emplace(lib, l).first;
            }
            const Library &l = it->second; const std::string leaf = encore_library_leaf(lib);
            const char *key = e.name.c_str() + (e.name[0] == '_');
            if (e.name == "dyld_stub_binder") continue;
            if (!l.handle) { line(e.weak ? "unresolved" : "unavailable", leaf, e.name); continue; }
            // dlsym also looks in what the library links. dyld does not when it binds: libc++ of iOS 16 links libc++abi but passes on less of it.
            if (dlsym(l.handle, key) && (unlisted || exports->has(lib, e.name))) continue;
            if (!e.weak && l.overlay && dlsym(l.overlay, key)) { line("overlay", leaf, e.name); if (!unlisted) continue; }
            line("unresolved", leaf, e.name);
        }
    }
    fflush(stdout);
    _exit(0);       // skip the frameworks' own teardown
}

static NSArray<NSString *> *widgetExtensions(NSString *app) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *rel in filesBelow(app)) {
        NSString *folder = rel.stringByDeletingLastPathComponent;
        if (![rel.lastPathComponent isEqual:@"Info.plist"] || ![folder.pathExtension isEqual:@"appex"]) continue;
        id extension = infoOf([app stringByAppendingPathComponent:folder])[@"NSExtension"];
        if ([extension isKindOfClass:NSDictionary.class] && [text(extension[@"NSExtensionPointIdentifier"]) isEqual:@"com.apple.widgetkit-extension"])
            [out addObject:[folder stringByAppendingString:@"/"]];
    }
    return out;
}

struct Signing { NSData *entitlements; NSString *identifier; };

// The original entitlements plus what a rewritten binary needs, and the original identifier.
static Signing signingFor(const Bytes &d) {
    NSMutableDictionary *merged = [NSMutableDictionary dictionary]; NSString *identifier = nil;
    auto u32 = [&](size_t at) -> uint32_t { if (at + 4 > d.size()) return 0; uint32_t v; memcpy(&v, d.data() + at, 4); return v; };
    size_t at = 32, signature = 0;
    for (uint32_t i = 0, n = u32(16); i < n && u32(at + 4) >= 8; i++, at += u32(at + 4)) if (u32(at) == 0x1d) signature = u32(at + 8);
    if (signature && ntohl(u32(signature)) == 0xfade0cc0) {
        for (uint32_t i = 0, n = ntohl(u32(signature + 8)); i < n && i < 64; i++) {
            size_t blob = signature + ntohl(u32(signature + 16 + i * 8)); uint32_t size = ntohl(u32(blob + 4));
            if (size < 44 || blob + size > d.size()) continue;
            if (ntohl(u32(blob)) == 0xfade0c02 && !identifier) {            // code directory
                uint32_t offset = ntohl(u32(blob + 20));
                if (offset < size) identifier = [[NSString alloc] initWithBytes:d.data() + blob + offset length:strnlen((const char *)d.data() + blob + offset, size - offset) encoding:NSUTF8StringEncoding];
            }
            if (ntohl(u32(blob)) != 0xfade7171) continue;                   // entitlements
            id plist = [NSPropertyListSerialization propertyListWithData:[NSData dataWithBytes:d.data() + blob + 8 length:size - 8] options:0 format:nil error:nil];
            if ([plist isKindOfClass:NSDictionary.class]) [merged addEntriesFromDictionary:plist];
        }
    }
    // Not no-container: it replaces the app sandbox with a profile in which web views cannot start.
    [merged removeObjectForKey:@"com.apple.private.security.no-container"];
    for (NSString *k in @[@"platform-application", @"get-task-allow", @"run-unsigned-code", @"com.apple.private.skip-library-validation"]) merged[k] = @YES;
    return {[NSPropertyListSerialization dataWithPropertyList:merged format:NSPropertyListXMLFormat_v1_0 options:0 error:nil], identifier};
}

static void makeFolder(NSString *path);
// `stored`: the file its content was written to. The programs of a large app are 700 MB together, and iOS ends whoever keeps that in memory.
static bool isEmbedded(NSString *rel) { return [rel hasPrefix:[kEmbedded stringByAppendingString:@"/"]]; }
// What this phone's processor lacks of what apps use without asking.
static const Processor &processor() {
    static const Processor found = [] {
        auto knows = [](std::initializer_list<const char *> names) {
            for (const char *name : names) { int yes = 0; size_t size = sizeof yes; if (!sysctlbyname(name, &yes, &size, nullptr, 0) && yes) return true; }
            return false;
        };
        Processor p;
        p.crc = knows({"hw.optional.armv8_crc32", "hw.optional.arm.FEAT_CRC32"}); p.atomics = knows({"hw.optional.armv8_1_atomics", "hw.optional.arm.FEAT_LSE"});
        p.rcpc = knows({"hw.optional.arm.FEAT_LRCPC"}); p.rcpc2 = knows({"hw.optional.arm.FEAT_LRCPC2"});
        int kind = 0; size_t size = sizeof kind;
        p.ownSegment = sysctlbyname("hw.cpusubtype", &kind, &size, nullptr, 0) || kind != 2 /* CPU_SUBTYPE_ARM64E: the A12 and later */;
        return p;
    }();
    return found;
}
// Whether the app will run without ElleKit: on RootHide, unless it is turned on for the app, and where an exported one goes. The file is what the library
// itself looks for (shims/common/ElleKit.h), for tests.
static bool sExported;
static bool withoutHooks() { return ENCORE_JAILBREAK == ENCORE_ROOTHIDE || sExported || access("/private/var/tmp/encore-no-hooks", F_OK) == 0; }
// Whether it changed something. For what is signed again anyway, or gets that by this.
static bool fitProcessor(Bytes &program, NSString *rel, bool verbose) {
    const Fitted fitted = encore_fit_processor(program, processor());
    if (verbose && fitted.replaced) say(@"  %@: %zu instructions replaced that this phone does not have", rel, fitted.replaced);
    if (verbose && fitted.left) say(@"  %@: %zu instructions are left that this phone does not have", rel, fitted.left);
    return fitted.replaced;
}

struct Change { NSString *path; Bytes data; Signing signing; NSString *stored = nil; };
static Bytes contentOf(const Change &c) { return c.stored ? readFile(c.stored) : c.data; }
static void keep(Change &c, NSString *folder) {
    c.stored = [folder stringByAppendingPathComponent:c.path];
    makeFolder(c.stored.stringByDeletingLastPathComponent);
    encore_keep_link_data(c.data);
    writeFile(c.stored, c.data.data(), c.data.size(), nullptr); Bytes().swap(c.data);
}

// The program of an app and every library in it that it loads by itself, directly or through another. The others are only loaded when the
// app asks for them: one of ChatGPT's 400 is, for a feature few have, and an iPhone 8 could not decrypt it (issue 154). Or only an extension
// loads them, like Google's for sharing: the app opens without it (issue 350).
static std::set<std::string> loadedAtLaunch(NSString *app) {
    std::map<std::string, std::vector<std::string>> loads, named; std::vector<std::string> next;
    for (NSString *rel in filesBelow(app)) @autoreleasepool {
        NSString *path = [app stringByAppendingPathComponent:rel];
        if (!looksLikeMacho(path)) continue;
        int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW); Bytes d(32);
        bool read = fd >= 0 && pread(fd, d.data(), 32, 0) == 32;
        if (read) { uint32_t size; memcpy(&size, d.data() + 20, 4); read = size < (16 << 20); if (read) { d.resize(32 + size); read = pread(fd, d.data() + 32, size, 32) == (ssize_t)size; } }
        if (fd >= 0) close(fd);
        const std::string name = rel.UTF8String; uint32_t kind = 0; if (read) memcpy(&kind, d.data() + 12, 4);
        if (read) loads[name] = encore_loads(d);
        named[rel.lastPathComponent.UTF8String].push_back(name);
        if ((!read || kind == 2) && name.find(".appex/") == std::string::npos) next.push_back(name);       // MH_EXECUTE
    }
    std::set<std::string> out(next.begin(), next.end());
    while (!next.empty()) {
        const std::string one = next.back(); next.pop_back();
        for (auto &path : loads[one]) if (path[0] == '@') for (auto &file : named[path.substr(path.rfind('/') + 1)]) if (out.insert(file).second) next.push_back(file);
    }
    return out;
}

// The files of an app that change, by relative path. With `embedded`, the binaries load this package's libraries from the app, and
// it receives the install names of those that have to be there. `again`: the app was patched before, maybe by an older version.
// `folder`: where to write the changed files at once, or nil to have them in memory. It can be the app itself, if it is a copy.
static std::vector<Change> rewriteApp(NSString *app, const RewriteSettings &settings, const Findings &found, ExportSource &exports, bool verbose,
                                      std::set<std::string> *embedded, bool again = false, NSString *folder = nil) {
    std::vector<Change> changes;
    auto changed = [&](NSString *rel, Bytes data, Signing signing) {
        encore_keep_link_data(data);
        changes.push_back({rel, std::move(data), signing});
        if (folder) keep(changes.back(), folder);
    };
    NSArray *widgets = widgetExtensions(app); std::set<std::string> atLaunch;
    settings.passedOn.clear(); settings.lacksSpan = true;
    for (NSString *rel in filesBelow(app)) @autoreleasepool {
        NSString *path = [app stringByAppendingPathComponent:rel];
        if ([rel.lastPathComponent isEqual:@(kSpanLibrary)]) settings.lacksSpan = false;
        if (isEmbedded(rel) || ![rel containsString:@"Frameworks/"] || !looksLikeMacho(path)) continue;
        try {
            const Bytes library = readFile(path);
            if (encore_is_executable(library)) continue;
            for (auto &e : encore_parse_reexports(library)) settings.passedOn[encore_library_leaf(path.UTF8String)][e.name] = encore_present_path(e.library, exports);
        } catch (const std::exception &) {}
    }
    for (NSString *rel in filesBelow(app)) @autoreleasepool {
        if (isEmbedded(rel)) continue;          // ours: embed() puts them there
        NSString *path = [app stringByAppendingPathComponent:rel];
        if ([rel.pathExtension isEqual:@"metallib"]) {
            MetallibResult r = retarget(path);
            if (verbose && (r.converted || r.failed)) say(@"  %@: %d shaders converted%@", rel, r.converted, r.failed ? [NSString stringWithFormat:@", %d left", r.failed] : @"");
            if (!r.data.empty()) changed(rel, Bytes(r.data.begin(), r.data.end()), {});
            continue;
        }
        if (!looksLikeMacho(path)) continue;
        bool widget = false; for (NSString *w in widgets) widget |= [rel hasPrefix:w];
        RewriteReport report; bool present = false, prepared = false; Signing signing;
        report.collectStandIns = verbose;
        auto prepare = [&] {
            Bytes image = encore_present_libraries(readFile(path), exports, present);
            if (again) {                        // the rewriter knows the libraries by their usual names
                std::map<std::string, std::string> usual; std::set<std::string> moved;
                for (auto &p : relocatedPaths()) usual[p.second] = p.first;
                if (embedded) for (auto &paths : {embeddedPaths(rel, kEmbedded), shortEmbeddedPaths(rel, image)}) for (auto &p : paths) usual[p.second] = p.first;
                image = encore_move_libraries(std::move(image), usual, moved);
            }
            return image;
        };
        try {
            Bytes out = prepare(); prepared = true;
            if (encore_has_classic_fixups(out) && !encore_is_executable(out) && !encore_needs_rewrite(out, settings, found, exports))
                throw std::runtime_error("an older format, and nothing is missing");
            signing = signingFor(out);
            out = encore_rewrite_macho(std::move(out), settings, found, exports, widget, report);
            if (withoutHooks()) encore_name_fields(out);
            fitProcessor(out, rel, verbose);
            if (embedded) out = moveEmbedded(std::move(out), rel, *embedded);
            if (verbose) say(@"  %@: %d redirected, %d weak, %d stand-ins", rel, report.redirected, report.weakened, report.standIns);
            for (const auto &name : report.standInNames) say(@"    stand-in: %s", name.c_str());
            for (const auto &name : report.missingNames) say(@"    nothing provides: %s", name.c_str());
            changed(rel, std::move(out), signing);
        } catch (const std::runtime_error &e) {
            if (verbose) say(@"  %@: left as it is (%s)", rel, e.what());
            Bytes original = prepared ? prepare() : readFile(path);
            bool given = settings.preferHostProviders && encore_give_caches(original);
            given |= withoutHooks() && encore_name_fields(original);
            given |= fitProcessor(original, rel, verbose);
            // A binary that needs nothing from us (an Objective-C or prebuilt SDK framework) keeps its original file. Encrypted
            // is fine there: it was not re-signed, so iOS still decrypts it at runtime as the App Store delivered it. Only one
            // we must edit but cannot read (still encrypted) is fatal, and an extension is skipped rather than blocking the whole app.
            if (encore_is_encrypted(original) && [rel rangeOfString:@".appex/"].location == NSNotFound
                    && (encore_needs_rewrite(original, settings, found, exports) || (embedded && encore_requires(original, embeddedPaths(rel))))) {
                if (atLaunch.empty()) atLaunch = loadedAtLaunch(app);
                if (atLaunch.count(rel.UTF8String)) fail(@"%@ is still encrypted", rel);
                say(@"  %@: the app opens without it, what needs it will not work", rel);
            }
            // Left as it is, but what it loads from this package is not at the system's path.
            if (embedded && !encore_is_encrypted(original)) {
                std::set<std::string> moved; signing = signingFor(original); Bytes out = moveEmbedded(std::move(original), rel, moved);
                if (!moved.empty() || present || given) { embedded->insert(moved.begin(), moved.end()); changed(rel, std::move(out), signing); }
            } else if ((present || given) && !encore_is_encrypted(original)) { signing = signingFor(original); changed(rel, std::move(original), signing); }
        }
    }
    if (embedded && !embedded->empty()) embedded->insert(kCompatName.UTF8String);       // the others may need it
    return changes;
}

// For rootful jailbreaks, after rewriteApp: points what the app loads from relocatedPaths there, in files that change anyway and others.
static void relocate(NSString *app, std::vector<Change> &changes, NSString *folder = nil) {
    std::set<std::string> moved, seen;
    for (auto &c : changes) @autoreleasepool {
        seen.insert(c.path.UTF8String);
        Bytes data = contentOf(c); std::set<std::string> here;
        if (!encore_is_macho(data)) continue;
        data = encore_move_libraries(std::move(data), relocatedPaths(), here);
        if (here.empty()) continue;
        c.data = std::move(data);
        if (folder) keep(c, folder);
    }
    for (NSString *rel in filesBelow(app)) @autoreleasepool {
        NSString *path = [app stringByAppendingPathComponent:rel];
        if (seen.count(rel.UTF8String) || !looksLikeMacho(path)) continue;
        Bytes original = readFile(path);
        if (encore_is_encrypted(original)) continue;
        std::set<std::string> found; Signing signing = signingFor(original); Bytes out = encore_move_libraries(std::move(original), relocatedPaths(), found);
        if (found.empty()) continue;
        changes.push_back({rel, std::move(out), signing});
        if (folder) keep(changes.back(), folder);
    }
}

// ---------------------------------------------------------------------------------------------- installed apps

// `decrypted`: the control app installed it from decrypt.day (tweak/app/Install.m). It has no encryption to know it by, and its
// signatures do not fit the decrypted code: also one for iOS 16 has to be signed again. `waits`: that is still to be done.
// `outside`: an app for iOS 17 or 18 that something else installed and nobody adapted yet, TrollStore for example (issue 21). It is not
// encrypted either, and is treated like those.
// `fits`: its Info.plist asks for a newer iOS, but nothing in it does.
// `hidden`: it needs a patch, and neither its Info.plist nor its program tells. EncoreLaunch has to be told (publish).
struct App { NSString *path, *identifier, *name, *version, *minimum, *executable; int major; bool decrypted, waits, outside, needsNewer, fits, hidden; };
enum Condition { Store, Patched, Foreign, Unreadable };

static NSString *recordFolder(NSString *identifier) { return [[kState stringByAppendingPathComponent:@"apps"] stringByAppendingPathComponent:identifier]; }
static NSDictionary *recordOf(NSString *identifier) { return [NSDictionary dictionaryWithContentsOfFile:[recordFolder(identifier) stringByAppendingPathComponent:@"record.plist"]]; }

// A file for each app that waits, created by the control app before it installs the app. It has the path of the copy that is being
// replaced, if there is one: that copy does not wait. launch/Waiting.h reads it too.
static NSString *waitingMark(NSString *identifier) { return [onPhone(@"/private/var/tmp/encore-decrypted") stringByAppendingPathComponent:identifier]; }
static bool marked(NSString *identifier, NSString *path) {
    NSString *replaced = [NSString stringWithContentsOfFile:waitingMark(identifier) encoding:NSUTF8StringEncoding error:nil];
    return replaced && ![replaced.stringByStandardizingPath isEqual:path.stringByStandardizingPath];
}

static Condition conditionOf(const App &a, uint32_t *built = nullptr);
// The iOS a program or library was built for, as 0x00MMmmpp, or 0.
static uint32_t builtFor(NSString *path) {
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW);
    if (fd < 0) return 0;
    uint32_t header[8] = {0}, built = 0; Bytes d;
    if (pread(fd, header, 32, 0) == 32 && header[0] == 0xFEEDFACF && header[5] < (16 << 20)) { d.resize(header[5]); if (pread(fd, d.data(), d.size(), 32) != (ssize_t)d.size()) d.clear(); }
    close(fd);
    for (size_t at = 0, i = 0; i < header[4] && at + 16 <= d.size(); i++) {
        uint32_t c[4]; memcpy(c, d.data() + at, 16);
        if (c[0] == 0x32) built = c[3];                     // LC_BUILD_VERSION
        else if (c[0] == 0x25) built = c[2];                // LC_VERSION_MIN_IPHONEOS
        if (c[1] < 8) break;
        at += c[1];
    }
    return built;
}
// The header and load commands of a program, or nothing.
static Bytes commandsOf(NSString *path) {
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW); Bytes d(32); uint32_t header[8] = {0};
    if (fd < 0) return {};
    bool ok = pread(fd, header, 32, 0) == 32 && header[0] == 0xFEEDFACF && header[5] < (16 << 20);
    if (ok) { memcpy(d.data(), header, 32); d.resize(32 + header[5]); ok = pread(fd, d.data() + 32, header[5], 32) == (ssize_t)header[5]; }
    close(fd);
    return ok ? d : Bytes();
}
// The App Store makes the app fit the iOS the phone reports: for 26 and later without the library that has Span for older ones, also when the
// app is for iOS 16. It ends as it is opened then (Gemini, Grok, ChatGPT's widgets).
static bool spanLeftOut(NSString *app, NSString *program) {
    if (!access([[app stringByAppendingPathComponent:@"Frameworks"] stringByAppendingPathComponent:@(kSpanLibrary)].fileSystemRepresentation, F_OK)) return false;
    try { const Bytes d = commandsOf(program); return !d.empty() && encore_loads_span(d); } catch (const std::exception &) { return false; }
}
static const uint32_t kSpanSystem = 26 << 16;               // the iOS that has Span itself

// The newest iOS a library in the app was built for, if this iOS lacks something that library cannot start without. Otherwise 0. The program can
// say iOS 16 all the same: 28 of HEPIQ's frameworks are for iOS 17, and it ended as it was opened. Kept until its frameworks change: this is asked for
// every app that is not patched, again and again.
static uint32_t librariesNeed(NSString *app, uint32_t host) {
    static std::mutex one; static std::map<std::string, uint32_t> known; static std::unique_ptr<ExportSource> exports;
    NSString *folder = [app stringByAppendingPathComponent:@"Frameworks"]; struct stat st;
    if (stat(folder.fileSystemRepresentation, &st)) return 0;
    const std::string key = std::string(folder.fileSystemRepresentation) + ' ' + std::to_string(st.st_mtimespec.tv_sec) + '.' + std::to_string(st.st_mtimespec.tv_nsec);
    std::lock_guard<std::mutex> lock(one);
    if (auto it = known.find(key); it != known.end()) return it->second;
    uint32_t newest = 0; bool lacks = false, whole = true;
    for (NSString *n in [NSFileManager.defaultManager contentsOfDirectoryAtPath:folder error:nil]) @autoreleasepool {
        NSString *path = [folder stringByAppendingPathComponent:n];
        if ([n.pathExtension isEqual:@"framework"]) {
            NSString *program = text(infoOf(path)[@"CFBundleExecutable"]);
            path = [path stringByAppendingPathComponent:program.length ? program : n.stringByDeletingPathExtension];
        } else if (![n.pathExtension isEqual:@"dylib"]) continue;
        const uint32_t built = builtFor(path);
        whole = whole && built;                             // it may be arriving still
        if (spanLeftOut(app, path)) { newest = std::max(newest, kSpanSystem); lacks = true; }
        if (built <= host) continue;
        newest = std::max(newest, built);
        if (lacks) continue;
        try { if (!exports) exports = encore_cache_exports(); lacks = encore_lacks(readFile(path), *exports); } catch (const std::exception &) {}
    }
    const uint32_t need = lacks ? newest : 0;
    if (whole) known[key] = need;
    return need;
}
// Whether iOS ends the program as it is opened, because it names a function that this iOS does not have. It can say that it runs here all the same:
// Linktree is for iOS 15.5, and a library in its program was built with a C++ function of iOS 18 (issue 318). Only for programs with chained fixups, for
// those iOS looks up all names at once. Of a program that can have hundreds of megabytes, this reads the load commands and that list.
static bool programLacks(NSString *path) {
    static std::mutex one; static std::unique_ptr<ExportSource> exports;
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW); struct stat st;
    if (fd < 0) return false;
    if (fstat(fd, &st)) { close(fd); return false; }
    Bytes d = commandsOf(path);
    uint32_t count = 0, built = 0, list[2] = {0}; size_t names = 0;
    if (!d.empty()) memcpy(&count, d.data() + 16, 4);
    for (size_t at = 32, i = 0; i < count && at + 16 <= d.size(); i++) {
        uint32_t c[4]; memcpy(c, d.data() + at, 16);
        if (c[1] < 8) break;
        if (c[0] == 0x32 && at + 20 <= d.size()) memcpy(&built, d.data() + at + 16, 4);         // LC_BUILD_VERSION: what it was made with
        if (c[0] == 0x80000034) { names = at; memcpy(list, c + 2, 8); }                         // LC_DYLD_CHAINED_FIXUPS
        at += c[1];
    }
    bool found = names && list[1] && list[1] < (128u << 20) && (off_t)list[0] + list[1] <= st.st_size;
    if (found) {                                                // the list right behind the load commands
        const uint32_t place = (uint32_t)((d.size() + 15) & ~(size_t)15);
        memcpy(d.data() + names + 8, &place, 4); d.resize(place + list[1]);
        found = pread(fd, d.data() + place, list[1], list[0]) == (ssize_t)list[1];
    }
    close(fd);
    if (!found || (built && built <= hostVersion())) return false;
    std::lock_guard<std::mutex> lock(one);
    try { if (!exports) exports = encore_cache_exports(); return encore_lacks(d, *exports); } catch (const std::exception &) { return false; }
}
// Kept from one run to the next in programs.plist, as this is asked for every app that is not patched. Written only when something is new: a change
// in this folder can start the next run (RootHide).
static NSString *statePath(NSString *name);
static bool programLacksKept(const App &a) {
    static std::mutex one; static NSMutableDictionary *known;
    NSString *program = [a.path stringByAppendingPathComponent:a.executable], *file = statePath(@"programs.plist"); struct stat st;
    if (stat(program.fileSystemRepresentation, &st)) return false;
    NSString *now = [NSString stringWithFormat:@"%lld %lld %u", (long long)st.st_mtimespec.tv_sec, (long long)st.st_size, hostVersion()];
    std::lock_guard<std::mutex> lock(one);
    if (!known) known = [NSMutableDictionary dictionaryWithContentsOfFile:file] ?: [NSMutableDictionary dictionary];
    NSArray *old = known[a.path];
    if ([old isKindOfClass:NSArray.class] && old.count == 2 && [old[0] isEqual:now]) return [old[1] boolValue];
    const bool lacks = programLacks(program);
    known[a.path] = @[now, @(lacks)];
    for (NSString *path in known.allKeys) if (access(path.fileSystemRepresentation, F_OK)) [known removeObjectForKey:path];
    [known writeToFile:file atomically:YES];                    // the control app may not, and does not need to
    return lacks;
}
// The same for the app as a whole: its libraries and its program.
static uint32_t appNeeds(const App &a, uint32_t host) {
    const uint32_t need = std::max(librariesNeed(a.path, host), spanLeftOut(a.path, [a.path stringByAppendingPathComponent:a.executable]) ? kSpanSystem : 0);
    return need || !programLacksKept(a) ? need : ((host >> 16) + 1) << 16;         // a newer one, which is not known: its Info.plist is wrong
}
static std::vector<App> installedApps() {
    const uint32_t host = hostVersion();
    std::vector<App> out; NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *uuid in [fm contentsOfDirectoryAtPath:kApps error:nil]) {
        NSString *folder = [kApps stringByAppendingPathComponent:uuid];
        for (NSString *n in [fm contentsOfDirectoryAtPath:folder error:nil]) {
            if (![n.pathExtension isEqual:@"app"]) continue;
            NSString *path = [folder stringByAppendingPathComponent:n]; NSDictionary *i = infoOf(path);
            App a = {path, text(i[@"CFBundleIdentifier"]), text(i[@"CFBundleDisplayName"] ?: i[@"CFBundleName"]), text(i[@"CFBundleVersion"]), text(i[@"MinimumOSVersion"]), text(i[@"CFBundleExecutable"]), 0, false, false, false, false, false, false};
            if (!a.identifier.length || !a.executable.length) continue;
            if (!a.name.length) a.name = n.stringByDeletingPathExtension;
            const uint32_t minimum = ELVersionNumber(a.minimum);
            a.major = minimum >> 16;
            a.needsNewer = minimum > host;
            if (ELAppleIdentifier(a.identifier)) continue;      // not supported
            NSDictionary *record = a.identifier.length ? recordOf(a.identifier) : nil;
            a.waits = a.identifier.length && marked(a.identifier, path);
            a.decrypted = a.waits || ([record[@"decrypted"] boolValue] && [path isEqual:record[@"path"]] && [a.version isEqual:record[@"version"]]);
            // Info.plist may ask for more than the program does: the App Store thins apps for the iOS that the phone reports and puts
            // that there. Such an app runs here as it is. One that was patched although it does is still looked after.
            uint32_t built = 0;
            if ((host >> 16) == 15 && ELFixtureBundle(a.identifier)) {
                // The iOS 15.6 fixture is forced through the normal update path even though its Info.plist already says 15.6,
                // so rollback and repatching work. Other apps use the ordinary minimum-version path.
                a.needsNewer = true;
                a.decrypted = true;
                a.outside = true;
            } else if (!a.needsNewer) {
                // It was patched before (not only signed again), or it asks for an iOS that its libraries do not run on.
                const bool before = record && (![record[@"decrypted"] boolValue] || [record[@"needed"] boolValue]);
                const uint32_t need = !before && (a.waits || !a.decrypted) && conditionOf(a) == Store ? appNeeds(a, host) : 0;
                a.needsNewer = a.hidden = before || need;
                if (need) a.minimum = [NSString stringWithFormat:@"%u.%u", need >> 16, need >> 8 & 255];
            } else if (a.needsNewer) {
                const Condition condition = conditionOf(a, &built);
                // With a record it was patched before, because it was asked for or by an older version, and stays an app that is: it may count on
                // what the patch brings, such as not seeing the jailbreak (HEPIQ). Without this an update on iOS 17 took the patch away.
                if (condition != Patched && built && built <= host) {
                    if (record || appNeeds(a, host)) a.hidden = true;
                    else { a.needsNewer = false; a.fits = true; }
                }
                if (a.needsNewer && !a.decrypted && condition == Foreign) a.decrypted = a.outside = true;
            }
            out.push_back(a);
        }
    }
    std::sort(out.begin(), out.end(), [](const App &a, const App &b) { return [a.name caseInsensitiveCompare:b.name] == NSOrderedAscending; });
    return out;
}
// Reads the load commands only: this runs for every newer app each time something is installed.
// `built`: the iOS the program was built for, as 0x00MMmmpp, if it says.
static Condition conditionOf(const App &a, uint32_t *built) {
    int fd = open([a.path stringByAppendingPathComponent:a.executable].fileSystemRepresentation, O_RDONLY | O_NOFOLLOW);
    if (fd < 0) return Unreadable;
    uint32_t header[8] = {0}; Bytes d;
    bool ok = pread(fd, header, 32, 0) == 32 && header[0] == 0xFEEDFACF && header[5] < (16 << 20);
    if (ok) { d.resize(header[5]); ok = pread(fd, d.data(), d.size(), 32) == (ssize_t)d.size(); }
    close(fd);
    if (!ok) return Unreadable;
    bool patched = false, encrypted = false;
    for (size_t at = 0, i = 0; i < header[4] && at + 24 <= d.size(); i++) {
        uint32_t c[6]; memcpy(c, d.data() + at, 24);
        if (c[1] < 8 || at + c[1] > d.size()) return Unreadable;
        if (c[0] == 0x2c && c[4]) encrypted = true;         // LC_ENCRYPTION_INFO_64, cryptid
        if (built && (c[0] == 0x32 || c[0] == 0x25)) *built = c[0] == 0x32 ? c[3] : c[2];    // LC_BUILD_VERSION, LC_VERSION_MIN_IPHONEOS
        if (c[0] == 0xc && c[2] < c[1]) {
            const char *name = (const char *)d.data() + at + c[2]; std::string library(name, strnlen(name, c[1] - c[2]));
            patched |= !library.compare(0, 15, "/usr/lib/Encore") || library.find("/encore-lite/EncoreApps16.dylib") != std::string::npos
                || library.find("/e/EncoreApps16.dylib") != std::string::npos;
        }
        at += c[1];
    }
    if (encrypted || a.waits || (a.outside && !patched)) return Store;
    return patched || a.decrypted ? Patched : Foreign;                     // Foreign: decrypted by something else, or on another library
}
// Asked for: patch it although it would run as it is. Its record keeps it that way afterwards.
static App patchedAnyway(App a) {
    if (!a.fits) return a;
    a.fits = false; a.needsNewer = true;
    if (!a.decrypted && conditionOf(a) == Foreign) a.decrypted = a.outside = true;
    return a;
}
static App findApp(NSString *identifier) {
    for (auto &a : installedApps()) if ([a.identifier isEqual:identifier]) return a;
    fail(@"%@ is not installed", identifier);
}
static void remove(NSString *path) { [NSFileManager.defaultManager removeItemAtPath:path error:nil]; }
static void makeFolder(NSString *path) {
    NSError *error;
    if (![NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:&error])
        fail(@"cannot create %@: %@", path, [error.userInfo[NSUnderlyingErrorKey] localizedDescription] ?: error.localizedDescription);
}
// The app and its extensions.
static void stopApp(const App &a) {
    std::vector<int> pids(8192); int n = proc_listallpids(pids.data(), (int)(pids.size() * sizeof(int)));
    NSString *folder = [a.path.stringByResolvingSymlinksInPath stringByAppendingString:@"/"];
    for (int i = 0; i < n; i++) {
        char path[4096]; int length = proc_pidpath(pids[i], path, sizeof path);
        if (length > 0 && [@(path).stringByResolvingSymlinksInPath hasPrefix:folder]) kill(pids[i], SIGKILL);
    }
}

static void linkShort(NSString *app, const struct stat *like) {
    NSString *link = [app stringByAppendingPathComponent:kEmbeddedShort];
    unlink(link.fileSystemRepresentation);
    if (symlink(kEmbedded.lastPathComponent.fileSystemRepresentation, link.fileSystemRepresentation)) fail(@"cannot create %@: %s", link, strerror(errno));
    if (like) (void)lchown(link.fileSystemRepresentation, like->st_uid, like->st_gid);
}
// Dopamine's RootHide trusts our signature on an app only if this file is beside it. Without it the app does not open, and leaves no crash
// report (issues 7 and 10). TrollStore Lite makes the same file: one that was there before stays when the app is restored.
static NSString *trustMarker(const App &a) { return [a.path.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"_TrollStoreLite"]; }
static bool makeTrustMarker(const App &a) {             // says whether it was missing
    if (ENCORE_JAILBREAK != ENCORE_ROOTHIDE) return false;
    int fd = open(trustMarker(a).fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0644);
    if (fd < 0) { if (errno != EEXIST) fail(@"cannot create %@: %s", trustMarker(a), strerror(errno)); return false; }
    close(fd);
    return true;
}
// The libraries look for the jailbreak's function hook. Its folder has a new name after each RootHide jailbreak.
static void noteRoot(const App &a, const struct stat &like) {
    if (ENCORE_JAILBREAK != ENCORE_ROOTHIDE) return;
    const char *root = jailbreakRoot().fileSystemRepresentation;
    writeFile([[a.path stringByAppendingPathComponent:kEmbedded] stringByAppendingPathComponent:kRootNote], root, strlen(root), &like);
}
// Copies the package's files an app needs into it: `names` is relative to kLibraries and to kEmbedded.
static void embed(const App &a, NSArray<NSString *> *names) {
    struct stat like, folder;
    if (stat([a.path stringByAppendingPathComponent:a.executable].fileSystemRepresentation, &like) || stat(a.path.fileSystemRepresentation, &folder)) fail(@"%@ cannot be read", a.name);
    for (NSString *name in names) @autoreleasepool {
        NSString *rel = [kEmbedded stringByAppendingPathComponent:name], *at = a.path;
        for (NSString *part in rel.stringByDeletingLastPathComponent.pathComponents) {
            at = [at stringByAppendingPathComponent:part];
            if (!mkdir(at.fileSystemRepresentation, 0755)) (void)lchown(at.fileSystemRepresentation, folder.st_uid, folder.st_gid);
            else if (errno != EEXIST) fail(@"cannot create %@: %s", at, strerror(errno));
        }
        Bytes b = readFile([kLibraries stringByAppendingPathComponent:name]);
        writeFile([a.path stringByAppendingPathComponent:rel], b.data(), b.size(), &like);
    }
    if (names.count) linkShort(a.path, &folder);
    if (names.count) noteRoot(a, like);
}
// ---- texts that iOS 15 can read
// Since iOS 16 an app may have one file with a text in all languages (Localizable.loctable) in place of a folder for each language with a
// file in it. iOS 15 finds nothing then, and the app shows the names of its texts (Claude). The same texts in the older files:
// strings, and for those that depend on a number stringsdict. `body` gets the place of each, below the app, and what is in it.
static void eachOlderText(NSString *app, const std::function<void(NSString *rel, NSDictionary *contents)> &body) {
    for (NSString *rel in filesBelow(app)) @autoreleasepool {
        if (![rel.pathExtension isEqual:@"loctable"] || isEmbedded(rel)) continue;
        NSDictionary *all = [NSDictionary dictionaryWithContentsOfFile:[app stringByAppendingPathComponent:rel]];
        NSString *folder = rel.stringByDeletingLastPathComponent, *name = rel.lastPathComponent.stringByDeletingPathExtension;
        for (NSString *language in all) {
            NSDictionary *texts = all[language];
            if ([language isEqual:@"LocProvenance"] || [language containsString:@"/"] || ![texts isKindOfClass:NSDictionary.class]) continue;
            NSMutableDictionary *plain = [NSMutableDictionary dictionary], *counted = [NSMutableDictionary dictionary];
            for (id key in texts) {
                if ([texts[key] isKindOfClass:NSString.class]) plain[key] = texts[key];
                else if ([texts[key] isKindOfClass:NSDictionary.class]) counted[key] = texts[key];
            }
            NSString *to = [[folder stringByAppendingPathComponent:[language stringByAppendingPathExtension:@"lproj"]] stringByAppendingPathComponent:name];
            if (plain.count) body([to stringByAppendingPathExtension:@"strings"], plain);
            if (counted.count) body([to stringByAppendingPathExtension:@"stringsdict"], counted);
        }
    }
}
// Those that the app does not have itself. `ours`: made for it before.
static NSArray<NSString *> *olderTexts(NSString *app, NSArray *ours = nil) {
    NSMutableArray *out = [NSMutableArray array];
    if (!kSystem || kSystem->major != 15) return out;
    eachOlderText(app, [&](NSString *rel, NSDictionary *) {
        struct stat st; if ([ours containsObject:rel] || lstat([app stringByAppendingPathComponent:rel].fileSystemRepresentation, &st)) [out addObject:rel];
    });
    return out;
}
static void writeOlderTexts(NSString *app, NSString *executable, NSArray<NSString *> *names) {
    if (!names.count) return;
    struct stat like, folder; NSSet *wanted = [NSSet setWithArray:names];
    if (stat([app stringByAppendingPathComponent:executable].fileSystemRepresentation, &like) || stat(app.fileSystemRepresentation, &folder)) fail(@"%@ cannot be read", app);
    like.st_mode = (like.st_mode & ~07777) | 0644;
    eachOlderText(app, [&](NSString *rel, NSDictionary *contents) {
        if (![wanted containsObject:rel]) return;
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:contents format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
        NSString *path = [app stringByAppendingPathComponent:rel], *at = path.stringByDeletingLastPathComponent;
        if (!data) return;
        if (!mkdir(at.fileSystemRepresentation, 0755)) (void)lchown(at.fileSystemRepresentation, folder.st_uid, folder.st_gid);
        else if (errno != EEXIST) fail(@"cannot create %@: %s", at, strerror(errno));
        writeFile(path, data.bytes, data.length, &like);
    });
    say(@"  %lu files with texts for iOS 15", (unsigned long)names.count);
}
static void removeOlderTexts(NSString *app, NSArray<NSString *> *names) {
    for (NSString *rel in names) {
        if (![rel containsString:@".lproj/"] || [rel containsString:@".."]) continue;
        NSString *path = [app stringByAppendingPathComponent:rel];
        unlink(path.fileSystemRepresentation); rmdir(path.stringByDeletingLastPathComponent.fileSystemRepresentation);       // if nothing else is in it
    }
}

// Identifies the version of the embedded files.
static NSString *digestOf(NSArray<NSString *> *names) {
    static NSMutableDictionary<NSString *, NSString *> *known = [NSMutableDictionary dictionary];       // asked for each app, and they are large
    NSMutableString *s = [NSMutableString string];
    @synchronized (known) { for (NSString *n in names) {
        if (!known[n]) known[n] = sha256([kLibraries stringByAppendingPathComponent:n]);
        [s appendFormat:@"%@ %@\n", known[n], n];
    } }
    if (ENCORE_JAILBREAK == ENCORE_ROOTHIDE) [s appendString:jailbreakRoot()];
    return s;
}
// On RootHide: the libraries in the app are these, but the jailbreak's folder has another name since. That is no update: without the new
// name they do not find the function hooks.
static bool onlyMoved(NSString *now, id recorded) {
    if (ENCORE_JAILBREAK != ENCORE_ROOTHIDE || ![recorded isKindOfClass:NSString.class] || [now isEqual:recorded]) return false;
    return [recorded hasPrefix:[now substringToIndex:now.length - jailbreakRoot().length]];
}

// Puts the kept files back. The main program goes last in both directions, so its state tells whether a swap finished.
static void putBack(const App &a, NSDictionary *record) {
    NSString *originals = [recordFolder(a.identifier) stringByAppendingPathComponent:@"originals"];
    for (NSString *rel in record[@"files"]) @autoreleasepool {
        // Until 0.4.5 an update of the package listed our own libraries as files of the app. If the App Store's files were back
        // already their folder was gone, and the app could never be adapted again (Gemini, eBay, Kindle).
        if (isEmbedded(rel)) continue;
        NSString *from = [originals stringByAppendingPathComponent:rel]; struct stat st;
        if (stat(from.fileSystemRepresentation, &st)) fail(@"the kept copy of %@ is missing", rel);
        Bytes b = readFile(from);
        writeFile([a.path stringByAppendingPathComponent:rel], b.data(), b.size(), &st);
    }
    if ([record[@"trustMarker"] boolValue]) unlink(trustMarker(a).fileSystemRepresentation);
    removeOlderTexts(a.path, record[@"texts"]);
    if (![record[@"embedded"] count]) return;
    unlink([a.path stringByAppendingPathComponent:kEmbeddedShort].fileSystemRepresentation);
    remove([a.path stringByAppendingPathComponent:kEmbedded]);
    rmdir([a.path stringByAppendingPathComponent:kEmbedded.stringByDeletingLastPathComponent].fileSystemRepresentation);     // if nothing else is in it
}
static bool describes(NSDictionary *record, const App &a) { return [a.path isEqual:record[@"path"]] && [a.version isEqual:record[@"version"]]; }

static bool rebuildPlain(const App &app, NSDictionary *record) {
    return kSystem->fromOriginals && app.decrypted && app.needsNewer && [record[@"decrypted"] boolValue] &&
           !record[@"discarded"] && describes(record, app);
}

static bool needsSignedUpdate(const App &app, NSDictionary *record) {
    return rebuildPlain(app, record) && ![record[@"signedInputs"] boolValue];
}

static void thinPrograms(NSString *copy) {
    for (NSString *rel in filesBelow(copy)) @autoreleasepool {
        NSString *path = [copy stringByAppendingPathComponent:rel]; struct stat status;
        if (!isUniversal(path) || stat(path.fileSystemRepresentation, &status)) continue;
        Bytes part = arm64Part(readFile(path));
        if (!part.empty()) writeFile(path, part.data(), part.size(), &status);
    }
}

static void stagePlainInputs(const App &app, NSDictionary *record, NSString *directory, NSString *folder) {
    NSString *originals = [directory stringByAppendingPathComponent:@"originals"];
    NSMutableSet *kept = [NSMutableSet setWithArray:record[@"files"]];
    if (![kept containsObject:app.executable]) fail(@"the original program of %@ is missing", app.name);
    for (NSString *rel in filesBelow(app.path)) @autoreleasepool {
        if (isEmbedded(rel)) continue;
        bool recorded = [kept containsObject:rel];
        NSString *source = [(recorded ? originals : app.path) stringByAppendingPathComponent:rel];
        if (!recorded && ![rel.lastPathComponent isEqual:@"Info.plist"] && ![rel.pathExtension isEqual:@"metallib"] &&
            !looksLikeMacho(source) && !isUniversal(source)) continue;
        NSString *to = [folder stringByAppendingPathComponent:rel]; struct stat status;
        makeFolder(to.stringByDeletingLastPathComponent);
        if (lstat(source.fileSystemRepresentation, &status) || !S_ISREG(status.st_mode) ||
            copyfile(source.fileSystemRepresentation, to.fileSystemRepresentation, nullptr, COPYFILE_DATA | COPYFILE_CLONE | COPYFILE_NOFOLLOW))
            fail(@"cannot stage %@", rel);
        [kept removeObject:rel];
    }
    for (NSString *rel in kept) if (!isEmbedded(rel)) fail(@"%@ disappeared during the update", rel);
    thinPrograms(folder);
    NSString *program = [folder stringByAppendingPathComponent:app.executable];
    if (!looksLikeMacho(program) || encore_is_encrypted(commandsOf(program))) fail(@"%@ has no plain program to update", app.name);
}

static void includePlainPrograms(std::vector<Change> &changes, NSString *copy, NSString *requiredProgram) {
    std::set<std::string> seen;
    for (const auto &change : changes) seen.insert(change.path.UTF8String);
    if (requiredProgram && !seen.count(requiredProgram.UTF8String)) fail(@"its program could not be rewritten");
    size_t before = changes.size();
    for (NSString *rel in filesBelow(copy)) @autoreleasepool {
        if (isEmbedded(rel) || seen.count(rel.UTF8String)) continue;
        NSString *path = [copy stringByAppendingPathComponent:rel];
        if (!looksLikeMacho(path)) continue;
        Bytes plain = readFile(path);
        if (encore_is_encrypted(plain)) { say(@"  %@: still encrypted", rel); continue; }
        Signing signing = signingFor(plain);
        changes.push_back({rel, std::move(plain), signing});
        keep(changes.back(), copy);
    }
    if (changes.size() > before) say(@"  %zu unchanged programs also need signing", changes.size() - before);
}

static NSString *const kEntitlements = @".encore-entitlements";
static void writeSigned(std::vector<Change> &changes, NSString *folder) {
    for (auto &c : changes) @autoreleasepool {
        NSString *path = [folder stringByAppendingPathComponent:c.path];
        if (!c.stored) keep(c, folder);
        if (!c.signing.entitlements) {
            if (kSystem->major == 15 && looksLikeMacho(path)) fail(@"%@ has no signing information", c.path);
            continue;
        }
        // Both files by their names alone, from their folder: on RootHide a whole path depends on a link in the jailbreak's folder, and one
        // phone signed nothing any more ("entitlements.plist: No such file", issue 35).
        NSString *plist = [path.stringByDeletingLastPathComponent stringByAppendingPathComponent:kEntitlements]; NSError *error = nil;
        if (![c.signing.entitlements writeToFile:plist options:0 error:&error]) fail(@"cannot write %@: %@", kEntitlements, error.localizedDescription);
        NSString *identifier = c.signing.identifier.length ? c.signing.identifier : c.path.lastPathComponent;
        if (chdir(path.stringByDeletingLastPathComponent.fileSystemRepresentation)) fail(@"cannot sign %@: %s", c.path, strerror(errno));
        const int status = run(@[kSigner, [@"-S" stringByAppendingString:kEntitlements], @"-Cadhoc", [@"-I" stringByAppendingString:identifier], [@"./" stringByAppendingString:path.lastPathComponent]]);
        chdir("/"); unlink(plist.fileSystemRepresentation);
        if (status) fail(@"cannot sign %@ (%d)", c.path, status);
        if (kSystem->major == 15 && !encore::signedPagesMatch(path.fileSystemRepresentation))
            fail(@"%@: signed code pages do not match", c.path);
    }
}

// For the control app, which is not root: it reads these files in kState.
//   status.plist    the apps that need a newer iOS, and what became of each (report)
//   working.plist   what is being done at the moment, whether it can be stopped, and if the app then stays the way it is
//   result.plist    how its last requests ended, by app
//   decrypting.log  what the helper says while it decrypts an app
// On a rootless jailbreak that is a folder of root's, and on some phones the app is not let in: it said "Looking for apps" forever (issue 143). So these
// files are in the jailbreak's own folder too, where it looks if it has to (stateFile in EncoreLite.m).
static NSString *const kShared = ENCORE_JAILBREAK == ENCORE_ROOTLESS ? jailbreakPath(@"/var/lib/encore-lite") : nil;
static void share(NSString *name) {
    if (!kShared) return;
    NSString *to = [kShared stringByAppendingPathComponent:name]; NSData *data = [NSData dataWithContentsOfFile:[kState stringByAppendingPathComponent:name]];
    if (!data) { unlink(to.fileSystemRepresentation); return; }
    if (mkdir(kShared.fileSystemRepresentation, 0755) && errno != EEXIST) return;
    chmod(kShared.fileSystemRepresentation, 0755);
    if ([data writeToFile:to atomically:YES]) chmod(to.fileSystemRepresentation, 0644);
}
static void tell(NSString *name, id contents) {
    NSString *path = [kState stringByAppendingPathComponent:name];
    if ([contents writeToFile:path atomically:YES]) chmod(path.fileSystemRepresentation, 0644);
    share(name);
}
struct Working {
    NSString *identifier;
    Working(const App &a, NSString *step) : identifier(a.identifier) { setStep(step); }
    void setStep(NSString *step) const {
        tell(@"working.plist", @{@"id": identifier, @"step": step, @"pid": @(getpid()), @"stepStarted": NSDate.date,
                                 @"stoppable": @(sStop == Stoppable), @"keeps": @(sKeeps)});
    }
    ~Working() { unlink([kState stringByAppendingPathComponent:@"working.plist"].fileSystemRepresentation); share(@"working.plist"); }
};

static bool sameContents(NSString *first, NSString *second) {
    struct stat left, right;
    if (lstat(first.fileSystemRepresentation, &left) || lstat(second.fileSystemRepresentation, &right) ||
        !S_ISREG(left.st_mode) || !S_ISREG(right.st_mode) || left.st_size != right.st_size) return false;
    std::ifstream original(first.fileSystemRepresentation, std::ios::binary), candidate(second.fileSystemRepresentation, std::ios::binary);
    std::vector<char> before(65536), after(65536);
    for (off_t remaining = left.st_size; remaining > 0; ) {
        auto size = std::min<off_t>(remaining, before.size());
        if (!original.read(before.data(), size) || !candidate.read(after.data(), size) || memcmp(before.data(), after.data(), size)) return false;
        remaining -= size;
    }
    return original && candidate;
}

static NSString *updateBackup(NSString *directory) {
    return [directory stringByAppendingPathComponent:@"update-backup"];
}

static bool pendingUpdate(NSString *directory) {
    return !access([updateBackup(directory) stringByAppendingPathComponent:@"pending.plist"].fileSystemRepresentation, F_OK);
}

static NSString *updateTarget(const App &app, NSString *rel) {
    if (!rel.length || rel.isAbsolutePath || [rel.pathComponents containsObject:@".."]) fail(@"invalid update path: %@", rel);
    NSString *parent = app.path;
    for (NSString *part in rel.stringByDeletingLastPathComponent.pathComponents) {
        parent = [parent stringByAppendingPathComponent:part]; struct stat status;
        if (lstat(parent.fileSystemRepresentation, &status)) {
            if (errno == ENOENT) break;
            fail(@"cannot inspect %@", parent);
        }
        if (!S_ISDIR(status.st_mode)) fail(@"invalid parent of %@", rel);
    }
    return [app.path stringByAppendingPathComponent:rel];
}

static void snapshotUpdate(const App &app, NSDictionary *record, NSString *directory, NSArray *changed, NSArray *embedded, NSArray *texts) {
    NSString *folder = updateBackup(directory), *journal = [folder stringByAppendingPathComponent:@"pending.plist"];
    if (pendingUpdate(directory)) fail(@"%@ has an unfinished update", app.name);
    remove(folder); makeFolder(folder);
    if (chmod(folder.fileSystemRepresentation, 0700)) fail(@"cannot protect %@", folder);
    NSMutableOrderedSet *paths = [NSMutableOrderedSet orderedSetWithArray:changed];
    [paths addObjectsFromArray:texts];
    for (NSString *name in embedded) [paths addObject:[kEmbedded stringByAppendingPathComponent:name]];
    if (embedded.count) {
        [paths addObject:kEmbeddedShort];
        if (ENCORE_JAILBREAK == ENCORE_ROOTHIDE) [paths addObject:[kEmbedded stringByAppendingPathComponent:kRootNote]];
    }
    NSMutableArray *missing = [NSMutableArray array];
    for (NSString *rel in paths) @autoreleasepool {
        NSString *from = updateTarget(app, rel); struct stat status;
        if (lstat(from.fileSystemRepresentation, &status)) {
            if (errno != ENOENT || [changed containsObject:rel]) fail(@"cannot back up %@", rel);
            [missing addObject:rel];
            continue;
        }
        if (!S_ISREG(status.st_mode) && !([rel isEqual:kEmbeddedShort] && S_ISLNK(status.st_mode))) fail(@"unexpected file at %@", rel);
        NSString *to = [folder stringByAppendingPathComponent:rel];
        makeFolder(to.stringByDeletingLastPathComponent);
        if (copyfile(from.fileSystemRepresentation, to.fileSystemRepresentation, nullptr, COPYFILE_ALL | COPYFILE_CLONE | COPYFILE_NOFOLLOW))
            fail(@"cannot back up %@: %s", rel, strerror(errno));
    }
    struct stat marker;
    bool unmarked = ENCORE_JAILBREAK == ENCORE_ROOTHIDE && lstat(trustMarker(app).fileSystemRepresentation, &marker) && errno == ENOENT;
    NSDictionary *snapshot = @{@"record": record, @"paths": paths.array, @"missing": missing, @"unmarked": @(unmarked)};
    if (![snapshot writeToFile:journal atomically:YES]) fail(@"cannot write the update backup");
}

static void finishUpdate(NSString *directory) {
    NSString *folder = updateBackup(directory);
    if (unlink([folder stringByAppendingPathComponent:@"pending.plist"].fileSystemRepresentation)) fail(@"cannot close the update backup");
    remove(folder);
}

static void rollbackUpdate(const App &app, NSString *directory) {
    NSString *folder = updateBackup(directory);
    NSDictionary *snapshot = [NSDictionary dictionaryWithContentsOfFile:[folder stringByAppendingPathComponent:@"pending.plist"]];
    NSDictionary *record = snapshot[@"record"];
    NSDictionary *current = infoOf(app.path);
    if (!describes(record, app) || ![current[@"CFBundleIdentifier"] isEqual:app.identifier] ||
        ![current[@"CFBundleVersion"] isEqual:app.version] || ![snapshot[@"paths"] isKindOfClass:NSArray.class])
        fail(@"cannot restore a different build of %@", app.name);
    say(@"%@: rolling back an incomplete update", app.name);
    stopApp(app);
    for (NSString *rel in [snapshot[@"paths"] reverseObjectEnumerator]) @autoreleasepool {
        NSString *target = updateTarget(app, rel);
        if ([snapshot[@"missing"] containsObject:rel]) {
            if (unlink(target.fileSystemRepresentation) && errno != ENOENT) fail(@"cannot remove %@", rel);
            continue;
        }
        NSString *source = [folder stringByAppendingPathComponent:rel], *temp = [target stringByAppendingString:@".encore-new"];
        unlink(temp.fileSystemRepresentation);
        if (copyfile(source.fileSystemRepresentation, temp.fileSystemRepresentation, nullptr, COPYFILE_ALL | COPYFILE_CLONE | COPYFILE_NOFOLLOW) ||
            rename(temp.fileSystemRepresentation, target.fileSystemRepresentation)) fail(@"cannot restore %@: %s", rel, strerror(errno));
    }
    if ([snapshot[@"unmarked"] boolValue] && unlink(trustMarker(app).fileSystemRepresentation) && errno != ENOENT) fail(@"cannot restore the marker");
    if (![record writeToFile:[directory stringByAppendingPathComponent:@"record.plist"] atomically:YES]) fail(@"cannot restore the record");
    finishUpdate(directory);
}

// Rewrites a patched app for this version of the package. Its programs are decrypted already, and until the new files are all
// signed the app stays as it is. If this fails it keeps working the way it did.
static void updateApp(const App &a, NSDictionary *record, const RewriteSettings &settings) {
    if (!describes(record, a)) fail(@"%@ was reinstalled or updated since", a.name);
    say(@"%@ %@: bringing it up to date", a.name, a.version);
    stoppable(true);
    Working working(a, @"Updating");
    NSString *work = [NSString stringWithFormat:@"%@/encore-patch-%d", kWork, getpid()], *folder = recordFolder(a.identifier);
    NSString *next = [work stringByAppendingPathComponent:@"new"];
    remove(work); makeFolder(next); chmod(work.fileSystemRepresentation, 0700);
    try {
        const bool rebuild = rebuildPlain(a, record);
        if (rebuild) {
            say(@"  staging kept inputs before signing");
            stagePlainInputs(a, record, folder, next);
        }
        NSString *source = rebuild ? next : a.path;
        NSString *findings = [work stringByAppendingPathComponent:@"findings.tsv"];
        if (run(@[NSBundle.mainBundle.executablePath, @"probe", source], findings)) fail(@"the check did not finish");
        Findings found; { std::ifstream in(findings.fileSystemRepresentation); addFindings(found, in); }
        auto exports = encore_cache_exports();
        std::set<std::string> libraries;
        std::vector<Change> changes = rewriteApp(source, settings, found, *exports, false, kEmbeds ? &libraries : nullptr, !rebuild, next);
        if (!kEmbeds) relocate(source, changes, next);
        if (rebuild) includePlainPrograms(changes, next, a.executable);
        if (rebuild) {
            working.setStep(@"Signing");
            writeSigned(changes, next);
            say(@"  checked signed pages of %zu programs", std::count_if(changes.begin(), changes.end(), [](const Change &change) { return change.signing.entitlements != nil; }));
        }
        changes.erase(std::remove_if(changes.begin(), changes.end(), [&](const Change &c) {
            @autoreleasepool { return sameContents([a.path stringByAppendingPathComponent:c.path], c.stored); }
        }), changes.end());
        NSMutableArray *names = [record[@"files"] mutableCopy], *changed = [NSMutableArray array];
        [names removeObject:a.executable];
        [names filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *rel, NSDictionary *) { return !isEmbedded(rel); }]];
        for (auto &c : changes) {
            if (![c.path isEqual:a.executable]) [changed addObject:c.path];
            if ([names containsObject:c.path] || [c.path isEqual:a.executable]) continue;
            if (record[@"discarded"]) { [names addObject:c.path]; continue; }
            NSString *to = [[folder stringByAppendingPathComponent:@"originals"] stringByAppendingPathComponent:c.path]; makeFolder(to.stringByDeletingLastPathComponent);
            remove(to);
            if (copyfile([a.path stringByAppendingPathComponent:c.path].fileSystemRepresentation, to.fileSystemRepresentation, nullptr, COPYFILE_ALL | COPYFILE_CLONE)) fail(@"cannot keep %@: %s", c.path, strerror(errno));
            [names addObject:c.path];
        }
        if (changes.size() > changed.count) [changed addObject:a.executable];
        [names addObject:a.executable];
        if (!rebuild) writeSigned(changes, next);

        NSMutableDictionary *entry = [record mutableCopy]; NSString *file = [folder stringByAppendingPathComponent:@"record.plist"];
        NSMutableArray *embedded = [NSMutableArray arrayWithArray:record[@"embedded"] ?: @[]];
        for (auto &l : libraries) if (![embedded containsObject:@(fileName(l).c_str())]) [embedded addObject:@(fileName(l).c_str())];
        entry[@"files"] = names; entry[@"embedded"] = embedded; entry[@"texts"] = olderTexts(a.path, record[@"texts"]);
        if (rebuild) entry[@"signedInputs"] = @YES;
        entry[@"adapter"] = adapterOf(settings); entry[@"library"] = kEmbeds ? digestOf(embedded) : sha256(kCompat); entry[@"date"] = NSDate.date;
        NSDictionary *current = infoOf(a.path);
        if (![current[@"CFBundleIdentifier"] isEqual:a.identifier] || ![current[@"CFBundleVersion"] isEqual:a.version] ||
            ![record isEqual:recordOf(a.identifier)]) fail(@"%@ changed during the update", a.name);
        finishing(); working.setStep(@"Installing");
        if (changed.count) stopApp(a);
        snapshotUpdate(a, record, folder, changed, embedded, entry[@"texts"]);
        try {
            if (makeTrustMarker(a)) entry[@"trustMarker"] = @YES;
            embed(a, embedded);
            writeOlderTexts(a.path, a.executable, entry[@"texts"]);
            for (NSString *rel in changed) @autoreleasepool {
                NSString *from = [next stringByAppendingPathComponent:rel], *to = updateTarget(a, rel); struct stat status;
                if (lstat(to.fileSystemRepresentation, &status) || !S_ISREG(status.st_mode)) fail(@"%@ disappeared", rel);
                Bytes data = readFile(from);
                writeFile(to, data.data(), data.size(), &status);
                if (!sameContents(from, to)) fail(@"%@: installed file differs from the checked copy", rel);
            }
            if (![entry writeToFile:file atomically:YES]) fail(@"cannot write the record");
            finishUpdate(folder);
        } catch (...) { rollbackUpdate(a, folder); throw; }
        say(@"  %lu files changed", (unsigned long)changed.count);
    } catch (...) { remove(work); throw; }
    remove(work);
}

// Dopamine makes our re-signed programs platform binaries, and iOS lets those load nothing that still has the App Store's signature.
static bool signsEverything() {
    static const bool yes = (ENCORE_JAILBREAK == ENCORE_ROOTLESS && [@"/var/jb".stringByResolvingSymlinksInPath containsString:@"/dopamine-"])
        || (ENCORE_JAILBREAK == ENCORE_ROOTHIDE && !access(jailbreakPath(@"/basebin/jbctl").fileSystemRepresentation, F_OK));
    return yes;
}
// Has it a signature that is not ad hoc? Libraries can have the App Store's without being encrypted.
static bool signedByStore(const Bytes &d) {
    auto u32 = [&](uint64_t at) -> uint32_t { if (at + 4 > d.size()) return 0; uint32_t v; memcpy(&v, d.data() + at, 4); return v; };
    uint64_t at = 32, signature = 0;
    for (uint32_t i = 0, n = u32(16); i < n && u32(at + 4) >= 8; i++, at += u32(at + 4)) if (u32(at) == 0x1d) signature = u32(at + 8);
    if (!signature || ntohl(u32(signature)) != 0xfade0cc0) return false;
    for (uint32_t i = 0, n = ntohl(u32(signature + 8)); i < n && i < 64; i++) {
        uint64_t blob = signature + ntohl(u32(signature + 16 + (uint64_t)i * 8));
        if (ntohl(u32(blob)) == 0xfade0c02) return !(ntohl(u32(blob + 12)) & 2 /* CS_ADHOC */);
    }
    return false;
}
// The binaries of an app that a re-signed program may load but the App Store signed. Not those of an extension whose own program is
// the App Store's: it is no platform binary. `changing`: files that are about to be signed again.
static NSArray<NSString *> *storeLibraries(const App &a, NSSet<NSString *> *changing) {
    NSMutableArray *out = [NSMutableArray array]; NSMutableDictionary<NSString *, NSNumber *> *ours = [NSMutableDictionary dictionary];
    auto resigned = [&](NSString *rel) {
        NSString *path = [a.path stringByAppendingPathComponent:rel];
        return [changing containsObject:rel] || (looksLikeMacho(path) && !signedByStore(readFile(path)))
            || (isUniversal(path) && !signedByStore(arm64Part(readFile(path))));
    };
    for (NSString *rel in filesBelow(a.path)) @autoreleasepool {
        NSString *path = [a.path stringByAppendingPathComponent:rel];
        if ([rel isEqual:a.executable] || !(looksLikeMacho(path) || isUniversal(path)) || resigned(rel)) continue;
        NSRange inside = [rel rangeOfString:@".appex/"];
        if (inside.location != NSNotFound) {
            NSString *extension = [rel substringToIndex:NSMaxRange(inside) - 1];
            if (!ours[extension]) {
                NSString *program = text(infoOf([a.path stringByAppendingPathComponent:extension])[@"CFBundleExecutable"]);
                ours[extension] = @(program.length && resigned([extension stringByAppendingPathComponent:program]));
            }
            if (!ours[extension].boolValue) continue;
        }
        [out addObject:rel];
    }
    return out;
}

// --------------------------------------------------------------------------- v5 FairPlay decrypt (hermes)

#include "StoreAccounts.h"

// The number of the account an app was bought with, as far as its license says it: 32 bits, 0 if it says nothing.
static uint32_t ownerOf(const App &a) {
    NSData *license = [NSData dataWithContentsOfFile:[a.path stringByAppendingFormat:@"/SC_Info/%@.sinf", a.executable.lastPathComponent]];
    const NSRange at = license ? [license rangeOfData:[NSData dataWithBytes:"user" length:4] options:0 range:NSMakeRange(0, license.length)] : NSMakeRange(NSNotFound, 0);
    if (at.location == NSNotFound || NSMaxRange(at) + 4 > license.length) return 0;
    uint32_t number; [license getBytes:&number range:NSMakeRange(NSMaxRange(at), 4)];
    return ntohl(number);
}

// The owner's account if it is on this phone, or else the one the App Store uses.
static bool storeAccountFor(const App &a, StoreAccount &out) {
    const uint32_t owner = ownerOf(a); const std::vector<StoreAccount> all = storeAccounts(); const StoreAccount *best = nullptr;
    for (auto &one : all) {
        if (!one.number.length) continue;
        const bool owns = owner && (uint32_t)one.number.longLongValue == owner;
        if (owns || (one.active && !best) || !best) best = &one;
        if (owns) break;
    }
    if (best) {
        out = *best;
        if (NSString *current = !out.storefront.length || out.active ? activeStorefront() : nil; current.length) out.storefront = current;
    }
    if (best && out.token.length && out.storefront.length) return true;
    // Which part it was: all of them were "nobody is signed in" (a phone with 17.2.1 whose owner was).
    say(@"  App Store account: %@, %zu known, number %@, store %@", tokenNote(), all.size(), best ? @"found" : @"missing", best && out.storefront.length ? @"found" : @"missing");
    return false;
}

static const int kNoSession = 90;
// Decrypt a v5 (iOS 26/27) app on-device with hermes, into `work` (producing work/<app>).
static int decryptV5(const App &a, NSString *work, NSString *log) {
    StoreAccount account;
    if (!storeAccountFor(a, account)) return kNoSession;
    // hermes keeps in HOME what it made for this account, which takes minutes to make. launchd gives its jobs none, and the control app and
    // a shell each have another: it is always root's own.
    if (const struct passwd *me = getpwuid(geteuid()); me && me->pw_dir) setenv("HOME", me->pw_dir, 1);
    setenv("HERMES_TOKEN", account.token.UTF8String, 1);
    setenv("HERMES_DSID", account.number.UTF8String, 1);
    setenv("HERMES_STOREFRONT", account.storefront.UTF8String, 1);
    setenv("HERMES_BIN", kHermesBin.UTF8String, 1);
    setenv("HERMES_URL", kHermesURL, 1);
    setenv("HERMES_SHA256", kHermesSHA256, 1);
    int status = run(@[kDecryptV5, a.path, work], log);
    unsetenv("HERMES_TOKEN"); unsetenv("HERMES_DSID"); unsetenv("HERMES_STOREFRONT");
    return status;
}

// "decryption failed (1)", and why if the helper said it (fatal in encore-decrypt.go).
static NSString *decryptionFailure(int status, NSString *log) {
    NSString *said = [NSString stringWithContentsOfFile:log encoding:NSUTF8StringEncoding error:nil], *mark = @"encore-decrypt: reason: ";
    NSRange at = [said rangeOfString:mark options:NSBackwardsSearch];
    NSString *why = at.length ? [[said substringFromIndex:NSMaxRange(at)] componentsSeparatedByString:@"\n"].firstObject : @"";
    return why.length ? [NSString stringWithFormat:@"decryption failed (%d): %@", status, why] : [NSString stringWithFormat:@"decryption failed (%d)", status];
}

// Refuse encrypted input before changing any files on a system without the decryption helper.
static void rejectEncrypted(const App &a) {
    if (ELCapabilityEnabled(ELCapEncrypted)) return;
    for (NSString *rel in filesBelow(a.path)) @autoreleasepool {
        NSString *path = [a.path stringByAppendingPathComponent:rel];
        if (!looksLikeMacho(path) && !isUniversal(path)) continue;
        Bytes d = readFile(path);
        if (encore_is_encrypted(isUniversal(path) ? arm64Part(d) : d))
            fail(@"%@: %@ is encrypted; decryption is not supported on %@", a.name, rel, ELSystemName());
    }
}

// `settle`: accept libraries that could not be decrypted. The app may not need them at launch.
static bool outdated(const App &a, NSDictionary *record);
static void saveDecryptedOriginal(const App &a, NSString *copy, unsigned long long size);
static void patchApp(const App &a, bool settle = false) {
    rejectEncrypted(a);
    if ((a.waits || a.decrypted) && encore_is_encrypted(readFile([a.path stringByAppendingPathComponent:a.executable]))) {  // the App Store's after all
        unlink(waitingMark(a.identifier).fileSystemRepresentation);
        App plain = a; plain.decrypted = plain.waits = false;
        if (a.needsNewer) patchApp(plain, settle);
        return;
    }
    const bool signOnly = !a.needsNewer;
    if (signOnly && !a.decrypted) fail(@"%@ supports %@ already", a.name, ELSystemName());
    // decrypt.day apps arrive already decrypted; v5 (iOS 26/27) apps are decrypted here by
    // hermes; older ones by the kHelper. `decrypted` becomes true once all of the app's programs
    // are in the clear, however that happened, so that they are all signed again below.
    bool decrypted = a.decrypted;
    const bool v5 = a.major >= 26 && !a.decrypted;
    switch (conditionOf(a)) {
    case Patched: {
        NSDictionary *record = recordOf(a.identifier);
        if (record && describes(record, a)) {
            RewriteSettings settings = settingsFrom(kData, kCompat);
            if (outdated(a, record)) { updateApp(a, record, settings); return; }
        }
        fail(@"%@ is patched already", a.name);
    }
    case Foreign: fail(@"%@ is not as the App Store delivered it", a.name);
    case Unreadable: fail(@"%@ cannot be read", a.name);
    case Store: break;
    }
    say(@"%@ %@", a.name, a.version);
    // Its program is original but there is a record: an earlier swap was cut off, and some files are already replaced.
    if (NSDictionary *unfinished = recordOf(a.identifier); unfinished && describes(unfinished, a)) putBack(a, unfinished);
    NSString *work = [NSString stringWithFormat:@"%@/encore-patch-%d", kWork, getpid()], *copy = [work stringByAppendingPathComponent:a.path.lastPathComponent];
    remove(work); makeFolder(work); chmod(work.fileSystemRepresentation, 0700);
    stoppable(false);
    Working working(a, @"Preparing");
    // A new file each time, so that the control app can tell it from the one it was reading.
    NSString *log = [kState stringByAppendingPathComponent:@"decrypting.log"]; unlink(log.fileSystemRepresentation);
    if (int fd = open(log.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0644); fd >= 0) { fchmod(fd, 0644); close(fd); }
    try {
        unsigned long long size = 0;
        for (NSString *rel in filesBelow(a.path)) size += [NSFileManager.defaultManager attributesOfItemAtPath:[a.path stringByAppendingPathComponent:rel] error:nil].fileSize;
        struct statfs fs; if (!statfs("/private/var", &fs) && (unsigned long long)fs.f_bavail * fs.f_bsize < size + (300ULL << 20)) fail(@"not enough free space");

        stopApp(a);                         // a running copy would be reused instead of launched
        if (a.decrypted) {
            if (copyfile(a.path.fileSystemRepresentation, copy.fileSystemRepresentation, nullptr, COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_CLONE)) fail(@"cannot copy the app: %s", strerror(errno));
        } else if (v5) {
            working.setStep(@"Decrypting");
            say(@"  decrypting (iOS %d FairPlay)", a.major);
            int status = decryptV5(a, work, log);
            if (status == kNoSession) fail(@"nobody is signed in to the App Store");
            if (status || encore_is_encrypted(readFile([copy stringByAppendingPathComponent:a.executable]))) fail(@"%@", decryptionFailure(status, log));
            decrypted = true;   // hermes decrypted every program: all are signed again, like those of a decrypt.day app
        } else {
            working.setStep(@"Decrypting");
            say(@"  decrypting");
            int status = run(@[kHelper, @"-v", @"decrypt", @"--out-dir", a.identifier, a.path, work], log);
            if (status || !looksLikeMacho([copy stringByAppendingPathComponent:a.executable])) fail(@"%@", decryptionFailure(status, log));
        }
        // Decrypted here, before anything is rewritten: keep the App Store files as they are now.
        if (!a.decrypted) saveDecryptedOriginal(a, copy, size);

        working.setStep(@"Checking");
        // What gets signed again is one program: keep only the part of a universal library that apps load.
        if (kEmbeds || decrypted) thinPrograms(copy);

        RewriteSettings settings = settingsFrom(kData, kCompat);
        std::set<std::string> libraries;
        std::vector<Change> changes;
        if (!signOnly) {
            say(@"  checking what %@ lacks", ELSystemName());
            NSString *findings = [work stringByAppendingPathComponent:@"findings.tsv"];
            if (run(@[NSBundle.mainBundle.executablePath, @"probe", copy], findings)) fail(@"the check did not finish");
            Findings found; { std::ifstream in(findings.fileSystemRepresentation); addFindings(found, in); }
            auto exports = encore_cache_exports();
            working.setStep(@"Patching");
            changes = rewriteApp(copy, settings, found, *exports, true, kEmbeds ? &libraries : nullptr, false, copy);
            if (!kEmbeds) relocate(copy, changes, copy);
        }
        if (decrypted) includePlainPrograms(changes, copy, signOnly ? nil : a.executable);
        bool main = false; for (auto &c : changes) main |= [c.path isEqual:a.executable];
        if (!main) fail(@"its program could not be rewritten");
        int unsettled = 0; NSMutableSet *changing = [NSMutableSet set];
        for (auto &c : changes) [changing addObject:c.path];
        if (kEmbeds && !decrypted) for (NSString *rel in storeLibraries(a, changing)) @autoreleasepool {
            Bytes plain = readFile([copy stringByAppendingPathComponent:rel]);
            if (!encore_is_encrypted(plain)) { say(@"  %@: signed again", rel); Signing s = signingFor(plain); changes.push_back({rel, std::move(plain), s}); keep(changes.back(), copy); continue; }
            if (signsEverything() && !settle && loadedAtLaunch(copy).count(rel.UTF8String)) fail(@"%@ is still encrypted", rel);
            say(@"  %@: still encrypted", rel); unsettled++;
        }

        working.setStep(@"Signing");
        say(@"  signing %zu files", changes.size());
        NSMutableArray *names = [NSMutableArray array];
        for (auto &c : changes) if (![c.path isEqual:a.executable]) [names addObject:c.path];
        [names addObject:a.executable];
        writeSigned(changes, copy);

        finishing(); working.setStep(@"Installing");
        // Keep the App Store files, then swap. The record is complete before the first file changes.
        NSString *record = recordFolder(a.identifier), *originals = [record stringByAppendingPathComponent:@"originals"];
        remove(record); makeFolder(originals); chmod(originals.fileSystemRepresentation, 0700); chmod(kState.fileSystemRepresentation, 0755);
        for (NSString *rel in names) {
            NSString *to = [originals stringByAppendingPathComponent:rel]; makeFolder(to.stringByDeletingLastPathComponent);
            if (copyfile([a.path stringByAppendingPathComponent:rel].fileSystemRepresentation, to.fileSystemRepresentation, nullptr, COPYFILE_ALL | COPYFILE_CLONE)) fail(@"cannot keep %@: %s", rel, strerror(errno));
        }
        NSMutableArray *embedded = [NSMutableArray array];
        for (auto &l : libraries) [embedded addObject:@(fileName(l).c_str())];
        if (kEmbeds && !signOnly) [embedded addObjectsFromArray:markersOf(a.identifier)];
        // `decrypted` is for one that came that way: given back, an app of the App Store's is encrypted again and has to be decrypted again.
        // The marker is made first and the record says so: an app that is given back does not keep it.
        NSDictionary *entry = @{@"trustMarker": @(makeTrustMarker(a)), @"texts": olderTexts(a.path), @"path": a.path, @"version": a.version, @"files": names, @"embedded": embedded,
                                @"library": kEmbeds ? digestOf(embedded) : sha256(kCompat), @"adapter": adapterOf(settings), @"allSigned": @(unsettled), @"decrypted": @(a.decrypted), @"signedInputs": @(kSystem->fromOriginals && a.decrypted), @"needed": @(a.needsNewer), @"outside": @(a.outside), @"date": NSDate.date};
        if (![entry writeToFile:[record stringByAppendingPathComponent:@"record.plist"] atomically:YES]) fail(@"cannot write the record");
        stopApp(a);
        try {
            if (embedded.count) embed(a, embedded);
            writeOlderTexts(a.path, a.executable, entry[@"texts"]);
            for (NSString *rel in names) @autoreleasepool {
                NSString *to = [a.path stringByAppendingPathComponent:rel]; struct stat st;
                if (stat(to.fileSystemRepresentation, &st)) fail(@"%@ disappeared", rel);
                Bytes b = readFile([copy stringByAppendingPathComponent:rel]);
                writeFile(to, b.data(), b.size(), &st);
            }
            if (a.waits && unlink(waitingMark(a.identifier).fileSystemRepresentation)) fail(@"cannot remove the mark: %s", strerror(errno));
        } catch (const std::exception &) { putBack(a, entry); throw; }
        say(@"  done");
    } catch (...) {                         // the reason is often in the helper's log: keep the last one
        copyfile(log.fileSystemRepresentation, kDecryptLog.fileSystemRepresentation, nullptr, COPYFILE_DATA);
        chmod(kDecryptLog.fileSystemRepresentation, 0644);       // the control app exports it, and it is not root
        remove(work); throw;
    }
    remove(work);
}

// ----------------------------------------------------------------------------------------------- exporting

// An IPA of an app that runs without this package: decrypted, rewritten, with the libraries in it. They are in Frameworks/e, here a real folder:
// not every tool that signs IPAs keeps links. What only the package can do is missing there: the function hooks need a jailbreak (without them
// some apps end, see shims/mobile/HookNotice.c), and so do EncoreCellular and the widgets' memory limit.
// Where the files the user keeps are: /var/mobile/Documents/Encore-Lite, which Filza, TrollStore and the control app can reach. One folder holds
// the App Store files as they were decrypted, before anything of ours changes them; the other the IPA that runs without this package.
static NSString *const kLibrary = onPhone(@"/private/var/mobile/Documents/Encore-Lite");
static NSString *const kDecryptedExports = [kLibrary stringByAppendingPathComponent:@"Decrypted"];
static NSString *const kPatchedExports = [kLibrary stringByAppendingPathComponent:@"Patched"];
static NSString *const kExports = onPhone(@"/private/var/tmp/encore-exports");      // where versions before 0.7 kept them: emptied too
static NSString *const kUIKit = jailbreakPath(@"/Library/MobileSubstrate/DynamicLibraries/EncoreUIKit16.dylib");

// Only what the app itself had. What signingFor adds is for jailbreaks: TrollStore refuses some of it, and no certificate has it.
static Signing plainSigning(Signing s, bool program) {
    NSMutableDictionary *own = [NSMutableDictionary dictionary];
    if (program && s.entitlements) {
        id had = [NSPropertyListSerialization propertyListWithData:s.entitlements options:0 format:nil error:nil];
        if ([had isKindOfClass:NSDictionary.class]) [own addEntriesFromDictionary:had];
        [own removeObjectsForKeys:@[@"platform-application", @"get-task-allow", @"run-unsigned-code", @"com.apple.private.skip-library-validation"]];
    }
    s.entitlements = [NSPropertyListSerialization dataWithPropertyList:own format:NSPropertyListXMLFormat_v1_0 options:0 error:nil];
    return s;
}
// What installs an IPA compares this with the system. The libraries read what it was from our own key (shims/common/RequiredVersion.h).
static void lowerMinimum(NSString *bundle, NSString *system) {
    NSString *path = [bundle stringByAppendingPathComponent:@"Info.plist"]; NSPropertyListFormat format = NSPropertyListBinaryFormat_v1_0;
    NSData *data = [NSData dataWithContentsOfFile:path];
    NSMutableDictionary *info = data ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListMutableContainers format:&format error:nil] : nil;
    if (![info isKindOfClass:NSDictionary.class]) fail(@"cannot read %@", path);
    if (ELVersionNumber(text(info[@"MinimumOSVersion"])) > ELVersionNumber(system)) {
        if (!info[@"EncoreMinimumOSVersion"]) info[@"EncoreMinimumOSVersion"] = info[@"MinimumOSVersion"];
        info[@"MinimumOSVersion"] = system;
    }
    [info removeObjectForKey:@"UISupportedDevices"];            // the App Store names the one model it was made for
    data = [NSPropertyListSerialization dataWithPropertyList:info format:format options:0 error:nil];
    if (!data) fail(@"cannot write %@", path);
    writeFile(path, data.bytes, data.length, nullptr); chmod(path.fileSystemRepresentation, 0644);
}
static NSArray<NSString *> *extensionsOf(NSString *app) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *folder in @[@"PlugIns", @"Extensions"])
        for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:[app stringByAppendingPathComponent:folder] error:nil])
            if ([name.pathExtension isEqual:@"appex"]) [out addObject:[folder stringByAppendingPathComponent:name]];
    return out;
}
// `copy`: a decrypted copy of the app, which becomes the exported one. `library`: the file of one of kProvided.
static void makeStandalone(NSString *copy, NSString *executable, bool again, const RewriteSettings &settings, const Findings &found, ExportSource &exports,
                           const std::function<NSString *(const std::string &)> &library, NSString *uikit, NSArray<NSString *> *markers, NSString *system) {
    for (NSString *name in @[@"SC_Info", @"Watch", @"WatchKitSupport2", @"com.apple.WatchPlaceholder", kEmbedded, kEmbeddedShort]) remove([copy stringByAppendingPathComponent:name]);
    NSMutableArray *old = [NSMutableArray array];               // the App Store's seals, which fit nothing any more, and a jailbreak's own files
    for (NSString *rel in [NSFileManager.defaultManager enumeratorAtPath:copy]) if ([@[@"_CodeSignature", @"SC_Info"] containsObject:rel.lastPathComponent] || isRootHides(rel)) [old addObject:rel];
    for (NSString *rel in old) remove([copy stringByAppendingPathComponent:rel]);

    sEmbedded = kEmbeddedShort; sExported = true;
    const ELSystem *here = ELSystemHere(); const bool packs = here && here->packs;
    std::set<std::string> libraries;
    std::vector<Change> changes = rewriteApp(copy, settings, found, exports, true, &libraries, again, copy);
    std::set<std::string> seen;
    for (auto &c : changes) @autoreleasepool {
        seen.insert(c.path.UTF8String);
        if (!c.signing.entitlements) continue;
        c.data = contentOf(c);
        if (packs) c.data = encore_redirect_runtime(std::move(c.data), false);
        c.signing = plainSigning(c.signing, encore_is_executable(c.data)); keep(c, copy);
    }
    for (NSString *rel in filesBelow(copy)) @autoreleasepool {  // nothing the App Store signed opens elsewhere
        NSString *path = [copy stringByAppendingPathComponent:rel];
        if (seen.count(rel.UTF8String) || !looksLikeMacho(path)) continue;
        Bytes plain = readFile(path);
        if (encore_is_encrypted(plain)) fail(@"%@ is still encrypted", rel);
        Signing s = plainSigning(signingFor(plain), encore_is_executable(plain));
        changes.push_back({rel, std::move(plain), s}); keep(changes.back(), copy);
    }
    // Ours, with all that they load themselves. They find each other in their own folder.
    std::map<std::string, std::string> beside; for (const char *p : kProvided) beside[p] = "@loader_path/" + fileName(p);
    libraries.insert(kCompatName.UTF8String);
    std::set<std::string> done;
    while (done.size() < libraries.size()) for (auto &name : std::set<std::string>(libraries)) if (done.insert(name).second) @autoreleasepool {
        const bool compat = name == kCompatName.UTF8String;
        Bytes image = encore_move_libraries(readFile(library(name)), beside, libraries);
        if (compat && encore_has_classic_fixups(image)) image = encore_chain_fixups(std::move(image));       // its imports can be changed then
        if (packs) image = encore_redirect_runtime(std::move(image), compat);
        changes.push_back({[kEmbeddedShort stringByAppendingPathComponent:@(fileName(name).c_str())], std::move(image), plainSigning({}, false)}); keep(changes.back(), copy);
    }
    if (uikit) changes.push_back({[kEmbeddedShort stringByAppendingPathComponent:@"EncoreUIKit16.dylib"], readFile(uikit), plainSigning({}, false)}), keep(changes.back(), copy);
    for (NSString *marker in markers) {
        NSString *to = [[copy stringByAppendingPathComponent:kEmbeddedShort] stringByAppendingPathComponent:marker];
        makeFolder(to.stringByDeletingLastPathComponent); writeFile(to, "", 0, nullptr); chmod(to.fileSystemRepresentation, 0644);
    }
    writeOlderTexts(copy, executable, olderTexts(copy));
    lowerMinimum(copy, system);
    for (NSString *extension in extensionsOf(copy)) lowerMinimum([copy stringByAppendingPathComponent:extension], system);
    say(@"  signing %zu files", changes.size());
    writeSigned(changes, copy);
    if (!looksLikeMacho([copy stringByAppendingPathComponent:executable])) fail(@"its program could not be rewritten");
}
// Extensions of kinds iOS 16 does not know. EncoreInstaller has them accepted; without it the whole app is refused ("AppexBundleUnknownExtensionPoint-
// Identifier"). Claude's helper for widgets has a kind of its own, and Muse's contact provider one of iOS 18.
#if !TARGET_OS_OSX
@interface NSObject (ExtensionPoint)
- (instancetype)initWithIdentifier:(NSString *)identifier platform:(int)platform error:(NSError **)error;       // LSExtensionPointRecord
@end
#endif
static bool knownKind(NSString *extension) {
    NSDictionary *info = infoOf(extension), *old = info[@"NSExtension"], *now = info[@"EXAppExtensionAttributes"];
    NSString *kind = text([old isKindOfClass:NSDictionary.class] ? old[@"NSExtensionPointIdentifier"] : nil);
    if (!kind.length) kind = text([now isKindOfClass:NSDictionary.class] ? now[@"EXExtensionPointIdentifier"] : nil);
    if (!kind.length) return false;
#if TARGET_OS_OSX
    return true;
#else
    dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_LAZY);
    Class points = objc_getClass("LSExtensionPointRecord");
    if (![points instancesRespondToSelector:@selector(initWithIdentifier:platform:error:)]) fail(@"iOS does not say which extensions it knows");
    return [[points alloc] initWithIdentifier:kind platform:2 /* iOS */ error:nil] != nil;
#endif
}
// The folder is in a place where anyone may put a link instead. It is opened once, and is ours or not used.
static int ownedFolder(NSString *path) {
    const char *at = path.fileSystemRepresentation; struct stat st;
    const uid_t owner = geteuid() ? geteuid() : 501;        // in the tests on a Mac the user running them; on a phone mobile
    for (int look = 0; look < 2; look++) {
        mkdir(at, 0755);
        int fd = open(at, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
        if (fd >= 0 && !fstat(fd, &st) && (st.st_uid == 0 || st.st_uid == owner)
            && (geteuid() || !fchown(fd, 501, 501)) && !fchmod(fd, 0755)) return fd;
        if (fd >= 0) close(fd); else unlink(at);
    }
    fail(@"cannot create %@", path);
}
// Documents/Encore-Lite and one of its folders (Decrypted, Patched). Root makes them for the phone's user, whose tools read and remove them.
static int libraryFolder(NSString *which) {
    makeFolder(kLibrary.stringByDeletingLastPathComponent);      // /var/mobile/Documents: on a phone it is there, in the tests on a Mac not
    int fd = ownedFolder(kLibrary); close(fd);
    return ownedFolder([kLibrary stringByAppendingPathComponent:which]);
}
// `Name_Version-Decrypted.ipa` / `Name_Version-Patched.ipa`, with what a file name cannot have taken out.
static NSString *exportFileName(const App &a, NSString *suffix) {
    NSString *release = text(infoOf(a.path)[@"CFBundleShortVersionString"]);
    NSString *name = [NSString stringWithFormat:@"%@_%@-%@.ipa", a.name, release.length ? release : a.version, suffix];
    name = [[name componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/:\\\n"]] componentsJoinedByString:@"-"];
    return [name hasPrefix:@"."] ? [@"_" stringByAppendingString:name] : name;
}
// What the App Store delivered, decrypted and before the rewrite: Documents/Encore-Lite/Decrypted. After patching this is the only
// place the plain files are in (restoring puts the encrypted ones back). Not fatal: if there is no room, patching goes on.
// The control app's "Keep decrypted original IPA" switch (KeepDecrypted.h): on only while its file is there.
static bool keepsDecryptedOriginal(void) { return access(kKeepDecryptedOn.fileSystemRepresentation, F_OK) == 0; }
static void saveDecryptedOriginal(const App &a, NSString *copy, unsigned long long size) {
    if (!keepsDecryptedOriginal()) { say(@"  not keeping the decrypted original (switched off in Settings)"); return; }
    NSString *name = exportFileName(a, @"Decrypted"), *ipa = [NSString stringWithFormat:@"%@/encore-patch-%d/decrypted.ipa", kWork, getpid()];
    int folder = -1;
    try {
        folder = libraryFolder(@"Decrypted");
        struct stat st;
        if (!fstatat(folder, name.fileSystemRepresentation, &st, AT_SYMLINK_NOFOLLOW)) { close(folder); say(@"  %@ is kept already", name); return; }
        struct statfs fs; if (!statfs("/private/var", &fs) && (unsigned long long)fs.f_bavail * fs.f_bsize < size * 2 + (300ULL << 20)) {
            close(folder); say(@"  not enough free space to keep %@", name); return;
        }
        say(@"  keeping the decrypted original");
        encore_write_ipa(copy.fileSystemRepresentation, ipa.fileSystemRepresentation);
        chmod(ipa.fileSystemRepresentation, 0644);
        if (!geteuid() && chown(ipa.fileSystemRepresentation, 501, 501)) fail(@"cannot keep %@: %s", name, strerror(errno));
        if (renameat(AT_FDCWD, ipa.fileSystemRepresentation, folder, name.fileSystemRepresentation)) fail(@"cannot keep %@: %s", name, strerror(errno));
        close(folder); folder = -1; unlink(ipa.fileSystemRepresentation);      // gone with the rename
        say(@"  %@", [kDecryptedExports stringByAppendingPathComponent:name]);
    } catch (const std::exception &e) {
        if (folder >= 0) close(folder);
        unlink(ipa.fileSystemRepresentation);
        say(@"  the decrypted original was not kept: %s", e.what());
    }
}
static NSString *exportApp(const App &a) {
    if (!ELCapabilityEnabled(ELCapExport)) fail(@"exporting is not supported on %@", ELSystemName());
    const Condition condition = conditionOf(a); const bool again = condition == Patched;
    if (condition == Unreadable) fail(@"%@ cannot be read", a.name);
    if (condition == Foreign || (!a.needsNewer && !again)) fail(@"%@ is not one that Encore Lite patches", a.name);
    say(@"%@ %@: exporting", a.name, a.version);
    stoppable(true);
    Working working(a, @"Exporting");
    NSString *work = [NSString stringWithFormat:@"%@/encore-patch-%d", kWork, getpid()], *copy = [work stringByAppendingPathComponent:a.path.lastPathComponent];
    remove(work); makeFolder(work); chmod(work.fileSystemRepresentation, 0700);
    NSString *log = [kState stringByAppendingPathComponent:@"decrypting.log"];
    try {
        unsigned long long size = 0; bool encrypted = false;
        for (NSString *rel in filesBelow(a.path)) @autoreleasepool {
            NSString *path = [a.path stringByAppendingPathComponent:rel];
            size += [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil].fileSize;
            if (!encrypted && (looksLikeMacho(path) || isUniversal(path))) { Bytes d = readFile(path); encrypted = encore_is_encrypted(isUniversal(path) ? arm64Part(d) : d); }
        }
        struct statfs fs; if (!statfs("/private/var", &fs) && (unsigned long long)fs.f_bavail * fs.f_bsize < size * 2 + (300ULL << 20)) fail(@"not enough free space");
        // A patched app still has programs that needed nothing from us, as the App Store encrypted them.
        if (encrypted) {
            stopApp(a); unlink(log.fileSystemRepresentation);
            const bool v5 = a.major >= 26 && !a.decrypted; if (v5) say(@"  decrypting (iOS %d FairPlay)", a.major); else say(@"  decrypting");
            int status = v5 ? decryptV5(a, work, log) : run(@[kHelper, @"-v", @"decrypt", @"--out-dir", a.identifier, a.path, work], log);
            if (status == kNoSession) fail(@"nobody is signed in to the App Store");
            chmod(log.fileSystemRepresentation, 0644);
            if (status || !looksLikeMacho([copy stringByAppendingPathComponent:a.executable])) fail(@"%@", decryptionFailure(status, log));
        } else if (copyfile(a.path.fileSystemRepresentation, copy.fileSystemRepresentation, nullptr, COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_CLONE)) fail(@"cannot copy the app: %s", strerror(errno));

        for (NSString *extension in extensionsOf(copy)) if (!knownKind([copy stringByAppendingPathComponent:extension])) {
            say(@"  %@: left out, %@ does not know its kind", extension, ELSystemName()); remove([copy stringByAppendingPathComponent:extension]);
        }
        for (NSString *rel in filesBelow(copy)) @autoreleasepool {
            NSString *path = [copy stringByAppendingPathComponent:rel]; struct stat st;
            if (!isUniversal(path) || stat(path.fileSystemRepresentation, &st)) continue;
            Bytes part = arm64Part(readFile(path));
            if (!part.empty()) writeFile(path, part.data(), part.size(), &st);
        }
        say(@"  checking what %@ lacks", ELSystemName());
        NSString *findings = [work stringByAppendingPathComponent:@"findings.tsv"];
        if (run(@[NSBundle.mainBundle.executablePath, @"probe", copy], findings)) fail(@"the check did not finish");
        Findings found; { std::ifstream in(findings.fileSystemRepresentation); addFindings(found, in); }
        auto exports = encore_cache_exports();
        // What this iOS lacks was put in: an older one may lack more.
        const uint32_t host = hostVersion();
        makeStandalone(copy, a.executable, again, settingsFrom(kData, kCompat), found, *exports, [](const std::string &name) { return @(openPath(name).c_str()); },
                       kSystem->uikit ? kUIKit : nil, markersOf(a.identifier), [NSString stringWithFormat:@"%u.%u", host >> 16, host >> 8 & 255]);

        say(@"  packing");
        NSString *name = exportFileName(a, @"Patched");
        NSString *ipa = [work stringByAppendingPathComponent:@"export.ipa"];
        encore_write_ipa(copy.fileSystemRepresentation, ipa.fileSystemRepresentation);
        chmod(ipa.fileSystemRepresentation, 0644); if (!geteuid() && chown(ipa.fileSystemRepresentation, 501, 501)) fail(@"cannot keep %@: %s", name, strerror(errno));
        finishing();
        int folder = libraryFolder(@"Patched"), failed = renameat(AT_FDCWD, ipa.fileSystemRepresentation, folder, name.fileSystemRepresentation), why = errno; close(folder);
        if (failed) fail(@"cannot keep %@: %s", name, strerror(why));
        remove(work);
        say(@"  done");
        return [kPatchedExports stringByAppendingPathComponent:name];
    } catch (...) { remove(work); throw; }
}
// Exported files that nobody fetched, and those that versions before 0.7 left in /private/var/tmp.
static void removeOldExports() {
    NSFileManager *files = NSFileManager.defaultManager; struct stat st;
    for (NSString *folder in @[kDecryptedExports, kPatchedExports, kExports]) {
        if (lstat(folder.fileSystemRepresentation, &st) || !S_ISDIR(st.st_mode)) continue;
        for (NSString *name in [files contentsOfDirectoryAtPath:folder error:nil]) {
            NSString *path = [folder stringByAppendingPathComponent:name];
            if ([name.pathExtension isEqual:@"ipa"] && !lstat(path.fileSystemRepresentation, &st) && S_ISREG(st.st_mode) && time(nullptr) - st.st_mtimespec.tv_sec > 24 * 3600) unlink(path.fileSystemRepresentation);
        }
    }
}

static void restoreApp(NSString *identifier) {
    NSDictionary *record = recordOf(identifier);
    if (!record) fail(@"no App Store files kept for %@", identifier);
    App a = findApp(identifier);
    if (!describes(record, a)) { remove(recordFolder(identifier)); fail(@"%@ was reinstalled or updated since; nothing to restore", a.name); }
    if (a.decrypted && !a.needsNewer) fail(@"%@ was only signed again, and does not open without that", a.name);
    if (record[@"discarded"]) fail(@"the App Store files of %@ were deleted: get it from the App Store again", a.name);
    Working working(a, @"Restoring");
    stopApp(a);
    if (a.decrypted && ![record[@"outside"] boolValue]) { makeFolder(waitingMark(identifier).stringByDeletingLastPathComponent); [NSData.data writeToFile:waitingMark(identifier) atomically:NO]; }
    putBack(a, record);
    remove(recordFolder(identifier));
    say(@"%@ is back to its App Store files", a.name);
}

static NSString *statePath(NSString *name) { return [kState stringByAppendingPathComponent:name]; }
static NSString *adapterNow();

// An update of the package reaches apps that carry its libraries only when they are copied again.
static void refreshEmbedded(const std::vector<App> &apps, bool manual) {
    if (!kEmbeds) return;
    for (auto &a : apps) @autoreleasepool {
        NSDictionary *record = recordOf(a.identifier);
        if (!record || !describes(record, a) || conditionOf(a) != Patched) continue;
        if (!manual && rebuildPlain(a, record) && (needsSignedUpdate(a, record) || ![record[@"adapter"] isEqual:adapterNow()])) continue;
        try {
            if (makeTrustMarker(a)) {           // adapted by an older version, which did not know about it
                NSMutableDictionary *marked = [record mutableCopy]; marked[@"trustMarker"] = @YES; record = marked;
                if (![marked writeToFile:[recordFolder(a.identifier) stringByAppendingPathComponent:@"record.plist"] atomically:YES]) fail(@"cannot write the record");
                say(@"%@: marked as trusted", a.name);
            }
            if (![record[@"embedded"] count]) continue;
            NSString *now = digestOf(record[@"embedded"]);
            if ([now isEqual:record[@"library"]]) continue;
            if (manual && !onlyMoved(now, record[@"library"])) {        // it keeps its libraries, but has to find the jailbreak
                struct stat like;
                if (!stat([a.path stringByAppendingPathComponent:a.executable].fileSystemRepresentation, &like)) noteRoot(a, like);
                continue;
            }
            embed(a, record[@"embedded"]);
            NSMutableDictionary *updated = [record mutableCopy]; updated[@"library"] = now;
            if (![updated writeToFile:[recordFolder(a.identifier) stringByAppendingPathComponent:@"record.plist"] atomically:YES]) fail(@"cannot write the record");
            say(@"%@: libraries updated", a.name);
        } catch (const std::exception &e) { say(@"%@: libraries not updated: %s", a.name, e.what()); }
    }
}

static NSString *const kStopped = @"iOS stopped it before it was finished, probably because memory was short";
static NSString *buildOf(const App &a) { return [NSString stringWithFormat:@"%@ %@", a.path, a.version]; }

// The space that the kept files of an app take.
static unsigned long long keptBytes(NSString *identifier) {
    NSString *folder = [recordFolder(identifier) stringByAppendingPathComponent:@"originals"]; unsigned long long size = 0;
    for (NSString *rel in [NSFileManager.defaultManager enumeratorAtPath:folder]) @autoreleasepool {
        struct stat st; if (!lstat([folder stringByAppendingPathComponent:rel].fileSystemRepresentation, &st) && S_ISREG(st.st_mode)) size += (unsigned long long)st.st_blocks * 512;
    }
    return size;
}
// Frees that space. The app keeps working, but cannot be restored.
static void discardKept(const App &a) {
    NSString *folder = recordFolder(a.identifier); NSDictionary *record = recordOf(a.identifier);
    if (!record && access(folder.fileSystemRepresentation, F_OK)) fail(@"no App Store files kept for %@", a.name);
    if (!record || !describes(record, a)) { remove(folder); return; }          // copied before a patch that failed, or of another version
    // As the App Store delivered it, with a record: a swap was cut off, and the next one starts from the kept files.
    if (conditionOf(a) == Store) fail(@"%@ still needs them, patch it first", a.name);
    NSMutableDictionary *updated = [record mutableCopy]; updated[@"discarded"] = @YES;
    if (![updated writeToFile:[folder stringByAppendingPathComponent:@"record.plist"] atomically:YES]) fail(@"cannot write the record");
    remove([folder stringByAppendingPathComponent:@"originals"]);
}

static NSString *adapterNow() {
    static NSString *const adapter = []() -> NSString * {
        try { return adapterOf(settingsFrom(kData, kCompat)); } catch (const std::exception &) { return nil; }
    }();
    return adapter;
}
static bool outdated(const App &a, NSDictionary *record) {
    if (!record || !describes(record, a)) return false;
    if (needsSignedUpdate(a, record)) return true;
    if (adapterNow() && ![record[@"adapter"] isEqual:adapterNow()]) return true;
    if (!kEmbeds || ![record[@"embedded"] count]) return false;
    try { return ![digestOf(record[@"embedded"]) isEqual:record[@"library"]]; } catch (const std::exception &) { return false; }
}
// How failures.plist names the update of a patched app.
static NSString *updateOf(const App &a, NSString *adapter) { return [NSString stringWithFormat:@"%@ %@", buildOf(a), adapter]; }

// The apps that were here already: on the phone when Encore Lite looked for the first time, or installed since for this iOS. They are not patched by
// themselves, whatever the App Store makes of them later, only when the user asks for it. By identifier, with 1 for one that needs a newer iOS, and 2 for one
// that runs here and that the user picked ("want"): the App Store may update it to a version for a newer iOS, and then it is patched. What is patched
// is not one of them.
enum { HereRuns = 0, HereNeedsNewer = 1, HerePicked = 2 };
static std::mutex sHereLock;                // for changing it
static NSDictionary *hereAlready() { return [NSDictionary dictionaryWithContentsOfFile:statePath(@"here.plist")]; }
// Whether an update of this app is patched without a question, as a new app is. One with a mark was installed by the control app, which said so.
static bool byItself(const App &a, NSDictionary *here) {
    return recordOf(a.identifier) || a.waits || [here[a.identifier] intValue] == HerePicked || ((a.needsNewer || a.decrypted) && here && !here[a.identifier]);
}

// What the control app shows. `state`: waiting, restored (or here already), failed, patched, outdated (patched by a version
// that did it differently or had other libraries; with a `reason` if the update failed), elsewhere, changed or unreadable.
// Always about what is installed now, and by one thread at a time (NewApps): an older list must not replace a newer one.
static void report() {
    static std::mutex one; std::lock_guard<std::mutex> lock(one);
    NSArray *skipped = [NSArray arrayWithContentsOfFile:statePath(@"skip.plist")];
    NSDictionary *failures = [NSDictionary dictionaryWithContentsOfFile:statePath(@"failures.plist")], *here = hereAlready();
    NSMutableArray *out = [NSMutableArray array];
    for (auto &a : installedApps()) @autoreleasepool {
        const bool runs = a.fits && !a.decrypted;       // shown, or it would seem to be missing
        if ((!a.needsNewer && !a.decrypted && !runs) || access(a.path.fileSystemRepresentation, F_OK)) continue;
        NSDictionary *record = recordOf(a.identifier), *failure = failures[a.identifier];
        const bool ours = record && describes(record, a);
        const Condition c = conditionOf(a); NSString *state = @"unreadable";
        if (c == Unreadable && access([a.path stringByAppendingPathComponent:a.executable].fileSystemRepresentation, F_OK)) continue;  // still arriving
        const bool old = c == Patched && outdated(a, record);
        const bool busy = [[NSDictionary dictionaryWithContentsOfFile:statePath(@"working.plist")][@"id"] isEqual:a.identifier]
            && [failure[@"reason"] isEqual:kStopped];              // counted before it started: no failure yet
        const bool failed = !busy && (old || c == Store) && [failure[@"build"] isEqual:old && adapterNow() ? updateOf(a, adapterNow()) : buildOf(a)];
        if (runs) state = @"runs";
        else if (c == Patched) state = old ? @"outdated" : ours ? @"patched" : @"elsewhere";
        else if (c == Foreign) state = @"changed";
        else if (c == Store) state = [skipped containsObject:a.identifier] ? @"restored" : failed ? @"failed" : byItself(a, here) ? @"waiting" : @"restored";
        NSMutableDictionary *entry = [@{@"id": a.identifier, @"name": a.name, @"minimum": a.minimum, @"state": state, @"restorable": @(ours && c != Store && !record[@"discarded"]),
                                        @"kept": @(keptBytes(a.identifier))} mutableCopy];
        if (kEmbeds && ours && [record[@"embedded"] count]) entry[@"libraries"] = @YES;          // "libraries" can be asked for
        entry[@"version"] = infoOf(a.path)[@"CFBundleShortVersionString"] ?: a.version;
        if (c == Patched && ours && [record[@"date"] isKindOfClass:NSDate.class]) entry[@"date"] = record[@"date"];
        if (failed) { entry[@"reason"] = failure[@"reason"] ?: @""; entry[@"tries"] = @([failure[@"tries"] intValue]); }
        if (old && [skipped containsObject:a.identifier]) entry[@"left"] = @YES;           // it waits for the user, also if others do not
        [out addObject:entry];
    }
    tell(@"status.plist", out);
}

// Tells EncoreStore which apps need nothing more ("settled"), and EncoreLaunch which ones have our signature ("signed") and which ones not to hold back,
// although they are as the App Store delivered them: those the user restored, and those that failed `tries` times, with the reason.
// Paths, because an update of an app has another one and is new again. Also those that were here already (look). And tells EncoreInstaller which apps are patched by themselves ("patched"): only for those does the App
// Store get to see a newer iOS when it looks for updates.
static void publish(const std::vector<App> &apps, NSArray *skipped, NSDictionary *failures, int tries) {
    NSDictionary *here = hereAlready(); NSMutableArray *patched = [NSMutableArray array];
    NSMutableArray *left = [NSMutableArray array], *waits = [NSMutableArray array], *settled = [NSMutableArray array], *resigned = [NSMutableArray array]; NSMutableDictionary *failed = [NSMutableDictionary dictionary], *names = [NSMutableDictionary dictionary];
    for (auto &a : apps) {
        names[a.identifier] = a.name;
        if (a.hidden) [waits addObject:a.path];
        const Condition condition = conditionOf(a);             // unreadable: it is still arriving
        if (!a.waits && condition != Unreadable && (!a.needsNewer || condition != Store)) [settled addObject:a.path];
        if (NSDictionary *record = condition == Patched ? recordOf(a.identifier) : nil; record && describes(record, a)) [resigned addObject:a.path];
        NSDictionary *failure = failures[a.identifier]; const bool ours = byItself(a, here);
        if (ours && ![skipped containsObject:a.identifier]) [patched addObject:a.identifier];
        if ([skipped containsObject:a.identifier]) [left addObject:a.path];
        else if ([failure[@"build"] isEqual:buildOf(a)] && [failure[@"tries"] intValue] >= tries) { [left addObject:a.path]; failed[a.path] = text(failure[@"reason"]); }
        else if (!ours && (a.needsNewer || a.decrypted)) [left addObject:a.path];
    }
    [@{@"left": left, @"failed": failed, @"waits": waits, @"signed": resigned, @"settled": [settled arrayByAddingObjectsFromArray:left]} writeToFile:kLaunchState atomically:YES];
    chmod(kLaunchState.fileSystemRepresentation, 0644);
    notify_post("dev.px86.encore-lite.waiting");           // EncoreLaunch: which icons show the ring
    if (![[NSArray arrayWithContentsOfFile:kPatchedList] isEqual:patched]) {
        makeFolder(kPatchedList.stringByDeletingLastPathComponent);
        if ([patched writeToFile:kPatchedList atomically:YES]) chmod(kPatchedList.fileSystemRepresentation, 0644);
        else say(@"%@ cannot be written: %s", kPatchedList, strerror(errno));
    }
    [names writeToFile:statePath(@"names.plist") atomically:YES];       // of what is installed, for the list in the control app
    for (NSString *name in @[@"names.plist", @"failures.plist", @"skip.plist", @"versions.plist"]) share(name);
    report();
}
static void publishNow() {
    publish(installedApps(), [NSArray arrayWithContentsOfFile:statePath(@"skip.plist")], [NSDictionary dictionaryWithContentsOfFile:statePath(@"failures.plist")], 3);
}

// Versions before 0.3.2 left libraries alone that needed no rewriting, and 0.3.2 universal ones. Such an app goes back to its App Store files, to be patched anew.
static void undoHalfSigned(const App &a) {
    NSDictionary *record = recordOf(a.identifier);
    if (rebuildPlain(a, record)) return;
    if (!signsEverything() || !record || record[@"allSigned"] || record[@"discarded"] || !describes(record, a) || conditionOf(a) != Patched) return;
    if (storeLibraries(a, nil).count) { say(@"%@: patching it again, its libraries were not all signed", a.name); stopApp(a); putBack(a, record); return; }
    NSMutableDictionary *checked = [record mutableCopy]; checked[@"allSigned"] = @0;
    [checked writeToFile:[recordFolder(a.identifier) stringByAppendingPathComponent:@"record.plist"] atomically:YES];
}

// Adapts one app in a process of its own. If iOS ends that one, the apps after it still get their turn, and its memory is free again.
static void setSkipped(NSString *identifier, bool skipped);
static void forgetFailure(NSString *identifier);
// "" for a request that cannot be read.
static NSString *requestFor(NSString *identifier) {
    char what[16] = {0}; struct stat st;
    int fd = open([kChoices stringByAppendingPathComponent:identifier].fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    if (fd >= 0) { if (fstat(fd, &st) || !S_ISREG(st.st_mode) || read(fd, what, sizeof what - 1) < 0) what[0] = 0; close(fd); }
    return [@(what) ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
static void answer(NSString *identifier, NSString *action, NSString *error, NSString *file) {
    NSMutableDictionary *results = [NSMutableDictionary dictionaryWithContentsOfFile:statePath(@"result.plist")] ?: [NSMutableDictionary dictionary];
    for (NSString *old in results.allKeys)
        if (![results[old] isKindOfClass:NSDictionary.class] || [results[old][@"date"] timeIntervalSinceNow] < -3600) [results removeObjectForKey:old];
    results[identifier] = @{@"action": action, @"error": error, @"file": file ?: @"", @"date": NSDate.date};
    tell(@"result.plist", results);
}
// Ends this process when the user asks for it. What it leaves in kWork is removed by separately().
static void watchForStop(const App &a) {
    std::thread([a] {
        for (int was = Stoppable; sStop != Finishing; was = Stoppable, usleep(200000)) @autoreleasepool {
            if (![requestFor(a.identifier) isEqual:@"stop"] || !sStop.compare_exchange_strong(was, Stopping)) continue;
            bool decrypts;
            { std::lock_guard<std::mutex> lock(sChildLock); decrypts = sChild && sChildDecrypts; if (sChild) { kill(-sChild, SIGKILL); kill(sChild, SIGKILL); } }      // encore-decrypt leads a group with hermes in it
            // The helper had the app started. That may still be on its way.
            for (int i = 0; decrypts && i < 10; i++) { stopApp(a); usleep(100000); }
            _exit(kStopCode);
        }
    }).detach();
}
// It would be started again by the next pass: from now on it waits for the user.
static void leaveStopped(NSString *identifier) {
    App a = findApp(identifier); const Condition c = conditionOf(a);
    forgetFailure(identifier);
    const bool open = (a.needsNewer || a.decrypted) && (c == Store || (c == Patched && outdated(a, recordOf(identifier))));
    if (open) setSkipped(identifier, true);
    say(open ? @"%@: stopped" : @"%@: nothing to stop", a.name);
}
static NSString *separately(const App &a, NSString *what) {
    NSString *reason = [NSString stringWithFormat:@"%@/encore-patch-reason-%d", kWork, getpid()];
    unlink(reason.fileSystemRepresentation);
    int status = run(@[NSBundle.mainBundle.executablePath, @"one", a.identifier, what, reason]);
    NSString *said = [NSString stringWithContentsOfFile:reason encoding:NSUTF8StringEncoding error:nil];
    unlink(reason.fileSystemRepresentation);
    if (!status) return said;
    unlink(statePath(@"working.plist").fileSystemRepresentation);              // an ended one could not remove it
    share(@"working.plist");
    if (pendingUpdate(recordFolder(a.identifier))) rollbackUpdate(a, recordFolder(a.identifier));
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:kWork error:nil])        // what an ended one left
        if ([name hasPrefix:@"encore-patch-"]) remove([kWork stringByAppendingPathComponent:name]);
    if (status == kStopCode) {
        remove([kChoices stringByAppendingPathComponent:a.identifier]);
        if ([what isEqual:@"export"]) say(@"%@: stopped", a.name); else leaveStopped(a.identifier);
        answer(a.identifier, @"stop", @"", nil);
        throw Stopped();
    }
    if (said.length) fail(@"%@", said);
    if (status == 128 + SIGKILL) fail(@"%@", kStopped);
    fail(@"encore-patch ended unexpectedly (%d)", status);
}
static void separately(const App &a, bool update, bool settle) { separately(a, update ? @"update" : settle ? @"settle" : @"patch"); }
// Whether an update has to start from the App Store's files to bring the app all that this version of the library has.
static bool gainsFromOriginals(const App &a, const RewriteSettings &settings) {
    if (a.major >= 26 && !a.decrypted && storeAccounts().empty()) return false;            // they could not be decrypted now, and the patched ones work
    for (NSString *rel in filesBelow(a.path)) @autoreleasepool {
        NSString *path = [a.path stringByAppendingPathComponent:rel];
        if (!isEmbedded(rel) && looksLikeMacho(path) && encore_can_replace_stand_ins(readFile(path), settings.compatExports)) return true;
    }
    return false;
}
static int one(NSString *identifier, NSString *what, NSString *reason) {
    try {
        if (!ELCapabilityEnabled([what isEqual:@"export"] ? ELCapExport : ELCapPatch))
            fail(@"%@ is not supported on %@", [what isEqual:@"export"] ? @"exporting" : what, ELSystemName());
        App a = findApp(identifier);
        watchForStop(a);
        if (![what isEqual:@"export"]) rejectEncrypted(a);
        if ([what isEqual:@"export"]) { if (![exportApp(a) writeToFile:reason atomically:YES encoding:NSUTF8StringEncoding error:nil]) fail(@"cannot write %@", reason); }
        else if (NSDictionary *record = recordOf(identifier); [what isEqual:@"update"] && describes(record, a) && !record[@"discarded"] && !rebuildPlain(a, record)
                 && [&](const RewriteSettings &settings) { return kSystem->fromOriginals || gainsFromOriginals(a, settings); }(settingsFrom(kData, kCompat))) {
            // Without those files, which can be deleted to save space, the patched ones have to do. settingsFrom throws before anything is changed.
            stopApp(a); putBack(a, record);
            patchApp(findApp(identifier));
        }
        else if ([what isEqual:@"update"]) updateApp(a, recordOf(identifier), settingsFrom(kData, kCompat));
        else patchApp([what isEqual:@"anyway"] ? patchedAnyway(a) : a, [what isEqual:@"settle"]);
        return 0;
    } catch (const std::exception &e) {
        waitForTheEnd();
        [@(e.what()) writeToFile:reason atomically:YES encoding:NSUTF8StringEncoding error:nil];
        return 1;
    }
}

// Changes when an app arrives, is updated or goes.
static struct timespec appsChanged() { struct stat st; return stat(kApps.fileSystemRepresentation, &st) ? timespec{} : st.st_mtimespec; }

static bool pick(NSString *identifier, bool picked) {
    std::lock_guard<std::mutex> lock(sHereLock);
    NSMutableDictionary *here = [hereAlready() mutableCopy];
    if (!here || (!picked && [here[identifier] intValue] != HerePicked)) return false;
    here[identifier] = @(picked ? HerePicked : HereRuns);
    tell(@"here.plist", here);
    return true;
}
static void setSkipped(NSString *identifier, bool skipped) {
    if (skipped) pick(identifier, false);
    {
        std::lock_guard<std::mutex> lock(sHereLock);            // look() takes apps that are gone off it
        NSString *path = statePath(@"skip.plist");
        NSMutableArray *list = [NSMutableArray arrayWithContentsOfFile:path] ?: [NSMutableArray array];
        [list removeObject:identifier]; if (skipped) [list addObject:identifier];
        makeFolder(kState); [list writeToFile:path atomically:YES];
    }
    if (!skipped) {                         // asked for: from now on it is treated as a new one, also if this try is cut off
        std::lock_guard<std::mutex> lock(sHereLock);
        NSMutableDictionary *here = [hereAlready() mutableCopy];
        if (here[identifier]) { [here removeObjectForKey:identifier]; tell(@"here.plist", here); }
    }
    publishNow();
}

// Keeps the newest lines of the log. In place, because launchd has it open for us (automatic() makes that append).
static void shortenLog(off_t most = 256 << 10, size_t keep = 192 << 10) {
    int fd = open(kLog.fileSystemRepresentation, O_RDWR | O_NOFOLLOW | O_CLOEXEC); struct stat st;
    if (fd < 0) return;
    if (!fstat(fd, &st) && S_ISREG(st.st_mode) && st.st_size > most) {
        std::string end(keep, 0); ssize_t got = keep ? pread(fd, &end[0], keep, st.st_size - (off_t)keep) : 0;
        if (got == (ssize_t)keep) {
            size_t line = end.find('\n'); end.erase(0, line == std::string::npos ? 0 : line + 1);
            if (pwrite(fd, end.data(), end.size(), 0) == (ssize_t)end.size()) ftruncate(fd, (off_t)end.size());
        }
    }
    close(fd);
}
static void clearLogs() {
    shortenLog(0, 0);
    unlink(kDecryptLog.fileSystemRepresentation); unlink([kState stringByAppendingPathComponent:@"decrypting.log"].fileSystemRepresentation);
    say(@"logs cleared");
}

// The control app asks by leaving a file in kChoices, named after the app, that says "adapt" (patch it, or update its patch), "leave"
// (as the App Store delivers it, from now on), "discard" (the kept files), "libraries" (copy ours into it again), "want" (HerePicked) or "unwant". Or one that says
// "clear-logs", or "clean", for what a run that was cut off left in kWork: automaticPass has just removed that when it gets here.
// Anyone may write there, so whatever is in it is only a wish: nothing else can be asked for, and only for installed apps.
// While this file is there, an app that is patched already is only updated when that is asked for. The control app makes and removes
// it, which starts a run.
static NSString *const kManual = [kChoices stringByAppendingPathComponent:@".manual"];
static NSString *const kManualSetting = [jailbreakPath(EL_SETTINGS) stringByAppendingPathComponent:EL_PATCHES_MANUAL];
static bool manualUpdates() {
    struct stat st; if (!lstat(onPhone(@EL_PATCHES_AUTO_ASKED).fileSystemRepresentation, &st)) return false;
    return !lstat(kManualSetting.fileSystemRepresentation, &st) || !lstat(kManual.fileSystemRepresentation, &st);
}
// What the control app could only ask for in /private/var/tmp, which iOS empties when it starts, goes to where it lasts (Settings.h). Anyone may write there, but
// all that can be said is on or off. True if something was taken over, or with `only`, if there is something to take over.
static bool settleSwitches(bool only = false) {
    const struct { NSString *setting; const char *older, *asked; } switches[] = {
        {EL_STORE_OFF, EL_STORE_OFF_OLDER, EL_STORE_ON_ASKED}, {EL_PATCHES_MANUAL, EL_PATCHES_MANUAL_OLDER, EL_PATCHES_AUTO_ASKED}};
    bool any = false; struct stat st; NSString *folder = jailbreakPath(EL_SETTINGS);
    for (auto &one : switches) {
        const std::string file = [folder stringByAppendingPathComponent:one.setting].fileSystemRepresentation;
        const std::string older = onPhone(@(one.older)).fileSystemRepresentation, asked = onPhone(@(one.asked)).fileSystemRepresentation;
        const bool on = !lstat(asked.c_str(), &st), off = !on && !lstat(older.c_str(), &st);
        if (!on && !off) continue;
        if (only) { any = true; continue; }
        if (on) {           // the wish goes last: until then it is what counts
            if ((!unlink(file.c_str()) || errno == ENOENT) && (!unlink(older.c_str()) || errno == ENOENT)) any |= !unlink(asked.c_str());
        } else {
            mkdir(folder.fileSystemRepresentation, 0755); (void)chown(folder.fileSystemRepresentation, 501, 501);
            const int fd = open(file.c_str(), O_CREAT | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0644);
            if (fd < 0) continue;
            (void)fchown(fd, 501, 501); close(fd); any |= !unlink(older.c_str());
        }
    }
    return any;
}
static NSArray<NSString *> *requests() {
    NSArray *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:kChoices error:nil];
    return [names filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"NOT SELF BEGINSWITH '.'"]];         // .x: being written
}
// Anyone may write to kWork too, and put a link in the place of this folder. What follows it would then be done to another folder: it is
// opened to everyone and emptied. So it has to be a folder, and root's, which nobody else can move away because kWork is sticky.
static bool ownChoices() {
    const char *path = kChoices.fileSystemRepresentation;
    for (int look = 0; look < 3; look++) {
        mkdir(path, 0777);
        int fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC); struct stat opened, there;
        if (fd >= 0) {
            const bool ours = !fchown(fd, 0, 0) && !fchmod(fd, 0777) && !fstat(fd, &opened) && !lstat(path, &there)
                && opened.st_dev == there.st_dev && opened.st_ino == there.st_ino;
            close(fd);
            if (ours) return true;
        } else unlink(path);                // the link itself, or a file
    }
    return false;
}
static int sUpdated = 0;                    // by themselves, since the last notification about that
static void tellReady(const App &a, bool libraries = false) {
    notify(a.identifier, [NSString stringWithFormat:ELText(@"%@ is ready", @"“%@”已就绪"), a.name],
           libraries ? ELText(@"Its libraries were installed again.", @"已重新安装兼容库。")
                     : ELText(@"It is patched and can be opened.", @"适配完成，现在可以打开 App。"));
}
static void tellFailure(const App &a, bool update, NSString *reason, bool again) {
    NSString *title = update ? ELText(@"%@ was not updated", @"“%@”的适配方案更新失败") : ELText(@"%@ could not be patched", @"“%@”适配失败");
    notify(a.identifier, [NSString stringWithFormat:title, a.name],
           [NSString stringWithFormat:ELText(@"%@.%@%@", @"%@。%@%@"), ELReason(reason),
            update && conditionOf(a) == Patched ? ELText(@" It keeps its older patch.", @"将继续使用原有的适配方案。") : @"",
            again ? ELText(@" It will be tried again by itself.", @"稍后会自动重试。") : @""]);
}
static void forgetFailure(NSString *identifier) {
    NSString *file = statePath(@"failures.plist");
    NSMutableDictionary *failures = [NSMutableDictionary dictionaryWithContentsOfFile:file];
    [failures removeObjectForKey:identifier]; [failures writeToFile:file atomically:YES];
}
    App a = findApp(identifier); NSDictionary *record = recordOf(identifier);
    if ([action isEqual:@"stop"]) { leaveStopped(identifier); return nil; }        // before its turn, or too late
    if ([action isEqual:@"leave"]) {
        if (record && conditionOf(a) == Patched) restoreApp(identifier);
        setSkipped(identifier, true); forgetFailure(identifier);
        say(@"%@: left alone from now on", a.name);
        return nil;
    }
    if ([action isEqual:@"want"]) {
        if (a.needsNewer || conditionOf(a) != Store) fail(@"%@ does not run without a patch", a.name);
        setSkipped(identifier, false);
        if (!pick(identifier, true)) fail(@"cannot write the list");
        say(@"%@: may be updated to a version for a newer iOS, and is patched then", a.name);
        return nil;
    }
    if ([action isEqual:@"unwant"]) { pick(identifier, false); return nil; }
    if ([action isEqual:@"export"]) {
        NSString *file = separately(a, @"export");
        notify(identifier, [NSString stringWithFormat:ELText(@"%@ is exported", @"“%@”已导出"), a.name], ELText(@"Open Encore Lite to share the IPA.", @"打开 Encore Lite 即可分享 IPA。"));
        return file;
    }
    if ([action isEqual:@"discard"]) { discardKept(a); return nil; }
    if ([action isEqual:@"libraries"]) {
        if (conditionOf(a) != Patched || !record || !describes(record, a)) fail(@"%@ is not patched", a.name);
        if (!kEmbeds || ![record[@"embedded"] count]) fail(@"%@ has no libraries of Encore Lite in it", a.name);
        Working working(a, @"Updating");
        stopApp(a);                         // a running one would go on with the old ones
        embed(a, record[@"embedded"]);
        NSMutableDictionary *updated = [record mutableCopy]; updated[@"library"] = digestOf(record[@"embedded"]); updated[@"date"] = NSDate.date;
        if (![updated writeToFile:[recordFolder(identifier) stringByAppendingPathComponent:@"record.plist"] atomically:YES]) fail(@"cannot write the record");
        tellReady(a, true);
        return nil;
    }
    setSkipped(identifier, false);
    const bool update = conditionOf(a) == Patched;
    // Asked for while an automatic pass was at it.
    if (update && record && describes(record, a) && adapterNow() && !outdated(a, record)) return nil;
    NSString *file = statePath(@"failures.plist");
    NSMutableDictionary *failures = [NSMutableDictionary dictionaryWithContentsOfFile:file] ?: [NSMutableDictionary dictionary];
    // Asked for again after a failure: accept libraries that could not be decrypted, as the last automatic try does.
    const bool again = [failures[identifier][@"build"] isEqual:buildOf(a)];
    try {
        if (update) undoHalfSigned(a);
        if (a.fits) separately(a, @"anyway");
        else separately(a, update && conditionOf(a) == Patched, again);
        [failures removeObjectForKey:identifier];
        if (update) notify(identifier, [NSString stringWithFormat:ELText(@"%@ is updated", @"“%@”的适配方案已更新"), a.name],
                           ELText(@"Its patch is up to date.", @"已应用最新方案，App 版本不变。"));
        else tellReady(a);
    }
    catch (const std::exception &e) {
        // Three tries: the next is up to the user.
        NSString *build = conditionOf(a) == Store ? buildOf(a) : update && adapterNow() ? updateOf(a, adapterNow()) : nil;
        if (build) { failures[identifier] = @{@"build": build, @"tries": @3, @"reason": @(e.what()) ?: @""}; [failures writeToFile:file atomically:YES]; }
        tellFailure(a, update, @(e.what()), false);
        throw;
    }
    [failures writeToFile:file atomically:YES];
    return nil;
}
// Says whether there was anything to do.
static bool serveRequests() {
    bool any = false;
    for (NSString *identifier in requests()) @autoreleasepool {
        NSString *action = requestFor(identifier);
        remove([kChoices stringByAppendingPathComponent:identifier]);       // first, so that a request that ends badly is not repeated
        if (![@[@"adapt", @"leave", @"discard", @"clean", @"libraries", @"clear-logs", @"export", @"stop", @"want", @"unwant"] containsObject:action]) continue;
        say(@"%@: asked for: %@", identifier, action);
        NSString *error = @"", *file = nil; any = true;
        try { file = serve(identifier, action); } catch (const Stopped &) { publishNow(); continue; } catch (const std::exception &e) { error = @(e.what()) ?: @"unknown error"; say(@"%@: %@", identifier, error); }
        publishNow();
        answer(identifier, action, error, file);
    }
    return any;
}

// Which version of every app is installed, and which ones were before: versions.plist, for the control app. With the App Store's number of the
// version, by which an old one can be found again. Whatever replaced it: the App Store by itself, too. `runs`: without a patch. That and the iOS it needs
// can change with the version staying the same: the App Store leaves out other libraries for another iOS. An app that was deleted and installed again
// with compatibility off stayed noted as one for iOS 26, and was missing from the list of updates (as American may have been).
static void noteVersions() {
    NSString *const file = @"versions.plist";
    NSDictionary *old = [NSDictionary dictionaryWithContentsOfFile:statePath(file)] ?: @{};
    NSMutableDictionary *all = [old mutableCopy]; NSCountedSet *times = [NSCountedSet set]; const auto apps = installedApps();
    for (auto &a : apps) [times addObject:a.identifier];
    for (auto &a : apps) @autoreleasepool {
        if ([times countForObject:a.identifier] > 1) continue;          // one is just replacing the other
        NSDictionary *known = [all[a.identifier] isKindOfClass:NSDictionary.class] ? all[a.identifier] : nil, *before = known[@"now"];
        NSString *shown = text(infoOf(a.path)[@"CFBundleShortVersionString"]); if (!shown.length) shown = a.version;
        if (!shown.length) continue;
        const bool same = [before[@"version"] isEqual:shown] && [before[@"build"] isEqual:a.version];
        NSNumber *runs = @(!a.needsNewer && !a.decrypted);
        const bool noted = [before[@"minimum"] isEqual:a.minimum] && [before[@"runs"] isEqual:runs];
        if (same && noted && before[@"store"] && known[@"front"]) continue;
        NSDictionary *metadata = [NSDictionary dictionaryWithContentsOfFile:[a.path.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"iTunesMetadata.plist"]];
        id store = metadata[@"softwareVersionExternalIdentifier"], track = metadata[@"itemId"], front = metadata[@"s"];       // the last: which country's App Store
        if (same && noted && !store) continue;
        NSMutableDictionary *now = [@{@"version": shown, @"build": a.version, @"minimum": a.minimum, @"runs": runs} mutableCopy];
        if (store) now[@"store"] = [NSString stringWithFormat:@"%@", store];
        else if (same && before[@"store"]) now[@"store"] = before[@"store"];
        NSMutableDictionary *entry = known ? [known mutableCopy] : [NSMutableDictionary dictionary];
        if (before && !same) {
            NSMutableDictionary *gone = [before mutableCopy]; gone[@"until"] = NSDate.date;
            NSArray *list = [@[gone] arrayByAddingObjectsFromArray:entry[@"before"] ?: @[]];        // the latest first
            entry[@"before"] = list.count > 20 ? [list subarrayWithRange:NSMakeRange(0, 20)] : list;
            say(@"%@ was %@, now it is %@", a.name, before[@"version"], shown);
        }
        entry[@"now"] = now; entry[@"name"] = a.name; if (track) entry[@"track"] = [NSString stringWithFormat:@"%@", track];
        if (front) entry[@"front"] = [NSString stringWithFormat:@"%@", front];
        all[a.identifier] = entry;
    }
    if (![all isEqual:old]) tell(file, all);
}
// What is in the folders of the apps: an app can also arrive in a folder that is there already, which kApps itself does not tell.
// `arriving`: one of them, not older than half an hour, has an app without its program. Noted for each, so that the program's arrival is a change.
struct Folder { time_t seconds; long nanoseconds; bool waits; bool operator==(const Folder &o) const { return seconds == o.seconds && nanoseconds == o.nanoseconds && waits == o.waits; } };
typedef std::map<std::string, Folder> Folders;
static Folders appFolders(bool &arriving) {
    Folders out; arriving = false; NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *uuid in [fm contentsOfDirectoryAtPath:kApps error:nil]) @autoreleasepool {
        if ([uuid hasPrefix:@"."]) continue;            // RootHide's own folder is one of them
        NSString *folder = [kApps stringByAppendingPathComponent:uuid]; struct stat st;
        if (stat(folder.fileSystemRepresentation, &st)) continue;
        Folder &one = out[uuid.UTF8String] = {st.st_mtimespec.tv_sec, st.st_mtimespec.tv_nsec, false};
        if (time(nullptr) - st.st_mtime > 1800) continue;
        for (NSString *n in [fm contentsOfDirectoryAtPath:folder error:nil]) {
            if (![n.pathExtension isEqual:@"app"]) continue;
            NSString *path = [folder stringByAppendingPathComponent:n], *program = text(infoOf(path)[@"CFBundleExecutable"]);
            if (!program.length || access([path stringByAppendingPathComponent:program].fileSystemRepresentation, F_OK)) one.waits = arriving = true;
        }
    }
    return out;
}

// Keeps here.plist (hereAlready). Without it this is the first look, after an installation or the update from a version without it, and all apps were
// here already. An app is gone when two looks, some seconds apart, do not find its program: while the App Store replaces one it can be missing for a
// moment. If it comes back later it was installed again, and is new: after "Delete App", and after "Offload App" too, because the App Store then
// brings the version for the newer iOS. So "Don't Patch This App" and the tries that failed are forgotten with it.
static void look() {
    std::lock_guard<std::mutex> lock(sHereLock);
    static std::map<std::string, time_t> missing;
    NSDictionary *old = hereAlready(), *working = old ? nil : [NSDictionary dictionaryWithContentsOfFile:statePath(@"working.plist")];
    NSMutableDictionary *here = [old mutableCopy] ?: [NSMutableDictionary dictionary]; NSCountedSet *present = [NSCountedSet set]; const auto apps = installedApps();
    if (apps.empty() && ![NSFileManager.defaultManager contentsOfDirectoryAtPath:kApps error:nil]) return;
    auto arrived = [](const App &a) { return !access([a.path stringByAppendingPathComponent:a.executable].fileSystemRepresentation, F_OK); };
    for (auto &a : apps) if (arrived(a)) [present addObject:a.identifier];
    for (auto &a : apps) @autoreleasepool {
        if ([present countForObject:a.identifier] != 1 || !arrived(a)) continue;        // one is just replacing the other, or it is on its way
        NSNumber *before = here[a.identifier];
        if (recordOf(a.identifier) || conditionOf(a) == Patched) { [here removeObjectForKey:a.identifier]; continue; }
        // The update of this package ended its first patch.
        if (!old && [working[@"id"] isEqual:a.identifier] && ![working[@"keeps"] boolValue]) continue;
        if (before.intValue == HerePicked) { if (a.needsNewer) [here removeObjectForKey:a.identifier]; continue; }      // it came: new from now on
        if (old && !before && (a.needsNewer || a.decrypted)) continue;                  // new
        here[a.identifier] = @(a.needsNewer);
        if (!before || before.boolValue || !a.needsNewer || a.waits) continue;
        say(@"%@ needs a newer iOS since it was updated, and was here before Encore Lite: it is patched when that is asked for", a.name);
        notify(a.identifier, [NSString stringWithFormat:ELText(@"%@ needs a patch now", @"“%@”需要适配"), a.name],
               ELText(@"It was updated to a version for a newer iOS. Open Encore Lite to patch it.", @"新版本需要更高版本的 iOS。请打开 Encore Lite，轻点此 App 并选择“适配”。"));
    }
    bool arriving = false; if (kSystem->arriveLate) appFolders(arriving);
    NSMutableArray *skipped = [NSMutableArray arrayWithContentsOfFile:statePath(@"skip.plist")];
    NSMutableDictionary *failures = [NSMutableDictionary dictionaryWithContentsOfFile:statePath(@"failures.plist")];
    NSMutableSet *noted = [NSMutableSet setWithArray:here.allKeys], *gone = [NSMutableSet set];
    [noted addObjectsFromArray:skipped ?: @[]]; [noted addObjectsFromArray:failures.allKeys ?: @[]];
    if (present.count && !arriving) for (NSString *identifier in noted) {
        const std::string key = identifier.UTF8String; const time_t now = time(nullptr);
        if ([present countForObject:identifier]) missing.erase(key);
        else if (!missing.count(key)) missing[key] = now;
        else if (now - missing[key] >= 3) { missing.erase(key); [gone addObject:identifier]; }
    }
    [here removeObjectsForKeys:gone.allObjects];
    if (![here isEqual:old]) tell(@"here.plist", here);
    if ([gone intersectsSet:[NSSet setWithArray:skipped ?: @[]]]) { [skipped removeObjectsInArray:gone.allObjects]; tell(@"skip.plist", skipped); }
    if ([gone intersectsSet:[NSSet setWithArray:failures.allKeys ?: @[]]]) { [failures removeObjectsForKeys:gone.allObjects]; tell(@"failures.plist", failures); }
}

// Patches what the App Store installed since Encore Lite is here, and what it updated of the apps that are patched. An app that fails is tried
// again on later runs (the phone may have been locked), three times for each version.
// Says whether another pass is needed: launchd does not report apps that arrive meanwhile.
static bool automaticPass() {
    if (!ELCapabilityEnabled(ELCapAutomatic)) return false;
    shortenLog();
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:kWork error:nil])        // of a killed run
        if ([name hasPrefix:@"encore-patch-"]) remove([kWork stringByAppendingPathComponent:name]);
    removeOldExports();
    serveRequests();
    noteVersions();
    look();
    sleep(4);                               // an app is registered shortly after its folder appears
    look();
    const struct timespec before = appsChanged();
    int patched = 0; auto apps = installedApps(); const bool manual = manualUpdates();
    refreshEmbedded(apps, manual);
    NSMutableDictionary *failures = [NSMutableDictionary dictionaryWithContentsOfFile:statePath(@"failures.plist")] ?: [NSMutableDictionary dictionary];
    NSArray *skipped = [NSArray arrayWithContentsOfFile:statePath(@"skip.plist")];
    for (auto &a : apps) if (!manual && ![skipped containsObject:a.identifier]) @autoreleasepool {
        try { undoHalfSigned(a); } catch (const std::exception &e) { say(@"%@: %s", a.name, e.what()); }
    }
    std::unique_ptr<RewriteSettings> settings; NSString *adapter = nil;
    publish(apps, skipped, failures, 3);
    NSDictionary *here = hereAlready();
    // New apps first: those patched by an older version work already.
    std::vector<std::pair<App, bool>> todo;
    auto stopped = [&](const App &a) { return [failures[a.identifier][@"reason"] isEqual:kStopped]; };       // last: it may happen again
    for (bool update : {false, true}) for (bool late : {false, true}) for (auto &a : apps) if (stopped(a) == late && (a.needsNewer || (a.decrypted && !update)) && byItself(a, here) && ![skipped containsObject:a.identifier]) todo.push_back({a, update});
    bool chosen = false;
    for (auto &[a, update] : todo) @autoreleasepool {
        if (serveRequests()) {              // somebody waits for those: not only after all the others
            chosen = true; skipped = [NSArray arrayWithContentsOfFile:statePath(@"skip.plist")];
            failures = [NSMutableDictionary dictionaryWithContentsOfFile:statePath(@"failures.plist")] ?: [NSMutableDictionary dictionary];
        }
        // One of those may be this app, which is not as it was listed any more: patching it again would fail, and be told as a failure.
        if (chosen) { try { a = findApp(a.identifier); } catch (const std::exception &) { continue; } }
        shortenLog();
        if (update && manualUpdates()) break;
        if (update) {                       // an app that came meanwhile cannot be opened yet, those that are updated can: it goes first, in a new pass
            const struct timespec now = appsChanged();
            if (now.tv_sec != before.tv_sec || now.tv_nsec != before.tv_nsec) {
                const auto all = installedApps(); NSDictionary *known = hereAlready();
                if (std::any_of(all.begin(), all.end(), [&](const App &n) {
                        return n.needsNewer && byItself(n, known) && ![skipped containsObject:n.identifier] && conditionOf(n) == Store
                            && std::none_of(apps.begin(), apps.end(), [&](const App &b) { return [b.path isEqual:n.path]; });
                    })) break;
            }
        }
        if ([skipped containsObject:a.identifier]) continue;
        NSDictionary *record = nil;
        if (conditionOf(a) != (update ? Patched : Store)) continue;
        if (update) {
            if (!(record = recordOf(a.identifier)) || !describes(record, a)) continue;
            if (!settings) { settings = std::make_unique<RewriteSettings>(settingsFrom(kData, kCompat)); adapter = adapterOf(*settings); }
            if ([record[@"adapter"] isEqual:adapter] && !needsSignedUpdate(a, record)) continue;
        }
        NSString *build = update ? updateOf(a, adapter) : buildOf(a);
        NSDictionary *failure = failures[a.identifier]; int tries = [failure[@"build"] isEqual:build] ? [failure[@"tries"] intValue] : 0;
        if (tries >= 3) continue;
        // Counted before it starts, for the case that this program is ended meanwhile. While "pid" runs it is not a failure yet.
        failures[a.identifier] = @{@"build": build, @"tries": @(tries + 1), @"reason": kStopped, @"pid": @(getpid())};
        [failures writeToFile:statePath(@"failures.plist") atomically:YES];
        try {
            separately(a, update, tries == 2);
            if (update) sUpdated++;
            else tellReady(a);
            patched++; [failures removeObjectForKey:a.identifier];
        }
        catch (const Stopped &) {
            skipped = [NSArray arrayWithContentsOfFile:statePath(@"skip.plist")];
            failures = [NSMutableDictionary dictionaryWithContentsOfFile:statePath(@"failures.plist")] ?: [NSMutableDictionary dictionary];
        }
        catch (const std::exception &e) {
            say(@"%@: %s", a.name, e.what());
            failures[a.identifier] = @{@"build": build, @"tries": @(tries + 1), @"reason": @(e.what())};
            if (tries != 1) tellFailure(a, update, @(e.what()), tries == 0);        // the first time and the last
        }
        [failures writeToFile:statePath(@"failures.plist") atomically:YES];
        publishNow();
    }
    const struct timespec now = appsChanged();
    const bool again = patched || chosen || requests().count || manual != manualUpdates() || now.tv_sec != before.tv_sec || now.tv_nsec != before.tv_nsec;
    if (!again) publish(apps, skipped, failures, 1);        // what failed waits for half an hour
    if (!again && sUpdated) {
        NSString *format = ELText(sUpdated == 1 ? @"%d app is up to date with this version of Encore Lite."
                                                : @"%d apps are up to date with this version of Encore Lite.",
                                  @"已使用当前版本的 Encore Lite 重新适配 %d 个 App。");
        notify(@"updates", ELText(@"Patches updated", @"适配方案已更新"), [NSString stringWithFormat:format, sUpdated]);
        sUpdated = 0;
    }
    // Forget the files of apps that are gone.
    NSMutableSet *present = [NSMutableSet set]; for (auto &a : apps) [present addObject:a.identifier];
    if (kSystem->arriveLate) for (auto &a : installedApps()) [present addObject:a.identifier];        // one that was just being replaced was missing for a moment
    if (present.count) for (NSString *identifier in [NSFileManager.defaultManager contentsOfDirectoryAtPath:statePath(@"apps") error:nil])
        if (![present containsObject:identifier]) remove(recordFolder(identifier));
    return again;
}
// Lists apps that arrive while another one is patched, which takes minutes. They are patched in the next pass.
class NewApps {
    std::atomic<bool> stop{false}; std::thread thread;
    void watch() {
        struct timespec seen = appsChanged(); int due = 0;
        while (!stop) @autoreleasepool {
            usleep(500000);
            const struct timespec now = appsChanged();
            // Its files may follow shortly after its folder: look for some seconds.
            if (now.tv_sec != seen.tv_sec || now.tv_nsec != seen.tv_nsec) { seen = now; due = 12; }
            if (due && due-- % 4 == 0) try { look(); report(); } catch (const std::exception &) {}
        }
    }
public:
    NewApps() : thread([this] { watch(); }) {}
    ~NewApps() { stop = true; thread.join(); }
};
// On iOS 17 the files of a new app can follow long after its folder, or come in a folder that is there already, and launchd does not start this
// again for them. Waits for such an app, but not forever. Says whether something changed since `before`, which the last pass may have missed.
static bool moreArrives(const Folders &before) {
    static const time_t start = time(nullptr); bool arriving;
    while (appFolders(arriving) == before) @autoreleasepool {
        if (!arriving || requests().count || time(nullptr) - start > 900) return requests().count;
        usleep(500000);
    }
    return true;
}

// launchd starts `auto` for whatever is written anywhere below kApps, not only for a new app. RootHide's folder is in there, with our log and
// kState, so each run was the reason for the next, every ten seconds without an end (issue 110: 92 times). A run that has nothing new to look at
// therefore ends before it writes anything. This is what there is to look at, a line for each thing.
static std::string installedState() {
    char session[64] = {0}; size_t size = sizeof session - 1; struct stat st;
    sysctlbyname("kern.bootsessionuuid", session, &size, nullptr, 0);           // the jailbreak may have moved, and has to be noted in the apps again
    std::ostringstream out; out << session << ' ' << jailbreakRoot().UTF8String << ' ' << manualUpdates() << '\n';
    auto note = [&](NSString *path) {
        if (stat(path.fileSystemRepresentation, &st)) out << " -";
        else out << ' ' << st.st_ino << ' ' << st.st_mtimespec.tv_sec << '.' << st.st_mtimespec.tv_nsec;
    };
    // dpkg gives every version of the package the same dates, but not this one.
    if (!stat(NSBundle.mainBundle.executablePath.fileSystemRepresentation, &st)) out << st.st_ino << ' ' << st.st_ctimespec.tv_sec << '.' << st.st_ctimespec.tv_nsec << '\n';
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *uuid in [[fm contentsOfDirectoryAtPath:kApps error:nil] sortedArrayUsingSelector:@selector(compare:)]) @autoreleasepool {
        if ([uuid hasPrefix:@"."]) continue;
        NSString *folder = [kApps stringByAppendingPathComponent:uuid]; out << uuid.UTF8String; note(folder);
        for (NSString *n in [[fm contentsOfDirectoryAtPath:folder error:nil] sortedArrayUsingSelector:@selector(compare:)]) {
            if (![n.pathExtension isEqual:@"app"]) continue;
            NSString *path = [folder stringByAppendingPathComponent:n], *program = text(infoOf(path)[@"CFBundleExecutable"]);
            note(path); note([path stringByAppendingPathComponent:@"Info.plist"]);
            if (program.length) note([path stringByAppendingPathComponent:program]); else out << " -";
        }
        out << '\n';
    }
    return out.str();
}
// `seen`: when the last whole run began, and what it had looked at when it ended. Not there while one is at work, or if it was cut off.
static void noteSeen(time_t began, const std::string &state) {
    std::ofstream(statePath(@"seen").fileSystemRepresentation, std::ios::trunc) << began << '\n' << state;
}
static bool nothingNew() {
    struct stat st; time_t began = 0; std::string line;
    // Without a list the control app is waiting for one, and without the folder of requests it cannot ask.
    if (kShared && access([kShared stringByAppendingPathComponent:@"status.plist"].fileSystemRepresentation, F_OK)) return false;
    if (access(statePath(@"status.plist").fileSystemRepresentation, F_OK) || lstat(kChoices.fileSystemRepresentation, &st) || !S_ISDIR(st.st_mode) || requests().count || settleSwitches(true)) return false;
    std::ifstream in(statePath(@"seen").fileSystemRepresentation);
    if (!in || !std::getline(in, line) || !(began = (time_t)atoll(line.c_str()))) return false;
    const time_t age = time(nullptr) - began;
    if (age < 0 || age > 1700) return false;            // the run of every half hour, which also tries again what failed
    std::ostringstream rest; rest << in.rdbuf();
    return rest.str() == installedState();
}
// For the same reason a run that cannot even begin says why only once.
static bool saidLast(const std::string &message) {
    std::ifstream in(kLog.fileSystemRepresentation, std::ios::binary | std::ios::ate); if (!in) return false;
    const std::streamoff size = in.tellg(), length = (std::streamoff)message.size();
    if (size < length) return false;
    std::string end(message.size(), 0); in.seekg(size - length); in.read(&end[0], length);
    return in && end == message;
}

static int automatic() {
    sAuto = true;
    const time_t began = time(nullptr); std::string state;
    unlink(statePath(@"seen").fileSystemRepresentation);
    for (int fd : {1, 2}) if (int flags = fcntl(fd, F_GETFL); flags >= 0) (void)fcntl(fd, F_SETFL, flags | O_APPEND);
    if (!ownChoices()) say(@"%@ cannot be used: %s", kChoices, strerror(errno));      // launchd watches it, the control app writes there
    settleSwitches();
    look();
    // At once, so that nobody opens an app before the first pass looks at it: after an installation of the package there is no list.
    publishNow();
    // launchd forgets what changes while this runs. So look once more after the last pass, which may end with a notification.
    for (;;) {
        struct timespec seen; bool manual, arriving; const Folders folders = kSystem->arriveLate ? appFolders(arriving) : Folders();
        { NewApps watcher; do { seen = appsChanged(); manual = manualUpdates(); state = installedState(); } while (automaticPass()); }
        const struct timespec now = appsChanged();
        if (settleSwitches() || requests().count || manual != manualUpdates() || now.tv_sec != seen.tv_sec || now.tv_nsec != seen.tv_nsec) continue;
        if (kSystem->arriveLate && moreArrives(folders)) continue;
        noteSeen(began, state);             // as it was before the last pass: what changed since is looked at by the run that is started for it
        return 0;
    }
}

// appstored keeps the updates it was given, also those for a newer iOS that it was given because of EncoreInstaller, and nothing takes them back once
// that is gone (forgetOldUpdates there): the App Store went on offering them with the package removed. So the ones that wait are forgotten. Not those that are
// being installed, nor what was installed. Its folder has a different name on every phone.
static void forgetUpdates() {
    NSString *folders = onPhone(@"/private/var/containers/Data/System");
    for (NSString *folder in [NSFileManager.defaultManager contentsOfDirectoryAtPath:folders error:nil]) {
        NSString *path = [[folders stringByAppendingPathComponent:folder] stringByAppendingPathComponent:@"Documents/Persistence/storeSystem.db"];
        if (access(path.fileSystemRepresentation, F_OK)) continue;
        sqlite3 *db = NULL; int forgotten = -1;
        if (sqlite3_open_v2(path.fileSystemRepresentation, &db, SQLITE_OPEN_READWRITE, NULL) == SQLITE_OK) {
            sqlite3_busy_timeout(db, 5000);
            for (const char *table : {"app_updates", "mapi_app_update"})            // iOS has two kinds of requests for them
                if (sqlite3_exec(db, (std::string("DELETE FROM ") + table + " WHERE update_state = 0").c_str(), NULL, NULL, NULL) == SQLITE_OK)
                    forgotten = std::max(forgotten, 0) + sqlite3_changes(db);
        }
        if (forgotten < 0) say(@"the App Store's list of updates could not be changed: %s", db ? sqlite3_errmsg(db) : "no memory");
        else say(@"the App Store forgets %d waiting updates", forgotten);
        sqlite3_close(db);
    }
}

static int restoreAll() {
    int failed = 0;
    forgetUpdates();
    remove(kLaunchState);                   // nothing will be adapted any more
    remove(kPatchedList);
    remove(statePath(@"here.plist"));       // if the package is installed again, what is here then was here already
    for (NSString *identifier in [NSFileManager.defaultManager contentsOfDirectoryAtPath:statePath(@"apps") error:nil]) {
        try { restoreApp(identifier); } catch (const std::exception &e) { say(@"%@: %s", identifier, e.what()); failed = 1; }
    }
    return failed;
}

// There are no libraries for other versions, and an app adapted with none would not open. Restoring works everywhere: after an update of iOS, too.
static void needsSystem() { if (!ELSystemHere()) fail(@"this version of iOS is not supported"); }
// kState was a link to nowhere on a phone with RootHide (issue 110): nothing could be written, and the control app looked for apps for ever.
// What is in its place and leads to no folder is kept under another name. A link to a folder is fine.
static void ownState() {
    const char *path = kState.fileSystemRepresentation; struct stat st;
    if (!lstat(path, &st) && !S_ISDIR(st.st_mode)) {
        const bool leads = !stat(path, &st);
        if (leads ? !S_ISDIR(st.st_mode) : errno == ENOENT || errno == ENOTDIR || errno == ELOOP) {
            NSString *aside = [kState stringByAppendingString:@".broken"];
            for (int i = 2; !lstat(aside.fileSystemRepresentation, &st); i++) aside = [kState stringByAppendingFormat:@".broken-%d", i];
            char to[4096] = {0}; if (readlink(path, to, sizeof to - 1) < 0) to[0] = 0;
            if (rename(path, aside.fileSystemRepresentation)) fail(@"%@ is not a folder and cannot be moved: %s", kState, strerror(errno));
            say(@"%@ was not a folder%s%s: it is %@ now", kState, to[0] ? " but a link to " : "", to, aside.lastPathComponent);
        }
    }
    makeFolder(kState);
    // The control app (mobile) reads records; originals stay 0700.
    if (!stat(path, &st) && (st.st_mode & 07777) != 0755) chmod(path, 0755);
}
static int lockState() {                    // one run at a time
    ownState();
    int fd = open([kState stringByAppendingPathComponent:@"lock"].fileSystemRepresentation, O_RDWR | O_CREAT | O_CLOEXEC, 0600);
    if (fd < 0 || flock(fd, LOCK_EX)) fail(@"cannot lock %@ (run as root)", kState);
    for (NSString *identifier in [NSFileManager.defaultManager contentsOfDirectoryAtPath:statePath(@"apps") error:nil]) {
        NSString *directory = recordFolder(identifier);
        if (!pendingUpdate(directory)) continue;
        for (const auto &app : installedApps()) if ([app.identifier isEqual:identifier] && describes(recordOf(identifier), app)) rollbackUpdate(app, directory);
    }
    return fd;
}

// Every name of iOS that the apps made for a newer one cannot do without, for a look at what the library should have next
// (tweak/ios17/needs.py). From the App Store's files, patched or not: nothing is changed or started.
static int needs(NSString *only) {
    for (auto &a : installedApps()) {
        if (!a.needsNewer || (only && ![only isEqual:a.identifier])) continue;
        NSString *originals = [recordFolder(a.identifier) stringByAppendingPathComponent:@"originals"];
        for (NSString *rel in filesBelow(a.path)) @autoreleasepool {
            if (isEmbedded(rel)) continue;
            NSString *kept = [originals stringByAppendingPathComponent:rel], *path = access(kept.fileSystemRepresentation, F_OK) ? [a.path stringByAppendingPathComponent:rel] : kept;
            if (!looksLikeMacho(path)) continue;
            try { for (auto &n : encore_required(readFile(path))) printf("%s\t%s\t%s\t%s\n", a.identifier.UTF8String, a.minimum.UTF8String, rel.lastPathComponent.UTF8String, n.c_str()); }
            catch (const std::exception &e) { fprintf(stderr, "%s: %s\n", rel.UTF8String, e.what()); }
        }
    }
    return 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSArray<NSString *> *args = NSProcessInfo.processInfo.arguments; (void)argv;
        raiseMemoryLimit(getpid());
        NSString *command = argc > 1 ? args[1] : @"";
        try {
            if ([command isEqual:@"list"]) {
                for (auto &a : installedApps()) {
                    if (!a.needsNewer) continue;
                    Condition c = conditionOf(a);
                    printf("%-28s %-38s iOS %-6s %s\n", a.name.UTF8String, a.identifier.UTF8String, a.minimum.UTF8String,
                        c == Store ? "not patched" : c == Patched ? (recordOf(a.identifier) ? "patched" : "patched elsewhere") : "changed by something else");
                }
                return 0;
            }
            if ([command isEqual:@"notify"] && argc == 5) return postNotification(args[2], args[3], args[4]);
            if ([command isEqual:@"probe"] && argc == 3) return probe(args[2]);
            if ([command isEqual:@"needs"] && argc <= 3) return needs(argc == 3 ? args[2] : nil);
            if ([command isEqual:@"patch"] && argc == 3) { needsSystem(); if (!ELCapabilityEnabled(ELCapPatch)) fail(@"patching is not supported on %@", ELSystemName()); int l = lockState(); setSkipped(args[2], false); patchApp(patchedAnyway(findApp(args[2]))); publishNow(); close(l); return 0; }
            if ([command isEqual:@"export"] && argc == 3) { needsSystem(); if (!ELCapabilityEnabled(ELCapExport)) fail(@"exporting is not supported on %@", ELSystemName()); int l = lockState(); NSString *ipa = exportApp(findApp(args[2])); close(l); puts(ipa.UTF8String); return 0; }
            if ([command isEqual:@"restore"] && argc == 3) { int l = lockState(); restoreApp(args[2]); setSkipped(args[2], true); close(l); return 0; }
            if ([command isEqual:@"restore-all"] && argc == 2) { int l = lockState(), r = restoreAll(); close(l); return r; }
            if ([command isEqual:@"forget-updates"] && argc == 2) { forgetUpdates(); return 0; }
            if ([command isEqual:@"one"] && argc == 5) return one(args[2], args[3], args[4]);          // for auto, which has the lock
            if ([command isEqual:@"auto"] && argc == 2) { needsSystem(); if (!ELCapabilityEnabled(ELCapAutomatic)) return 0; if (nothingNew()) return 0; stayAlive(); int l = lockState(), r = automatic(); close(l); return r; }
            if ([command isEqual:@"metallib"] && argc == 4) {
                MetallibResult r = retarget(args[2]);
                say(@"%d converted, %d left", r.converted, r.failed); for (auto &w : r.reasons) say(@"  %s", w.c_str());
                if (!r.data.empty()) writeFile(args[3], r.data.data(), r.data.size(), nullptr);
                return 0;
            }
            if ([command isEqual:@"chain"] && argc == 4) {      // tweak/tests/classic_fixups.py
                Bytes b = encore_chain_fixups(readFile(args[2])); encore_keep_link_data(b); writeFile(args[3], b.data(), b.size(), nullptr);
                return 0;
            }
            // What exportApp does with the decrypted copy, for tweak/tests/standalone.py: copy, IPA, data, folder of the libraries, tbds, findings.
            if ([command isEqual:@"standalone"] && argc >= 8) {
                Findings found; { std::ifstream in(args[7].fileSystemRepresentation); if (!in) fail(@"missing %@", args[7]); addFindings(found, in); }
                NSString *folder = args[5]; auto exports = encore_tbd_exports(args[6].fileSystemRepresentation);
                makeStandalone(args[2], text(infoOf(args[2])[@"CFBundleExecutable"]), argc > 8, settingsFrom(args[4], [folder stringByAppendingPathComponent:@"EncoreApps16.dylib"]), found, *exports,
                               [&](const std::string &name) { return [folder stringByAppendingPathComponent:@(fileName(name).c_str())]; },
                               ELSystemHere()->uikit ? [folder stringByAppendingPathComponent:@"EncoreUIKit16.dylib"] : nil, @[], ELSystemHere()->uikit ? @"16.7" : @"17.0");
                encore_write_ipa(args[2].stringByStandardizingPath.fileSystemRepresentation, args[3].fileSystemRepresentation);
                return 0;
            }
            if ([command isEqual:@"rewrite"] && argc >= 6) {
                RewriteSettings settings = settingsFrom(args[4], args[5]); Findings found; NSString *tbds = nil, *embed = nil; bool again = false, moves = false;
                for (int i = 6; i < argc; i++) {
                    if ([args[i] isEqual:@"yes"]) continue;        // some of the tests give these three a value
                    if ([args[i] isEqual:@"--prefer-host"]) { settings.preferHostProviders = true; continue; }
                    if ([args[i] isEqual:@"--again"]) { again = true; continue; }
                    if ([args[i] isEqual:@"--relocate"]) { moves = true; continue; }
                    if (i + 1 >= argc) break;
                    if ([args[i] isEqual:@"--tbds"]) tbds = args[i + 1];
                    if ([args[i] isEqual:@"--embed"]) embed = args[i + 1];
                    if ([args[i] isEqual:@"--findings"]) { std::ifstream in(args[i + 1].fileSystemRepresentation); if (!in) fail(@"missing %@", args[i + 1]); addFindings(found, in); }
                    i++;
                }
                auto exports = tbds ? encore_tbd_exports(tbds.fileSystemRepresentation) : encore_cache_exports();
                std::set<std::string> libraries;
                auto changes = rewriteApp(args[2], settings, found, *exports, true, embed ? &libraries : nullptr, again);
                if (moves) relocate(args[2], changes);
                for (auto &l : libraries) {
                    NSString *name = @(fileName(l).c_str()), *to = [[args[3] stringByAppendingPathComponent:kEmbedded] stringByAppendingPathComponent:name];
                    makeFolder(to.stringByDeletingLastPathComponent);
                    Bytes b = readFile([embed stringByAppendingPathComponent:name]); writeFile(to, b.data(), b.size(), nullptr);
                }
                if (!libraries.empty()) linkShort(args[3], nullptr);
                for (auto &c : changes) {
                    NSString *to = [args[3] stringByAppendingPathComponent:c.path]; makeFolder(to.stringByDeletingLastPathComponent);
                    writeFile(to, c.data.data(), c.data.size(), nullptr);
                }
                return 0;
            }
        } catch (const std::exception &e) {
            const std::string message = std::string("encore-patch: ") + e.what() + "\n";
            if (![command isEqual:@"auto"] || !saidLast(message)) fputs(message.c_str(), stderr);
            return 1;
        }
        fprintf(stderr, "usage: encore-patch list | patch <bundle id> | restore <bundle id> | export <bundle id> | auto\n");
        return 2;
    }
}
