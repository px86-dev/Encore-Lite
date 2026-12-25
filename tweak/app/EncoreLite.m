// Encore Lite — the on-device control app.
//
// One screen: the Encore mark, a switch that turns the App Store version spoof on and off, the list of apps Encore Lite has
// adapted (or failed to), and a button that gathers the logs and any recent app crash reports into a zip and opens the share
// sheet. It is a plain UIKit app so it runs on iOS 16 itself; nothing here is spoofed or rewritten.
//
// Spoofing is the EncoreInstaller kill switch: the file /private/var/tmp/encore-installer.off. Present = the phone reports its
// real iOS 16 to the App Store (nothing to download that needs 17/18, nothing looks wrong to Apple). Absent = it reports 18.7
// so 17/18 apps can be downloaded. Turn it off once the apps you want are installed.
#import <UIKit/UIKit.h>
#include <dirent.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <zlib.h>
#import "DecryptDay.h"
#import "Install.h"
#include <objc/message.h>

static NSString *const kOffFile = @"/private/var/tmp/encore-installer.off";
static NSString *const kDecryptDayOn = @"/private/var/tmp/encore-decryptday.on";
static NSString *const kChoices = @"/private/var/tmp/encore-choices";       // read by applyChoices in patcher/main.mm

// ---- jailbreak root ---------------------------------------------------------
// The daemon logs and state sit under the jailbreak root: '' on rootful, /var/jb on rootless, and on RootHide a folder with a new
// name after each jailbreak. This app is in it (<root>/Applications/EncoreLite.app), so it knows the name.
static NSString *roothideRoot(void) {
    NSString *path = NSBundle.mainBundle.bundlePath, *below = @"/Applications/EncoreLite.app";
    return [path containsString:@"/.jbroot-"] && [path hasSuffix:below] ? [path substringToIndex:path.length - below.length] : nil;
}
static NSString *jbRoot(void) {
    if (roothideRoot()) return roothideRoot();
    struct stat st;
    if (stat("/var/jb", &st) == 0 && S_ISDIR(st.st_mode)) return @"/var/jb";
    return @"";
}
static NSString *jbPath(NSString *p) { return [jbRoot() stringByAppendingString:p]; }
static NSString *stateDir(void) {                       // kState in patcher/main.mm
    if (roothideRoot()) return jbPath(@"/var/lib/encore-lite");
    NSString *rootless = @"/var/root/Library/encore-lite";
    return [jbRoot() length] ? rootless : @"/var/lib/encore-lite";
}

// ---- spoofing switch --------------------------------------------------------
static BOOL spoofingOn(void) { return access(kOffFile.fileSystemRepresentation, F_OK) != 0; }
static void setSpoofing(BOOL on) {
    if (on) unlink(kOffFile.fileSystemRepresentation);
    else { int fd = open(kOffFile.fileSystemRepresentation, O_CREAT | O_WRONLY, 0644); if (fd >= 0) close(fd); }
}

// ---- decrypt.day switch ----------------------------------------------------
static BOOL decryptDayOn(void) { return access(kDecryptDayOn.fileSystemRepresentation, F_OK) == 0; }
static void setDecryptDay(BOOL on) {
    if (on) { int fd = open(kDecryptDayOn.fileSystemRepresentation, O_CREAT | O_WRONLY, 0644); if (fd >= 0) close(fd); }
    else unlink(kDecryptDayOn.fileSystemRepresentation);
}

// ---- adapted-app records ----------------------------------------------------
typedef struct { NSString *name, *status; } AppRow;

