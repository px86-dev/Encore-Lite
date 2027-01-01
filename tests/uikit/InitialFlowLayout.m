#import "../../shims/older15/uikit/InitialFlowLayout15.h"

static int failures;
#define CHECK(condition) do { if (!(condition)) { printf("FAIL line %d: %s\n", __LINE__, #condition); failures++; } } while (0)

typedef NS_ENUM(NSInteger, FlowCase) {
    InsetChange, PlainResize, ExistingWidth, RefreshAfter, InheritedFrame, Fresh, Vertical,
    OtherParent, OtherSource, CustomFlow, CustomList, ExistingHeight, BoundsOnly, PinnedHeader,
    PinnedFooter, SelfSizing, Transformed, CaseCount
};

@interface CustomStripLayout : UICollectionViewFlowLayout @end
@implementation CustomStripLayout @end
@interface InheritedStripList : UICollectionView @end
@implementation InheritedStripList
- (void)layoutSubviews { [super layoutSubviews]; }
@end
@interface CustomStripList : UICollectionView @end
@implementation CustomStripList
- (void)setFrame:(CGRect)frame { [super setFrame:frame]; }
@end

static const CGRect target = {{4, 2}, {338, 44}};
static uintptr_t setterStart;
static NSUInteger measuredOffset;

@interface Strip : UIView <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>
@property(nonatomic) UICollectionView *list;
@property(nonatomic) Strip *other;
@property(nonatomic) FlowCase kind;
@property(nonatomic) BOOL pending, ready, setting;
@property(nonatomic) NSInteger early, calls, inside;
@end

@implementation Strip
- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section {
    return 4;
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    return [view dequeueReusableCellWithReuseIdentifier:@"test" forIndexPath:path];
}
- (CGSize)collectionView:(UICollectionView *)view layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)path {
    self.calls++;
    if (self.setting) self.inside++;
    if (!self.ready) {
        self.early++;
        if (self.setting && self.kind == InsetChange && !measuredOffset) {
            for (NSNumber *address in NSThread.callStackReturnAddresses) {
                uintptr_t delta = address.unsignedLongLongValue - setterStart;
                if (delta < 2048) measuredOffset = delta;
            }
        }
    }
    return CGSizeMake(self.ready ? 91 + 2 * path.item : 17, 30);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (!self.pending) return;
    self.pending = NO;
    self.setting = YES;
    if (self.kind == BoundsOnly) self.list.bounds = (CGRect){self.list.bounds.origin, target.size};
    else self.list.frame = target;
    self.setting = NO;
    self.ready = YES;
    if (self.kind == RefreshAfter) [self.list reloadData];
}
@end

typedef struct {
    NSInteger early, inside, calls;
    CGFloat width;
} Measurement;

