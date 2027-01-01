// A compositional layout tells the app which items are visible (visibleItemsInvalidationHandler) after each pass over the cells. An app that asks for a
// new layout there gets it in the next pass on iOS 16. iOS 15 makes the next pass at once, inside of the one that has just told, and that one tells
// again: when an answer of Gemini came in, 100 passes deep UIKit gave up with an exception (issue 220). Here such a request waits for the next turn.
// Not every handler comes through the setter: Gemini's was called by the pass directly, on 15.1. So UIKit's own
// two methods that call handlers count as telling too.
#import <objc/runtime.h>

typedef void (^VisibleItemsHandler)(NSArray<id<NSCollectionLayoutVisibleItem>> *, CGPoint, id<NSCollectionLayoutEnvironment>);
static void (*originalSetHandler)(NSCollectionLayoutSection *, SEL, VisibleItemsHandler);
static void (*originalInvalidateLayout)(UICollectionViewLayout *, SEL, UICollectionViewLayoutInvalidationContext *);
static void (*originalPassEnded)(UICollectionViewLayout *, SEL, CGPoint);
static void (*originalTell)(UICollectionViewLayout *, SEL, CGRect);
static int telling;                                            // main thread only

static void passEnded(UICollectionViewLayout *self, SEL command, CGPoint offset) {
    if (!NSThread.isMainThread) { originalPassEnded(self, command, offset); return; }
    telling++;
    @try { originalPassEnded(self, command, offset); } @finally { telling--; }
}
static void tell(UICollectionViewLayout *self, SEL command, CGRect bounds) {
    if (!NSThread.isMainThread) { originalTell(self, command, bounds); return; }
    telling++;
    @try { originalTell(self, command, bounds); } @finally { telling--; }
}

static void setHandler(NSCollectionLayoutSection *self, SEL command, VisibleItemsHandler handler) {
    originalSetHandler(self, command, !handler ? nil : ^(NSArray<id<NSCollectionLayoutVisibleItem>> *items, CGPoint offset, id<NSCollectionLayoutEnvironment> environment) {
        if (!NSThread.isMainThread) { handler(items, offset, environment); return; }
        telling++;
        @try { handler(items, offset, environment); } @finally { telling--; }
    });
}

static void invalidateLayoutLater(UICollectionViewLayout *self, SEL command, UICollectionViewLayoutInvalidationContext *context) {
    if (!NSThread.isMainThread || !telling) { originalInvalidateLayout(self, command, context); return; }
    __weak UICollectionViewLayout *layout = self;
    dispatch_async(dispatch_get_main_queue(), ^{ UICollectionViewLayout *still = layout; if (still) originalInvalidateLayout(still, command, context); });
}

static void installVisibleItems(void) {
    if (originalInvalidateLayout) return;                       // Methods15.m installs again when UIKit comes later: ours would call itself
    Class layout = objc_getClass("UICollectionViewCompositionalLayout");
    Method set = class_getInstanceMethod(objc_getClass("NSCollectionLayoutSection"), @selector(setVisibleItemsInvalidationHandler:));
    Method invalidate = class_getInstanceMethod(layout, @selector(invalidateLayoutWithContext:));
    if (!set || !invalidate || invalidate == class_getInstanceMethod(UICollectionViewLayout.class, @selector(invalidateLayoutWithContext:))) return;
    originalInvalidateLayout = (void *)method_setImplementation(invalidate, (IMP)invalidateLayoutLater);
    originalSetHandler = (void *)method_setImplementation(set, (IMP)setHandler);
    SEL ended = NSSelectorFromString(@"_didPerformUpdateVisibleCellsPassWithLayoutOffset:");
    Method pass = class_getInstanceMethod(layout, ended);
    if (pass && pass != class_getInstanceMethod(UICollectionViewLayout.class, ended)) originalPassEnded = (void *)method_setImplementation(pass, (IMP)passEnded);
    Method tells = class_getInstanceMethod(layout, NSSelectorFromString(@"_invokeVisibleItemsInvalidationHandlerIfNeededForVisibleBounds:"));
    if (tells) originalTell = (void *)method_setImplementation(tells, (IMP)tell);
}