static NSArray<NSDictionary *> *adaptedApps(void) {
    NSMutableArray *rows = [NSMutableArray array];
    NSString *apps = [stateDir() stringByAppendingPathComponent:@"apps"];
    NSDictionary *failures = [NSDictionary dictionaryWithContentsOfFile:[stateDir() stringByAppendingPathComponent:@"failures.plist"]] ?: @{};
    NSArray *left = [NSArray arrayWithContentsOfFile:[stateDir() stringByAppendingPathComponent:@"skip.plist"]] ?: @[];
    NSMutableSet *all = [NSMutableSet setWithArray:[NSFileManager.defaultManager contentsOfDirectoryAtPath:apps error:nil] ?: @[]];
    NSDictionary *names = [NSDictionary dictionaryWithContentsOfFile:[stateDir() stringByAppendingPathComponent:@"names.plist"]] ?: @{};   // of installed apps
    NSMutableSet *others = [NSMutableSet setWithArray:left];
    [others addObjectsFromArray:failures.allKeys];
    for (NSString *id_ in others) if (names[id_]) [all addObject:id_];
    for (NSString *id_ in all) {
        NSDictionary *rec = [NSDictionary dictionaryWithContentsOfFile:[[apps stringByAppendingPathComponent:id_] stringByAppendingPathComponent:@"record.plist"]];
        NSDictionary *info = rec[@"path"] ? [NSDictionary dictionaryWithContentsOfFile:[rec[@"path"] stringByAppendingPathComponent:@"Info.plist"]] : nil;
        NSString *name = info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: names[id_]
            ?: [rec[@"path"] lastPathComponent].stringByDeletingPathExtension ?: id_;
        NSString *status = rec ? @"Adapted" : @"Pending";
        if (failures[id_]) status = @"Failed";
        if ([left containsObject:id_]) status = @"Not adapted";
        if (!access([kChoices stringByAppendingPathComponent:id_].fileSystemRepresentation, F_OK)) status = @"Working…";
        [rows addObject:@{ @"name": name, @"status": status, @"id": id_, @"reason": failures[id_][@"reason"] ?: @"" }];
    }
    [rows sortUsingComparator:^(NSDictionary *a, NSDictionary *b) { return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]]; }];
    return rows;
}

// Asks encore-patch, which runs as root and is started by the new file, to leave an app alone or to adapt it.
static BOOL choose(NSString *identifier, NSString *choice) {
    mkdir(kChoices.fileSystemRepresentation, 0777);
    return [choice writeToFile:[kChoices stringByAppendingPathComponent:identifier] atomically:NO encoding:NSUTF8StringEncoding error:nil];
}

// ---- zip writer (store + deflate via libz) ----------------------------------
// A minimal forward-only zip so the share sheet gets one file. crc32/deflate come from libz in the shared cache.
@interface Zip : NSObject
- (void)add:(NSString *)name data:(NSData *)data;
- (NSData *)finish;
@end
@implementation Zip {
    NSMutableData *_out;
    NSMutableArray *_central;
}
- (instancetype)init { if ((self = [super init])) { _out = [NSMutableData data]; _central = [NSMutableArray array]; } return self; }
static void put16(NSMutableData *d, uint16_t v) { [d appendBytes:&v length:2]; }
static void put32(NSMutableData *d, uint32_t v) { [d appendBytes:&v length:4]; }
- (void)add:(NSString *)name data:(NSData *)data {
    NSData *nameData = [name dataUsingEncoding:NSUTF8StringEncoding];
    uint32_t crc = (uint32_t)crc32(0, data.bytes, (uInt)data.length);
    // deflate (raw) with libz
    NSMutableData *comp = [NSMutableData dataWithLength:data.length + 64];
    z_stream s = {0}; deflateInit2(&s, Z_BEST_COMPRESSION, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY);
    s.next_in = (Bytef *)data.bytes; s.avail_in = (uInt)data.length;
    s.next_out = (Bytef *)comp.mutableBytes; s.avail_out = (uInt)comp.length;
    int method = 8; NSData *body;
    if (deflate(&s, Z_FINISH) == Z_STREAM_END) { comp.length = s.total_out; body = comp; }
    else { method = 0; body = data; }   // store if deflate overflowed
    deflateEnd(&s);
    uint32_t offset = (uint32_t)_out.length;
    put32(_out, 0x04034b50); put16(_out, 20); put16(_out, 0); put16(_out, method);
    put16(_out, 0); put16(_out, 0x21); put32(_out, crc);
    put32(_out, (uint32_t)body.length); put32(_out, (uint32_t)data.length);
    put16(_out, (uint16_t)nameData.length); put16(_out, 0);
    [_out appendData:nameData]; [_out appendData:body];
    NSMutableData *c = [NSMutableData data];
    put32(c, 0x02014b50); put16(c, 20); put16(c, 20); put16(c, 0); put16(c, method);
    put16(c, 0); put16(c, 0x21); put32(c, crc);
    put32(c, (uint32_t)body.length); put32(c, (uint32_t)data.length);
    put16(c, (uint16_t)nameData.length); put16(c, 0); put16(c, 0); put16(c, 0); put16(c, 0);
    put32(c, 0); put32(c, offset); [c appendData:nameData];
    [_central addObject:c];
}
- (NSData *)finish {
    uint32_t start = (uint32_t)_out.length, size = 0;
    for (NSData *c in _central) { [_out appendData:c]; size += (uint32_t)c.length; }
    put32(_out, 0x06054b50); put16(_out, 0); put16(_out, 0);
    put16(_out, (uint16_t)_central.count); put16(_out, (uint16_t)_central.count);
    put32(_out, size); put32(_out, start); put16(_out, 0);
    return _out;
}
@end

