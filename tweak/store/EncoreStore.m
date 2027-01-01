// EncoreStore: show GET* in the App Store and redirect downloads to decrypt.day.
//
// Apps that are on the phone read OPEN and open, also where the App Store offers a download: it does so for apps that need a newer
// iOS than the phone reports. With decrypt.day downloads on (DecryptDayMode.h, one global switch) every third-party app's download
// button reads GET* and opens the Encore Lite app, which installs a decrypted copy from decrypt.day. With it off the buttons stay
// Apple's: the app downloads from the App Store and encore-patch decrypts it on the device.
//
// OfferButton is a plain UIView whose taps the App Store handles elsewhere, so a tap recognizer on the button takes them first.
#import "../DecryptDayMode.h"
#import "../PatchedApps.h"
#import "../Places.h"
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "../Localization.h"
#import "../Capabilities.h"
#import "../../shims/common/SystemVersion.h"
#include <notify.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <os/log.h>
#include <unistd.h>

#define kSpoofOff EL_OFF_FILE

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

// ---- apps that are not ready yet ----

// The App Store is done with an app when it is installed. One for a newer iOS is patched after that, and would not open: the button's ring
// is not full until encore-patch says that nothing is left to do ("settled", publish in patcher/main.mm). That names the copy, by its path: an
// update has another one. The files of the app itself may be out of reach here.
#define kLaunchState EL_LAUNCH_STATE
static NSString *plainPath(NSString *path) { return [path hasPrefix:@"/private/"] ? [path substringFromIndex:8] : path; }

typedef enum { Unknown, Ready, NotReady } Readiness;
static Readiness readiness(NSString *identifier, NSString *__strong *copy) {         // main thread
    static NSMutableDictionary<NSString *, NSDate *> *since;
    if (!since) since = [NSMutableDictionary dictionary];
    SEL find = sel_registerName("applicationProxyForIdentifier:");
    Class proxies = objc_getClass("LSApplicationProxy");
    if (![proxies respondsToSelector:find]) return Ready;
    if (!identifier) return Unknown;
    id app = ((id (*)(id, SEL, id))objc_msgSend)(proxies, find, identifier);
    NSURL *url = [app respondsToSelector:@selector(bundleURL)] ? ((id (*)(id, SEL))objc_msgSend)(app, @selector(bundleURL)) : nil;
    NSString *minimum = textOf(app, "minimumSystemVersion"), *path = [url isKindOfClass:NSURL.class] ? plainPath(url.path) : nil;
    if (copy) *copy = path;
    if (!path || !minimum) return Unknown;                              // iOS is not done with it
    if (![path containsString:@"/containers/Bundle/Application/"]) return Ready;
    NSDictionary *said = [NSDictionary dictionaryWithContentsOfFile:kLaunchState];
    NSArray *settled = said[@"settled"], *waits = said[@"waits"];
    if (![settled isKindOfClass:NSArray.class]) return Ready;           // an older encore-patch
    for (id one in settled) if ([one isKindOfClass:NSString.class] && [plainPath(one) isEqual:path]) { [since removeObjectForKey:path]; return Ready; }
    BOOL needs = minimum && ELVersionNumber(minimum) > ELHostVersion();
    if (!needs && [waits isKindOfClass:NSArray.class]) for (id one in waits) needs |= [one isKindOfClass:NSString.class] && [plainPath(one) isEqual:path];
    if (!needs) return Ready;
    if (!since[path]) since[path] = NSDate.date;
    return since[path].timeIntervalSinceNow > -900 ? NotReady : Ready;  // something is wrong then: do not hide the button for good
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
// decrypt.day is one global switch (DecryptDayMode.h): when it is on, every third-party app gets its decrypted copy.
static BOOL fromDecryptDay(NSString *name) {
    (void)name;
    return ELDecryptDayOn();
}

// ---- the button ----

enum { RingNone, RingLoads, RingHolds, RingFills };
@interface EncoreStoreButton : NSObject <UIGestureRecognizerDelegate>        // what was added to one OfferButton
@property (nonatomic, weak) UIView *button;
@property (nonatomic, strong) UITapGestureRecognizer *tap;
@property (nonatomic, strong) UILabel *overlay;
@property (nonatomic, strong) UIImageView *cloud;
@property (nonatomic) int phase;                                     // of the ring, see below
@property (nonatomic) BOOL asked;                                    // its own circle turned at the last look: the download was asked for
@property (nonatomic) double part, wanted;                           // how much of the ring is drawn, and how much it should be
@property (nonatomic) BOOL stopped;                                  // the ring was touched while it loads: that ends the download
@property (nonatomic, strong) UILongPressGestureRecognizer *touch;
@property (nonatomic) NSTimeInterval since, read;
@property (nonatomic, copy) NSString *ringName, *oldCopy;
@property (nonatomic, strong) CALayer *ring;
@property (nonatomic, strong) CAShapeLayer *arc;
@property (nonatomic, copy) NSArray<CALayer *> *covered;
@property (nonatomic, copy) NSString *openIdentifier;
@property (nonatomic, copy) NSString *shown, *original, *name;       // the title written here, the App Store's own, and for which app
@end

@implementation EncoreStoreButton
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)one shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { return one == self.touch; }
- (void)touched:(UIGestureRecognizer *)touch { if (self.phase == RingLoads && touch.state == UIGestureRecognizerStateEnded) self.stopped = YES; }
- (void)handleTap:(UITapGestureRecognizer *)recognizer {
    if (self.phase) return;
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

static BOOL isUpdate(NSString *text) { return [text isEqualToString:@"UPDATE"] || [text isEqualToString:@"更新"]; }

static UIImageView *cloudOf(UIView *button) {
    for (UIView *sub in button.subviews)
        if ([sub isKindOfClass:UIImageView.class] && !sub.hidden && sub.alpha > 0 && sub.frame.size.width > 0) return (UIImageView *)sub;
    return nil;
}

static void takeTaps(EncoreStoreButton *state);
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
    takeTaps(state);
}

