#import "../Activity.h"
#import <QuartzCore/QuartzCore.h>

// Never become key or intercept a tap, even at the centre of the display.
@interface ELActivityWindow : UIWindow
@end
@implementation ELActivityWindow
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)event { return nil; }
@end

static ELActivityWindow *ELWindow;
static NSHashTable<UIView *> *ELIcons;
static char ELBadgeKey;

static BOOL ELDisplayOff(void) {
    id controller = get(objc_getClass("SBBacklightController"), "sharedInstanceIfExists");
    SEL screen = sel_registerName("screenIsOn");
    if ([controller respondsToSelector:screen])
        return !((BOOL (*)(id, SEL))objc_msgSend)(controller, screen);
    return NO; // An unavailable screen signal must not hide a live task.
}

static UIView *ELMark(CGFloat size) {
    UIView *mark = [[UIView alloc] initWithFrame:CGRectMake(0, 0, size, size)];
    mark.userInteractionEnabled = NO;
    mark.layer.cornerRadius = size / 2;
    mark.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.84];
    UIImageView *symbol = [[UIImageView alloc] initWithImage:
        [UIImage systemImageNamed:@"arrow.triangle.2.circlepath"]];
    symbol.frame = CGRectInset(mark.bounds, size * 0.17, size * 0.17);
    symbol.contentMode = UIViewContentModeScaleAspectFit;
    symbol.tintColor = UIColor.systemTealColor;
    [mark addSubview:symbol];
    return mark;
}

// The cameras behind the Dynamic Island have no pixels. The black shape grows past both of them, with the icon on the left and a ring
// that turns on the right. Sizes are those of the iPhone 14 Pro and 15, in points of a screen that is not zoomed.
static const CGFloat ELIslandWidth = 126, ELIslandHeight = 37, ELIslandTop = 11, ELIslandSide = 28, ELIslandMark = 16, ELIslandLift = 1.5;

static UIImageView *ELBall(CGFloat size, CGFloat scale) {
    SEL icon = sel_registerName("_applicationIconImageForBundleIdentifier:format:scale:");
    UIImage *art = [UIImage respondsToSelector:icon]
        ? ((id(*)(id,SEL,id,NSInteger,CGFloat))objc_msgSend)(UIImage.class, icon, @"dev.px86.encorelite", 2, scale) : nil;
    UIImageView *ball = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, size, size)];
    ball.image = art ?: [UIImage systemImageNamed:@"arrow.triangle.2.circlepath.circle.fill"];
    ball.tintColor = UIColor.systemTealColor;
    ball.contentMode = UIViewContentModeScaleAspectFill;
    ball.layer.cornerRadius = size / 2;
    ball.clipsToBounds = YES;
    return ball;
}

// From the middle to one side, across to the other and back, turning as far as a ball of this size rolls.
static void ELRoll(UIView *ball, CGFloat travel) {
    CGFloat radius = CGRectGetWidth(ball.bounds) / 2;
    if (UIAccessibilityIsReduceMotionEnabled()) {
        ball.transform = CGAffineTransformMakeTranslation(-travel, 0);      // the middle can be behind the camera
        return;
    }
    for (NSString *axis in @[@"transform.translation.x", @"transform.rotation.z"]) {
        CGFloat far = [axis hasSuffix:@".x"] ? travel : travel / radius;
        CAKeyframeAnimation *roll = [CAKeyframeAnimation animationWithKeyPath:axis];
        roll.values = @[@0, @(far), @0, @(-far), @0];
        CAMediaTimingFunction *slows = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        CAMediaTimingFunction *speeds = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
        roll.timingFunctions = @[slows, speeds, slows, speeds];
        roll.duration = 3.2;
        roll.repeatCount = HUGE_VALF;
        roll.removedOnCompletion = NO;                  // stays when SpringBoard goes to the background
        [ball.layer addAnimation:roll forKey:axis];
    }
}

