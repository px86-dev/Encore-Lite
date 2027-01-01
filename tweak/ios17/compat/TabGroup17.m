// UITabGroup (iOS 18), on top of our UITab (shims/missing/uikit/UIKitClasses.m).
#import <Foundation/Foundation.h>
#import <objc/message.h>

@protocol EncoreTabOwner17
- (id)tab;
@end

@protocol EncoreTabHost17
- (void)setSelectedTab:(id)tab;
- (id)selectedViewController;
@end

__attribute__((visibility("default")))
@interface UITabBarControllerSidebar : NSObject
@property (nonatomic, weak) id delegate;
@property (nonatomic, getter=isHidden) BOOL hidden;
@property (nonatomic) NSInteger preferredPlacement;
@property (nonatomic, copy) NSArray *navigationOverflowItems;
@end
@implementation UITabBarControllerSidebar
// The iOS 17 fallback presents destinations in the native tab bar.
- (BOOL)isAvailable { return NO; }
@end

__attribute__((visibility("default")))
@interface UITab : NSObject
@property (nonatomic, strong, readonly) NSString *identifier;
- (instancetype)initWithTitle:(NSString *)title image:(id)image identifier:(NSString *)identifier viewControllerProvider:(id)provider;
- (id)viewController;
@property (nonatomic, weak) UITab *encoreParent17;
@property (nonatomic, weak) id<EncoreTabHost17> tabBarController;
@property (nonatomic, getter=isHidden) BOOL hidden;
- (void)encoreRefreshTabs17;
- (NSArray<UITab *> *)encoreVisibleTabs17;
- (UITab *)encoreFind17:(NSString *)identifier;
@end

__attribute__((visibility("default")))
@interface UITabGroup : UITab
@property (nonatomic, copy) NSArray<UITab *> *children;
@property (nonatomic, strong) UITab *selectedChild;
@property (nonatomic, copy) NSString *defaultChildIdentifier;
@property (nonatomic) BOOL allowsReordering;
@property (nonatomic, copy) NSArray<NSString *> *displayOrderIdentifiers;
@property (nonatomic, strong) id managingNavigationController;
@property (nonatomic, copy) NSArray *sidebarActions;
@property (nonatomic) NSUInteger sidebarAppearance;
- (instancetype)initWithTitle:(NSString *)title
                        image:(id)image
                   identifier:(NSString *)identifier
                     children:(NSArray<UITab *> *)children
       viewControllerProvider:(id)viewControllerProvider;
- (NSArray<UITab *> *)displayOrder;
- (UITab *)tabForIdentifier:(NSString *)identifier;
@end

@implementation UITabGroup {
    NSArray<UITab *> *_children;
    UITab *_selectedChild;
}

- (instancetype)initWithTitle:(NSString *)title
                        image:(id)image
                   identifier:(NSString *)identifier
                     children:(NSArray<UITab *> *)children
       viewControllerProvider:(id)viewControllerProvider {
    if ((self = [super initWithTitle:title image:image identifier:identifier viewControllerProvider:viewControllerProvider])) {
        self.children = children;
        _displayOrderIdentifiers = @[];
        _sidebarActions = @[];
    }
    return self;
}

- (instancetype)initWithTitle:(NSString *)title
                        image:(id)image
                   identifier:(NSString *)identifier
       viewControllerProvider:(id)viewControllerProvider {
    return [self initWithTitle:title image:image identifier:identifier children:@[] viewControllerProvider:viewControllerProvider];
}

- (NSArray<UITab *> *)children {
    return _children ?: @[];
}

- (void)setTabBarController:(id<EncoreTabHost17>)controller {
    [super setTabBarController:controller];
    for (UITab *child in _children) child.tabBarController = controller;
}

- (void)setChildren:(NSArray<UITab *> *)children {
    NSMutableArray *valid = [NSMutableArray array];
    for (UITab *child in children) {
        if (![child isKindOfClass:UITab.class] || [valid containsObject:child]) continue;
        if (child.encoreParent17 != self && (child.encoreParent17 || child.tabBarController)) continue;
        UITab *ancestor = self;
        while (ancestor && ancestor != child) ancestor = ancestor.encoreParent17;
        if (!ancestor) [valid addObject:child];
    }
    for (UITab *old in _children) {
        if ([valid containsObject:old]) continue;
        old.encoreParent17 = nil;
        old.tabBarController = nil;
    }
    _children = [valid copy];
    if (_selectedChild && ![_children containsObject:_selectedChild]) _selectedChild = nil;
    for (UITab *child in _children) {
        child.encoreParent17 = self;
        child.tabBarController = self.tabBarController;
    }
    [self encoreRefreshTabs17];
}

- (void)encoreRememberChild17:(UITab *)child {
    if (child.encoreParent17 == self) _selectedChild = child;
}

- (UITab *)selectedChild {
    // A native tap can change the controller without calling setSelectedTab:.
    id current = self.tabBarController.selectedViewController;
    if ([current respondsToSelector:@selector(tab)]) {
        UITab *tab = [(id<EncoreTabOwner17>)current tab];
        while (tab && tab.encoreParent17 != self) tab = tab.encoreParent17;
        if (tab && !tab.hidden) _selectedChild = tab;
    }
    if (_selectedChild && !_selectedChild.hidden) return _selectedChild;
    UITab *first = nil;
    for (UITab *child in self.displayOrder) {
        if (child.hidden) continue;
        if ([child.identifier isEqualToString:_defaultChildIdentifier]) return child;
        if (!first) first = child;
    }
    return first;
}

- (void)setSelectedChild:(UITab *)child {
    if (child && (child.encoreParent17 != self || child.hidden)) return;
    _selectedChild = child;
    if (child) [self.tabBarController setSelectedTab:child];
}

- (void)setDisplayOrderIdentifiers:(NSArray<NSString *> *)identifiers {
    _displayOrderIdentifiers = [identifiers copy] ?: @[];
    [self encoreRefreshTabs17];
}

- (NSArray<UITab *> *)displayOrder {
    if (!_displayOrderIdentifiers.count) return self.children;
    NSMutableArray<UITab *> *ordered = [NSMutableArray array];
    for (NSString *identifier in _displayOrderIdentifiers) {
        for (UITab *child in self.children) {
            if (![child.identifier isEqualToString:identifier]) continue;
            if (![ordered containsObject:child]) [ordered addObject:child];
            break;
        }
    }
    for (UITab *tab in self.children)
        if (![ordered containsObject:tab]) [ordered addObject:tab];
    return ordered;
}

- (UITab *)tabForIdentifier:(NSString *)identifier {
    for (UITab *child in self.children) {
        UITab *found = [child encoreFind17:identifier];
        if (found) return found;
    }
    return nil;
}

- (UITab *)encoreFind17:(NSString *)identifier {
    return [super encoreFind17:identifier] ?: [self tabForIdentifier:identifier];
}

// A provider-backed group owns a destination. Without one, expose the
// children directly so switching destinations does not require a sidebar.
- (NSArray<UITab *> *)encoreVisibleTabs17 {
    if (self.hidden) return @[];
    if ([super viewController]) return @[self];
    NSMutableArray *tabs = [NSMutableArray array];
    for (UITab *child in self.displayOrder)
        [tabs addObjectsFromArray:child.encoreVisibleTabs17];
    return tabs;
}

- (id)viewController {
    return [super viewController] ?: self.selectedChild.viewController;
}
@end
