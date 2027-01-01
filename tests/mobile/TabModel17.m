// Run the production Objective-C tab implementation against a small macOS
// controller double. Installing a new list resets the selection like UIKit.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <assert.h>

@class UIImage, EncoreTab;
@interface UITabBarItem : NSObject
@property (copy) NSString *title, *badgeValue;
@property (strong) UIImage *image, *selectedImage;
@property BOOL enabled;
- (instancetype)initWithTitle:(NSString *)title image:(UIImage *)image selectedImage:(UIImage *)selected;
@end
@implementation UITabBarItem
- (instancetype)initWithTitle:(NSString *)title image:(UIImage *)image selectedImage:(UIImage *)selected {
    if ((self = [super init])) self.title = title;
    return self;
}
@end
@interface UIViewController : NSObject
@property (strong) UITabBarItem *tabBarItem;
@end
@implementation UIViewController
@end
@interface UITabBarController : UIViewController
@property (strong) UIViewController *selectedViewController;
@property (copy) NSArray *viewControllers;
@property NSUInteger writes;
- (void)setViewControllers:(NSArray *)controllers animated:(BOOL)animated;
@end
@implementation UITabBarController
- (void)setViewControllers:(NSArray *)controllers animated:(BOOL)animated {
    self.writes++;
    self.viewControllers = controllers;
    self.selectedViewController = controllers.firstObject;
}
@end
@interface UITabBarController (TabAPI)
@property (copy) NSArray *tabs;
@property (strong) EncoreTab *selectedTab;
@property (readonly) id sidebar;
- (void)performBatchUpdates:(void (^)(void))updates;
- (EncoreTab *)tabForIdentifier:(NSString *)identifier;
@end

#include "TabAPI17.inc"

@interface UITabGroup : EncoreTab
@property (copy) NSArray *children, *displayOrderIdentifiers;
@property (copy) NSString *defaultChildIdentifier;
@property (strong) EncoreTab *selectedChild;
@property (strong) id managingNavigationController;
@end

static EncoreTab *make(NSString *name) {
    return [[EncoreTab alloc] initWithTitle:name image:nil identifier:name viewControllerProvider:^UIViewController *(EncoreTab *tab) {
        return [UIViewController new];
    }];
}
int main(void) {
    @autoreleasepool {
        UITabBarController *bar = [UITabBarController new];
        __block EncoreTab *a, *b, *c;
        __block UITabGroup *outer, *inner;
        __block int calls = 0;
        [bar performBatchUpdates:^{
            calls++;
            a = make(@"a"); b = make(@"b"); c = make(@"c");
            outer = [[UITabGroup alloc] initWithTitle:@"G" image:nil identifier:@"g" viewControllerProvider:nil];
            inner = [[UITabGroup alloc] initWithTitle:@"H" image:nil identifier:@"h" viewControllerProvider:nil];
            inner.children = @[a,b,b];
            inner.defaultChildIdentifier = @"b";
            outer.children = @[inner,c];
            outer.managingNavigationController = [NSObject new];
            bar.tabs = @[outer];
            [bar performBatchUpdates:^{
                calls++;
                inner.children = @[a,b,outer,inner];
                outer.displayOrderIdentifiers = @[@"a",@"h"];
            }];
            assert(bar.writes == 0);
        }];
        assert(calls == 2 && bar.writes == 1);
        assert(inner.children.count == 2 && bar.viewControllers.count == 3);
        assert(bar.selectedTab == b && inner.selectedChild == b && outer.selectedChild == inner);
        assert([a parent] == inner && [a managingTabGroup] == outer);
        assert([bar tabForIdentifier:@"h"] == inner && [bar tabForIdentifier:@"b"] == b);
        assert(bar.sidebar && bar.sidebar == bar.sidebar);
        inner.selectedChild = a;
        assert(bar.selectedViewController == a.viewController);
        bar.selectedViewController = b.viewController;
        assert(inner.selectedChild == b);
        inner.displayOrderIdentifiers = @[@"b",@"a"];
        assert(bar.viewControllers.firstObject == b.viewController && bar.selectedTab == b);
        [bar performBatchUpdates:^{
            b.hidden = YES;
            bar.selectedTab = c;
        }];
        assert(bar.selectedTab == c && bar.viewControllers.count == 2);
        assert([bar tabForIdentifier:@"b"] == b);
        bar.selectedTab = b;
        bar.selectedTab = make(@"foreign");
        assert(bar.selectedTab == c);
        inner.hidden = YES;
        assert(!a.hasVisiblePlacement && bar.viewControllers.count == 1);
        outer.children = @[c];
        assert(![inner parent] && !a.tabBarController && ![bar tabForIdentifier:@"a"]);
        bar.tabs = @[];
        assert(!c.tabBarController && !bar.selectedTab && !bar.viewControllers.count);
        NSLog(@"tab lookup, ordering, nested batches, visibility and selection passed");
    }
    return 0;
}
