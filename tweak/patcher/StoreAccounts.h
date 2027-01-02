#pragma once
// Who is signed in to the App Store on this phone: for hermes, which fetches what belongs to an app of iOS 26 and 27. Included by main.mm.
#include <dlfcn.h>
#include <objc/message.h>
#import "../AccountAnswer.h"
static id encoreFindKey(id obj, NSString *key) {
    if ([obj isKindOfClass:NSDictionary.class]) {
        if (id v = ((NSDictionary *)obj)[key]) return v;
        for (id k in (NSDictionary *)obj) if (id r = encoreFindKey(((NSDictionary *)obj)[k], key)) return r;
    } else if ([obj isKindOfClass:NSArray.class]) {
        for (id e in (NSArray *)obj) if (id r = encoreFindKey(e, key)) return r;
    }
    return nil;
}

// The App Store accounts of this phone. A saved token names its account, and the accounts database knows the number of that. There can be several:
// one that signed out, or another for Media & Purchases. The number was taken from the record of the Apple Music subscription before, which can be
// another account: "downloaded with another Apple ID" for one's own app (issues 197 and 252).
static id answer(id object, NSString *name) { const SEL sel = NSSelectorFromString(name); return [object respondsToSelector:sel] ? ((id (*)(id, SEL))objc_msgSend)(object, sel) : nil; }
static NSArray *accountsOfTheSystem(void) {
#if !TARGET_OS_IPHONE          // the tests on a Mac: its own accounts are none of our business
    return @[];
#endif
    if (!dlopen("/System/Library/Frameworks/Accounts.framework/Accounts", RTLD_LAZY)) return @[];
    @try {
        id store = [NSClassFromString(@"ACAccountStore") new];
        id (*with)(id, SEL, id) = (id (*)(id, SEL, id))objc_msgSend;
        id type = store ? with(store, NSSelectorFromString(@"accountTypeWithAccountTypeIdentifier:"), @"com.apple.account.iTunesStore") : nil;
        NSArray *all = type ? with(store, NSSelectorFromString(@"accountsWithAccountType:"), type) : nil;
        // An account does not answer once its store is gone.
        static id keep; keep = store; (void)keep;
        return [all isKindOfClass:NSArray.class] ? all : @[];
    } @catch (NSException *e) { return @[]; }
}
// Whether iOS grants this process the keychain group of the tokens, which its signature asks for. Without it the answer is the same as for a token that is not there.
static bool mayReadTokens(void) {
    CFTypeRef (*self)(CFAllocatorRef) = (CFTypeRef (*)(CFAllocatorRef))dlsym(RTLD_DEFAULT, "SecTaskCreateFromSelf");
    CFTypeRef (*read)(CFTypeRef, CFStringRef, CFErrorRef *) = (CFTypeRef (*)(CFTypeRef, CFStringRef, CFErrorRef *))dlsym(RTLD_DEFAULT, "SecTaskCopyValueForEntitlement");
    id task = self ? (__bridge_transfer id)self(NULL) : nil; if (!task || !read) return true;       // not known
    id groups = (__bridge_transfer id)read((__bridge CFTypeRef)task, CFSTR("keychain-access-groups"), NULL);
    return [groups isKindOfClass:NSArray.class] && [groups containsObject:@"apple"];
}
// What each place said, for the log: tokens in the keychain, accounts in the database, accounts of the service, and the token of one account asked for by name.
static OSStatus tokenStatus, namedStatus; static NSUInteger tokenCount, storedCount, systemCount; static int databaseStatus; static bool askedByName, askedApple; static NSString *appstoredNote;
static NSString *tokenNote(void) {
    NSString *note = [NSString stringWithFormat:@"%lu saved (%d), %lu in the database (%d), %lu from iOS", (unsigned long)tokenCount, (int)tokenStatus, (unsigned long)storedCount, databaseStatus, (unsigned long)systemCount];
    if (askedByName) note = [note stringByAppendingFormat:@", by name %d%@", (int)namedStatus, askedApple ? @", none from AppleMediaServices" : @""];
    if (!mayReadTokens()) note = [note stringByAppendingString:@", no right to the keychain"];
    if (appstoredNote) note = [note stringByAppendingFormat:@", appstored: %@", appstoredNote];
    return note;
}
// The token of one account, asked for as AppleMediaServices does, and then by its own method: on a phone with 17.2.1 whose owner was signed in, the question for all
// tokens had no answer.
static NSString *tokenOf(NSString *identifier, id account) {
    CFTypeRef result = NULL; askedByName = true;
    NSDictionary *query = @{(id)kSecClass: (id)kSecClassGenericPassword, (id)kSecAttrService: @"com.apple.itunesstored.token", (id)kSecAttrAccessGroup: @"apple",
                            (id)kSecAttrAccount: identifier, (id)kSecReturnData: @YES, (id)kSecMatchLimit: (id)kSecMatchLimitOne};
    namedStatus = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
#ifdef ENCORE_TEST_NO_NAMED
    namedStatus = errSecItemNotFound;
#endif
    if (namedStatus == errSecSuccess && result) {
        id data = (__bridge_transfer id)result;
        if ([data isKindOfClass:NSData.class]) if (NSString *token = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]; token.length) return token;
    }