static void takeTaps(EncoreStoreButton *state) {
    UIView *button = state.button;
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

// ---- the ring ----
//
// From the first byte until the app can be opened there is one ring, drawn here over the App Store's own: the download fills three quarters of it,
// there it stays while encore-patch works, and when that is done it fills up and the button comes back.
//
// An OfferButton has two shapes. The first is the button's outline or the ring's track, the second is the part that is filled and hidden otherwise.
// In the ring is a square to stop the download, in the same image view that has the cloud at other times.

static const double kDownloaded = 0.75;

static CAShapeLayer *shapeOf(UIView *button, NSUInteger which) {
    for (CALayer *layer in button.layer.sublayers) if ([layer isKindOfClass:CAShapeLayer.class] && which-- == 0) return (CAShapeLayer *)layer;
    return nil;
}
static BOOL loads(UIView *button) { CAShapeLayer *part = shapeOf(button, 1); return part && !part.hidden && part.path; }

static void endRing(EncoreStoreButton *state) {
    if (!state.phase) return;
    state.phase = RingNone;
    [state.ring removeFromSuperlayer];
    state.ring = nil; state.arc = nil;
    for (CALayer *layer in state.covered) layer.mask = nil;
    state.covered = nil;
    state.tap.enabled = NO;
}

static void beginRing(EncoreStoreButton *state, NSString *name, int phase, double part) {
    UIView *button = state.button;
    NSMutableArray *covered = [NSMutableArray array];
    for (CALayer *layer in button.layer.sublayers) { layer.mask = [CALayer layer]; [covered addObject:layer]; }      // empty masks, as above
    state.covered = covered;
    state.phase = phase; state.part = state.wanted = part;
    state.ringName = name; state.since = CACurrentMediaTime(); state.read = 0; state.stopped = NO;
    if (!state.touch) {                         // only looks on
        state.touch = [[UILongPressGestureRecognizer alloc] initWithTarget:state action:@selector(touched:)];
        state.touch.minimumPressDuration = 0;
        state.touch.cancelsTouchesInView = state.touch.delaysTouchesEnded = NO;
        state.touch.delegate = state;
        [button addGestureRecognizer:state.touch];
    }
    // On its own page the app has the button at the left, and there the ring is where the button begins.
    const CGRect bounds = button.bounds;
    const BOOL left = button.window && [button convertPoint:CGPointMake(0, 0) toView:nil].x < button.window.bounds.size.width / 2;
    UIColor *tint = button.tintColor ?: UIColor.systemBlueColor;
    CALayer *ring = [CALayer layer];
    ring.frame = CGRectMake(left ? 0 : (bounds.size.width - 28) / 2, (bounds.size.height - 28) / 2, 28, 28);
    CGPathRef circle = [UIBezierPath bezierPathWithArcCenter:CGPointMake(14, 14) radius:13 startAngle:-M_PI_2 endAngle:1.5 * M_PI clockwise:YES].CGPath;
    CAShapeLayer *track = [CAShapeLayer layer], *arc = [CAShapeLayer layer], *square = [CAShapeLayer layer];
    for (CAShapeLayer *one in @[track, arc]) { one.path = circle; one.fillColor = nil; one.lineWidth = 2; }
    track.strokeColor = [UIColor.systemGray5Color resolvedColorWithTraitCollection:button.traitCollection].CGColor;
    arc.strokeColor = square.fillColor = [tint resolvedColorWithTraitCollection:button.traitCollection].CGColor;
    arc.strokeEnd = part;
    square.path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(9.75, 9.75, 8.5, 8.5) cornerRadius:1.5].CGPath;
    for (CALayer *one in @[track, arc, square]) [ring addSublayer:one];
    [button.layer addSublayer:ring];
    state.ring = ring; state.arc = arc;
}