static Measurement measure(FlowCase kind, BOOL fixed) {
    InitialFlowFrame *previous = initialFlowFrame;
    Strip *strip = [[Strip alloc] initWithFrame:CGRectMake(0, 0, 390, 60)];
    strip.kind = kind;
    strip.ready = kind == ExistingHeight;
    UICollectionViewFlowLayout *layout = kind == CustomFlow ? [CustomStripLayout new] : [UICollectionViewFlowLayout new];
    layout.scrollDirection = kind == Vertical ? UICollectionViewScrollDirectionVertical : UICollectionViewScrollDirectionHorizontal;
    layout.sectionHeadersPinToVisibleBounds = kind == PinnedHeader;
    layout.sectionFootersPinToVisibleBounds = kind == PinnedFooter;
    if (kind == SelfSizing) layout.estimatedItemSize = CGSizeMake(91, 30);
    Class listClass = kind == CustomList ? CustomStripList.class : UICollectionView.class;
    if (kind == InheritedFrame) listClass = InheritedStripList.class;
    CGRect initial = CGRectZero;
    if (kind == ExistingWidth) initial.size.width = 320;
    if (kind == ExistingHeight) initial.size = CGSizeMake(310, 40);
    UICollectionView *list = [[listClass alloc] initWithFrame:initial collectionViewLayout:layout];
    if (kind == Transformed) list.transform = CGAffineTransformMakeScale(0.9, 0.9);
    strip.list = list;
    [list registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"test"];
    if (kind == OtherSource) strip.other = [Strip new];
    list.dataSource = strip.other ?: strip;
    list.delegate = strip;
    UIView *parent = strip;
    if (kind == OtherParent) {
        parent = [[UIView alloc] initWithFrame:strip.bounds];
        [strip addSubview:parent];
    }
    [parent addSubview:list];
    if (kind != Fresh) {
        [list setNeedsLayout];
        [list layoutIfNeeded];
    }
    if (kind != PlainResize) list.contentInset = UIEdgeInsetsMake(2, 0, 0, 0);
    BOOL candidate = kind <= Fresh;
    if (candidate) CHECK(strip.calls == 0);
    CHECK(initialHorizontalFlow(list, layout, target.size) == (candidate || kind == BoundsOnly));
    if (kind == InsetChange) {
        CHECK(!initialHorizontalFlow(list, layout, CGSizeZero));
        CHECK(!initialHorizontalFlow(list, layout, CGSizeMake(-1, 44)));
        CHECK(!initialHorizontalFlow(list, layout, CGSizeMake(338, NAN)));
        CHECK(!initialHorizontalFlow(list, layout, CGSizeMake(INFINITY, 44)));
        CHECK(([layout shouldInvalidateLayoutForBoundsChange:(CGRect){list.bounds.origin, target.size}]));
    }
    strip.pending = YES;
    [strip setNeedsLayout];
    [strip layoutIfNeeded];
    [list layoutIfNeeded];
    CHECK(!strip.pending && !strip.setting && strip.ready);
    CHECK(initialFlowFrame == previous);
    CHECK(list.superview == parent);
    CHECK(list.delegate == strip && list.dataSource == (strip.other ?: strip));
    CHECK(list.collectionViewLayout == layout);
    CHECK([list numberOfItemsInSection:0] == 4);
    NSIndexPath *first = [NSIndexPath indexPathForItem:0 inSection:0];
    CGFloat width = [list layoutAttributesForItemAtIndexPath:first].size.width;
    Measurement result = {strip.early, strip.inside, strip.calls, width};
    if (candidate && fixed) {
        CHECK(!strip.early && !strip.inside && strip.calls >= 4);
        CHECK(CGRectEqualToRect(list.frame, target));
        CHECK(list.contentSize.width > list.bounds.size.width);
        for (NSInteger index = 0; index < 4; index++) {
            NSIndexPath *path = [NSIndexPath indexPathForItem:index inSection:0];
            CGSize size = [list layoutAttributesForItemAtIndexPath:path].size;
            CHECK(size.width == 91 + 2 * index && size.height == 30);
        }
        list.contentOffset = CGPointMake(30, list.contentOffset.y);
        [list layoutIfNeeded];
        CHECK(list.contentOffset.x == 30 && list.indexPathsForVisibleItems.count > 0);
        [list reloadData];
        [list layoutIfNeeded];
        CHECK([list layoutAttributesForItemAtIndexPath:first].size.width == 91);
        list.frame = CGRectMake(8, 3, 310, 48);
        [list layoutIfNeeded];
        CHECK([list layoutAttributesForItemAtIndexPath:first].size.width == 91);
        CHECK(!initialHorizontalFlow(list, layout, target.size));
    }
    return result;
}

static void (*nativeSetter)(UICollectionView *, SEL, CGRect);

static void nestedSetter(UICollectionView *list, SEL selector, CGRect frame) {
    originalCollectionFrame = nativeSetter;
    InitialFlowFrame *outer = initialFlowFrame;
    CHECK(outer && outer->view == list);
    measure(InsetChange, YES);
    CHECK(initialFlowFrame == outer && outer && !outer->deferred);
    [NSException raise:@"FixtureException" format:@"End nested setter"];
}