#ifdef ENCORE_TEST_NO_APPLE
    askedApple = true; return nil;
#endif
    if (!account || !dlopen("/System/Library/PrivateFrameworks/AppleMediaServices.framework/AppleMediaServices", RTLD_LAZY)) return nil;
    @try { if (NSString *token = text(answer(account, @"ams_secureToken")); token.length) return token; } @catch (NSException *e) {}
    askedApple = true; return nil;
}
struct StoreAccount { NSString *identifier, *token, *number, *storefront; bool active; };
// The same from EncoreInstaller in appstored, which iOS itself gives the tokens to. It fills a file that is made for it here, which only it and root can read, and
// which is gone as soon as it is read.
static std::vector<StoreAccount> askAppstored(void) {
    std::vector<StoreAccount> out; NSString *folders = onPhone(@"/private/var/containers/Data/System"), *file = nil; struct stat st;
    appstoredNote = @"its folder was not found";
    for (NSString *folder in [NSFileManager.defaultManager contentsOfDirectoryAtPath:folders error:nil]) {
        NSString *place = [[folders stringByAppendingPathComponent:folder] stringByAppendingPathComponent:@"Documents/Persistence"];
        if (!stat([place stringByAppendingPathComponent:@"storeSystem.db"].fileSystemRepresentation, &st)) { file = [place stringByAppendingPathComponent:EL_ACCOUNT_FILE]; break; }
    }
    if (!file) return out;
    const char *path = file.fileSystemRepresentation; unlink(path);
    const int fd = open(path, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd < 0 || fchmod(fd, 0600) || fchown(fd, st.st_uid, st.st_gid)) {
        appstoredNote = [NSString stringWithFormat:@"no file for the answer (%s)", strerror(errno)];
        if (fd >= 0) { close(fd); unlink(path); }
        return out;
    }
    appstoredNote = @"no answer"; NSArray *answers = nil;
    for (int i = 0; i < 80 && !answers; i++) {         // 8 seconds
        if (i % 10 == 0) notify_post(EL_ACCOUNT_ASKED);
        if (i == 10) for (NSString *tool in @[@"/usr/bin/launchctl", @"/bin/launchctl"])        // it may not be running
            if (NSString *here = jailbreakPath(tool); !access(here.fileSystemRepresentation, X_OK)) { run(@[here, @"kickstart", @"system/com.apple.appstored"]); break; }
        usleep(100000);
        char bytes[65536]; const ssize_t size = pread(fd, bytes, sizeof bytes, 0);
        id read = size > 0 ? [NSPropertyListSerialization propertyListWithData:[NSData dataWithBytes:bytes length:(NSUInteger)size] options:0 format:NULL error:nil] : nil;
        if ([read isKindOfClass:NSArray.class]) answers = read;
    }
    ftruncate(fd, 0); close(fd); unlink(path);
    if (!answers) return out;
    for (NSDictionary *one in answers) if ([one isKindOfClass:NSDictionary.class] && text(one[@"token"]).length)
        out.push_back({text(one[@"identifier"]), text(one[@"token"]), text(one[@"number"]), text(one[@"storefront"]), (bool)[one[@"active"] boolValue]});
    appstoredNote = [NSString stringWithFormat:@"%zu of %lu with a token", out.size(), (unsigned long)answers.count];
    return out;
}
static std::vector<StoreAccount> storeAccounts(void) {
    NSMutableDictionary<NSString *, NSString *> *tokens = [NSMutableDictionary dictionary];
    NSDictionary *query = @{(id)kSecClass: (id)kSecClassGenericPassword, (id)kSecAttrService: @"com.apple.itunesstored.token",
                            (id)kSecReturnData: @YES, (id)kSecReturnAttributes: @YES, (id)kSecMatchLimit: (id)kSecMatchLimitAll};
    CFTypeRef result = NULL;
    tokenStatus = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
#ifdef ENCORE_TEST_NO_TOKENS
    tokenStatus = errSecItemNotFound;
#endif
    if (tokenStatus == errSecSuccess && result) {
        id found = (__bridge_transfer id)result;
        if ([found isKindOfClass:NSArray.class]) for (NSDictionary *item in found) {
            NSString *account = text(item[(id)kSecAttrAccount]); NSData *data = item[(id)kSecValueData];
            NSString *token = [data isKindOfClass:NSData.class] && data.length ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
            if (account.length && token.length) tokens[account] = token;
        }
    }
    tokenCount = tokens.count; storedCount = systemCount = 0; databaseStatus = -1; askedByName = askedApple = false; appstoredNote = nil;
    std::vector<StoreAccount> out;
    auto place = [&](NSString *identifier, bool active) -> StoreAccount & {
        auto it = std::find_if(out.begin(), out.end(), [&](const StoreAccount &one) { return [one.identifier isEqual:identifier]; });
        if (it == out.end()) it = out.insert(out.end(), {identifier, tokens[identifier], nil, nil, active});
        return *it;
    };
#ifndef ENCORE_TEST_NO_DATABASE
    sqlite3 *db = NULL; sqlite3_stmt *row = NULL;
    const char *ask = "SELECT a.ZIDENTIFIER, a.ZACTIVE, p.ZKEY, p.ZVALUE FROM ZACCOUNT a JOIN ZACCOUNTTYPE t ON a.ZACCOUNTTYPE = t.Z_PK JOIN ZACCOUNTPROPERTY p ON p.ZOWNER = a.Z_PK "
                      "WHERE t.ZIDENTIFIER = 'com.apple.account.iTunesStore' AND p.ZKEY IN ('dsid', 'storefrontID')";
    if ((databaseStatus = sqlite3_open_v2(onPhone(@"/var/mobile/Library/Accounts/Accounts3.sqlite").fileSystemRepresentation, &db, SQLITE_OPEN_READONLY, NULL)) == SQLITE_OK) {
        sqlite3_busy_timeout(db, 2000);
        if ((databaseStatus = sqlite3_prepare_v2(db, ask, -1, &row, NULL)) == SQLITE_OK) while ((databaseStatus = sqlite3_step(row)) == SQLITE_ROW) {
            const char *identifier = (const char *)sqlite3_column_text(row, 0), *key = (const char *)sqlite3_column_text(row, 2); const void *bytes = sqlite3_column_blob(row, 3);
            if (!identifier || !key || !bytes) continue;
            id value = [NSKeyedUnarchiver unarchivedObjectOfClasses:[NSSet setWithObjects:NSNumber.class, NSString.class, nil]
                                                           fromData:[NSData dataWithBytes:bytes length:(NSUInteger)sqlite3_column_bytes(row, 3)] error:NULL];
            StoreAccount &one = place(@(identifier), sqlite3_column_int(row, 1) != 0);
            if (!strcmp(key, "dsid")) one.number = [value description]; else one.storefront = [value description];
        }
        sqlite3_finalize(row);
    }
    sqlite3_close(db);
#endif
    storedCount = out.size();
    for (auto &one : out) if (!one.token.length) one.token = tokenOf(one.identifier, nil);
    // What the database did not say, iOS's own service for accounts may.
    const auto complete = [](const StoreAccount &one) { return one.token.length && one.number.length && one.storefront.length; };
    if (!(out.size() && std::any_of(out.begin(), out.end(), complete) && std::all_of(out.begin(), out.end(), [](const StoreAccount &one) { return !one.token.length || (one.number.length && one.storefront.length); }))) for (id account in accountsOfTheSystem()) {
        NSString *identifier = text(answer(account, @"identifier"));
        if (!identifier.length) continue;
        systemCount++;
        StoreAccount &one = place(identifier, [[account valueForKey:@"active"] boolValue]);
        if (!one.token.length) one.token = tokenOf(identifier, account);
        id (*property)(id, SEL, NSString *) = (id (*)(id, SEL, NSString *))objc_msgSend;
        const SEL name = NSSelectorFromString(@"accountPropertyForKey:");
        if (!one.number.length) one.number = [property(account, name, @"dsid") description];
        if (!one.storefront.length) one.storefront = [property(account, name, @"storefrontID") description];
    }
    // One that signed out has no token, and is of no use.
    out.erase(std::remove_if(out.begin(), out.end(), [](const StoreAccount &one) { return !one.token.length; }), out.end());
    if (out.empty() && (storedCount || systemCount)) out = askAppstored();
    // Without an answer from the database: what the store's settings say, with the only token there is.
    if (!std::any_of(out.begin(), out.end(), [](const StoreAccount &one) { return one.number.length > 0; }) && tokens.count) {
        id number = encoreFindKey([NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/com.apple.itunesstored.plist"], @"aid");
        if (number) out = {{tokens.allKeys.firstObject, tokens.allValues.firstObject, [number description], nil, true}};
    }
    return out;
}
static NSString *activeStorefront(void) {
#ifndef ENCORE_TEST_NO_DATABASE
    NSDictionary *p = [NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/com.apple.itunesstored.plist"];
    if (NSString *saved = text(p[@"AccountsNotificationPlugin.ActiveStorefrontIdentifier"] ?: encoreFindKey(p, @"ActiveStorefrontIdentifier")); saved.length) return saved;
#endif
    if (!dlopen("/System/Library/PrivateFrameworks/StoreServices.framework/StoreServices", RTLD_LAZY)) return nil;
    @try { return text(answer(answer(NSClassFromString(@"SSDevice"), @"currentDevice"), @"storeFrontIdentifier")); } @catch (NSException *e) { return nil; }
}
