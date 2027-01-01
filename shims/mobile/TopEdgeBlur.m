// ChatGPT's page for Dot has a header without a background, and messages scroll through it. On iOS 26 the app asks for a soft
// topEdgeEffect there: the list gets more and more blurred towards the top. It does so only when the system is iOS 26, and gives
// older ones nothing instead, so the text runs through the clock and the buttons. This lays the same kind of effect between the
// list and the header. It never takes a touch, and it is not there without the app's class.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

@interface EncoreTopEdgeBlur : UIVisualEffectView
@property (nonatomic, weak) UIScrollView *list;
@end

@implementation EncoreTopEdgeBlur {
    CAGradientLayer *_shade;
}

// Opaque where the blur is strongest (the top), clear at the lower edge.
static CGImageRef encoreBlurMask(void) {
    static CGImageRef mask;
    if (mask) return mask;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 4, 128, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    const CGFloat parts[] = {0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0}, places[] = {0, 0.35, 1};
    CGGradientRef gradient = CGGradientCreateWithColorComponents(space, parts, places, 3);
    CGContextDrawLinearGradient(context, gradient, CGPointMake(0, 128), CGPointZero, 0);     // a bitmap's zero is at the bottom
    mask = CGBitmapContextCreateImage(context);
    CGGradientRelease(gradient);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return mask;
}

- (instancetype)init {
    if (!(self = [super initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleRegular]])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    // The effect's own blur is even and ends in a hard line. CoreAnimation has one that follows a mask, as iOS uses it itself.
    Class filterClass = objc_getClass("CAFilter");
    SEL make = sel_registerName("filterWithType:");
    id filter = [filterClass respondsToSelector:make] ? ((id (*)(id, SEL, id))objc_msgSend)(filterClass, make, @"variableBlur") : nil;
    UIView *backdrop = self.subviews.firstObject;
    if (filter && backdrop) {
        [filter setValue:@12 forKey:@"inputRadius"];
        [filter setValue:(__bridge id)encoreBlurMask() forKey:@"inputMaskImage"];
        [filter setValue:@YES forKey:@"inputNormalizeEdges"];
        backdrop.layer.filters = @[filter];
        for (UIView *tint in [self.subviews subarrayWithRange:NSMakeRange(1, self.subviews.count - 1)]) tint.alpha = 0;
    } else {
        self.effect = nil;
    }
    _shade = [CAGradientLayer layer];
    _shade.locations = @[@0, @0.45, @1];
    [self.contentView.layer addSublayer:_shade];
    [self encoreColor];
    return self;
}

- (void)encoreColor {
    UIColor *page = [UIColor.systemBackgroundColor resolvedColorWithTraitCollection:self.traitCollection];
    _shade.colors = @[(id)[page colorWithAlphaComponent:0.85].CGColor, (id)[page colorWithAlphaComponent:0.6].CGColor, (id)[page colorWithAlphaComponent:0].CGColor];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    // Not UIVisualEffectView's own: it would put its filters back.
    [self encoreColor];
}

- (void)encorePlace {
    UIScrollView *list = self.list;
    const CGFloat height = list.adjustedContentInset.top;
    self.hidden = !list || list.hidden || height < 1;
    if (self.hidden) return;
    const CGRect place = CGRectMake(CGRectGetMinX(list.frame), CGRectGetMinY(list.frame), CGRectGetWidth(list.frame), height);
    if (CGRectEqualToRect(place, self.frame)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.frame = place;
    _shade.frame = self.bounds;
    [CATransaction commit];
}
@end

static char blurKey;

static void encoreUpdateTopEdge(UIScrollView *list) {
    EncoreTopEdgeBlur *blur = objc_getAssociatedObject(list, &blurKey);
    UIView *page = list.superview;
    if (!list.window || !page) { [blur removeFromSuperview]; return; }
    if (!blur) {
        blur = [EncoreTopEdgeBlur new];
        blur.list = list;
        objc_setAssociatedObject(list, &blurKey, blur, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (blur.superview != page) [page insertSubview:blur aboveSubview:list];
    [blur encorePlace];
}

static void encoreWrapList(Class cls, SEL selector) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return;
    void (*original)(id, SEL) = (void (*)(id, SEL))method_getImplementation(method);
    IMP wrapped = imp_implementationWithBlock(^(UIScrollView *list) {
        original(list, selector);
        encoreUpdateTopEdge(list);
    });
    if (!class_addMethod(cls, selector, wrapped, method_getTypeEncoding(method))) method_setImplementation(method, wrapped);
}

__attribute__((constructor)) static void encoreInstallTopEdgeBlur(void) {
    // Not while the app is being loaded: looking for a method can start its class.
    __block id token = [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        [NSNotificationCenter.defaultCenter removeObserver:token];
        token = nil;
        if (@available(iOS 26.0, *)) return;
        Class list = objc_getClass("ChatGPTCalpicoRooms.CalpicoMessagesCollectionView");
        if (![list isSubclassOfClass:UIScrollView.class]) return;
        encoreWrapList(list, @selector(didMoveToWindow));
        encoreWrapList(list, @selector(layoutSubviews));
        encoreWrapList(list, @selector(adjustedContentInsetDidChange));
    }];
}