static void checkUnwinding(void) {
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:[UICollectionViewFlowLayout new]];
    nativeSetter = originalCollectionFrame;
    originalCollectionFrame = nestedSetter;
    @try {
        list.frame = target;
        CHECK(NO);
    } @catch (NSException *exception) {
        CHECK([exception.name isEqualToString:@"FixtureException"]);
    } @finally {
        originalCollectionFrame = nativeSetter;
    }
    CHECK(initialFlowFrame == NULL);
    measure(InsetChange, YES);
}

int main(void) {
    @autoreleasepool {
        setbuf(stdout, NULL);
        NSOperatingSystemVersion version = NSProcessInfo.processInfo.operatingSystemVersion;
        if (version.majorVersion != 15) return 77;
        Method setter = class_getInstanceMethod(UICollectionView.class, @selector(setFrame:));
        Method query = class_getInstanceMethod(UICollectionViewFlowLayout.class, @selector(shouldInvalidateLayoutForBoundsChange:));
        IMP frameBefore = method_getImplementation(setter), queryBefore = method_getImplementation(query);
        setterStart = (uintptr_t)frameBefore;
        IMP parentFrame = class_getMethodImplementation(UIScrollView.class, @selector(setFrame:));
        IMP parentQuery = class_getMethodImplementation(UICollectionViewLayout.class, @selector(shouldInvalidateLayoutForBoundsChange:));
        @try {
            installInitialFlowLayout((NSOperatingSystemVersion){16, 0, 0});
            CHECK(method_getImplementation(setter) == frameBefore && method_getImplementation(query) == queryBefore);
            Measurement baseline[CaseCount];
            for (FlowCase kind = InsetChange; kind < CaseCount; kind++)
                @autoreleasepool { baseline[kind] = measure(kind, NO); }
            printf("Baseline: UIKit setFrame:+%lu\n", (unsigned long)measuredOffset);
            CHECK(measuredOffset != 0);
            CHECK(baseline[InsetChange].early == 4 && baseline[InsetChange].inside == 4);
            CHECK(baseline[PlainResize].early == 4 && baseline[ExistingWidth].early == 4);
            CHECK(baseline[InheritedFrame].early == 4);
            CHECK(baseline[Fresh].early == 0);
            installInitialFlowLayout(version);
            installInitialFlowLayout(version);
            CHECK(method_getImplementation(setter) == (IMP)setCollectionFrame);
            CHECK(method_getImplementation(query) == (IMP)flowInvalidation);
            CHECK(class_getMethodImplementation(UIScrollView.class, @selector(setFrame:)) == parentFrame);
            CHECK(class_getMethodImplementation(UICollectionViewLayout.class, @selector(shouldInvalidateLayoutForBoundsChange:)) == parentQuery);
            for (FlowCase kind = InsetChange; kind < CaseCount; kind++) {
                @autoreleasepool {
                    Measurement before = baseline[kind], after = measure(kind, YES);
                    printf("case=%ld early=%ld->%ld inside=%ld->%ld calls=%ld->%ld width=%.0f->%.0f\n",
                           (long)kind, (long)before.early, (long)after.early, (long)before.inside, (long)after.inside,
                           (long)before.calls, (long)after.calls, before.width, after.width);
                    if (kind >= Fresh) {
                        CHECK(before.early == after.early && before.inside == after.inside);
                        CHECK(before.calls == after.calls && before.width == after.width);
                    }
                }
            }
            checkUnwinding();
        } @catch (NSException *exception) {
            printf("Exception: %s %s\n", exception.name.UTF8String, exception.reason.UTF8String);
            return 2;
        }
        printf("Initial flow layout: %d failures\n", failures);
        return failures != 0;
    }
}