// The App Store builds a page anew when an update is about to be installed, and the new button reads UPDATE for some seconds. So what a ring waits for is
// kept for the app: name -> when it was last seen, and the copy there was before.
static NSMutableDictionary<NSString *, NSArray *> *unfinished;
static void remember(EncoreStoreButton *state) {
    if (!unfinished) unfinished = [NSMutableDictionary dictionary];
    if (state.stopped) { [unfinished removeObjectForKey:state.ringName]; return; }
    unfinished[state.ringName] = @[@(CACurrentMediaTime()), state.oldCopy ?: @""];
}
static NSArray *remembered(NSString *name) {
    NSArray *found = unfinished[name];
    return found && CACurrentMediaTime() - [found[0] doubleValue] < 3 ? found : nil;
}

// Looks at the App Store's button and says what the ring should show. Called for each picture on the screen.
static void stepRing(EncoreStoreButton *state, double seconds) {
    UIView *button = state.button;
    const NSTimeInterval now = CACurrentMediaTime();
    NSString *name = state.ringName;
    if (state.phase == RingLoads || state.phase == RingHolds) remember(state);
    if (state.phase == RingLoads) {
        if (loads(button)) state.wanted = kDownloaded * MIN(1, MAX(0, shapeOf(button, 1).strokeEnd));
        else if (titleOf(button)) {             // over. A GET again: it was stopped
            NSString *text = titleOf(button).text;
            if (state.stopped || [text isEqualToString:@"GET"] || [text isEqualToString:@"获取"]) { [unfinished removeObjectForKey:name]; endRing(state); [button setNeedsLayout]; return; }
            state.phase = RingHolds; state.since = now;
        } else if (cloudOf(button)) { endRing(state); [button setNeedsLayout]; return; }
    }
    if (state.phase == RingHolds) {
        if (loads(button)) { state.phase = RingLoads; state.tap.enabled = NO; return; }       // once more from the start: the ring stays where it is
        if (!titleOf(button) && !cloudOf(button)) state.since = now;                            // about to
        state.wanted = kDownloaded;
        takeTaps(state);
        if (now - state.read > 0.4) {
            state.read = now;
            if (!installedApps[name] || now - state.since < 1) readInstalledApps();
            NSString *copy = nil;
            Readiness ready = readiness(installedApps[name], &copy);
            // iOS may not know the new copy for a moment. For an update the App Store tries first what differs from the version before, which does
            // not fit a patched app, and then loads all of it. In between the button reads UPDATE for some seconds.
            // Then it reads OPEN, with the version before still there for as long as a large app takes to be put in place.
            const BOOL before = copy && [copy isEqual:state.oldCopy];
            const double patience = isUpdate(titleOf(button).text) ? 25 : before ? 90 : 6;
            if ((ready == Unknown || (ready == Ready && before)) && now - state.since < patience) ready = NotReady;
            if (ready != NotReady && state.part >= kDownloaded - 0.005) state.phase = RingFills;
        }
    }
    if (state.phase == RingFills) {
        state.wanted = 1;
        if (state.part >= 0.999) { if (now - state.since > 0.15) { [unfinished removeObjectForKey:name]; endRing(state); [button setNeedsLayout]; } return; }
        state.since = now;
    }
    // Never back, and never faster than the eye follows.
    const double left = state.wanted - state.part;
    if (left <= 0) return;
    state.part = MIN(state.wanted, state.part + MIN(1.1, MAX(0.12, left * 5)) * seconds);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    state.arc.strokeEnd = state.part;
    [CATransaction commit];
}