static void ELBreathe(UIView *ball) {
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    CABasicAnimation *breath = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    breath.fromValue = @0.86;
    breath.toValue = @1;
    breath.duration = 1.3;
    breath.autoreverses = YES;
    breath.repeatCount = HUGE_VALF;
    breath.removedOnCompletion = NO;
    breath.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [ball.layer addAnimation:breath forKey:@"breath"];
}

static UIView *ELRing(CGFloat size, CGFloat line) {
    UIView *ring = [[UIView alloc] initWithFrame:CGRectMake(0, 0, size, size)];
    UIBezierPath *circle = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(ring.bounds, line / 2, line / 2)];
    for (int part = 0; part < 2; part++) {
        CAShapeLayer *arc = [CAShapeLayer layer];
        arc.path = circle.CGPath;
        arc.lineWidth = line;
        arc.fillColor = nil;
        arc.lineCap = kCALineCapRound;
        arc.strokeColor = (part ? [UIColor colorWithRed:1 green:0.37 blue:0.55 alpha:1] : [UIColor colorWithWhite:1 alpha:0.22]).CGColor;
        if (part) arc.strokeEnd = 0.3;
        [ring.layer addSublayer:arc];
    }
    CABasicAnimation *turn = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    turn.toValue = @(2 * M_PI);
    turn.duration = 1.5;
    turn.repeatCount = HUGE_VALF;
    turn.removedOnCompletion = NO;
    [ring.layer addAnimation:turn forKey:@"turn"];
    return ring;
}

static void ELHideCenter(BOOL animated) {
    ELActivityWindow *window = ELWindow;
    ELWindow = nil;
    if (!window) return;
    UIView *shape = window.rootViewController.view.subviews.firstObject;
    void (^end)(void) = ^{ window.hidden = YES; window.rootViewController = nil; };
    if (!animated) { end(); return; }
    [UIView animateWithDuration:0.3 animations:^{
        shape.transform = CGAffineTransformMakeScale(ELIslandWidth / (ELIslandWidth + 2 * ELIslandSide), 1);
        shape.alpha = 0;
    } completion:^(BOOL finished) { end(); }];
}

static void ELCenter(void) {
    BOOL off = ELDisplayOff(), visible = ELActiveKey && !off;
    if (!visible || ELWindow.windowScene.activationState == UISceneActivationStateUnattached) ELHideCenter(!visible && !off);
    if (!visible || ELWindow) return;
    UIWindowScene *found = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] || ((UIWindowScene *)scene).screen != UIScreen.mainScreen ||
            scene.activationState == UISceneActivationStateUnattached) continue;
        if (!found || scene.activationState == UISceneActivationStateForegroundActive) found = (UIWindowScene *)scene;
    }
    if (!found) return;
    ELWindow = [[ELActivityWindow alloc] initWithWindowScene:found];
    ELWindow.windowLevel = UIWindowLevelStatusBar + 1;
    ELWindow.userInteractionEnabled = NO;
    ELWindow.backgroundColor = UIColor.clearColor;
    ELWindow.rootViewController = [UIViewController new];
    UIView *root = ELWindow.rootViewController.view;
    root.backgroundColor = UIColor.clearColor;
    ELWindow.hidden = NO;
    [ELWindow layoutIfNeeded];
    CGFloat middle = CGRectGetMidX(root.bounds), scale = found.screen.scale;
    CGFloat top = MAX(ELWindow.safeAreaInsets.top, CGRectGetHeight(found.statusBarManager.statusBarFrame));
    CGFloat zoom = 3 / MAX(found.screen.nativeScale, 1);        // Display Zoom draws the same island with fewer points
    if (top > 50 * MIN(zoom, 1)) {                              // a notch ends at 50 or above
        CGFloat width = (ELIslandWidth + 2 * ELIslandSide) * zoom, height = ELIslandHeight * zoom, size = ELIslandMark * zoom;
        UIView *shape = [[UIView alloc] initWithFrame:CGRectMake(middle - width / 2, ELIslandTop * zoom, width, height)];
        shape.backgroundColor = UIColor.blackColor;
        shape.layer.cornerRadius = height / 2;
        shape.layer.cornerCurve = kCACornerCurveContinuous;
        shape.clipsToBounds = YES;
        UIView *ball = ELBall(size, scale);
        UIView *ring = ELRing(size, 2.5 * zoom);
        // Half way between the cameras and the outer edge. The cameras look a little higher than the middle of the shape.
        CGFloat side = ELIslandSide * zoom / 2, line = height / 2 - ELIslandLift * zoom;
        ball.center = CGPointMake(side, line);
        ring.center = CGPointMake(width - side, line);
        [shape addSubview:ball];
        [shape addSubview:ring];
        [root addSubview:shape];
        ELBreathe(ball);
        shape.transform = CGAffineTransformMakeScale(ELIslandWidth / (ELIslandWidth + 2 * ELIslandSide), 1);
        [UIView animateWithDuration:0.45 delay:0 usingSpringWithDamping:0.75 initialSpringVelocity:0 options:0
                         animations:^{ shape.transform = CGAffineTransformIdentity; } completion:nil];
    } else {
        UIView *ball = ELBall(12, scale);                       // no island: a small one below the clock and the notch
        ball.center = CGPointMake(middle, top + 7);
        [root addSubview:ball];
        ELRoll(ball, 12 * M_PI);
    }
}