// ---- log collection ---------------------------------------------------------
static NSData *collectLogsZip(void) {
    Zip *zip = [Zip new];
    // 1) a short summary
    NSMutableString *info = [NSMutableString string];
    UIDevice *d = UIDevice.currentDevice;
    [info appendFormat:@"Encore Lite diagnostics\nDate: %@\n", NSDate.date];
    struct utsname machine; uname(&machine);
    [info appendFormat:@"Encore Lite: %@\n", NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"]];
    [info appendFormat:@"Model: %@ (%s)\niOS (real): %@\n", d.model, machine.machine, d.systemVersion];
    [info appendFormat:@"Spoofing: %@\n", spoofingOn() ? @"ON (reports iOS 18.7)" : @"OFF (reports real iOS 16)"];
    [info appendFormat:@"Jailbreak root: %@\n", [jbRoot() length] ? jbRoot() : @"/ (rootful)"];
    // What is missing says as much as what is there.
    for (NSString *p in @[jbPath(@"/var/log/encore-patch.log"), jbPath(@"/var/log/encore-decrypt.log"), stateDir(), @"/private/var/tmp/encore-launch.plist"])
        [info appendFormat:@"%@: %s\n", p, access(p.fileSystemRepresentation, R_OK) ? strerror(errno) : "found"];
    [zip add:@"summary.txt" data:[info dataUsingEncoding:NSUTF8StringEncoding]];
    // 2) encore logs
    for (NSString *p in @[jbPath(@"/var/log/encore-patch.log"), jbPath(@"/var/log/encore-decrypt.log")]) {
        NSData *data = [NSData dataWithContentsOfFile:p];
        if (data) [zip add:[@"logs/" stringByAppendingString:p.lastPathComponent] data:data];
    }
    NSData *launch = [NSData dataWithContentsOfFile:@"/private/var/tmp/encore-launch.plist"];
    if (launch) [zip add:@"state/encore-launch.plist" data:launch];
    // 3) adaptation state
    for (NSString *n in @[@"failures.plist", @"skip.plist"]) {
        NSData *data = [NSData dataWithContentsOfFile:[stateDir() stringByAppendingPathComponent:n]];
        if (data) [zip add:[@"state/" stringByAppendingString:n] data:data];
    }
    for (NSDictionary *row in adaptedApps()) {
        NSString *rp = [[[stateDir() stringByAppendingPathComponent:@"apps"] stringByAppendingPathComponent:row[@"id"]] stringByAppendingPathComponent:@"record.plist"];
        NSData *data = [NSData dataWithContentsOfFile:rp];
        if (data) [zip add:[NSString stringWithFormat:@"state/apps/%@.plist", row[@"id"]] data:data];
    }
    // 4) recent crash reports (any app), newest 40 within 7 days
    NSString *cr = @"/private/var/mobile/Library/Logs/CrashReporter";
    NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtPath:cr error:nil];
    NSMutableArray *ips = [NSMutableArray array];
    NSDate *cutoff = [NSDate dateWithTimeIntervalSinceNow:-7 * 24 * 3600];
    for (NSString *f in files) {
        if (![f.pathExtension isEqual:@"ips"] && ![f.pathExtension isEqual:@"crash"]) continue;
        // Reports of battery and disk use are no crashes and took the place of some.
        if ([f containsString:@"_resource-"] && ![f hasPrefix:@"decrypt."] && ![f hasPrefix:@"encore-patch."]) continue;
        NSString *full = [cr stringByAppendingPathComponent:f];
        NSDate *m = [NSFileManager.defaultManager attributesOfItemAtPath:full error:nil].fileModificationDate;
        if (m && [m compare:cutoff] == NSOrderedAscending) continue;
        [ips addObject:@{ @"path": full, @"date": m ?: NSDate.distantPast, @"name": f }];
    }
    [ips sortUsingComparator:^(NSDictionary *a, NSDictionary *b) { return [b[@"date"] compare:a[@"date"]]; }];
    NSUInteger count = MIN(ips.count, 40u);
    for (NSUInteger i = 0; i < count; i++) {
        NSData *data = [NSData dataWithContentsOfFile:ips[i][@"path"]];
        if (data) [zip add:[@"crashes/" stringByAppendingString:ips[i][@"name"]] data:data];
    }
    return [zip finish];
}

