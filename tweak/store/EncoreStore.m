// EncoreStore: show GET* in the App Store and redirect downloads to decrypt.day.
//
// Apps that are on the phone read OPEN and open, also where the App Store offers a download: it does so for apps that need a newer
// iOS than the phone reports. With decrypt.day downloads on (DecryptDayMode.h) the buttons that would download an app read GET* and open the
// Encore Lite app: all of them, or only those of apps for iOS 26 and 27, which iOS 16 cannot decrypt itself. The App Store does not say what
// a button's app needs, so for the second its listing is looked up; until that is known the button is Apple's.
//
// OfferButton is a plain UIView whose taps the App Store handles elsewhere, so a tap recognizer on the button takes them first.
#import "../DecryptDayMode.h"
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "../Localization.h"
#import "../System.h"
#import "../Activity.h"
#include <objc/message.h>
#include <objc/runtime.h>
#include <os/log.h>
#include <unistd.h>

static NSString *const kSpoofOff    = @"/private/var/tmp/encore-installer.off";

// ---- installed apps ----

// App Store name -> bundle identifier, from iOS's own list: the App Store's sandbox hides the apps' folders on some phones. The store
// name ("Claude by Anthropic") often differs from the one on the Home Screen ("Claude"). Apps installed without it go by their own.
static NSDictionary<NSString *, NSString *> *installedApps;

static NSString *textOf(id object, const char *name) {
    SEL s = sel_registerName(name);
    id value = [object respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(object, s) : nil;
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

// An app installed by other means has no store name, and developers change theirs: ask for the current names, once for each app.
static NSMutableDictionary<NSString *, NSString *> *currentNames;        // main thread only; empty while asked for or unknown
static void refresh(void);

static void askForNames(NSArray<NSString *> *items) {
    NSString *country = [NSLocale.currentLocale objectForKey:NSLocaleCountryCode] ?: @"US";
    for (NSUInteger at = 0; at < items.count; at += 100) {
        NSArray *some = [items subarrayWithRange:NSMakeRange(at, MIN(100, items.count - at))];
        for (NSString *item in some) currentNames[item] = @"";
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://itunes.apple.com/lookup?bundleId=%@&country=%@&entity=software&limit=200", [some componentsJoinedByString:@","], country]];
        [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            NSArray *results = [json isKindOfClass:NSDictionary.class] ? json[@"results"] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (![results isKindOfClass:NSArray.class]) { [currentNames removeObjectsForKeys:some]; return; }      // no network: next time
                for (NSDictionary *app in results)
                    if ([app[@"trackName"] isKindOfClass:NSString.class] && [app[@"bundleId"] isKindOfClass:NSString.class]) currentNames[app[@"bundleId"]] = app[@"trackName"];
                refresh();
            });
        }] resume];
    }
}

static void readInstalledApps(void) {
    if (!currentNames) currentNames = [NSMutableDictionary dictionary];
    NSMutableArray *unknown = [NSMutableArray array];
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    id workspace = ((id (*)(id, SEL))objc_msgSend)(objc_getClass("LSApplicationWorkspace"), sel_registerName("defaultWorkspace"));
    SEL all = sel_registerName("allInstalledApplications");
    NSUInteger fromStore = 0, known = 0;
    if ([workspace respondsToSelector:all]) for (id app in ((id (*)(id, SEL))objc_msgSend)(workspace, all)) {
        NSString *identifier = textOf(app, "applicationIdentifier"), *name = textOf(app, "itemName");
        if (name) fromStore++;
        else name = textOf(app, "localizedName");
        if (identifier && name && (textOf(app, "itemName") || !found[name])) found[name] = identifier;
        if (!identifier || ![textOf(app, "applicationType") isEqual:@"User"]) continue;
        if (!currentNames[identifier]) [unknown addObject:identifier];
        else if (currentNames[identifier].length) { found[currentNames[identifier]] = identifier; known++; }
    }
    installedApps = found;
    if (unknown.count) askForNames(unknown);
    os_log(OS_LOG_DEFAULT, "EncoreStore: %lu names of installed apps, %lu from their installation, %lu current ones", (unsigned long)found.count, (unsigned long)fromStore, (unsigned long)known);
}

// ---- adam ID extraction ----

