// Foundation stand-ins allow the actual ObjC scheduling code to run on a
// macOS CI worker without pretending that these are iOS rendering tests.
#import <Foundation/Foundation.h>
#define ENCORE_PROPERTY_TESTS
typedef NSObject UITraitCollection;
@protocol UITraitEnvironment
- (UITraitCollection *)traitCollection;
@end
@interface UIView : NSObject <UITraitEnvironment>
@property (nonatomic) NSInteger layouts, requests, updates;
- (id)window;
- (void)setNeedsLayout;
- (void)layoutSubviews;
- (void)didMoveToWindow;
@end
@implementation UIView
- (id)window { return self; }
- (UITraitCollection *)traitCollection { return self; }
- (void)setNeedsLayout { ++_requests; }
- (void)layoutSubviews { ++_layouts; }
- (void)didMoveToWindow {}
@end
@interface UIViewController : NSObject <UITraitEnvironment>
@property (nonatomic, strong) UIView *viewIfLoaded;
- (void)viewDidLoad;
- (void)viewWillLayoutSubviews;
@end
@implementation UIViewController
- (UITraitCollection *)traitCollection { return self; }
- (void)viewDidLoad {}
- (void)viewWillLayoutSubviews { [self.viewIfLoaded layoutSubviews]; }
@end
#import "../../tweak/ios17/compat/PropertyUpdates17.m"

@interface PropertyProbe : UIView
@end
@implementation PropertyProbe
- (void)updateProperties {
    self.updates += 1;
    flush(self, NULL);
}
- (void)layoutSubviews {
    NSCAssert(self.updates > 0, @"first layout before update");
    [super layoutSubviews];
}
@end
@interface ControllerProbe : UIViewController
@end
@implementation ControllerProbe
- (void)updateProperties { self.viewIfLoaded.updates += 1; }
@end
void testProperties17(void) {
    installProperties17();
    SEL dirty = sel_registerName("setNeedsUpdateProperties");
    SEL now = sel_registerName("updatePropertiesIfNeeded");
    void (*send)(id, SEL) = (void (*)(id, SEL))objc_msgSend;
    PropertyProbe *v = [PropertyProbe new];
    [v didMoveToWindow];
    [v layoutSubviews];
    [v layoutSubviews];
    NSCAssert(v.updates == 1 && v.layouts == 2, @"unexpected update count");
    send(v, dirty);
    send(v, dirty);
    send(v, now);
    [v layoutSubviews];
    NSCAssert(v.updates == 2 && v.layouts == 3, @"coalescing or recursion failure");
    UIView *plain = [UIView new];
    [plain didMoveToWindow];
    [plain layoutSubviews];
    NSCAssert(plain.requests == 0 && plain.layouts == 1, @"unrelated view invalidated");
    ControllerProbe *vc = [ControllerProbe new];
    vc.viewIfLoaded = plain;
    [vc viewDidLoad];
    [vc viewWillLayoutSubviews];
    NSCAssert(plain.updates == 1 && plain.layouts == 2, @"controller pass");
}