// ---- decrypt.day download screen --------------------------------------------
@interface DownloadVC : UIViewController
- (void)start:(NSString *)appID name:(NSString *)name;       // `name`: what the App Store calls the app
@end
@implementation DownloadVC {
    UIButton *_close;
    UIActivityIndicatorView *_spinner;
    UIImageView *_result;
    UILabel *_status;
    DecryptDayDownloader *_downloader;
    BOOL _installing;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;

    _close = [UIButton buttonWithType:UIButtonTypeSystem];
    _close.titleLabel.font = [UIFont systemFontOfSize:17];
    [_close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];

    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    _result = [UIImageView new];
    _result.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:44];

    _status = [UILabel new];
    _status.font = [UIFont systemFontOfSize:15];
    _status.textAlignment = NSTextAlignmentCenter;
    _status.numberOfLines = 0;

    for (UIView *v in @[_close, _spinner, _result, _status]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [self.view addSubview:v];
    }
    UILayoutGuide *g = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_close.topAnchor constraintEqualToAnchor:g.topAnchor constant:8],
        [_close.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:20],
        [_close.heightAnchor constraintEqualToConstant:44],
        [_spinner.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_spinner.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [_result.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_result.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [_status.topAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:40],
        [_status.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:32],
        [_status.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-32],
    ]];
}
- (void)start:(NSString *)appID name:(NSString *)name {
    if (_installing) return;
    [_downloader cancel];
    _close.hidden = NO;
    _result.image = nil;
    [_spinner startAnimating];
    [_close setTitle:@"Cancel" forState:UIControlStateNormal];
    _status.textColor = UIColor.secondaryLabelColor;
    _status.text = @"Starting…";
    _downloader = [DecryptDayDownloader new];
    __weak typeof(self) weakSelf = self;
    [_downloader downloadApp:appID inHost:self.view.window progress:^(NSString *message) {
        typeof(self) me = weakSelf;
        if (me && me->_spinner.animating) me->_status.text = message;
    } completion:^(NSString *status, NSString *path, NSString *error) {
        if (error) [weakSelf finish:status failed:YES];
        else [weakSelf install:path appID:appID name:name];
    }];
}
- (void)install:(NSString *)path appID:(NSString *)appID name:(NSString *)name {
    _installing = YES;
    _close.hidden = YES;                    // iOS cannot stop an installation halfway
    UIApplication *app = UIApplication.sharedApplication;
    __block UIBackgroundTaskIdentifier task = [app beginBackgroundTaskWithExpirationHandler:^{ [app endBackgroundTask:task]; task = UIBackgroundTaskInvalid; }];
    EncoreInstallIPA(path, [appID stringByReplacingOccurrencesOfString:@"id" withString:@""], name, stateDir(), ^(NSString *message) {
        self->_status.text = message;
    }, ^(NSString *error) {
        self->_installing = NO;
        self->_close.hidden = NO;
        if (error) [self finish:error failed:YES];
        else [self returnToStore];
        if (task != UIBackgroundTaskInvalid) [app endBackgroundTask:task];
    });
}
// The App Store is still on the page the download was started from.
- (void)returnToStore {
    BOOL inFront = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    [self dismissViewControllerAnimated:!inFront completion:nil];
    if (!inFront) return;                   // the user is elsewhere by now
    id workspace = ((id (*)(id, SEL))objc_msgSend)(NSClassFromString(@"LSApplicationWorkspace"), NSSelectorFromString(@"defaultWorkspace"));
    ((BOOL (*)(id, SEL, id))objc_msgSend)(workspace, NSSelectorFromString(@"openApplicationWithBundleID:"), @"com.apple.AppStore");
}
- (void)finish:(NSString *)status failed:(BOOL)failed {
    [_spinner stopAnimating];
    _result.image = [UIImage systemImageNamed:failed ? @"exclamationmark.triangle" : @"checkmark.circle"];
    _result.tintColor = failed ? UIColor.systemRedColor : UIColor.systemGreenColor;
    _status.textColor = UIColor.labelColor;
    _status.text = status;
    if (!failed) [_close setTitle:@"Done" forState:UIControlStateNormal];
}
- (void)closeTapped {
    [_downloader cancel];
    [self dismissViewControllerAnimated:YES completion:nil];
}
@end

