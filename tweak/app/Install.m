#import "../AppleApps.h"
#import "../DecryptDayMode.h"
#import "../Localization.h"
#import "Install.h"
#import "../PatchedApps.h"
#include <errno.h>
#include <fcntl.h>
#include <objc/message.h>
#include <unistd.h>
#include <zlib.h>

// ---- what is in the IPA ------------------------------------------------------
static uint32_t u16(const uint8_t *p) { return p[0] | p[1] << 8; }
static uint32_t u32(const uint8_t *p) { return u16(p) | u16(p + 2) << 16; }
static uint64_t u64(const uint8_t *p) { return u32(p) | (uint64_t)u32(p + 4) << 32; }

static NSData *readAt(int fd, uint64_t at, size_t size) {
    NSMutableData *d = [NSMutableData dataWithLength:size];
    ssize_t n = pread(fd, d.mutableBytes, size, (off_t)at);
    if (n < 0) return nil;
    d.length = (NSUInteger)n;
    return d;
}

// All of a file up to 16 MB, or with `most` only its beginning.
static NSData *entryData(int fd, const uint8_t *entry, uint32_t most) {
    uint32_t method = u16(entry + 10), packed = u32(entry + 20), size = u32(entry + 24);
    uint64_t at = u32(entry + 42);
    const BOOL part = most && size > most;
    if (part) { size = most; packed = MIN(packed, most + (64 << 10)); }     // compressing does not add more than that
    if (packed > (16 << 20) || size > (16 << 20)) return nil;
    if (at == 0xFFFFFFFF) {                                 // zip64: the only field that can need it for a small file
        const uint8_t *extra = entry + 46 + u16(entry + 28), *end = extra + u16(entry + 30);
        for (; extra + 12 <= end; extra += 4 + u16(extra + 2)) if (u16(extra) == 1) { at = u64(extra + 4); break; }
    }
    NSData *local = readAt(fd, at, 30);
    if (local.length < 30 || u32(local.bytes) != 0x04034b50) return nil;
    const uint8_t *l = local.bytes;
    NSData *body = readAt(fd, at + 30 + u16(l + 26) + u16(l + 28), packed);
    if (body.length != packed) return nil;
    if (method == 0) return part ? [body subdataWithRange:NSMakeRange(0, MIN(body.length, (NSUInteger)size))] : body;
    if (method != 8) return nil;
    NSMutableData *out = [NSMutableData dataWithLength:size];
    z_stream s = {0};
    if (inflateInit2(&s, -15) != Z_OK) return nil;
    s.next_in = (Bytef *)body.bytes; s.avail_in = packed; s.next_out = out.mutableBytes; s.avail_out = size;
    int result = inflate(&s, Z_FINISH);
    inflateEnd(&s);
    return (result == Z_STREAM_END || part) && s.total_out == size ? out : nil;
}

