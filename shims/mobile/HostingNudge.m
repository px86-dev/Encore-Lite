// Make an invalidated SwiftUI graph actually update.
//
// An Observation change invalidates the attribute that read the value
// (Graph.c), but on iOS 16 nothing schedules the update cycle that re-runs
// the body: it happens only when some other change or layout pass comes along. An app that
// finishes loading and flips an @Observable flag then stays on its previous
// screen until the next unrelated event.
//
// iOS 16's hosting view evaluates the invalidated graph in layoutSubviews, so
// ask the hosting view of that graph for a layout pass, and only that one: an app
// has one for each cell of a list, and ChatGPT's menus lagged while every change
// laid all of them out five times. Calls are coalesced to one per run loop turn. The first
// update can be swallowed: ObservationRegistrar.swift asks again for a view that has still
// not read its model, and only for that. Without a graph to name, all views get three passes.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <string.h>

// A window can become visible before its scene is listed in connectedScenes.
// Track these weakly so a detached host never keeps its controller alive.
static NSHashTable<UIWindow *> *visibleWindows;
__attribute__((constructor)) static void observeWindows(void) {
    [NSNotificationCenter.defaultCenter addObserverForName:UIWindowDidBecomeVisibleNotification
        object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (![NSThread isMainThread] || ![note.object isKindOfClass:UIWindow.class]) return;
            if (!visibleWindows) visibleWindows = NSHashTable.weakObjectsHashTable;
            [visibleWindows addObject:note.object];
        }];
}

// The graphs (SwiftUI.ViewGraph) whose views a pass is for.
typedef struct { const void *graphs[32]; unsigned count; BOOL all; } Targets;

// SwiftUI's own hosting views, and those of a UIHostingConfiguration (UIHostingContentView).
static BOOL isHosting(UIView *view) {
    const char *name = object_getClassName(view);
    return strstr(name, "HostingView") || strstr(name, "UIHostingContentView");
}

// A hosting view holds its graph in a stored property. YES also for one that keeps it elsewhere.
static BOOL isTarget(UIView *view, const Targets *targets) {
    if (targets->all) return YES;
    static CFMutableDictionaryRef offsets;              // by class; 0: no such property
    if (!offsets) offsets = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    Class cls = object_getClass(view);
    const void *known;
    if (!CFDictionaryGetValueIfPresent(offsets, (__bridge const void *)cls, &known)) {
        Ivar graph = class_getInstanceVariable(cls, "viewGraph");
        known = (const void *)(graph ? ivar_getOffset(graph) : 0);
        CFDictionarySetValue(offsets, (__bridge const void *)cls, known);
    }
    if (!known) return YES;
    const void *graph = *(const void *const *)((const char *)(__bridge const void *)view + (uintptr_t)known);
    for (unsigned i = 0; i < targets->count; i++) if (targets->graphs[i] == graph) return YES;
    return NO;
}

static void markHostingViews(UIView *view, const Targets *targets, int depth) {
    if (depth > 128) return;
    if (isHosting(view) && isTarget(view, targets)) [view setNeedsLayout];
    for (UIView *child in view.subviews) markHostingViews(child, targets, depth + 1);
}

static BOOL isShown(UIView *view, const Targets *targets, int depth) {
    if (depth > 128) return NO;
    if (isHosting(view) && isTarget(view, targets)) return YES;
    for (UIView *child in view.subviews) if (isShown(child, targets, depth + 1)) return YES;
    return NO;
}

static NSSet<UIWindow *> *allWindows(void) {
    NSMutableSet<UIWindow *> *windows = [NSMutableSet set];
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:UIWindowScene.class])
            [windows addObjectsFromArray:((UIWindowScene *)scene).windows];
    }
    if (visibleWindows) [windows addObjectsFromArray:visibleWindows.allObjects];
    return windows;
}

static void nudge(const Targets *targets) {
    for (UIWindow *window in allWindows()) if (!window.isHidden) markHostingViews(window, targets, 0);
}

// Whether the view of a graph is in a window, where it could have answered.
BOOL encoreGraphIsShown(const void *graph) {
    const Targets one = {{graph}, 1, NO};
    for (UIWindow *window in allWindows()) if (!window.isHidden && isShown(window, &one, 0)) return YES;
    return NO;
}

// The graph bridge calls this on the main thread. Keep at most one pending
// traversal per delay, even if many readers change on successive run loops.
// A new change still gets a prompt pass while older retries are outstanding.
void encoreNudgeHostingViews(const void *graph) {
    enum { slots = 3 };
    static const int delays[slots] = {0, 80, 320};
    static Targets waiting[slots];
    static BOOL pending[slots];
    for (unsigned slot = 0; slot < (graph ? 1 : slots); slot++) {
        Targets *targets = &waiting[slot];
        BOOL known = NO;
        for (unsigned i = 0; i < targets->count; i++) known |= targets->graphs[i] == graph;
        if (!graph || (!known && targets->count == sizeof targets->graphs / sizeof *targets->graphs)) targets->all = YES;
        else if (!known) targets->graphs[targets->count++] = graph;
        if (pending[slot]) continue;
        pending[slot] = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delays[slot] * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            const Targets now = waiting[slot];
            waiting[slot] = (Targets){0};
            pending[slot] = NO;
            nudge(&now);
        });
    }
}
