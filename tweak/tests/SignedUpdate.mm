#define main encore_patcher_main
#include "../patcher/main.mm"
#undef main

static void expect(bool passed, NSString *message) {
    if (!passed) fail(@"%@", message);
}

static void testUpdate(NSString *root) {
    App app = {[root stringByAppendingPathComponent:@"Payload/Example.app"], @"example.signed", @"Example", @"1",
               @"18.0", @"Example", 18, true, false, false, true, false, false};
    NSString *framework = @"Frameworks/Kit.framework/Kit", *added = @"en.lproj/File.strings";
    NSString *folder = [root stringByAppendingPathComponent:@"record"], *next = [root stringByAppendingPathComponent:@"stage"];
    NSString *recordPath = [folder stringByAppendingPathComponent:@"record.plist"];
    NSArray *files = @[framework, app.executable];
    NSDictionary *entry = @{@"path":app.path, @"version":app.version, @"decrypted":@YES, @"files":files};
    auto write = [](NSString *path, NSString *value) {
        makeFolder(path.stringByDeletingLastPathComponent);
        writeFile(path, value.UTF8String, strlen(value.UTF8String), nullptr);
    };
    auto live = [&](NSString *rel) { return [app.path stringByAppendingPathComponent:rel]; };
    auto original = [&](NSString *rel) { return [[folder stringByAppendingPathComponent:@"originals"] stringByAppendingPathComponent:rel]; };
    for (NSString *rel in files) {
        write(live(rel), @"working");
        makeFolder(original(rel).stringByDeletingLastPathComponent);
        expect([NSFileManager.defaultManager copyItemAtPath:NSBundle.mainBundle.executablePath toPath:original(rel) error:nil], @"fixture copy failed");
    }
    expect([@{@"CFBundleIdentifier":app.identifier, @"CFBundleVersion":app.version} writeToFile:live(@"Info.plist") atomically:YES], @"Info.plist");
    expect([entry writeToFile:recordPath atomically:YES], @"record");
    expect(needsSignedUpdate(app, entry), @"old plain record not scheduled");
    NSMutableDictionary *updated = [entry mutableCopy];
    updated[@"signedInputs"] = @YES;
    expect(!needsSignedUpdate(app, updated) && rebuildPlain(app, updated), @"repeated migration");
    updated[@"discarded"] = @YES;
    expect(!rebuildPlain(app, updated), @"discarded inputs were used");
    updated = [entry mutableCopy]; updated[@"version"] = @"2";
    expect(!rebuildPlain(app, updated), @"wrong build was used");
    updated = [entry mutableCopy]; updated[@"decrypted"] = @NO;
    expect(!rebuildPlain(app, updated), @"non-plain record selected");
    NSString *library = [kEmbedded stringByAppendingPathComponent:@"Test.dylib"];
    write(live(library), @"old library");
    linkShort(app.path, nullptr);
    stagePlainInputs(app, entry, folder, next);
    expect(sameContents(original(framework), [next stringByAppendingPathComponent:framework]) &&
           !sameContents(live(framework), original(framework)), @"staged files did not come from originals");
    std::vector<Change> changes = {{app.executable, {}, {}, [next stringByAppendingPathComponent:app.executable]}};
    includePlainPrograms(changes, next, app.executable);
    expect(changes.size() == 2 && [changes.back().path isEqual:framework] && changes.back().signing.entitlements,
           @"unchanged framework was not scheduled for signing");
    remove(original(framework)); remove(next);
    bool rejected = false;
    try { stagePlainInputs(app, entry, folder, next); } catch (const std::exception &) { rejected = true; }
    expect(rejected && !pendingUpdate(folder), @"missing original not rejected");
    snapshotUpdate(app, entry, folder, files, @[@"Test.dylib"], @[added]);
    expect(pendingUpdate(folder), @"no recovery journal");
    write(live(framework), @"partial"); write(live(library), @"new"); write(live(added), @"extra");
    unlink(live(kEmbeddedShort).fileSystemRepresentation);
    expect([updated writeToFile:recordPath atomically:YES], @"interrupted record");
    rollbackUpdate(app, folder);
    expect(!pendingUpdate(folder) && [entry isEqual:[NSDictionary dictionaryWithContentsOfFile:recordPath]], @"record not restored");
    expect([[NSString stringWithContentsOfFile:live(framework) encoding:NSUTF8StringEncoding error:nil] isEqual:@"working"], @"framework not restored");
    expect([[NSString stringWithContentsOfFile:live(library) encoding:NSUTF8StringEncoding error:nil] isEqual:@"old library"] &&
           !access(live(kEmbeddedShort).fileSystemRepresentation, F_OK) && access(live(added).fileSystemRepresentation, F_OK), @"companions not restored");
    snapshotUpdate(app, entry, folder, files, @[], @[]);
    write(live(framework), @"accepted");
    finishUpdate(folder);
    expect(!pendingUpdate(folder) && [[NSString stringWithContentsOfFile:live(framework) encoding:NSUTF8StringEncoding error:nil] isEqual:@"accepted"],
           @"commit failed");
}

