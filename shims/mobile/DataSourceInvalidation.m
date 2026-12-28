// A collection view gets its first data source while its layout is asked to start over.
//
// -[UICollectionView setDataSource:] has the layout invalidate itself at once. A layout of the app's own can ask for the data source there, and
// an app that makes that one the first time it is asked for makes another, which is set and has the layout ask again, until the stack is
// used up (ChatGPT 1.2026.342, in the logs of issue 56). A view that had no data source and is in no window has nothing laid out yet, so
// that can wait until the data source is there; in a window only what the first request leads to waits. Only for layouts that have their own answer to invalidateLayoutWithContext:.
#import <UIKit/UIKit.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <pthread.h>
#include <string.h>

static void (*originalSet)(UICollectionView *, SEL, id);
static void (*originalInvalidate)(UICollectionView *, SEL);
static SEL invalidate;
static Class diffableImplementation;

@protocol EncoreSwiftDiffableSource
- (id)_diffableDataSourceImpl;
@end

static BOOL isDiffableHandoff(id<EncoreSwiftDiffableSource> source, id previous) {
    // iOS 16.2 first attaches the Objective-C implementation, then replaces it
    // with the Swift wrapper before the app can store its lazy data source.
    return diffableImplementation && previous != source && [previous isKindOfClass:diffableImplementation] &&
           [(id)source respondsToSelector:@selector(_diffableDataSourceImpl)] && [source _diffableDataSourceImpl] == previous;
}

// A setter may initialize a second collection. Keep one pending reload per
// active view, including reloads for an outer view during the nested setter.
typedef struct Setup {
    __unsafe_unretained UICollectionView *view;
    struct Setup *previous;
    BOOL waited;
    BOOL now;           // in a window: the first request is carried out, only those it leads to wait
} Setup;
static Setup *starting;                                        // main thread only
static Setup *setupFor(UICollectionView *view) {
    for (Setup *item = starting; item; item = item->previous)
        if (item->view == view) return item;
    return NULL;
}

static BOOL layoutIsTheApps(UICollectionView *view) {
    UICollectionViewLayout *layout = view.collectionViewLayout;
    if (!layout) return NO;
    // The class whose method would run: one of UIKit's, or the app's.
    static SEL s; if (!s) s = @selector(invalidateLayoutWithContext:);
    Method method = class_getInstanceMethod(object_getClass(layout), s);
    for (Class c = object_getClass(layout); c; c = class_getSuperclass(c)) {
        if (class_getInstanceMethod(class_getSuperclass(c), s) == method) continue;         // inherited
        const char *image = class_getImageName(c);
        return image && strncmp(image, "/System/", 8) && strncmp(image, "/usr/lib/", 9);
    }
    return NO;
}

static void invalidateForReload(UICollectionView *self, SEL s) {
    Setup *item = pthread_main_np() ? setupFor(self) : NULL;
    if (item && !item->now) { item->waited = YES; return; }
    if (item) item->now = NO;
    originalInvalidate(self, s);
}
static void setDataSource(UICollectionView *self, SEL s, id source) {
    if (!pthread_main_np() || !source || setupFor(self)) { originalSet(self, s, source); return; }
    id previous = self.dataSource;
    BOOL handoff = isDiffableHandoff(source, previous);
    if ((previous && !handoff) || !layoutIsTheApps(self)) { originalSet(self, s, source); return; }
    // A view in a window may be laid out before the next turn of the main queue, so there the layout still hears of it at once. If the app
    // makes another data source then (ChatGPT's voice mode on iOS 16.0, issue 5), the outer one is the one the app keeps: it is set again.
    // During the Swift handoff, even an on-screen layout must wait until the initializer returns.
    Setup item = {self, starting, NO, !handoff && self.window != nil};
    starting = &item;
    @try {
        originalSet(self, s, source);
        if (!handoff && item.waited && self.dataSource != source) originalSet(self, s, source);
    } @finally { starting = item.previous; }
    if (!item.waited) return;
    __weak UICollectionView *view = self;
    // The backing source and its wrapper can each queue an invalidation. Only
    // the one for the source that remains attached should run.
    BOOL diffableBinding = handoff || (diffableImplementation && [source isKindOfClass:diffableImplementation]);
    __weak id expectedSource = diffableBinding ? source : nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        UICollectionView *still = view;
        id currentSource = still.dataSource;
        if (currentSource && (!diffableBinding || currentSource == expectedSource)) originalInvalidate(still, invalidate);
    });
}

#ifndef ENCORE_DATASOURCE_TEST
__attribute__((constructor)) static void install(void) {
    Class view = objc_getClass("UICollectionView"); invalidate = sel_registerName("_invalidateLayoutForReload");
    Method set = class_getInstanceMethod(view, @selector(setDataSource:)), reload = class_getInstanceMethod(view, invalidate);
    if (!set || !reload) return;
    NSOperatingSystemVersion version = NSProcessInfo.processInfo.operatingSystemVersion;
    if (version.majorVersion == 16 && version.minorVersion == 2) diffableImplementation = objc_getClass("__UIDiffableDataSource");
    originalInvalidate = (void *)method_setImplementation(reload, (IMP)invalidateForReload);
    originalSet = (void *)method_setImplementation(set, (IMP)setDataSource);
}
#endif