static void ELUpdateIcon(UIView *view) {
    UIView *badge = objc_getAssociatedObject(view, &ELBadgeKey);
    id icon = ELActiveKey ? get(view, "icon") : nil;
    id identifier = get(icon, "applicationBundleID");
    if (!identifier) identifier = get(get(icon, "application"), "bundleIdentifier");
    if (!view.window || ![identifier isKindOfClass:NSString.class] || ELAppKey(identifier) != ELActiveKey) {
        if (badge) {
            [badge removeFromSuperview];
            objc_setAssociatedObject(view, &ELBadgeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!badge) {
        badge = ELMark(20);
        objc_setAssociatedObject(view, &ELBadgeKey, badge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [view addSubview:badge];
    }
    id image = get(view, "iconImageView");
    CGRect box = [image isKindOfClass:UIView.class] && [image isDescendantOfView:view]
        ? [image convertRect:[image bounds] toView:view] : view.bounds;
    badge.center = CGPointMake(CGRectGetMinX(box) + 9, CGRectGetMinY(box) + 9);
}

static void ELStartUI(void) {
    ELIcons = [NSHashTable weakObjectsHashTable];
    Class cls = objc_getClass("SBIconView");
    SEL sel = @selector(layoutSubviews);
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (m && method_getNumberOfArguments(m) == 2 && method_getTypeEncoding(m)[0] == 'v') {
        IMP original = method_getImplementation(m);
        IMP replacement = imp_implementationWithBlock(^(UIView *view) {
            ((void (*)(id, SEL))original)(view, sel);
            if (![ELIcons containsObject:view]) [ELIcons addObject:view];
            if (ELActiveKey || objc_getAssociatedObject(view, &ELBadgeKey)) ELUpdateIcon(view);
        });
        // Do not replace UIView's implementation when layout is inherited.
        if (!class_addMethod(cls, sel, replacement, method_getTypeEncoding(m)))
            class_replaceMethod(cls, sel, replacement, method_getTypeEncoding(m));
    }
    static int displayToken;
    notify_register_dispatch("com.apple.iokit.hid.displayStatus", &displayToken,
        dispatch_get_main_queue(), ^(int t) { if (ELActiveKey) ELCenter(); });
    [NSNotificationCenter.defaultCenter addObserverForName:UISceneDidActivateNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { if (ELActiveKey) ELCenter(); }];
    ELObserveActivity(^{
        ELCenter();
        for (UIView *view in ELIcons.allObjects) ELUpdateIcon(view);
    });
}

#include <fcntl.h>
#include <signal.h>
#include <unistd.h>
#include <errno.h>

static NSString *folder;
static dispatch_queue_t queue;
static dispatch_source_t watch;
static unsigned revision;
static NSString *reported;                              // the app that is shown as being adapted
static CFAbsoluteTime since;
static const CFTimeInterval ELShortest = 6;             // a small app takes two seconds: nobody would see what the sign was

static void readWorking(void) {
    unsigned current = ++revision;
    NSDictionary *w = [NSDictionary dictionaryWithContentsOfFile:[folder stringByAppendingPathComponent:@"working.plist"]];
    id identifier = w[@"id"], step = w[@"step"], number = w[@"pid"];
    int pid = [number isKindOfClass:NSNumber.class] ? [number intValue] : 0;
    BOOL visible = pid > 0 && [identifier isKindOfClass:NSString.class] && [identifier length] &&
        [@[@"Updating", @"Preparing", @"Checking", @"Patching", @"Signing", @"Installing", @"Decrypting"] containsObject:step]
        && (kill(pid, 0) == 0 || errno == EPERM);
    if (visible) {
        if (![reported isEqual:identifier]) { reported = [identifier copy]; since = CFAbsoluteTimeGetCurrent(); }
    } else if (reported) {
        CFTimeInterval left = since + ELShortest - CFAbsoluteTimeGetCurrent();
        if (left > 0 && left <= ELShortest) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(left * NSEC_PER_SEC)), queue, ^{
                if (current == revision) readWorking();
            });
            return;
        }
        reported = nil;
    }
    ELReportActivity(visible ? identifier : nil);
    if (!visible) return;
    // A killed task might not have removed its snapshot. No wakeups while idle.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), queue, ^{
        if (current == revision) readWorking();
    });
}