// Goes through the files in the IPA until `visit` says YES. It gets the path, and the entry, which entryData can read.
static void entriesOf(NSString *ipa, BOOL (^visit)(int fd, NSArray<NSString *> *path, const uint8_t *entry)) {
    int fd = open(ipa.fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return;
    uint64_t length = (uint64_t)lseek(fd, 0, SEEK_END), tailSize = MIN(length, 65536 + 22 + 20), start = 0, size = 0;
    NSData *tail = readAt(fd, length - tailSize, (size_t)tailSize);
    const uint8_t *t = tail.bytes;
    for (NSInteger i = (NSInteger)tail.length - 22; i >= 0; i--) {
        if (u32(t + i) != 0x06054b50) continue;             // end of the central directory
        size = u32(t + i + 12); start = u32(t + i + 16);
        if ((start == 0xFFFFFFFF || size == 0xFFFFFFFF) && i >= 20 && u32(t + i - 20) == 0x07064b50) {
            NSData *end = readAt(fd, u64(t + i - 12), 56);
            if (end.length == 56 && u32(end.bytes) == 0x06064b50) { size = u64((const uint8_t *)end.bytes + 40); start = u64((const uint8_t *)end.bytes + 48); }
        }
        break;
    }
    if (size && size < (256 << 20) && start < length) {
        NSData *directory = readAt(fd, start, (size_t)size);
        const uint8_t *d = directory.bytes; size_t n = directory.length;
        for (size_t at = 0; at + 46 <= n && u32(d + at) == 0x02014b50;) {
            size_t name = u16(d + at + 28), next = at + 46 + name + u16(d + at + 30) + u16(d + at + 32);
            if (next > n) break;
            NSString *path = [[NSString alloc] initWithBytes:d + at + 46 length:name encoding:NSUTF8StringEncoding];
            if (path && visit(fd, path.pathComponents, d + at)) break;
            at = next;
        }
    }
    close(fd);
}

static NSDictionary *plist(NSData *data) {
    id value = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:nil error:nil] : nil;
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}
static BOOL inApp(NSArray<NSString *> *path, NSString *name) {      // Payload/Some.app/name
    return path.count == 3 && [path[0] isEqual:@"Payload"] && [path[1].pathExtension isEqual:@"app"] && [path[2] isEqual:name];
}
static NSDictionary *infoOfIPA(NSString *ipa) {
    __block NSData *found = nil;
    entriesOf(ipa, ^BOOL(int fd, NSArray *path, const uint8_t *entry) { if (inApp(path, @"Info.plist")) found = entryData(fd, entry, 0); return found != nil; });
    return plist(found);
}

// -1 if it is no program that iOS can run, or whether it is encrypted.
static int encryptionOf(NSData *program) {
    const uint8_t *p = program.bytes; const size_t n = program.length;
    if (n < 32 || u32(p) != 0xFEEDFACF) return -1;
    for (size_t at = 32, i = 0; i < u32(p + 16) && at + 24 <= n; i++) {
        const uint32_t size = u32(p + at + 4);
        if (size < 8 || size > n - at) return -1;
        if (u32(p + at) == 0x2c) return u32(p + at + 16) != 0;          // LC_ENCRYPTION_INFO_64, cryptid
        at += size;
    }
    return 0;
}

// ---- installing --------------------------------------------------------------
static NSString *text(id value) { return [value isKindOfClass:NSString.class] ? value : nil; }

// While this file exists, encore-patch has not made the app ready and EncoreLaunch does not let it start (launch/Waiting.h).
// It has the path of the installed copy that the new one replaces.
static NSString *markOf(NSString *identifier) { return [@"/private/var/tmp/encore-decrypted" stringByAppendingPathComponent:identifier]; }

static NSString *installedPath(NSString *identifier) {
    NSString *base = @"/private/var/containers/Bundle/Application";
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *uuid in [fm contentsOfDirectoryAtPath:base error:nil]) {
        NSString *folder = [base stringByAppendingPathComponent:uuid];
        for (NSString *name in [fm contentsOfDirectoryAtPath:folder error:nil]) {
            if (![name.pathExtension isEqual:@"app"]) continue;
            NSString *app = [folder stringByAppendingPathComponent:name];
            if ([[NSDictionary dictionaryWithContentsOfFile:[app stringByAppendingPathComponent:@"Info.plist"]][@"CFBundleIdentifier"] isEqual:identifier]) return app;
        }
    }
    return nil;
}

