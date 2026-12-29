#!/usr/bin/env python3
"""When EncoreStore asks the App Store's daemon for a new list of updates: reloadUpdates() itself, with a made-up daemon.
And what EncoreInstaller takes out of the daemon's database before that: forgetOldUpdates() itself, with a database like the real one.
The same for the apps that are turned off in the control app: forgetHiddenUpdates()."""
import re
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
START = r'''
#import <Foundation/Foundation.h>
#include <assert.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <os/log.h>
#include <unistd.h>
static BOOL off, fails, silent; static int asked; static void (^held)(id, NSError *);
#define access(path, mode) (off ? 0 : -1)
typedef enum { ELDecryptDayOff, ELDecryptDayNewest, ELDecryptDayAll } ELDecryptDayMode;
static ELDecryptDayMode ELDecryptDay(void) { return ELDecryptDayOff; }
static NSString *const kSpoofOff = @"/unused";
@interface ASDUpdatesService : NSObject
@end
@implementation ASDUpdatesService
+ (instancetype)defaultService { static id one; if (!one) one = [self new]; return one; }
#ifdef OLDER
- (void)reloadFromServer { asked++; }
#else
- (void)reloadFromServerWithCompletionBlock:(void (^)(id, NSError *))block {
    asked++;
    if (silent) held = block; else block(fails ? nil : @[], fails ? [NSError errorWithDomain:NSURLErrorDomain code:-1009 userInfo:nil] : nil);
}
#endif
@end
'''
END = r'''
static int opened(void) {       // how often the App Store's coming to the front asks
    asked = 0; reloadUpdates();
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    return asked;
}
int main(void) { @autoreleasepool {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults; NSString *key = @"EncoreLiteCompatibility";
    [defaults setObject:@"off" forKey:key]; off = YES;          // as 0.4.13 to 0.5.6 left it
    assert(opened() == 1 && [[defaults stringForKey:key] isEqual:@"off 9.9"] && opened() == 0);
    [defaults setObject:@"off 9.8" forKey:key]; assert(opened() == 1 && opened() == 0);         // after an update
    off = NO; assert(opened() == 1 && opened() == 0);
#ifndef OLDER
    off = YES; fails = YES; assert(opened() == 1 && opened() == 1 && [[defaults stringForKey:key] isEqual:@"on 9.9"]);
    fails = NO; assert(opened() == 1 && opened() == 0);
    off = NO; silent = YES; assert(opened() == 1 && opened() == 0);         // not twice while the first is under way
    void (^late)(id, NSError *) = held; silent = NO; off = YES;
    [defaults removeObjectForKey:key]; assert(opened() == 1); late(@[], nil);
    assert(opened() == 0 && [[defaults stringForKey:key] isEqual:@"off 9.9"]);      // an answer for the switch as it was
#endif
    [defaults removeObjectForKey:key];
} }
'''