static void observeDirectory(void) {
    int fd = open(folder.fileSystemRepresentation, O_EVTONLY);
    BOOL parent = fd < 0;
    if (parent && errno != ENOENT) return;
    if (parent) fd = open(folder.stringByDeletingLastPathComponent.fileSystemRepresentation, O_EVTONLY);
    if (fd < 0) return;
    watch = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE, fd,
        DISPATCH_VNODE_WRITE | DISPATCH_VNODE_RENAME | DISPATCH_VNODE_DELETE, queue);
    if (!watch) { close(fd); return; }
    dispatch_source_set_cancel_handler(watch, ^{ close(fd); });
    dispatch_source_set_event_handler(watch, ^{
        unsigned long flags = dispatch_source_get_data(watch);
        if ((flags & (DISPATCH_VNODE_DELETE | DISPATCH_VNODE_RENAME)) ||
            (parent && !access(folder.fileSystemRepresentation, F_OK))) {
            dispatch_source_cancel(watch);
            watch = nil;
            ELReportActivity(nil);
            reported = nil;
            ++revision;
            observeDirectory();
        } else if (!parent) readWorking();
    });
    dispatch_resume(watch);
    if (!parent) readWorking();
    else if (!access(folder.fileSystemRepresentation, F_OK)) {
        dispatch_source_cancel(watch);
        watch = nil;
        dispatch_async(queue, ^{ observeDirectory(); });
    }
}

// Where encore-patch keeps what this process may read: kShared, and kState where that is the same, in patcher/main.mm. RootHide's folder
// has another name after each jailbreak, and this library is in it.
static NSString *sharedFolder(void) {
    Dl_info here;
    NSString *path = dladdr((const void *)sharedFolder, &here) && here.dli_fname ? @(here.dli_fname) : @"";
    NSRange mark = [path rangeOfString:@"/.jbroot-"];
    if (mark.length) {
        NSRange end = [path rangeOfString:@"/" options:0 range:NSMakeRange(NSMaxRange(mark), path.length - NSMaxRange(mark))];
        if (end.length) return [[path substringToIndex:end.location] stringByAppendingString:@"/var/lib/encore-lite"];
    }
    return !access("/var/jb/var/lib", F_OK) ? @"/var/jb/var/lib/encore-lite" : @"/var/lib/encore-lite";
}

static void ELWatchSummary(void) {
    folder = sharedFolder();
    queue = dispatch_queue_create("dev.px86.encorelite.summary", DISPATCH_QUEUE_SERIAL);
    dispatch_async(queue, ^{ observeDirectory(); });
}
