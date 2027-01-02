#!/usr/bin/env python3
"""The App Store account when iOS does not give encore-patch its token: askAppstored() in StoreAccounts.h and answerAccount() in EncoreInstaller, each as it is,
in two processes with the real signal between them. The account is made up, and nothing of this Mac's own is asked for."""
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
DAEMON = r'''
#include <objc/runtime.h>
#define objc_getClass(name) (objc_getClass)(!strcmp(name, "ACAccountStore") ? "MadeUpStore" : name)
#include "%s"
@interface MadeUpAccount : NSObject
@property NSString *identifier, *ams_secureToken; @property BOOL active; @property NSDictionary *more;
@end
@implementation MadeUpAccount
- (id)accountPropertyForKey:(NSString *)key { return self.more[key]; }
@end
static NSString *kind;
@interface MadeUpStore : NSObject
@end
@implementation MadeUpStore
- (id)accountTypeWithAccountTypeIdentifier:(NSString *)name { return name; }
- (NSArray *)accountsWithAccountType:(id)type {
    if (![type isEqual:@"com.apple.account.iTunesStore"]) return nil;
    MadeUpAccount *out = [MadeUpAccount new], *in = [MadeUpAccount new];
    out.identifier = @"A"; out.more = @{@"dsid": @1};
    in.identifier = @"B"; in.active = YES; in.more = @{@"dsid": @4294967297, @"storefrontID": @"143441-1,29"};
    if (![kind isEqual:@"none"]) in.ams_secureToken = @"made up";
    return @[out, in];
}
@end
int main(int argc, char **argv) { @autoreleasepool {
    kind = @(argv[2]);
    int db = open([@(argv[1]) stringByAppendingPathComponent:@"storeSystem.db"].fileSystemRepresentation, O_RDONLY); if (db < 0) return 1;
    answerAccount();                            // nobody asked: no file is made
    if (![kind isEqual:@"silent"]) hookAccount();
    puts("ready"); fflush(stdout); dispatch_main();
} }
'''
ASKER = r'''
#import <Foundation/Foundation.h>
#import <Security/Security.h>
#include <fcntl.h>
#include <notify.h>
#include <sqlite3.h>
#include <sys/stat.h>
#include <unistd.h>
#include <algorithm>
#include <vector>
#define SecItemCopyMatching(query, result) ((void)(query), (void)(result), errSecItemNotFound)
static NSString *root;
static NSString *onPhone(NSString *path) { return [root stringByAppendingString:path]; }
static NSString *jailbreakPath(NSString *path) { return onPhone(path); }
static NSString *text(id v) { return [v isKindOfClass:NSString.class] ? v : @""; }
static int ran; static int run(NSArray *) { ran++; return 0; }
#include "%s"
int main(int, char **argv) { @autoreleasepool {
    root = @(argv[1]); auto all = storeAccounts(); (void)activeStorefront;
    printf("%%zu|%%s|%%s|%%s|%%d|%%d|%%s\n", all.size(), all.size() ? all[0].token.UTF8String : "", all.size() ? all[0].number.UTF8String : "", all.size() ? all[0].storefront.UTF8String : "",
           all.size() && all[0].active, ran, (appstoredNote ?: @"not asked").UTF8String);
} }
'''.replace('%%', '%')


def main():
    import plistlib
    import sqlite3
    flags = ['-fobjc-arc', '-Wall', '-Werror', '-Wno-unused-function', '-I', HERE.parent, '-framework', 'Foundation', '-framework', 'Security', '-lsqlite3']
    with tempfile.TemporaryDirectory() as folder:
        folder = Path(folder).resolve()
        jobs = []
        for name, code, source, tool in (('daemon.m', DAEMON, 'installer/EncoreInstaller.m', ['clang']), ('asker.mm', ASKER, 'patcher/StoreAccounts.h', ['clang++', '-std=c++17'])):
            (folder / name).write_text(code.replace('"%s"', '"%s"' % (HERE.parent / source), 1))
            jobs.append(subprocess.Popen([*tool, *flags, folder / name, '-o', folder / name.split('.')[0]]))
        assert not any([job.wait() for job in jobs])
        root = folder / 'phone'
        place, accounts = root / 'private/var/containers/Data/System/0123/Documents/Persistence', root / 'var/mobile/Library/Accounts'
        place.mkdir(parents=True); accounts.mkdir(parents=True); (root / 'private/var/containers/Data/System/0000').mkdir()
        sqlite3.connect(place / 'storeSystem.db').execute('create table a (b)').connection.close()
        launchctl = root / 'usr/bin/launchctl'; launchctl.parent.mkdir(parents=True); launchctl.write_text('#!/bin/sh\n'); launchctl.chmod(0o755)
        file = place / 'encore-lite-account'

        def ask(): return subprocess.run([folder / 'asker', root], check=True, capture_output=True, text=True).stdout.strip()
        db = sqlite3.connect(accounts / 'Accounts3.sqlite')
        db.executescript('create table ZACCOUNT (Z_PK, ZIDENTIFIER, ZACTIVE, ZACCOUNTTYPE); create table ZACCOUNTTYPE (Z_PK, ZIDENTIFIER); create table ZACCOUNTPROPERTY (ZOWNER, ZKEY, ZVALUE);')
        assert ask() == '0||||0|0|not asked', 'nobody is signed in: there is nothing to ask'
        db.execute("insert into ZACCOUNTTYPE values (1, 'com.apple.account.iTunesStore')"); db.execute("insert into ZACCOUNT values (1, 'B', 1, 1)")
        db.execute("insert into ZACCOUNTPROPERTY values (1, 'dsid', ?)", (plistlib.dumps({'a': 1}),)); db.commit(); db.close()
        for kind, expected in (('signed in', '1|made up|4294967297|143441-1,29|1|0|1 of 2 with a token'), ('none', '0||||0|0|0 of 2 with a token'), ('silent', '0||||0|1|no answer')):
            daemon = subprocess.Popen([folder / 'daemon', place, kind], stdout=subprocess.PIPE, text=True)
            try:
                assert daemon.stdout.readline() == 'ready\n' and not file.exists()
                if kind == 'signed in':
                    # What is there already, and not made for it, stays as it is.
                    for mode, content in ((0o644, b''), (0o600, b'mine')):
                        file.write_bytes(content); file.chmod(mode); subprocess.run(['notifyutil', '-p', 'dev.px86.encore-lite.account'], check=True)
                        subprocess.run(['sleep', '0.3']); assert file.read_bytes() == content; file.unlink()
                said = ask()
                assert said == expected, (kind, said)
                assert not file.exists(), 'the answer is still there'
            finally:
                daemon.kill(); daemon.wait()
    print('Account passed')


if __name__ == '__main__':
    sys.exit(main())