NSDictionary<NSString *, NSString *> *EncoreReadIPA(NSString *ipa, NSString **error) {
    NSDictionary *info = infoOfIPA(ipa);
    NSString *identifier = text(info[@"CFBundleIdentifier"]), *program = text(info[@"CFBundleExecutable"]), *minimum = text(info[@"MinimumOSVersion"]) ?: @"";
    if (!identifier.length || [identifier containsString:@"/"] || [identifier hasPrefix:@"."] || !program.length) { *error = EL(@"import.invalid"); return nil; }
    if (ELAppleIdentifier(identifier)) { *error = EL(@"import.apple"); return nil; }
    __block NSData *head = nil, *store = nil; __block uint64_t size = 0;
    entriesOf(ipa, ^BOOL(int fd, NSArray *path, const uint8_t *entry) {
        size += u32(entry + 24);
        if (inApp(path, program)) head = entryData(fd, entry, 512 << 10);
        if (path.count == 1 && [path[0] isEqual:@"iTunesMetadata.plist"]) store = entryData(fd, entry, 0);
        return NO;
    });
    const int encrypted = encryptionOf(head);
    if (encrypted < 0) { *error = EL(@"import.program"); return nil; }
    if (encrypted && ELNeedsDecryptDay(minimum.UTF8String)) { *error = [NSString stringWithFormat:EL(@"import.encrypted"), minimum]; return nil; }
    // encore-patch works on a copy while the installed app is there.
    NSNumber *room = [NSFileManager.defaultManager attributesOfFileSystemForPath:ipa.stringByDeletingLastPathComponent error:nil][NSFileSystemFreeSize];
    const uint64_t needed = size * 2 + (300ULL << 20);
    if (room && room.unsignedLongLongValue < needed) {
        *error = [NSString stringWithFormat:EL(@"import.space"), [NSByteCountFormatter stringFromByteCount:(long long)needed countStyle:NSByteCountFormatterCountStyleFile]];
        return nil;
    }
    NSMutableDictionary *out = [@{@"id": identifier, @"minimum": minimum} mutableCopy];
    out[@"version"] = text(info[@"CFBundleShortVersionString"]) ?: text(info[@"CFBundleVersion"]) ?: @"?";
    out[@"name"] = text(info[@"CFBundleDisplayName"]) ?: text(info[@"CFBundleName"]) ?: identifier;
    id item = plist(store)[@"itemId"];
    if ([item isKindOfClass:NSNumber.class] && [item longLongValue] > 0) out[@"item"] = [item stringValue];
    NSString *before = installedPath(identifier);
    if (before) {
        NSDictionary *old = [NSDictionary dictionaryWithContentsOfFile:[before stringByAppendingPathComponent:@"Info.plist"]];
        out[@"installed"] = text(old[@"CFBundleShortVersionString"]) ?: text(old[@"CFBundleVersion"]) ?: @"?";
    }
    return out;
}

// AppSync Unified has iOS's installer take an app with any signature. All its packages have this file. If the sandbox does not say, it is there.
static BOOL hasAppSync(void) {
    static const char here; Dl_info own;
    NSString *root = ELRootOf(dladdr(&here, &own) && own.dli_fname ? @(own.dli_fname) : @"");
    return !access([root stringByAppendingString:@"/Library/MobileSubstrate/DynamicLibraries/AppSyncUnified-installd.dylib"].fileSystemRepresentation, F_OK) || errno != ENOENT;
}
static BOOL hasTrollStore(void) {
    NSString *app = installedPath(@"com.opa334.TrollStore");
    return app && !access([app stringByAppendingPathComponent:@"trollstorehelper"].fileSystemRepresentation, F_OK);
}
// The user's own from the App Store. iOS installs it as it is, and TrollStore cannot.
static BOOL encryptedIPA(NSString *ipa, NSString *program) {
    __block int encrypted = 0;
    entriesOf(ipa, ^BOOL(int fd, NSArray *path, const uint8_t *entry) {
        if (!inApp(path, program)) return NO;
        encrypted = encryptionOf(entryData(fd, entry, 512 << 10));
        return YES;
    });
    return encrypted > 0;
}