static NSMutableDictionary *nameToListing(void) {
    static NSMutableDictionary *d;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ d = [NSMutableDictionary dictionary]; });
    return d;
}

static NSString *appNameNearButton(UIView *button) {
    SEL title = sel_registerName("accessibilityTitleLabel");
    for (UIView *v = button.superview; v && ![v isKindOfClass:UICollectionView.class]; v = v.superview) {
        if (![v respondsToSelector:title]) continue;
        id label = ((id (*)(id, SEL))objc_msgSend)(v, title);
        NSString *text = [label isKindOfClass:UILabel.class] ? ((UILabel *)label).text : nil;
        if (text.length) return text;
    }
    return nil;
}

static NSString *escaped(NSString *s) {
    NSMutableCharacterSet *plain = [NSCharacterSet.alphanumericCharacterSet mutableCopy];
    [plain formIntersectionWithCharacterSet:[NSCharacterSet characterSetWithRange:NSMakeRange(0, 128)]];
    return [s stringByAddingPercentEncodingWithAllowedCharacters:plain];
}

static NSHashTable<UIView *> *buttons;       // those laid out so far

static NSDictionary *listingForAppName(NSString *name) {
    if (!name.length) return nil;
    @synchronized (nameToListing()) {
        NSDictionary *cached = nameToListing()[name];
        if (cached) return cached.count ? cached : nil;
    }
    NSString *country = [NSLocale.currentLocale objectForKey:NSLocaleCountryCode] ?: @"US";
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://itunes.apple.com/search?term=%@&entity=software&limit=25&country=%@", escaped(name), country]];
    NSURLRequest *req = [NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReturnCacheDataElseLoad timeoutInterval:8];
    __block NSData *data = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        data = d; dispatch_semaphore_signal(sem);
    }] resume];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC));
    NSDictionary *listing = nil;
    if (data.length) {
        NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSArray *results = [json isKindOfClass:NSDictionary.class] ? json[@"results"] : nil;
        // Only the app itself: the first result can be another one, and it would be installed.
        if ([results isKindOfClass:NSArray.class]) for (NSDictionary *app in results) {
            if (![app isKindOfClass:NSDictionary.class] || ![app[@"trackName"] isKindOfClass:NSString.class] ||
                [app[@"trackName"] caseInsensitiveCompare:name] != NSOrderedSame ||
                ![app[@"trackId"] isKindOfClass:NSNumber.class] || ![app[@"bundleId"] isKindOfClass:NSString.class]) continue;
            if (listing && ![listing[@"trackId"] isEqual:app[@"trackId"]]) return nil;
            listing = app;
        }
    }
    if (data.length) @synchronized (nameToListing()) { nameToListing()[name] = listing ?: @{}; }
    return listing;
}

// Whether this app's current version is one that only decrypt.day has in a form iOS 16 can open. Asks for the listing if it is not known,
// one app after the other: Apple answers only some twenty searches a minute. The buttons are laid out again with the answer.
static BOOL needsDecryptDay(NSString *name) {        // main thread
    static NSMutableDictionary<NSString *, NSDate *> *asked; static dispatch_queue_t queue;
    if (!name.length) return NO;
    NSDictionary *known;
    @synchronized (nameToListing()) { known = nameToListing()[name]; }
    if (known) { id minimum = known[@"minimumOsVersion"]; return [minimum isKindOfClass:NSString.class] && ELNeedsDecryptDay([minimum UTF8String]); }
    if (!asked) { asked = [NSMutableDictionary dictionary]; queue = dispatch_queue_create("dev.px86.encore-lite.listings", DISPATCH_QUEUE_SERIAL); }
    if (asked[name] && asked[name].timeIntervalSinceNow > -60) return NO;
    asked[name] = NSDate.date;
    dispatch_async(queue, ^{
        if (!listingForAppName(name)) return;
        dispatch_async(dispatch_get_main_queue(), ^{ for (UIView *button in buttons.allObjects) [button setNeedsLayout]; });
    });
    return NO;
}
static BOOL fromDecryptDay(NSString *name) {
    const ELDecryptDayMode mode = ELDecryptDay();
    return mode == ELDecryptDayAll || (mode == ELDecryptDayNewest && needsDecryptDay(name));
}

