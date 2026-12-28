// Run on an Apple UIKit target with ARC.
#define ENCORE_DATASOURCE_TEST
#import "../../shims/mobile/DataSourceInvalidation.m"
#include <assert.h>

@interface MockDiffableImplementation : NSObject @end
@implementation MockDiffableImplementation @end

@interface MockSwiftSource : NSObject
@property (nonatomic, strong) id implementation;
@end
@implementation MockSwiftSource
- (id)_diffableDataSourceImpl { return self.implementation; }
@end

@interface MockLayout : NSObject @end
@implementation MockLayout
- (void)invalidateLayoutWithContext:(id)context { (void)context; }
@end

@interface MockCollection : NSObject
@property (nonatomic, strong) id dataSource;
@property (nonatomic, strong) id collectionViewLayout;
@property (nonatomic, strong) id window;
@property (nonatomic) NSUInteger invalidations;
@end
@implementation MockCollection @end

static void fakeInvalidate(UICollectionView *view, SEL selector) {
    (void)selector;
    ((MockCollection *)(id)view).invalidations++;
}

static void fakeSet(UICollectionView *view, SEL selector, id source) {
    (void)selector;
    ((MockCollection *)(id)view).dataSource = source;
    invalidateForReload(view, invalidate);
}

static void drainMainQueue(void) {
    __block BOOL drained = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:1];
    while (!drained && deadline.timeIntervalSinceNow > 0) {
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:deadline];
    }
    assert(drained);
}

int main(void) {
    @autoreleasepool {
        originalSet = fakeSet;
        originalInvalidate = fakeInvalidate;
        invalidate = sel_registerName("_invalidateLayoutForReload");
        diffableImplementation = MockDiffableImplementation.class;
        SEL setter = @selector(setDataSource:);
        MockCollection *view = [MockCollection new];
        view.collectionViewLayout = [MockLayout new];
        view.window = [NSObject new];
        id backing = [MockDiffableImplementation new];
        MockSwiftSource *wrapper = [MockSwiftSource new];
        wrapper.implementation = backing;

        // A normal first assignment in a window still delivers its first invalidation inline.
        setDataSource((UICollectionView *)(id)view, setter, backing);
        assert(view.dataSource == backing && view.invalidations == 1);

        // Installing the wrapper must finish before its custom layout is called again.
        setDataSource((UICollectionView *)(id)view, setter, wrapper);
        assert(view.dataSource == wrapper && view.invalidations == 1);
        drainMainQueue();
        assert(view.dataSource == wrapper && view.invalidations == 2);

        // A wrapper for a different backing source must preserve the ordinary setter behavior.
        view.dataSource = [MockDiffableImplementation new];
        setDataSource((UICollectionView *)(id)view, setter, wrapper);
        assert(view.dataSource == wrapper && view.invalidations == 3);
        setDataSource((UICollectionView *)(id)view, setter, nil);
        assert(!view.dataSource && view.invalidations == 4);

        view.dataSource = backing;
        setDataSource((UICollectionView *)(id)view, setter, wrapper);
        setDataSource((UICollectionView *)(id)view, setter, [MockSwiftSource new]);
        assert(view.invalidations == 5);
        drainMainQueue();
        assert(view.invalidations == 5);

        // An off-screen view defers both assignments, but the stale backing callback is dropped.
        MockCollection *offscreen = [MockCollection new];
        offscreen.collectionViewLayout = [MockLayout new];
        setDataSource((UICollectionView *)(id)offscreen, setter, backing);
        setDataSource((UICollectionView *)(id)offscreen, setter, wrapper);
        assert(offscreen.dataSource == wrapper && offscreen.invalidations == 0);
        drainMainQueue();
        assert(offscreen.dataSource == wrapper && offscreen.invalidations == 1);
    }
    return 0;
}
