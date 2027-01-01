// A layout that is asked for again from its visibleItemsInvalidationHandler (VisibleItems15.h). Build for arm64-apple-ios15.0 as a library, load it into an app on iOS 15:
// each line has to say 2 calls at once, not as many as the limit.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
static int calls, limit;
#import "../../shims/older15/uikit/VisibleItems15.h"

@interface CVT : NSObject <UICollectionViewDataSource> @end
@implementation CVT
- (NSInteger)collectionView:(UICollectionView *)v numberOfItemsInSection:(NSInteger)s { return 60; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)v cellForItemAtIndexPath:(NSIndexPath *)p { UICollectionViewCell *c = [v dequeueReusableCellWithReuseIdentifier:@"c" forIndexPath:p]; c.contentView.backgroundColor = [UIColor colorWithHue:p.item / 60. saturation:.6 brightness:.9 alpha:1]; return c; }
@end
static BOOL direct;                         // the handler is set with UIKit's own setter, past ours, as Gemini's is (issue 220)
static UIWindow *w; static CVT *source; static UICollectionView *view;
static void run(int n) {
    limit = n; calls = 0;
    NSCollectionLayoutSize *s = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1] heightDimension:[NSCollectionLayoutDimension absoluteDimension:44]];
    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup horizontalGroupWithLayoutSize:s subitems:@[[NSCollectionLayoutItem itemWithLayoutSize:s]]]];
    VisibleItemsHandler handler = ^(NSArray *items, CGPoint o, id<NSCollectionLayoutEnvironment> e) {
        if (++calls > limit) return;
        UICollectionViewLayout *l = view.collectionViewLayout; UICollectionViewLayoutInvalidationContext *c = [UICollectionViewLayoutInvalidationContext new]; [l invalidateLayoutWithContext:c]; };
    if (direct) originalSetHandler(section, @selector(setVisibleItemsInvalidationHandler:), handler); else section.visibleItemsInvalidationHandler = handler;
    UICollectionViewLayout *layout = [[UICollectionViewCompositionalLayout alloc] initWithSection:section];
    w = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)UIApplication.sharedApplication.connectedScenes.anyObject]; w.windowLevel = UIWindowLevelAlert + 1; w.rootViewController = [UIViewController new];
    view = [[UICollectionView alloc] initWithFrame:w.bounds collectionViewLayout:layout]; source = [CVT new]; view.dataSource = source; [view registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"c"];
    [w.rootViewController.view addSubview:view]; w.hidden = NO;
    @try { [view layoutIfNeeded]; NSLog(@"CVT %d limit %d: fine after %d calls, %lu cells", direct, n, calls, (unsigned long)view.visibleCells.count); } @catch (NSException *x) { NSLog(@"CVT %d limit %d: %d calls, %@", direct, n, calls, [x.reason substringToIndex:MIN(x.reason.length, 300)]); }
    int first = calls; dispatch_after(dispatch_time(0, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ NSLog(@"CVT %d limit %d: a second later %d calls (%d at once), %lu cells", direct, n, calls, first, (unsigned long)view.visibleCells.count); });
}
__attribute__((constructor)) static void go(void) { installVisibleItems();
    int n[] = {5, 60, 300, 100000}; for (int i = 0; i < 8; i++) { int k = n[i % 4]; dispatch_after(dispatch_time(0, (3 + 2 * i) * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ direct = i > 3; run(k); }); }
}