// Has TrollStore install it. Its helper has to run as root, so encore-patch starts it (installWithTrollStore in patcher/main.mm) and finds the file by the
// app's identifier.
static NSString *installWithTrollStore(NSString *ipa, NSString *identifier) {
    NSString *file = [[ipa.stringByDeletingLastPathComponent stringByAppendingPathComponent:identifier] stringByAppendingPathExtension:@"ipa"];
    NSDictionary *(^answer)(void) = ^NSDictionary *{ id one = [NSDictionary dictionaryWithContentsOfFile:EncoreStateFile(@"result.plist")][identifier]; return [one isKindOfClass:NSDictionary.class] ? one : nil; };
    NSDictionary *old = answer();
    if (rename(ipa.fileSystemRepresentation, file.fileSystemRepresentation)) return [NSString stringWithFormat:EL(@"install.trollstoreFailed"), @(strerror(errno))];
    NSString *error = EncoreAsk(identifier, @"install");
    if (error) error = [NSString stringWithFormat:EL(@"install.trollstoreFailed"), error];
    for (NSDate *start = NSDate.date; !error && -start.timeIntervalSinceNow < 900; usleep(500000)) @autoreleasepool {      // it may be patching another app
        NSDictionary *now = answer();
        if (!now || [now isEqual:old] || ![now[@"action"] isEqual:@"install"]) continue;
        sleep(1);                           // the date has whole seconds: the next request must not find this answer
        NSString *why = text(now[@"error"]);
        return why.length ? [NSString stringWithFormat:EL(@"install.trollstoreFailed"), ELReason(why)] : nil;
    }
    unlink(file.fileSystemRepresentation);
    return error ?: EL(@"install.trollstoreTimeout");
}

static NSString *install(NSString *ipa, NSString *identifier, NSDictionary *metadata, void (^progress)(NSString *)) {
    id workspace = ((id (*)(id, SEL))objc_msgSend)(NSClassFromString(@"LSApplicationWorkspace"), NSSelectorFromString(@"defaultWorkspace"));
    SEL run = NSSelectorFromString(@"installApplication:withOptions:error:usingBlock:");
    if (![workspace respondsToSelector:run]) return EL(@"install.unsupported");
    NSDictionary *options = @{
        @"CFBundleIdentifier": identifier, @"AllowInstallLocalProvisioned": @YES,
        @"iTunesMetadata": [NSPropertyListSerialization dataWithPropertyList:metadata format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil],
    };
    NSError *error = nil;
    BOOL ok = ((BOOL (*)(id, SEL, NSURL *, NSDictionary *, NSError **, void (^)(NSDictionary *)))objc_msgSend)(workspace, run, [NSURL fileURLWithPath:ipa], options, &error, ^(NSDictionary *step) {
        NSNumber *percent = [step isKindOfClass:NSDictionary.class] ? step[@"PercentComplete"] : nil;
        if ([percent isKindOfClass:NSNumber.class]) progress([NSString stringWithFormat:EL(@"install.progress"), percent.intValue]);
    });
    NSLog(@"encore-install: %@ %d %@", identifier, ok, error);
    if (ok) return nil;
    NSString *why = [NSString stringWithFormat:EL(@"install.failed"), error.localizedDescription ?: EL(@"install.unknown")];
    return hasAppSync() ? why : [NSString stringWithFormat:@"%@\n\n%@", why, EL(@"install.needs")];
}

NSString *EncoreUninstall(NSString *identifier) {
    if (!identifier.length || ELAppleIdentifier(identifier)) return EL(@"delete.unsupported");
    id workspace = ((id (*)(id, SEL))objc_msgSend)(NSClassFromString(@"LSApplicationWorkspace"), NSSelectorFromString(@"defaultWorkspace"));
    SEL run = NSSelectorFromString(@"uninstallApplication:withOptions:error:usingBlock:");
    if (![workspace respondsToSelector:run]) return EL(@"delete.unsupported");
    NSError *error = nil;
    BOOL ok = ((BOOL (*)(id, SEL, NSString *, NSDictionary *, NSError **, id))objc_msgSend)(workspace, run, identifier, nil, &error, nil);
    NSLog(@"encore-delete: %@ %d %@", identifier, ok, error);
    return ok ? nil : error.localizedDescription ?: EL(@"install.unknown");
}

// encore-patch notes a failure before it starts, in case it is ended meanwhile, and removes it after. Until then it is none.
static BOOL stillWorking(NSDictionary *failure) {
    const pid_t pid = [failure[@"pid"] intValue];
    return pid > 0 && (!kill(pid, 0) || errno == EPERM);
}

