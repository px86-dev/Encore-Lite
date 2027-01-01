// Included in UIKitClasses.m. Keep all selection changes on the iOS 17
// view-controller API, including changes made inside a provider or a batch.
@protocol EncoreGroupNavigation17
- (id)managingNavigationController;
- (void)encoreRememberChild17:(EncoreTab *)child;
@end

@interface EncoreTabState17 : NSObject
@property (nonatomic, copy) NSArray<EncoreTab *> *roots;
@property (nonatomic, strong) EncoreTab *requested;
@property (nonatomic, strong) id sidebar;
@property (nonatomic) NSUInteger depth;
@property (nonatomic) BOOL dirty, animated, applying;
@end
@implementation EncoreTabState17
@end

static EncoreTabState17 *encoreState17(UITabBarController *bar) {
    EncoreTabState17 *state = objc_getAssociatedObject(bar, &kTabs);
    if (!state) {
        state = [EncoreTabState17 new];
        objc_setAssociatedObject(bar, &kTabs, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

static EncoreTab *encoreRemember17(UIViewController *controller) {
    EncoreTab *tab = controller ? tabOfController(controller) : nil;
    for (EncoreTab *t = tab; t.encoreParent17; t = t.encoreParent17)
        [(id<EncoreGroupNavigation17>)t.encoreParent17 encoreRememberChild17:t];
    return tab;
}

static void encoreFlushTabs17(UITabBarController *bar, EncoreTabState17 *state) {
    if (state.depth || state.applying) return;
    state.applying = YES;
    @try {
        while (state.dirty || state.requested) {
            BOOL rebuild = state.dirty, animated = state.animated;
            state.dirty = state.animated = NO;
            UIViewController *previous = bar.selectedViewController;
            UIViewController *fallback = nil;
            if (rebuild) {
                NSMutableArray *controllers = [NSMutableArray array];
                for (EncoreTab *root in state.roots) {
                    for (EncoreTab *tab in root.encoreVisibleTabs17) {
                        UIViewController *vc = tab.viewController;
                        if (vc && [controllers indexOfObjectIdenticalTo:vc] == NSNotFound)
                            [controllers addObject:vc];
                    }
                }
                // Resolve the default before UIKit automatically selects index 0.
                if (!previous || [controllers indexOfObjectIdenticalTo:previous] == NSNotFound) {
                    for (EncoreTab *root in state.roots) {
                        if (root.hidden) continue;
                        fallback = root.viewController;
                        if (fallback && [controllers indexOfObjectIdenticalTo:fallback] != NSNotFound) break;
                    }
                }
                if (![controllers isEqualToArray:bar.viewControllers])
                    [bar setViewControllers:controllers animated:animated];
            }
            EncoreTab *target = state.requested;
            state.requested = nil;
            NSArray *available = bar.viewControllers;
            UIViewController *next = nil;
            if (target.tabBarController == bar && target.hasVisiblePlacement)
                next = target.viewController;
            if (!next || [available indexOfObjectIdenticalTo:next] == NSNotFound)
                next = previous;
            if (!next || [available indexOfObjectIdenticalTo:next] == NSNotFound)
                next = fallback;
            if (next && [available indexOfObjectIdenticalTo:next] != NSNotFound &&
                next != bar.selectedViewController)
                bar.selectedViewController = next;
            encoreRemember17(bar.selectedViewController);
        }
    } @finally { state.applying = NO; }
}

static void encoreUpdateTabs17(UITabBarController *bar, BOOL animated) {
    EncoreTabState17 *state = encoreState17(bar);
    state.dirty = YES;
    state.animated |= animated;
    encoreFlushTabs17(bar, state);
}

static void encoreInstallTabs17(void) {
    Class cls = UITabBarController.class;
    provide(cls, "tabs", ^NSArray *(UITabBarController *bar) {
        return encoreState17(bar).roots ?: @[];
    }, "@@:");
    void (^set)(UITabBarController *, NSArray *, BOOL) = ^(UITabBarController *bar, NSArray *tabs, BOOL animated) {
        EncoreTabState17 *state = encoreState17(bar);
        NSMutableArray *roots = [NSMutableArray array];
        for (EncoreTab *tab in tabs) {
            if (![tab isKindOfClass:EncoreTab.class] || tab.encoreParent17 ||
                (tab.tabBarController && tab.tabBarController != bar) || [roots containsObject:tab]) continue;
            [roots addObject:tab];
        }
        for (EncoreTab *old in state.roots)
            if (![roots containsObject:old]) old.tabBarController = nil;
        state.roots = roots;
        for (EncoreTab *root in roots) root.tabBarController = bar;
        encoreUpdateTabs17(bar, animated);
    };
    provide(cls, "setTabs:", ^(UITabBarController *bar, NSArray *tabs) { set(bar, tabs, NO); }, "v@:@");
    provide(cls, "setTabs:animated:", set, "v@:@B");
    provide(cls, "selectedTab", ^id(UITabBarController *bar) {
        return encoreState17(bar).requested ?: encoreRemember17(bar.selectedViewController);
    }, "@@:");
    provide(cls, "setSelectedTab:", ^(UITabBarController *bar, EncoreTab *tab) {
        if (![tab isKindOfClass:EncoreTab.class] || tab.tabBarController != bar || !tab.hasVisiblePlacement) return;
        EncoreTabState17 *state = encoreState17(bar);
        state.requested = tab;
        encoreFlushTabs17(bar, state);
    }, "v@:@");
    provide(cls, "tabForIdentifier:", ^id(UITabBarController *bar, NSString *identifier) {
        for (EncoreTab *root in encoreState17(bar).roots) {
            EncoreTab *found = [root encoreFind17:identifier];
            if (found) return found;
        }
        return nil;
    }, "@@:@");
    provide(cls, "performBatchUpdates:", ^(UITabBarController *bar, void (^updates)(void)) {
        EncoreTabState17 *state = encoreState17(bar);
        state.depth++;
        @try { if (updates) updates(); }
        @finally {
            state.depth--;
            encoreFlushTabs17(bar, state);
        }
    }, "v@:@?");
    provide(cls, "sidebar", ^id(UITabBarController *bar) {
        EncoreTabState17 *state = encoreState17(bar);
        if (!state.sidebar) state.sidebar = [NSClassFromString(@"UITabBarControllerSidebar") new];
        return state.sidebar;
    }, "@@:");
    provide(UIViewController.class, "tab", ^id(UIViewController *vc) { return tabOfController(vc); }, "@@:");
}