DAEMON = r'''
#include "%s"
#include <assert.h>
static int count(sqlite3 *db, const char *sql) { sqlite3_stmt *s; assert(!sqlite3_prepare_v2(db, sql, -1, &s, NULL)); assert(sqlite3_step(s) == SQLITE_ROW); int n = sqlite3_column_int(s, 0); sqlite3_finalize(s); return n; }
static sqlite3 *make(NSString *path, const char *sql) { sqlite3 *db; assert(!sqlite3_open(path.UTF8String, &db) && !sqlite3_exec(db, sql, NULL, NULL, NULL)); return db; }
int main(int argc, char **argv) { @autoreleasepool {
    NSString *folder = [@(argv[1]) stringByAppendingPathComponent:@"Persistence"], *key = @"EncoreLiteListVersion";
    [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
    sqlite3 *other = make([folder stringByAppendingPathComponent:@"other.db"], "PRAGMA journal_mode=WAL; CREATE TABLE a (b)");
    const char *fill = "INSERT INTO app_updates VALUES ('waits', 0), ('waits too', 0), ('installed', 1), ('installing', 2)";
    sqlite3 *db = make([folder stringByAppendingPathComponent:@"storeSystem.db"], "PRAGMA journal_mode=WAL; CREATE TABLE app_updates (bundle_id TEXT, update_state INTEGER);"
        "CREATE TABLE mapi_app_update (bundle_id TEXT, update_state INTEGER); INSERT INTO mapi_app_update VALUES ('newer kind', 0), ('installed', 1)");
    assert(!sqlite3_exec(db, fill, NULL, NULL, NULL));
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults; [defaults removeObjectForKey:key];
    forgetOldUpdates();                         // while the daemon has it open
    assert(count(db, "SELECT count(*) FROM app_updates WHERE update_state = 0") == 0 && count(db, "SELECT count(*) FROM app_updates") == 2);
    assert(count(db, "SELECT count(*) FROM mapi_app_update") == 1 && [[defaults stringForKey:key] isEqual:@"18.7"]);
    assert(!sqlite3_exec(db, fill, NULL, NULL, NULL)); forgetOldUpdates();     // the version is the same: a new list is only added to
    assert(count(db, "SELECT count(*) FROM app_updates WHERE update_state = 0") == 2);
    [defaults setObject:@"17.2.1" forKey:key]; forgetOldUpdates();
    assert(count(db, "SELECT count(*) FROM app_updates WHERE update_state = 0") == 0);
    NSFileManager *files = NSFileManager.defaultManager; NSData *before = [NSData dataWithContentsOfFile:ELPolicyPath];
    assert(!sqlite3_exec(db, "DELETE FROM app_updates; INSERT INTO app_updates VALUES ('hidden', 0), ('hidden', 2), ('shown', 0), ('unknown', 0);"
        "DELETE FROM mapi_app_update; INSERT INTO mapi_app_update VALUES ('hidden', 0), ('hidden', 1)", NULL, NULL, NULL));
    [files removeItemAtPath:ELPolicyPath error:nil]; forgetHiddenUpdates();                 // no choice was made yet
    assert(count(db, "SELECT count(*) FROM app_updates") == 4 && count(db, "SELECT count(*) FROM mapi_app_update") == 2);
    assert(([@{@"hidden": @NO, @"shown": @YES} writeToFile:ELPolicyPath atomically:YES])); forgetHiddenUpdates();
    assert(count(db, "SELECT count(*) FROM app_updates WHERE bundle_id = 'hidden'") == 1 && count(db, "SELECT count(*) FROM app_updates WHERE update_state = 0") == 2);
    assert(count(db, "SELECT count(*) FROM mapi_app_update") == 1);
    if (before) [before writeToFile:ELPolicyPath atomically:YES]; else [files removeItemAtPath:ELPolicyPath error:nil];
    sqlite3_close(db); [defaults setObject:@"17.2.1" forKey:key]; forgetOldUpdates();       // not found: tried again the next time
    assert([[defaults stringForKey:key] isEqual:@"17.2.1"]);
    [defaults removeObjectForKey:key]; sqlite3_close(other);
} }
'''


def main():
    source = (HERE.parent / 'store/EncoreStore.m').read_text()
    function = re.search(r'^static void reloadUpdates\(void\) \{.*?^\}\n', source, re.M | re.S)[0]
    with tempfile.TemporaryDirectory() as folder:
        for name, flags in (('now', []), ('older', ['-DOLDER'])):
            code, program = Path(folder, name + '.m'), Path(folder, 'encore-update-list-' + name)
            code.write_text(START + function + END)
            subprocess.run(['clang', '-fobjc-arc', '-Wall', '-Werror', '-Wno-unused-variable', '-DENCORE_VERSION="9.9"', *flags, '-framework', 'Foundation', code, '-o', program], check=True)
            subprocess.run([program], check=True)
        code, program = Path(folder, 'daemon.m'), Path(folder, 'encore-update-list-daemon')
        code.write_text(DAEMON.replace('%s', str(HERE.parent / 'installer/EncoreInstaller.m'), 1))
        subprocess.run(['clang', '-fobjc-arc', '-Wall', '-Werror', '-framework', 'Foundation', '-lsqlite3', code, '-o', program], check=True)
        subprocess.run([program, folder], check=True)
    print('Update list passed')


if __name__ == '__main__':
    sys.exit(main())
