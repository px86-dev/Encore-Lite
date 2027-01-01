#pragma once
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <math.h>
#include <pthread.h>

typedef struct {
    __unsafe_unretained UICollectionView *view;
    CGSize size;
    __strong UICollectionViewFlowLayout *deferred;
} InitialFlowFrame;

static InitialFlowFrame *initialFlowFrame;
static void (*originalCollectionFrame)(UICollectionView *, SEL, CGRect);
static BOOL (*originalFlowInvalidation)(UICollectionViewFlowLayout *, SEL, CGRect);

static BOOL initialHorizontalFlow(UICollectionView *view, UICollectionViewFlowLayout *layout, CGSize size) {
    if (size.width <= 0 || size.height <= 0 || !isfinite(size.width) || !isfinite(size.height) ||
        object_getClass(layout) != UICollectionViewFlowLayout.class || layout.collectionView != view ||
        layout.scrollDirection != UICollectionViewScrollDirectionHorizontal ||
        view.bounds.size.height != 0 || !CGAffineTransformIsIdentity(view.transform) ||
        !CGSizeEqualToSize(layout.estimatedItemSize, CGSizeZero) ||
        layout.sectionHeadersPinToVisibleBounds || layout.sectionFootersPinToVisibleBounds) return NO;
    SEL setter = @selector(setFrame:);
    if (class_getInstanceMethod(object_getClass(view), setter) != class_getInstanceMethod(UICollectionView.class, setter))
        return NO;
    UIView *owner = view.superview;
    return owner && view.delegate == (id)owner && view.dataSource == (id)owner &&
        class_getInstanceMethod(object_getClass(owner), @selector(collectionView:layout:sizeForItemAtIndexPath:));
}

static BOOL flowInvalidation(UICollectionViewFlowLayout *layout, SEL selector, CGRect bounds) {
    BOOL needed = originalFlowInvalidation(layout, selector, bounds);
    if (!needed || !pthread_main_np()) return needed;
    InitialFlowFrame *frame = initialFlowFrame;
    if (!frame || frame->deferred || !CGSizeEqualToSize(bounds.size, frame->size) ||
        !initialHorizontalFlow(frame->view, layout, frame->size)) return needed;
    frame->deferred = layout;
    return NO;
}

static void setCollectionFrame(UICollectionView *view, SEL selector, CGRect frame) {
    if (!pthread_main_np()) {
        originalCollectionFrame(view, selector, frame);
        return;
    }
    InitialFlowFrame current = {view, frame.size, nil};
    InitialFlowFrame *previous = initialFlowFrame;
    initialFlowFrame = &current;
    @try {
        originalCollectionFrame(view, selector, frame);
    } @finally {
        initialFlowFrame = previous;
    }
    if (current.deferred && view.collectionViewLayout == current.deferred) [current.deferred invalidateLayout];
}

static void installInitialFlowLayout(NSOperatingSystemVersion version) {
    if (version.majorVersion != 15) return;          // measured on 15.7.1 and 15.8.8, which do the same
    Class view = objc_getClass("UICollectionView"), flow = objc_getClass("UICollectionViewFlowLayout");
    SEL frame = @selector(setFrame:), change = @selector(shouldInvalidateLayoutForBoundsChange:);
    Method setter = class_getInstanceMethod(view, frame), query = class_getInstanceMethod(flow, change);
    if (!setter || !query || setter == class_getInstanceMethod(class_getSuperclass(view), frame) ||
        query == class_getInstanceMethod(class_getSuperclass(flow), change)) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        originalFlowInvalidation = (void *)method_setImplementation(query, (IMP)flowInvalidation);
        originalCollectionFrame = (void *)method_setImplementation(setter, (IMP)setCollectionFrame);
    });
}