// ---- the button ----

@interface EncoreStoreButton : NSObject        // what was added to one OfferButton
@property (nonatomic, weak) UIView *button;
@property (nonatomic, strong) UITapGestureRecognizer *tap;
@property (nonatomic, strong) UILabel *overlay;
@property (nonatomic, strong) UIImageView *cloud;
@property (nonatomic, strong) UIControl *busy;
@property (nonatomic, copy) NSString *openIdentifier;
@property (nonatomic, copy) NSString *shown, *original, *name;       // the title written here, the App Store's own, and for which app
@end

@implementation EncoreStoreButton
- (void)handleTap:(UITapGestureRecognizer *)recognizer {
    if (self.openIdentifier) {
        id workspace = ((id (*)(id, SEL))objc_msgSend)(objc_getClass("LSApplicationWorkspace"), sel_registerName("defaultWorkspace"));
        BOOL opened = ((BOOL (*)(id, SEL, id))objc_msgSend)(workspace, sel_registerName("openApplicationWithBundleID:"), self.openIdentifier);
        os_log(OS_LOG_DEFAULT, "EncoreStore: open %{public}@: %d", self.openIdentifier, opened);
        return;
    }
    NSString *name = appNameNearButton(self.button);
    os_log(OS_LOG_DEFAULT, "EncoreStore: tap app='%{public}@'", name ?: @"(nil)");
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSDictionary *listing = listingForAppName(name);
        NSString *adamID = [listing[@"trackId"] stringValue];
        if (!adamID) {
            os_log(OS_LOG_DEFAULT, "EncoreStore: no adam ID for '%{public}@'", name ?: @"?");
            dispatch_async(dispatch_get_main_queue(), ^{
                NSString *message = ELText(@"This app could not be looked up. Try again, or open its own page first.",
                                           @"未找到此 App。请重试，或先打开它的详情页。");
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Encore Lite" message:message
                                                                         preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:ELText(@"OK", @"好") style:UIAlertActionStyleDefault handler:nil]];
                UIViewController *top = self.button.window.rootViewController;
                while (top.presentedViewController) top = top.presentedViewController;
                [top presentViewController:alert animated:YES completion:nil];
            });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            os_log(OS_LOG_DEFAULT, "EncoreStore: decrypt.day id%{public}@", adamID);
            NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"encorelite://decrypt?id=id%@&name=%@", adamID, escaped(name)]];
            [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
        });
    });
}
@end

