// The view of a UIHostingConfiguration tells Auto Layout its size once. When its SwiftUI content grows or shrinks later,
// iOS 17 has Auto Layout ask again; iOS 16 does that only inside the cells of a list. In a view of the app's own it keeps
// the first answer: Duolingo's Start button is measured while it is still empty, and stays 0 points wide (issue 336).
//
// So: whenever such a view has laid itself out, compare its size with the last answer Auto Layout got. Once more a moment
// later: a content that measures the view around it (as that button does) only knows its size after the whole pass.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <string.h>

@interface EncoreContentAnswer : NSObject {
@public
    CGSize size;
    BOOL asking, waiting;
    CFTimeInterval since;
    int changes;
}
@end
@implementation EncoreContentAnswer
@end

static char answerKey, wrappedKey;
enum { kChangesPerSecond = 20 };                        // a content that depends on its own width must not go on for ever

static BOOL encoreInCell(UIView *view) {
    UIView *parent = view.superview;
    return [parent isKindOfClass:UICollectionViewCell.class] || [parent isKindOfClass:UITableViewCell.class];
}

static void encoreCompareSize(UIView *view) {
    EncoreContentAnswer *answer = objc_getAssociatedObject(view, &answerKey);
    if (!answer || view.translatesAutoresizingMaskIntoConstraints || encoreInCell(view)) return;
    const CGSize old = answer->size;
    answer->asking = YES;
    const CGSize now = view.intrinsicContentSize;
    answer->asking = NO;
    if (fabs(now.width - old.width) < 0.5 && fabs(now.height - old.height) < 0.5) return;
    const CFTimeInterval time = CACurrentMediaTime();
    if (time - answer->since > 1) { answer->since = time; answer->changes = 0; }
    if (answer->changes++ >= kChangesPerSecond) return;
    answer->size = now;
    [view invalidateIntrinsicContentSize];
}

static void encoreCompareLater(UIView *view) {
    EncoreContentAnswer *answer = objc_getAssociatedObject(view, &answerKey);
    if (!answer || answer->waiting) return;
    answer->waiting = YES;
    __weak UIView *later = view;
    dispatch_async(dispatch_get_main_queue(), ^{ if (later.window) encoreCompareSize(later); });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        answer->waiting = NO;
        if (later.window) encoreCompareSize(later);
    });
}

static void encoreWrapClass(Class cls) {
    if (objc_getAssociatedObject(cls, &wrappedKey)) return;
    objc_setAssociatedObject(cls, &wrappedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    const SEL ask = @selector(intrinsicContentSize), layout = @selector(layoutSubviews);
    Method askMethod = class_getInstanceMethod(cls, ask), layoutMethod = class_getInstanceMethod(cls, layout);
    CGSize (*oldAsk)(UIView *, SEL) = (void *)method_getImplementation(askMethod);
    void (*oldLayout)(UIView *, SEL) = (void *)method_getImplementation(layoutMethod);
    class_replaceMethod(cls, ask, imp_implementationWithBlock(^CGSize(UIView *view) {
        const CGSize size = oldAsk(view, ask);
        if (!NSThread.isMainThread) return size;
        EncoreContentAnswer *answer = objc_getAssociatedObject(view, &answerKey);
        if (!answer) {
            answer = [EncoreContentAnswer new];
            objc_setAssociatedObject(view, &answerKey, answer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!answer->asking) answer->size = size;
        return size;
    }), method_getTypeEncoding(askMethod));
    class_replaceMethod(cls, layout, imp_implementationWithBlock(^(UIView *view) {
        oldLayout(view, layout);
        if (!NSThread.isMainThread) return;
        encoreCompareSize(view);
        encoreCompareLater(view);
    }), method_getTypeEncoding(layoutMethod));
}

__attribute__((constructor)) static void encoreInstallContentSize(void) {
#ifndef ENCORE_TEST
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion != 16) return;
#endif
    static BOOL done; if (done) return; done = YES;
    // Only a view that takes part in Auto Layout matters, and that is what this says about it.
    const SEL selector = @selector(setTranslatesAutoresizingMaskIntoConstraints:);
    Method method = class_getInstanceMethod(UIView.class, selector);
    void (*old)(UIView *, SEL, BOOL) = (void *)method_getImplementation(method);
    method_setImplementation(method, imp_implementationWithBlock(^(UIView *view, BOOL translates) {
        if (!translates && strstr(object_getClassName(view), "UIHostingContentView")) encoreWrapClass(object_getClass(view));
        old(view, selector, translates);
    }));
}