// encore-patch signs the app again, and adapts it if it needs a newer iOS. Then it removes the mark.
static NSString *waitUntilReady(NSString *identifier, NSString *state) {
    NSString *failures = [state stringByAppendingPathComponent:@"failures.plist"];
    NSDictionary *old = [NSDictionary dictionaryWithContentsOfFile:failures][identifier];      // of an earlier installation
    for (NSDate *start = NSDate.date; -start.timeIntervalSinceNow < 600; sleep(1)) @autoreleasepool {
        if (access(markOf(identifier).fileSystemRepresentation, F_OK)) return nil;
        NSDictionary *failure = [NSDictionary dictionaryWithContentsOfFile:failures][identifier];
        if (!failure || [failure isEqual:old] || stillWorking(failure)) continue;
        // It may have finished since the file was read.
        if (access(markOf(identifier).fileSystemRepresentation, F_OK)) return nil;
        if ([failure isEqual:[NSDictionary dictionaryWithContentsOfFile:failures][identifier]]) return [NSString stringWithFormat:EL(@"install.patchError"), ELReason(failure[@"reason"])];
    }
    return EL(@"install.timeout");
}

void EncoreInstallIPA(NSString *ipa, NSString *itemID, NSString *name, BOOL chosen, NSString *state, void (^progress)(NSString *), void (^completion)(NSString *)) {
    void (^report)(NSString *) = ^(NSString *message) { dispatch_async(dispatch_get_main_queue(), ^{ progress(message); }); };
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSDictionary *info = infoOfIPA(ipa);
        NSString *identifier = text(info[@"CFBundleIdentifier"]), *minimum = text(info[@"MinimumOSVersion"]), *error = nil;
        if (!identifier.length || [identifier containsString:@"/"] || [identifier hasPrefix:@"."]) error = EL(@"install.invalid");
        // iOS 16 cannot open the encryption of apps for iOS 26 and 27, so those are taken only from decrypt.day, which has them decrypted.
        else if (!chosen && ELNeedsDecryptDay(minimum.UTF8String) && !ELDecryptDayOn()) error = [NSString stringWithFormat:EL(@"install.version"), minimum];
        else {
            NSMutableDictionary *metadata = [@{@"softwareVersionBundleId": identifier, @"kind": @"software",
                                               // Which release this is, in Apple's own numbering, is not known. Without a number the App Store
                                               // takes the app for an old one: it shows UPDATE and may replace it. So: newer than any.
                                               @"softwareVersionExternalIdentifier": @(INT32_MAX)} mutableCopy];
            if (itemID.longLongValue > 0) metadata[@"itemId"] = @(itemID.longLongValue);     // a chosen IPA may not say
            if (name.length) metadata[@"itemName"] = name;
            metadata[@"bundleShortVersionString"] = text(info[@"CFBundleShortVersionString"]);
            metadata[@"bundleVersion"] = text(info[@"CFBundleVersion"]);
            // With AppSync Unified as before: the App Store knows an app that iOS installed, and it can be deleted on the Home Screen.
            const BOOL trollStore = !hasAppSync() && hasTrollStore() && !encryptedIPA(ipa, text(info[@"CFBundleExecutable"]));
            report(trollStore ? EL(@"install.trollstore") : EL(@"install.start"));
            NSString *mark = markOf(identifier);
            [NSFileManager.defaultManager createDirectoryAtPath:mark.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
            if (![(installedPath(identifier) ?: @"") writeToFile:mark atomically:YES encoding:NSUTF8StringEncoding error:nil]) error = EL(@"install.prepareError");
            else if ((error = trollStore ? installWithTrollStore(ipa, identifier) : install(ipa, identifier, metadata, report))) unlink(mark.fileSystemRepresentation);
        }
        unlink(ipa.fileSystemRepresentation);
        if (!error && !chosen) { report(EL(@"install.prepare")); error = waitUntilReady(identifier, state); }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(error); });
    });
}