@interface EncoreStoreRings : NSObject
@end
@implementation EncoreStoreRings
static CADisplayLink *pictures;
+ (void)run {
    if (pictures) return;
    pictures = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
    [pictures addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
+ (void)step:(CADisplayLink *)now {
    BOOL any = NO;
    for (UIView *button in buttons.allObjects) {
        EncoreStoreButton *state = stateOf(button, NO);
        if (!state.phase) continue;
        if (!button.window && state.phase != RingLoads) { endRing(state); continue; }           // off the screen: begun anew when it is back
        stepRing(state, MIN(0.1, now.duration));
        any |= state.phase != RingNone;
    }
    if (!any) { [pictures invalidate]; pictures = nil; }
}
@end

static void refresh(void) {
    readInstalledApps();                    // a name lookup that ends calls this again, with nothing left to ask for
    for (UIView *button in buttons.allObjects) [button setNeedsLayout];
}

static IMP origLayout;
static void hookedLayout(UIView *self, SEL _cmd) {
    [buttons addObject:self];
    EncoreStoreButton *known = stateOf(self, NO);
    if (!known.phase) restore(known);
    ((void (*)(id, SEL))origLayout)(self, _cmd);
    UILabel *title = titleOf(self);
    const BOOL loading = loads(self);
    UIImageView *cloud = title || loading ? nil : cloudOf(self);
    NSString *text = title.text, *name = appNameNearButton(self);
    // Laid out again without a new title from the App Store: it still means what it said before it was replaced here.
    EncoreStoreButton *before = stateOf(self, NO);
    if (before.shown && [text isEqualToString:before.shown] && (name == before.name || [name isEqualToString:before.name])) text = before.original;
    NSString *getTitle = ELText(@"GET*", @"获取*");
    BOOL download = cloud || [text isEqualToString:@"GET"] || [text isEqualToString:@"获取"] || [text isEqualToString:getTitle];
    BOOL update = isUpdate(text);
    NSString *identifier = name ? installedApps[name] : nil;
    static NSMutableDictionary *logged;                         // app -> its last state
    if (!logged) logged = [NSMutableDictionary dictionary];
    NSString *line = [NSString stringWithFormat:@"store=%@ installed=%@", cloud ? @"cloud" : text, identifier];
    if (name && ![logged[name] isEqual:line]) { logged[name] = line; os_log(OS_LOG_DEFAULT, "EncoreStore: '%{public}@' %{public}@", name, line); }
    if (known.phase) {
        if (!name || [name isEqualToString:known.ringName]) return;
        endRing(known);                         // used for another app now
        restore(known);
    }
    if (name) {
        const BOOL asked = !title && !cloud && !loading;            // its circle turns, there is no progress yet
        const BOOL was = known.asked, mayPatch = access(kSpoofOff.fileSystemRepresentation, F_OK) || fromDecryptDay(name);
        if (asked || was) stateOf(self, YES).asked = asked;
        NSString *copy = nil;
        const Readiness ready = readiness(identifier, &copy);
        int phase = RingNone;
        if (loading && mayPatch) phase = RingLoads;
        else if (was && title && !download && !update) phase = RingHolds;                   // so small that there was no progress to see
        else if (title && !download && !update && ready == NotReady) phase = RingHolds;     // the page was opened meanwhile
        NSArray *again = phase == RingNone && update ? remembered(name) : nil;              // a new button for the same update
        if (again) phase = RingHolds;
        if (phase) {
            EncoreStoreButton *state = stateOf(self, YES);
            state.oldCopy = [again[1] length] ? again[1] : was || loading ? copy : nil;
            beginRing(state, name, phase, phase == RingLoads || was ? 0 : kDownloaded);
            [EncoreStoreRings run];
            return;
        }
        if (asked) return;
    }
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
// was told the wrong version here, and the list that came back stayed. Also when other apps are patched, because only their
// updates are asked for as a newer iOS. Noted only when the list has come, so that a failure is tried again.
#ifndef ENCORE_VERSION
#define ENCORE_VERSION ""
#endif
static void reloadUpdates(void) {               // main thread
    static NSString *asking;
    NSString *const key = @"EncoreLiteCompatibility";
    NSString *state = ELDecryptDayOn() ? @"newest" : access(kSpoofOff.fileSystemRepresentation, F_OK) == 0 ? @"off" : @"on";
    NSString *now = [state stringByAppendingString:@" " ENCORE_VERSION];
    if (![state isEqual:@"off"] && ELPatchedApps().count) now = [now stringByAppendingFormat:@" %@", [ELPatchedApps() componentsJoinedByString:@" "]];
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
        readInstalledApps();
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillEnterForegroundNotification object:nil queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *note) { refresh(); reloadUpdates(); }];
        Method lay = class_getInstanceMethod(offer, @selector(layoutSubviews));
        if (lay) origLayout = method_setImplementation(lay, (IMP)hookedLayout);
        static int changes;                     // encore-patch began or finished with an app
        notify_register_dispatch("dev.px86.encore-lite.waiting", &changes, dispatch_get_main_queue(), ^(int token) { refresh(); });
        os_log(OS_LOG_DEFAULT, "EncoreStore: loaded (decrypt.day=%d, spoofOff=%d)", (int)ELDecryptDayOn(), (int)(access(kSpoofOff.fileSystemRepresentation, F_OK) == 0));
        refresh();                              // buttons that were laid out before
        reloadUpdates();
    }
}

__attribute__((constructor)) static void start(void) {
    // NSProcessInfo only on the main queue: see begin().
    dispatch_async(dispatch_get_main_queue(), ^{ if (ELCapabilityEnabled(ELCapStore)) begin(); });
}
