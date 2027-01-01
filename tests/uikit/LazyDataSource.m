// A layout that asks for the data source while it is being set, and an app that makes the data source the first time it is asked for
// (shims/mobile/DataSourceInvalidation.m). Link this file before that one: its constructor has to run first.
// Both iOS 15 and 16 can invalidate the layout immediately, using different selectors.
#import <UIKit/UIKit.h>
#include <objc/message.h>

static int made, reloads, nestedReloads;
static void (^onSet)(UICollectionView *);
static SEL reloadSelector;

// Newer systems leave the layout alone here. Put iOS 16's order back, before the fix is installed.
static void (*set)(id, SEL, id);
static void setAndInvalidate(UICollectionView *self, SEL s, id source) {
    set(self, s, source);
    if (onSet) onSet(self);
    ((void (*)(id, SEL))objc_msgSend)(self, reloadSelector);
}
static void invalidateAsBefore(UICollectionView *self, SEL s) {
    UICollectionViewLayout *layout = self.collectionViewLayout;
    [layout invalidateLayoutWithContext:[[layout.class invalidationContextClass] new]];
}
__attribute__((constructor(101))) static void asOnSixteen(void) {
    Class view = objc_getClass("UICollectionView");
    Method m = class_getInstanceMethod(view, @selector(setDataSource:));
    reloadSelector = sel_registerName("_invalidateLayoutForReload");
    if (!class_getInstanceMethod(view, reloadSelector)) reloadSelector = sel_registerName("_invalidateLayoutIfNecessaryForReload");
    Method reload = class_getInstanceMethod(view, reloadSelector);
    if (!reload) return;
    method_setImplementation(reload, (IMP)invalidateAsBefore);
    set = (void *)method_setImplementation(m, (IMP)setAndInvalidate);
}

// Says that it is in a window while its data source is set. A real one needs a scene, which a program on the command line has not.
static BOOL inWindow;
@interface Shown : UICollectionView @end
@implementation Shown
- (UIWindow *)window { return inWindow ? (UIWindow *)self : [super window]; }
@end
@interface Layout : UICollectionViewFlowLayout @property (nonatomic, copy) void (^ask)(void); @end
@implementation Layout
- (void)invalidateLayoutWithContext:(UICollectionViewLayoutInvalidationContext *)context { if (self.ask) self.ask(); [super invalidateLayoutWithContext:context]; }
@end
@interface Source : NSObject <UICollectionViewDataSource> @end
@implementation Source
- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section { return 3; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path { return [view dequeueReusableCellWithReuseIdentifier:@"c" forIndexPath:path]; }
@end
@interface Screen : NSObject @property (nonatomic, strong) UICollectionView *view; @property (nonatomic, strong) Source *lazySource; @end
@implementation Screen
- (Source *)source {
    if (!_lazySource) {
        if (++made > 50) { puts("made data sources without end"); exit(1); }
        Source *source = [Source new]; self.view.dataSource = source; _lazySource = source;
    }
    return _lazySource;
}
@end

int main(void) { @autoreleasepool {
    Method m = class_getInstanceMethod(UICollectionView.class, reloadSelector);
    printf("%s %s here\n", sel_getName(reloadSelector), m ? "is" : "is not");
    Screen *screen = [Screen new]; Layout *layout = [Layout new];
    screen.view = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 300, 300) collectionViewLayout:layout];
    [screen.view registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"c"];
    __weak Screen *weak = screen; layout.ask = ^{ reloads++; (void)[weak source]; };
    Source *source = [screen source];
    if (made != 1 || screen.view.dataSource != source) { printf("%d data sources, the view has %s\n", made, screen.view.dataSource == source ? "the right one" : "another"); return 1; }
    const int before = reloads;
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    [screen.view layoutIfNeeded];
    if (m && reloads == before) return puts("the layout was never told"), 1;
    if ([screen.view numberOfItemsInSection:0] != 3 || made != 1) return puts("the items are missing"), 1;
    // Setting a first source can also build another list before the outer setter returns.
    Screen *outer = [Screen new], *inner = [Screen new];
    Layout *outerLayout = [Layout new], *innerLayout = [Layout new];
    outer.view = [[UICollectionView alloc] initWithFrame:screen.view.frame collectionViewLayout:outerLayout];
    inner.view = [[UICollectionView alloc] initWithFrame:screen.view.frame collectionViewLayout:innerLayout];
    __weak Screen *weakOuter = outer, *weakInner = inner;
    outerLayout.ask = ^{ reloads++; (void)[weakOuter source]; };
    innerLayout.ask = ^{ nestedReloads++; (void)[weakInner source]; };
    onSet = ^(UICollectionView *view) {
        if (view == weakOuter.view) (void)[weakInner source];
        if (view == weakInner.view && m) {
            // A reload for an outer list can arrive while the inner setter is active.
            ((void (*)(id, SEL))objc_msgSend)(weakOuter.view, method_getName(m));
        }
    };
    const int prior = reloads;
    (void)[outer source];
    onSet = nil;
    if (made != 3 || nestedReloads || reloads != prior) return puts("reentrant layout during setup"), 1;
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    if (m && (!nestedReloads || reloads == prior)) return puts("lost a deferred reload"), 1;
    if (made != 3 || inner.view.dataSource != inner.lazySource || outer.view.dataSource != outer.lazySource)
        return puts("wrong nested sources"), 1;
    // A view that is on the screen already: the layout hears of it at once, and the app keeps the data source the view has.
    Screen *shown = [Screen new]; Layout *shownLayout = [Layout new];
    shown.view = [[Shown alloc] initWithFrame:screen.view.frame collectionViewLayout:shownLayout];
    __weak Screen *weakShown = shown; __block int asked = 0;
    shownLayout.ask = ^{ asked++; (void)[weakShown source]; };
    made = 0; inWindow = YES; Source *kept = [shown source]; inWindow = NO;
    if (made > 2 || (m && !asked)) return printf("in a window: %d data sources, asked %d times\n", made, asked), 1;
    if (shown.view.dataSource != kept || shown.lazySource != kept) return puts("in a window: the view has another data source than the app"), 1;
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    if ([shown.view numberOfItemsInSection:0] != 3) return puts("in a window: the items are missing"), 1;
    if (reloadSelector == sel_registerName("_invalidateLayoutIfNecessaryForReload")) {
        // A second, unrelated source must still invalidate synchronously. The
        // callback from a previous assignment should not survive a replacement.
        Layout *replacementLayout = [Layout new];
        UICollectionView *list = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:replacementLayout];
        Source *first = [Source new], *second = [Source new];
        __block int changes = 0;
        replacementLayout.ask = ^{ changes++; };
        list.dataSource = first;
        if (changes) return puts("first layout was synchronous"), 1;
        list.dataSource = second;
        if (!changes) return puts("ordinary replacement was deferred"), 1;
        int immediate = changes;
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
        if (changes != immediate) return puts("stale callback after replacement"), 1;
        list.dataSource = nil;
        list.dataSource = first;
        list.dataSource = nil;
        list.dataSource = first;
        immediate = changes;
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
        if (changes != immediate + 1) return puts("wrong callback count after rebinding"), 1;
    }
    puts("Lazy data source passed"); return 0;
} }