// Which libraries an app cannot open without: those of its own program, not those that only an extension loads (Google on an iPhone SE, issue 350).
static void testAtLaunch(NSString *root) {
    NSString *app = [root stringByAppendingPathComponent:@"Launch.app"], *source = [root stringByAppendingPathComponent:@"empty.c"];
    auto at = [&](NSString *rel) { NSString *path = [app stringByAppendingPathComponent:rel]; makeFolder(path.stringByDeletingLastPathComponent); return path; };
    writeFile(source, "int main(void) { return 0; }", 28, nullptr);
    auto build = [&](NSString *rel, bool library, NSArray *with) {
        NSMutableArray *command = [@[@"/usr/bin/xcrun", @"clang", source, @"-o", at(rel), @"-Wl,-headerpad_max_install_names"] mutableCopy];
        if (library) [command addObjectsFromArray:@[@"-dynamiclib", @"-install_name", [@"@rpath/" stringByAppendingString:[rel substringFromIndex:11]]]];
        for (NSString *other in with) [command addObject:at(other)];
        NSTask *task = [NSTask launchedTaskWithLaunchPath:command[0] arguments:[command subarrayWithRange:NSMakeRange(1, command.count - 1)]]; [task waitUntilExit];
        expect(!task.terminationStatus, rel);
    };
    NSString *deep = @"Frameworks/Deep.framework/Deep", *kit = @"Frameworks/Kit.framework/Kit", *share = @"Frameworks/Share.framework/Share", *later = @"Frameworks/Later.framework/Later";
    build(deep, true, @[]); build(kit, true, @[deep]); build(share, true, @[]); build(later, true, @[]);
    build(@"Launch", false, @[kit]); build(@"PlugIns/Share.appex/Share", false, @[share]);
    const auto needed = loadedAtLaunch(app);
    expect(needed.count(kit.UTF8String) && needed.count(deep.UTF8String), @"a library of the app itself is not needed at launch");
    expect(!needed.count(share.UTF8String), @"a library of an extension stops the app");
    expect(!needed.count(later.UTF8String), @"a library that nothing loads stops the app");
}

int main() {
    @autoreleasepool {
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"encore-signed-test." stringByAppendingString:NSUUID.UUID.UUIDString]];
        if (!root || mkdir(root.fileSystemRepresentation, 0700)) { perror("test directory"); return 1; }
        try {
            testUpdate(root); testAtLaunch(root);
            remove(root);
            puts("Staging, signing selection, rollback, commit and libraries at launch passed");
            return 0;
        } catch (const std::exception &error) {
            remove(root);
            fprintf(stderr, "%s\n", error.what());
            return 1;
        }
    }
}