static EncoreStoreButton *stateOf(UIView *button, BOOL create) {
    static const char key;
    EncoreStoreButton *state = objc_getAssociatedObject(button, &key);
    if (!state && create) {
        state = [EncoreStoreButton new];
        state.button = button;
        objc_setAssociatedObject(button, &key, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

// Buttons are reused for other apps, so each layout starts from what the App Store itself shows.
static void restore(EncoreStoreButton *state) {
    state.overlay.hidden = YES;
    state.cloud.layer.mask = nil;
    state.cloud = nil;
    state.tap.enabled = NO;
    state.openIdentifier = nil;
}

static UILabel *titleOf(UIView *button) {
    UILabel *overlay = stateOf(button, NO).overlay;
    for (UIView *sub in button.subviews)
        if (sub != overlay && !sub.hidden && [sub isKindOfClass:UILabel.class] && ((UILabel *)sub).text.length) return (UILabel *)sub;
    return nil;
}

static UIImageView *cloudOf(UIView *button) {
    for (UIView *sub in button.subviews)
        if ([sub isKindOfClass:UIImageView.class] && !sub.hidden && sub.alpha > 0 && sub.frame.size.width > 0) return (UIImageView *)sub;
    return nil;
}

static void show(EncoreStoreButton *state, NSString *text, UILabel *title, UIImageView *cloud) {
    UIView *button = state.button;
    if (title) {
        state.shown = text;
        if (![title.text isEqualToString:text]) title.text = text;
    } else {
        if (!state.overlay) {
            UILabel *overlay = [UILabel new];
            overlay.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
            overlay.textColor = UIColor.systemBlueColor;
            overlay.translatesAutoresizingMaskIntoConstraints = NO;
            state.overlay = overlay;
            [button addSubview:overlay];
            [NSLayoutConstraint activateConstraints:@[
                [overlay.centerXAnchor constraintEqualToAnchor:button.centerXAnchor],
                [overlay.centerYAnchor constraintEqualToAnchor:button.centerYAnchor],
            ]];
        }
        state.overlay.text = text;
        state.overlay.hidden = NO;
        state.cloud = cloud;
        cloud.layer.mask = [CALayer layer];     // an empty mask: `hidden` is the App Store's, which changes it when the app's state changes
    }
    if (!state.tap) {
        state.tap = [[UITapGestureRecognizer alloc] initWithTarget:state action:@selector(handleTap:)];
        for (UIView *v = button; v; v = v.superview) {
            for (UIGestureRecognizer *other in v.gestureRecognizers) [other requireGestureRecognizerToFail:state.tap];
            if ([v isKindOfClass:UICollectionViewCell.class]) break;
        }
        [button addGestureRecognizer:state.tap];
        button.userInteractionEnabled = YES;
    }
    state.tap.enabled = YES;
}

static void refresh(void) {
    readInstalledApps();                    // a name lookup that ends calls this again, with nothing left to ask for
    for (UIView *button in buttons.allObjects) [button setNeedsLayout];
}

static IMP origLayout;
// Cover the original control only during the post-install phase. Never
// replace its accessibility title or mutate the App Store's purchase state.
static void ELBusyButton(EncoreStoreButton *state) {
    UIView *button = state.button;
    if (!state.busy) {
        UIControl *cover = [[UIControl alloc] initWithFrame:button.bounds];
        cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        cover.backgroundColor = UIColor.secondarySystemBackgroundColor;
        cover.isAccessibilityElement = YES;
        cover.accessibilityLabel = [NSLocale.preferredLanguages.firstObject hasPrefix:@"vi"]
            ? @"Đang xử lý" : ELText(@"Adapting", @"正在适配");
        cover.accessibilityTraits = UIAccessibilityTraitNotEnabled;
        UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc]
            initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        spinner.color = UIColor.systemBlueColor;
        spinner.center = CGPointMake(CGRectGetMidX(cover.bounds), CGRectGetMidY(cover.bounds));
        spinner.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                                   UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
        [cover addSubview:spinner];
        [spinner startAnimating];
        state.busy = cover;
        [button addSubview:cover];
    }
    state.busy.layer.cornerRadius = CGRectGetHeight(button.bounds) / 2;
    if (button.subviews.lastObject != state.busy) [button bringSubviewToFront:state.busy];
}

static void hookedLayout(UIView *self, SEL _cmd) {
    [buttons addObject:self];
    restore(stateOf(self, NO));
    ((void (*)(id, SEL))origLayout)(self, _cmd);
    UILabel *title = titleOf(self);
    UIImageView *cloud = title ? nil : cloudOf(self);
    NSString *text = title.text, *name = appNameNearButton(self);
    // Laid out again without a new title from the App Store: it still means what it said before it was replaced here.
    EncoreStoreButton *before = stateOf(self, NO);
    if (before.shown && [text isEqualToString:before.shown] && (name == before.name || [name isEqualToString:before.name])) text = before.original;
    NSString *getTitle = ELText(@"GET*", @"获取*");
    BOOL download = cloud || [text isEqualToString:@"GET"] || [text isEqualToString:@"获取"] || [text isEqualToString:getTitle];
    BOOL update = [text isEqualToString:@"UPDATE"] || [text isEqualToString:@"更新"];
    NSString *identifier = name ? installedApps[name] : nil;
    if (ELActiveKey && ELAppKey(identifier) == ELActiveKey) {
        ELBusyButton(stateOf(self, YES));
        return;
    }
    if (before.busy) {
        [before.busy removeFromSuperview];
        before.busy = nil;
    }
    static NSMutableDictionary *logged;                         // app -> its last state
    if (!logged) logged = [NSMutableDictionary dictionary];
    NSString *line = [NSString stringWithFormat:@"store=%@ installed=%@", cloud ? @"cloud" : text, identifier];
    if (name && ![logged[name] isEqual:line]) { logged[name] = line; os_log(OS_LOG_DEFAULT, "EncoreStore: '%{public}@' %{public}@", name, line); }
    if (!download && !update) return;

    if (!identifier && !fromDecryptDay(name)) {         // the App Store's own business
        if (before.shown && [title.text isEqualToString:before.shown]) title.text = text;
        before.shown = nil;
        return;
    }
    EncoreStoreButton *state = stateOf(self, YES);
    state.original = text;
    state.name = name;
    if (identifier && download) {
        show(state, ELText(@"OPEN", @"打开"), title, cloud);
        state.openIdentifier = identifier;
    } else {
        if (identifier) return;                 // a real update of an installed app
        show(state, getTitle, title, cloud);
    }
}

// The App Store keeps the list of updates it was given. After App Store compatibility was turned off, that still had the versions for a newer
// iOS, and offered them. Ask for a new list once after each change of the switch, and once after each update of Encore Lite: until 0.5.0 Apple
// was told the wrong version here, and the list that came back stayed. Noted only when the list has come, so that a failure is tried again.
#ifndef ENCORE_VERSION
#define ENCORE_VERSION ""
#endif
static void reloadUpdates(void) {               // main thread
    static NSString *asking;
    NSString *const key = @"EncoreLiteCompatibility";
    NSString *state = ELDecryptDay() == ELDecryptDayAll ? @"newest" : access(kSpoofOff.fileSystemRepresentation, F_OK) == 0 ? @"off" : @"on";
    NSString *now = [state stringByAppendingString:@" " ENCORE_VERSION];
    if ([asking isEqual:now] || [[NSUserDefaults.standardUserDefaults stringForKey:key] isEqual:now]) return;
    Class updates = objc_getClass("ASDUpdatesService"); SEL service = sel_registerName("defaultService");
    if (![updates respondsToSelector:service]) return;
    asking = now;
    void (^end)(BOOL) = ^(BOOL came) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![asking isEqual:now]) return;          // the switch was changed meanwhile, and that is what counts
            asking = nil;
            if (came) [NSUserDefaults.standardUserDefaults setObject:now forKey:key];
            os_log(OS_LOG_DEFAULT, "EncoreStore: compatibility is %{public}@, new list of updates: %d", now, came);
        });
    };
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        id shared = ((id (*)(id, SEL))objc_msgSend)(updates, service);
        SEL reload = sel_registerName("reloadFromServerWithCompletionBlock:"), plain = sel_registerName("reloadFromServer");
        if ([shared respondsToSelector:reload])         // the error is only compared, never used as an object
            ((void (*)(id, SEL, id))objc_msgSend)(shared, reload, ^(const void *result, const void *error) { end(error == NULL); });
        else if ([shared respondsToSelector:plain]) { ((void (*)(id, SEL))objc_msgSend)(shared, plain); end(YES); }
        else end(NO);
    });
}