// ---- view controller --------------------------------------------------------
@interface EncoreVC : UIViewController <UITableViewDataSource, UITableViewDelegate>
- (void)startDecryptDownload:(NSString *)appStoreID name:(NSString *)name;
@end
@implementation EncoreVC {
    UISwitch *_toggle;
    UILabel *_toggleSub;
    UISwitch *_ddToggle;
    UILabel *_ddToggleSub;
    UITableView *_table;
    NSArray *_rows;
    DownloadVC *_download;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.title = @"Encore Lite";

    UIImageView *mark = [[UIImageView alloc] initWithImage:
        [[UIImage imageNamed:@"mark"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
    mark.tintColor = UIColor.labelColor;
    mark.contentMode = UIViewContentModeScaleAspectFit;
    mark.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:mark];

    UILabel *title = [UILabel new];
    title.text = @"Encore Lite";
    title.font = [UIFont systemFontOfSize:28 weight:UIFontWeightBold];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:title];

    UILabel *sub = [UILabel new];
    NSString *ver = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"";
    sub.text = [NSString stringWithFormat:@"Version %@", ver];
    sub.font = [UIFont systemFontOfSize:14]; sub.textColor = UIColor.secondaryLabelColor;
    sub.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:sub];

    // Spoofing card
    UIView *card = [UIView new];
    card.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    card.layer.cornerRadius = 12;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:card];

    UILabel *tLabel = [UILabel new];
    tLabel.text = @"App Store compatibility";
    tLabel.font = [UIFont systemFontOfSize:17];
    tLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:tLabel];

    _toggle = [UISwitch new];
    _toggle.on = spoofingOn();
    [_toggle addTarget:self action:@selector(toggled) forControlEvents:UIControlEventValueChanged];
    _toggle.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:_toggle];

    _toggleSub = [UILabel new];
    _toggleSub.font = [UIFont systemFontOfSize:13]; _toggleSub.textColor = UIColor.secondaryLabelColor;
    _toggleSub.numberOfLines = 0;
    _toggleSub.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:_toggleSub];
    [self updateToggleText];

    // decrypt.day card
    UIView *ddCard = [UIView new];
    ddCard.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    ddCard.layer.cornerRadius = 12;
    ddCard.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:ddCard];

    UILabel *ddLabel = [UILabel new];
    ddLabel.text = @"decrypt.day downloads";
    ddLabel.font = [UIFont systemFontOfSize:17];
    ddLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [ddCard addSubview:ddLabel];

    _ddToggle = [UISwitch new];
    _ddToggle.on = decryptDayOn();
    [_ddToggle addTarget:self action:@selector(ddToggled) forControlEvents:UIControlEventValueChanged];
    _ddToggle.translatesAutoresizingMaskIntoConstraints = NO;
    [ddCard addSubview:_ddToggle];

    _ddToggleSub = [UILabel new];
    _ddToggleSub.font = [UIFont systemFontOfSize:13]; _ddToggleSub.textColor = UIColor.secondaryLabelColor;
    _ddToggleSub.numberOfLines = 0;
    _ddToggleSub.translatesAutoresizingMaskIntoConstraints = NO;
    [ddCard addSubview:_ddToggleSub];
    [self updateDDText];

    // Export button
    UIButton *exportBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [exportBtn setTitle:@"Export Logs…" forState:UIControlStateNormal];
    exportBtn.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    exportBtn.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    exportBtn.layer.cornerRadius = 12;
    [exportBtn addTarget:self action:@selector(exportTapped:) forControlEvents:UIControlEventTouchUpInside];
    exportBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:exportBtn];

    UILabel *listHeader = [UILabel new];
    listHeader.text = @"Apps (tap one for options)";
    listHeader.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    listHeader.textColor = UIColor.secondaryLabelColor;
    listHeader.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:listHeader];

    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    _table.dataSource = self;
    _table.delegate = self;
    _table.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_table];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh)
        name:UIApplicationDidBecomeActiveNotification object:nil];

    UILayoutGuide *g = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [mark.topAnchor constraintEqualToAnchor:g.topAnchor constant:16],
        [mark.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:20],
        [mark.widthAnchor constraintEqualToConstant:76], [mark.heightAnchor constraintEqualToConstant:76],
        [title.leadingAnchor constraintEqualToAnchor:mark.trailingAnchor constant:14],
        [title.topAnchor constraintEqualToAnchor:mark.topAnchor constant:14],
        [sub.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [sub.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:2],

        [card.topAnchor constraintEqualToAnchor:mark.bottomAnchor constant:20],
        [card.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:16],
        [card.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-16],
        [tLabel.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
        [tLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [_toggle.centerYAnchor constraintEqualToAnchor:tLabel.centerYAnchor],
        [_toggle.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [_toggleSub.topAnchor constraintEqualToAnchor:tLabel.bottomAnchor constant:8],
        [_toggleSub.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [_toggleSub.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [_toggleSub.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14],

        [ddCard.topAnchor constraintEqualToAnchor:card.bottomAnchor constant:12],
        [ddCard.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:16],
        [ddCard.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-16],
        [ddLabel.topAnchor constraintEqualToAnchor:ddCard.topAnchor constant:14],
        [ddLabel.leadingAnchor constraintEqualToAnchor:ddCard.leadingAnchor constant:16],
        [_ddToggle.centerYAnchor constraintEqualToAnchor:ddLabel.centerYAnchor],
        [_ddToggle.trailingAnchor constraintEqualToAnchor:ddCard.trailingAnchor constant:-16],
        [_ddToggleSub.topAnchor constraintEqualToAnchor:ddLabel.bottomAnchor constant:8],
        [_ddToggleSub.leadingAnchor constraintEqualToAnchor:ddCard.leadingAnchor constant:16],
        [_ddToggleSub.trailingAnchor constraintEqualToAnchor:ddCard.trailingAnchor constant:-16],
        [_ddToggleSub.bottomAnchor constraintEqualToAnchor:ddCard.bottomAnchor constant:-14],

        [exportBtn.topAnchor constraintEqualToAnchor:ddCard.bottomAnchor constant:16],
        [exportBtn.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:16],
        [exportBtn.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-16],
        [exportBtn.heightAnchor constraintEqualToConstant:50],

        [listHeader.topAnchor constraintEqualToAnchor:exportBtn.bottomAnchor constant:20],
        [listHeader.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:32],
        [_table.topAnchor constraintEqualToAnchor:listHeader.bottomAnchor constant:4],
        [_table.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],
        [_table.trailingAnchor constraintEqualToAnchor:g.trailingAnchor],
        [_table.bottomAnchor constraintEqualToAnchor:g.bottomAnchor],
    ]];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self refresh]; }
- (void)refresh {
    NSArray *rows = adaptedApps();
    if (![rows isEqual:_rows]) { _rows = rows; [_table reloadData]; }
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(refresh) object:nil];
    for (NSDictionary *row in rows) if ([row[@"status"] isEqual:@"Working…"] || [row[@"status"] isEqual:@"Pending"]) {
        [self performSelector:@selector(refresh) withObject:nil afterDelay:1];
        break;
    }
    _toggle.on = spoofingOn(); [self updateToggleText];
    _ddToggle.on = decryptDayOn(); [self updateDDText];
}
- (void)updateToggleText {
    _toggleSub.text = spoofingOn()
        ? @"On: the phone reports iOS 18.7 so you can download apps that need iOS 17 or 18. Turn this off once you have them — it keeps the phone looking normal to Apple and stops apps updating to versions that need adapting."
        : @"Off: the phone reports its real iOS 16. You cannot download iOS 17/18 apps until you turn this back on.";
}
- (void)toggled { setSpoofing(_toggle.on); [self updateToggleText]; }
- (void)updateDDText {
    _ddToggleSub.text = decryptDayOn()
        ? @"On: apps that need iOS 17 or 18 show GET* in the App Store. Tapping GET* downloads and installs a decrypted copy from decrypt.day instead of going through Apple. Works with version spoofing off."
        : @"Off: downloads go through the App Store normally. Turn this on to download incompatible apps from decrypt.day without spoofing.";
}
- (void)ddToggled { setDecryptDay(_ddToggle.on); [self updateDDText]; }
- (void)startDecryptDownload:(NSString *)input name:(NSString *)name {
    NSString *s = [input stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"id([0-9]{6,})" options:0 error:nil];
    NSTextCheckingResult *m = [re firstMatchInString:s options:0 range:NSMakeRange(0, s.length)];
    NSString *appID = m ? [s substringWithRange:[m rangeAtIndex:1]] : s;
    if (![appID hasPrefix:@"id"]) appID = [@"id" stringByAppendingString:appID];
    if (appID.length < 4 || ![appID hasPrefix:@"id"]) return;
    if (_download.presentingViewController) { [_download start:appID name:name]; return; }
    DownloadVC *download = _download = [DownloadVC new];
    download.modalPresentationStyle = UIModalPresentationFullScreen;
    void (^present)(void) = ^{ [self presentViewController:download animated:YES completion:^{ [download start:appID name:name]; }]; };
    if (self.presentedViewController) [self dismissViewControllerAnimated:NO completion:present];
    else present();
}
- (void)exportTapped:(UIButton *)sender {
    NSData *zip = collectLogsZip();
    NSDateFormatter *df = [NSDateFormatter new]; df.dateFormat = @"yyyy-MM-dd-HHmm";
    NSString *name = [NSString stringWithFormat:@"EncoreLite-logs-%@.zip", [df stringFromDate:NSDate.date]];
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
    [zip writeToFile:path atomically:YES];
    NSURL *url = [NSURL fileURLWithPath:path];
    UIActivityViewController *av = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    av.popoverPresentationController.sourceView = sender;
    av.popoverPresentationController.sourceRect = sender.bounds;
    [self presentViewController:av animated:YES completion:nil];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return _rows.count ?: 1; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    if (!_rows.count) { cell.textLabel.text = @"No adapted apps yet"; cell.textLabel.textColor = UIColor.secondaryLabelColor; return cell; }
    NSDictionary *row = _rows[ip.row];
    cell.textLabel.text = row[@"name"];
    cell.detailTextLabel.text = row[@"status"];
    cell.detailTextLabel.textColor = [row[@"status"] isEqual:@"Failed"] ? UIColor.systemRedColor
        : [row[@"status"] isEqual:@"Adapted"] ? UIColor.systemGreenColor : UIColor.secondaryLabelColor;
    return cell;
}
- (NSIndexPath *)tableView:(UITableView *)t willSelectRowAtIndexPath:(NSIndexPath *)ip { return _rows.count ? ip : nil; }
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    NSDictionary *row = _rows[ip.row];
    NSString *status = row[@"status"];
    if ([status isEqual:@"Working…"]) return;
    BOOL left = [status isEqual:@"Not adapted"], failed = [status isEqual:@"Failed"];
    NSString *message = left ? @"Encore Lite leaves this app as the App Store delivers it, also when it is updated."
        : @"Does this app work on iOS 16 without Encore Lite? Then it can be left alone. It gets its App Store files back, and updates are not adapted either.";
    if (failed && [row[@"reason"] length]) message = [NSString stringWithFormat:@"It could not be adapted: %@.\n\n%@", row[@"reason"], message];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:row[@"name"] message:message preferredStyle:UIAlertControllerStyleActionSheet];
    void (^add)(NSString *, NSString *) = ^(NSString *title, NSString *choice) {
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            choose(row[@"id"], choice);
            [self refresh];
        }]];
    };
    if (left) add(@"Adapt This App", @"adapt");
    else {
        if (failed) add(@"Try Again", @"adapt");
        add(@"Don’t Adapt This App", @"leave");
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    UITableViewCell *cell = [t cellForRowAtIndexPath:ip];
    sheet.popoverPresentationController.sourceView = cell ?: t;
    sheet.popoverPresentationController.sourceRect = (cell ?: t).bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:[EncoreVC new]];
    [self.window makeKeyAndVisible];
    // UIKit calls application:openURL:options: after this for a launch by URL too.
    return YES;
}
- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey,id> *)options {
    if ([url.scheme.lowercaseString isEqualToString:@"encorelite"] && [url.host.lowercaseString isEqualToString:@"decrypt"]) {
        NSURLComponents *comp = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
        NSString *value = nil, *name = nil;
        for (NSURLQueryItem *item in comp.queryItems) {
            if ([item.name isEqualToString:@"id"] || [item.name isEqualToString:@"app"]) value = item.value;
            if ([item.name isEqualToString:@"name"]) name = item.value;
        }
        if (!value.length) value = [url.path stringByRemovingPercentEncoding];
        UIViewController *root = self.window.rootViewController;
        if ([root isKindOfClass:UINavigationController.class]) root = ((UINavigationController *)root).topViewController;
        if ([root isKindOfClass:EncoreVC.class] && value.length) {
            dispatch_async(dispatch_get_main_queue(), ^{ [(EncoreVC *)root startDecryptDownload:value name:name]; });
        }
    }
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class)); }
}