// On the main thread, once the App Store runs. While a library is loaded, this thread holds dyld's lock. Another one that is setting up a class can
// want that lock, and a message to the same class from here then waits for it forever: the App Store stayed black (issue 47).
static void begin(void) {
    @autoreleasepool {
        Class offer = objc_getClass("_TtC8AppStore11OfferButton");
        if (!offer) { os_log(OS_LOG_DEFAULT, "EncoreStore: OfferButton class not found"); return; }
        buttons = [NSHashTable weakObjectsHashTable];
        ELObserveActivity(^{
            if (ELActiveKey) readInstalledApps();
            for (UIView *button in buttons.allObjects) [button setNeedsLayout];
        });
        readInstalledApps();
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillEnterForegroundNotification object:nil queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *note) { refresh(); reloadUpdates(); }];
        Method lay = class_getInstanceMethod(offer, @selector(layoutSubviews));
        if (lay) origLayout = method_setImplementation(lay, (IMP)hookedLayout);
        os_log(OS_LOG_DEFAULT, "EncoreStore: loaded (decrypt.day=%d, spoofOff=%d)", (int)ELDecryptDay(), (int)(access(kSpoofOff.fileSystemRepresentation, F_OK) == 0));
        refresh();                              // buttons that were laid out before
        reloadUpdates();
    }
}

__attribute__((constructor)) static void start(void) {
    // NSProcessInfo only on the main queue: see begin().
    dispatch_async(dispatch_get_main_queue(), ^{ if (ELSystemHere()) begin(); });
}
