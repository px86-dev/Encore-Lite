// Methods that iOS 16 added and apps send, for iOS 15. Where nothing here answers, AppSelectorGaps.m answers zero; these are the ones
// where zero would leave an await waiting, hand back an object that is not there, or lose something the user sees.
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <UserNotifications/UserNotifications.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "AttachmentViews15.h"
#import "HapticPattern15.h"
#include <dlfcn.h>
#include <pthread.h>
#import "InitialFlowLayout15.h"
#import "VisibleItems15.h"
#import "InputReload15.h"

static void add(const char *className, const char *selector, id block, const char *types, BOOL onClass) {
    Class cls = objc_getClass(className);
    if (!cls) return;
    if (onClass) cls = object_getClass(cls);
    SEL sel = sel_registerName(selector);
    // What the system or the app has stays. A method without an image is one of ours (shims/mobile/UIKitSelectors.m): it only remembers.
    Method there = class_getInstanceMethod(cls, sel); Dl_info info;
    if (there && dladdr((const void *)method_getImplementation(there), &info)) return;
    IMP imp = imp_implementationWithBlock(block);
    if (there) { method_setImplementation(there, imp); return; }
    if (!class_addMethod(cls, sel, imp, types)) imp_removeBlock(imp);
}

// A property that is only remembered: the app reads back what it wrote.
static void remember(const char *className, const char *getter, const char *setter, BOOL copied) {
    const void *key = sel_registerName(getter);
    add(className, getter, ^id(id self) { return objc_getAssociatedObject(self, key); }, "@@:", NO);
    add(className, setter, ^(id self, id value) { objc_setAssociatedObject(self, key, value, copied ? OBJC_ASSOCIATION_COPY_NONATOMIC : OBJC_ASSOCIATION_RETAIN_NONATOMIC); }, "v@:@", NO);
}
static void rememberNumber(const char *className, const char *getter, const char *setter) {
    const void *key = sel_registerName(getter);
    add(className, getter, ^NSInteger(id self) { return [objc_getAssociatedObject(self, key) integerValue]; }, "q@:", NO);
    add(className, setter, ^(id self, NSInteger value) { objc_setAssociatedObject(self, key, @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }, "v@:q", NO);
}

// ---- turning the screen ----------------------------------------------------------------------------------------------------------
static UIInterfaceOrientation firstOf(UIInterfaceOrientationMask mask, UIInterfaceOrientation now) {
    if (mask & (1UL << now)) return now;
    if (mask & UIInterfaceOrientationMaskPortrait) return UIInterfaceOrientationPortrait;
    if (mask & UIInterfaceOrientationMaskLandscapeRight) return UIInterfaceOrientationLandscapeRight;
    if (mask & UIInterfaceOrientationMaskLandscapeLeft) return UIInterfaceOrientationLandscapeLeft;
    return UIInterfaceOrientationPortraitUpsideDown;
}
@interface UIWindowSceneGeometry (Encore)
+ (instancetype)encoreOf:(UIWindowScene *)scene;
@end
static void installOrientation(void) {
    add("UIViewController", "setNeedsUpdateOfSupportedInterfaceOrientations", ^(UIViewController *self) {
        dispatch_async(dispatch_get_main_queue(), ^{
            UIWindowScene *scene = self.viewIfLoaded.window.windowScene;
            UIInterfaceOrientationMask mask = self.supportedInterfaceOrientations; UIInterfaceOrientation now = scene.interfaceOrientation;
            if (scene && mask && !(mask & (1UL << now))) [UIDevice.currentDevice setValue:@(firstOf(mask, now)) forKey:@"orientation"];
            [UIViewController attemptRotationToDeviceOrientation];
        });
    }, "v@:", NO);
    add("UIViewController", "setNeedsUpdateOfPrefersInterfaceOrientationLocked", ^(id self) {}, "v@:", NO);
    add("UIWindowScene", "requestGeometryUpdateWithPreferences:errorHandler:", ^(UIWindowScene *self, id preferences, void (^failed)(NSError *)) {
        if (![preferences respondsToSelector:@selector(interfaceOrientations)]) return;
        UIInterfaceOrientationMask mask = [(UIWindowSceneGeometryPreferencesIOS *)preferences interfaceOrientations];
        if (!mask) return;
        [UIDevice.currentDevice setValue:@(firstOf(mask, self.interfaceOrientation)) forKey:@"orientation"];
        [UIViewController attemptRotationToDeviceOrientation];
    }, "v@:@@?", NO);
    add("UIWindowScene", "effectiveGeometry", ^id(UIWindowScene *self) { return [UIWindowSceneGeometry encoreOf:self]; }, "@@:", NO);
}

// ---- bars ------------------------------------------------------------------------------------------------------------------------
static void installBars(void) {
    // A bar button cannot be hidden on iOS 15. One without a picture, a title or a view shows nothing and takes no touch.
    static const char hiddenKey = 0, keptKey = 0;
    add("UIBarButtonItem", "isHidden", ^BOOL(id self) { return [objc_getAssociatedObject(self, &hiddenKey) boolValue]; }, "B@:", NO);
    add("UIBarButtonItem", "setHidden:", ^(UIBarButtonItem *self, BOOL hidden) {
        if ([objc_getAssociatedObject(self, &hiddenKey) boolValue] == hidden) return;
        objc_setAssociatedObject(self, &hiddenKey, @(hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (hidden) {
            NSMutableDictionary *kept = [NSMutableDictionary dictionary];
            kept[@"image"] = self.image; kept[@"title"] = self.title; kept[@"enabled"] = @(self.enabled); kept[@"tint"] = self.tintColor;
            objc_setAssociatedObject(self, &keptKey, kept, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (self.customView) { self.customView.hidden = YES; return; }
            if (self.image) self.image = [UIImage new];
            if (self.title) self.title = @"";
            self.tintColor = UIColor.clearColor; self.enabled = NO;
        } else {
            NSDictionary *kept = objc_getAssociatedObject(self, &keptKey);
            if (self.customView) { self.customView.hidden = NO; return; }
            // What the app gave it in the meantime stays.
            if (kept[@"image"] && self.image.size.width == 0) self.image = kept[@"image"];
            if (kept[@"title"] && !self.title.length) self.title = kept[@"title"];
            self.tintColor = kept[@"tint"]; self.enabled = [kept[@"enabled"] boolValue];
        }
    }, "v@:B", NO);
    rememberNumber("UIBarButtonItem", "preferredMenuElementOrder", "setPreferredMenuElementOrder:");
    remember("UIBarButtonItem", "menuRepresentation", "setMenuRepresentation:", NO);

    add("UIBarButtonItemGroup", "fixedGroupWithRepresentativeItem:items:", ^id(Class self, UIBarButtonItem *item, NSArray *items) {
        return [[UIBarButtonItemGroup alloc] initWithBarButtonItems:items ?: @[] representativeItem:item];
    }, "@@:@@", YES);
    add("UIBarButtonItemGroup", "movableGroupWithCustomizationIdentifier:representativeItem:items:", ^id(Class self, NSString *name, UIBarButtonItem *item, NSArray *items) {
        return [[UIBarButtonItemGroup alloc] initWithBarButtonItems:items ?: @[] representativeItem:item];
    }, "@@:@@@", YES);
    add("UIBarButtonItemGroup", "optionalGroupWithCustomizationIdentifier:inDefaultCustomization:representativeItem:items:", ^id(Class self, NSString *name, BOOL shown, UIBarButtonItem *item, NSArray *items) {
        return [[UIBarButtonItemGroup alloc] initWithBarButtonItems:items ?: @[] representativeItem:item];
    }, "@@:@B@@", YES);
    add("UIBarButtonItem", "creatingFixedGroup", ^id(UIBarButtonItem *self) { return [[UIBarButtonItemGroup alloc] initWithBarButtonItems:@[self] representativeItem:nil]; }, "@@:", NO);
    add("UIBarButtonItem", "creatingMovableGroupWithCustomizationIdentifier:", ^id(UIBarButtonItem *self, id name) { return [[UIBarButtonItemGroup alloc] initWithBarButtonItems:@[self] representativeItem:nil]; }, "@@:@", NO);
    add("UIBarButtonItem", "creatingOptionalGroupWithCustomizationIdentifier:inDefaultCustomization:", ^id(UIBarButtonItem *self, id name, BOOL shown) { return [[UIBarButtonItemGroup alloc] initWithBarButtonItems:@[self] representativeItem:nil]; }, "@@:@B", NO);

    // Groups of buttons go where the single buttons are.
    NSArray *(^items)(NSArray *) = ^NSArray *(NSArray *groups) {
        NSMutableArray *all = [NSMutableArray array];
        for (UIBarButtonItemGroup *group in groups) [all addObjectsFromArray:group.barButtonItems ?: @[]];
        return all;
    };
    static const char leadingKey = 0, trailingKey = 0, centerKey = 0, pinnedKey = 0;
    add("UINavigationItem", "leadingItemGroups", ^id(id self) { return objc_getAssociatedObject(self, &leadingKey) ?: @[]; }, "@@:", NO);
    add("UINavigationItem", "setLeadingItemGroups:", ^(UINavigationItem *self, NSArray *groups) {
        objc_setAssociatedObject(self, &leadingKey, groups, OBJC_ASSOCIATION_COPY_NONATOMIC); self.leftBarButtonItems = items(groups);
    }, "v@:@", NO);
    void (^trailing)(UINavigationItem *) = ^(UINavigationItem *item) {        // from the outside in, as single items are
        NSMutableArray *groups = [NSMutableArray array];
        [groups addObjectsFromArray:objc_getAssociatedObject(item, &centerKey) ?: @[]];
        [groups addObjectsFromArray:objc_getAssociatedObject(item, &trailingKey) ?: @[]];
        id pinned = objc_getAssociatedObject(item, &pinnedKey); if (pinned) [groups addObject:pinned];
        item.rightBarButtonItems = items(groups).reverseObjectEnumerator.allObjects;
    };
    add("UINavigationItem", "trailingItemGroups", ^id(id self) { return objc_getAssociatedObject(self, &trailingKey) ?: @[]; }, "@@:", NO);
    add("UINavigationItem", "setTrailingItemGroups:", ^(UINavigationItem *self, NSArray *groups) { objc_setAssociatedObject(self, &trailingKey, groups, OBJC_ASSOCIATION_COPY_NONATOMIC); trailing(self); }, "v@:@", NO);
    add("UINavigationItem", "centerItemGroups", ^id(id self) { return objc_getAssociatedObject(self, &centerKey) ?: @[]; }, "@@:", NO);
    add("UINavigationItem", "setCenterItemGroups:", ^(UINavigationItem *self, NSArray *groups) { objc_setAssociatedObject(self, &centerKey, groups, OBJC_ASSOCIATION_COPY_NONATOMIC); trailing(self); }, "v@:@", NO);
    add("UINavigationItem", "pinnedTrailingGroup", ^id(id self) { return objc_getAssociatedObject(self, &pinnedKey); }, "@@:", NO);
    add("UINavigationItem", "setPinnedTrailingGroup:", ^(UINavigationItem *self, id group) { objc_setAssociatedObject(self, &pinnedKey, group, OBJC_ASSOCIATION_RETAIN_NONATOMIC); trailing(self); }, "v@:@", NO);
    rememberNumber("UINavigationItem", "style", "setStyle:");
    rememberNumber("UINavigationItem", "preferredSearchBarPlacement", "setPreferredSearchBarPlacement:");
    remember("UINavigationItem", "customizationIdentifier", "setCustomizationIdentifier:", YES);
    remember("UINavigationItem", "documentProperties", "setDocumentProperties:", NO);
    remember("UINavigationItem", "titleMenuProvider", "setTitleMenuProvider:", YES);
    // The back button with an action of the app's own.
    static const char backKey = 0;
    add("UINavigationItem", "backAction", ^id(id self) { return objc_getAssociatedObject(self, &backKey); }, "@@:", NO);
    add("UINavigationItem", "setBackAction:", ^(UINavigationItem *self, UIAction *action) {
        objc_setAssociatedObject(self, &backKey, action, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!action) { self.leftBarButtonItem = nil; return; }
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        [button setImage:action.image ?: [UIImage systemImageNamed:@"chevron.backward" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
        if (action.title.length) [button setTitle:[@" " stringByAppendingString:action.title] forState:UIControlStateNormal];
        [button addAction:action forControlEvents:UIControlEventTouchUpInside];
        self.leftBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:button];
    }, "v@:@", NO);
    add("UISearchBar", "isEnabled", ^BOOL(UISearchBar *self) { return self.searchTextField.enabled; }, "B@:", NO);
    add("UISearchBar", "setEnabled:", ^(UISearchBar *self, BOOL enabled) { self.searchTextField.enabled = enabled; self.userInteractionEnabled = enabled; self.alpha = enabled ? 1 : 0.6; }, "v@:B", NO);
}

// ---- sheets, popovers, menus -----------------------------------------------------------------------------------------------------
@interface EncoreDetentContext : NSObject
@property (nonatomic) CGFloat maximumDetentValue;
@property (nonatomic) UITraitCollection *containerTraitCollection;
@end
@implementation EncoreDetentContext
@end
static NSString *detentName(id detent) {
    for (NSString *key in @[@"_identifier", @"_internalIdentifier"]) {
        SEL get = NSSelectorFromString(key);
        if ([detent respondsToSelector:get]) { id name = ((id (*)(id, SEL))objc_msgSend)(detent, get); if ([name isKindOfClass:NSString.class]) return name; }
    }
    return nil;
}
static void installSheets(void) {
    static const char resolverKey = 0, nameKey = 0;
    add("UISheetPresentationControllerDetent", "customDetentWithIdentifier:resolver:", ^id(Class self, NSString *name, CGFloat (^resolver)(id)) {
        NSString *identifier = name ?: NSUUID.UUID.UUIDString;
        // iOS 15 has such detents, only not in public. Its block gets the view the sheet is in.
        CGFloat (^height)(UIView *) = ^CGFloat(UIView *container) {
            EncoreDetentContext *context = [EncoreDetentContext new];
            UIEdgeInsets safe = container.safeAreaInsets;
            context.maximumDetentValue = MAX(0, container.bounds.size.height - safe.top - safe.bottom - 10);
            context.containerTraitCollection = container.traitCollection ?: UITraitCollection.currentTraitCollection;
            CGFloat value = resolver ? resolver(context) : 0;
            return value == CGFLOAT_MAX ? -1 : value;          // UISheetPresentationControllerDetentInactive
        };
        UISheetPresentationControllerDetent *detent = nil;
        SEL named = NSSelectorFromString(@"_detentWithIdentifier:containerViewBlock:"), plain = NSSelectorFromString(@"_detentWithContainerViewBlock:"), constant = NSSelectorFromString(@"_detentWithIdentifier:constant:");
        if ([(id)self respondsToSelector:named]) detent = ((id (*)(id, SEL, id, id))objc_msgSend)(self, named, identifier, height);
        else if ([(id)self respondsToSelector:plain]) detent = ((id (*)(id, SEL, id))objc_msgSend)(self, plain, height);
        else if ([(id)self respondsToSelector:constant]) {
            EncoreDetentContext *context = [EncoreDetentContext new];
            context.maximumDetentValue = UIScreen.mainScreen.bounds.size.height - 60; context.containerTraitCollection = UITraitCollection.currentTraitCollection;
            detent = ((id (*)(id, SEL, id, CGFloat))objc_msgSend)(self, constant, identifier, resolver ? resolver(context) : 0);
        }
        if (!detent) return UISheetPresentationControllerDetent.mediumDetent;
        objc_setAssociatedObject(detent, &resolverKey, resolver, OBJC_ASSOCIATION_COPY_NONATOMIC);
        objc_setAssociatedObject(detent, &nameKey, identifier, OBJC_ASSOCIATION_COPY_NONATOMIC);
        return detent;
    }, "@@:@@?", YES);
    add("UISheetPresentationControllerDetent", "identifier", ^id(id self) { return objc_getAssociatedObject(self, &nameKey) ?: detentName(self) ?: @""; }, "@@:", NO);
    add("UISheetPresentationControllerDetent", "resolvedValueInContext:", ^CGFloat(id self, id context) {
        CGFloat (^resolver)(id) = objc_getAssociatedObject(self, &resolverKey);
        CGFloat most = [(EncoreDetentContext *)context maximumDetentValue];
        return resolver ? resolver(context) : [detentName(self) hasSuffix:@"medium"] ? most / 2 : most;
    }, "d@:@", NO);
    add("UISheetPresentationController", "invalidateDetents", ^(UISheetPresentationController *self) {
        self.detents = [self.detents copy];
        [self.containerView setNeedsLayout];
    }, "v@:", NO);
    add("UIPopoverPresentationController", "sourceItem", ^id(UIPopoverPresentationController *self) { return self.barButtonItem ?: self.sourceView; }, "@@:", NO);
    add("UIPopoverPresentationController", "setSourceItem:", ^(UIPopoverPresentationController *self, id item) {
        if ([item isKindOfClass:UIBarButtonItem.class]) self.barButtonItem = item;
        else if ([item isKindOfClass:UIView.class]) { self.sourceView = item; self.sourceRect = ((UIView *)item).bounds; }
        else if (!item) { self.barButtonItem = nil; self.sourceView = nil; }
    }, "v@:@", NO);
    add("UIViewController", "activePresentationController", ^id(UIViewController *self) { return self.presentingViewController || self.isBeingPresented ? self.presentationController : nil; }, "@@:", NO);
    rememberNumber("UIAlertController", "severity", "setSeverity:");
    rememberNumber("UIMenu", "preferredElementSize", "setPreferredElementSize:");
    rememberNumber("UIContextMenuConfiguration", "badgeCount", "setBadgeCount:");
    add("UIAction", "performWithSender:target:", ^(UIAction *self, id sender, id target) { [[UIControl new] sendAction:self]; }, "v@:@@", NO);
    add("UICommand", "performWithSender:target:", ^(UICommand *self, id sender, id target) { [UIApplication.sharedApplication sendAction:self.action to:target from:sender ?: self forEvent:nil]; }, "v@:@@", NO);
}

// By name: the Mac has a class of this name in AppKit, and this library is linked on one.
@protocol EncoreGroups
+ (id)horizontalGroupWithLayoutSize:(id)size subitem:(id)item count:(NSInteger)count;
+ (id)verticalGroupWithLayoutSize:(id)size subitem:(id)item count:(NSInteger)count;
@end

// ---- views, lists, text ----------------------------------------------------------------------------------------------------------
// An app can bring the newer text engine in a text container (Gemini's answers, issue 220). iOS 15 has that engine, but its text view asks for
// the older one's layout manager as it is made and ends the app, and stumbles again where that is answered. So the view gets a container of
// the older engine over the same text. The app's own layout manager stays on that text too, and the view names it.
static char newerLayout;
static NSTextLayoutManager *newerManagerForView(UITextView *view) {
    return objc_getAssociatedObject(view, &newerLayout);
}

static void olderTextEngine(void) {
    SEL make = @selector(initWithFrame:textContainer:);
    Method method = class_getInstanceMethod(UITextView.class, make);
    if (!method) return;
    // An initializer takes over the object it is sent to: the pointers keep ARC out of that. The classes are asked for by name, because on the
    // Mac, where this is compiled, they are AppKit's.
    __block void *(*old)(void *, SEL, CGRect, void *) = (void *(*)(void *, SEL, CGRect, void *))method_getImplementation(method);
    method_setImplementation(method, imp_implementationWithBlock(^void *(void *self, CGRect frame, __unsafe_unretained NSTextContainer *given) {
        NSTextLayoutManager *newer = given.textLayoutManager;
        if (!newer || given.layoutManager) return old(self, make, frame, (__bridge void *)given);
        NSTextContentStorage *content = (NSTextContentStorage *)newer.textContentManager;
        const BOOL shared = [content isKindOfClass:objc_getClass("NSTextContentStorage")];
        NSTextStorage *text = shared ? content.textStorage : nil;
        if (!text) { text = [objc_getClass("NSTextStorage") new]; if (shared) content.textStorage = text; }
        NSTextContainer *older = [(NSTextContainer *)[objc_getClass("NSTextContainer") alloc] initWithSize:given.size];
        older.lineFragmentPadding = given.lineFragmentPadding; older.maximumNumberOfLines = given.maximumNumberOfLines; older.lineBreakMode = given.lineBreakMode;
        older.exclusionPaths = given.exclusionPaths; older.widthTracksTextView = given.widthTracksTextView; older.heightTracksTextView = given.heightTracksTextView;
        NSLayoutManager *layout = [objc_getClass("NSLayoutManager") new];
        [layout addTextContainer:older]; [text addLayoutManager:layout];
        void *view = old(self, make, frame, (__bridge void *)older);
        if (view) objc_setAssociatedObject((__bridge id)view, &newerLayout, newer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return view;
    }));
}

static void installViews(void) {
    add("UIView", "anchorPoint", ^CGPoint(UIView *self) { return self.layer.anchorPoint; }, "{CGPoint=dd}@:", NO);
    add("UIView", "setAnchorPoint:", ^(UIView *self, CGPoint point) { self.layer.anchorPoint = point; }, "v@:{CGPoint=dd}", NO);
    add("UIScreen", "potentialEDRHeadroom", ^CGFloat(id self) { return 1; }, "d@:", NO);
    add("UIScreen", "currentEDRHeadroom", ^CGFloat(id self) { return 1; }, "d@:", NO);
    add("UIScreen", "referenceDisplayModeStatus", ^NSInteger(id self) { return 0; }, "q@:", NO);
    rememberNumber("UICollectionView", "selfSizingInvalidation", "setSelfSizingInvalidation:");
    rememberNumber("UITableView", "selfSizingInvalidation", "setSelfSizingInvalidation:");
    rememberNumber("UIPageControl", "direction", "setDirection:");
    add("UIPageControl", "preferredCurrentPageIndicatorImage", ^id(id self) { return nil; }, "@@:", NO);
    add("NSCollectionLayoutGroup", "horizontalGroupWithLayoutSize:repeatingSubitem:count:", ^id(Class<EncoreGroups> self, NSCollectionLayoutSize *size, NSCollectionLayoutItem *item, NSInteger count) {
        return [self horizontalGroupWithLayoutSize:size subitem:item count:count];
    }, "@@:@@q", YES);
    add("NSCollectionLayoutGroup", "verticalGroupWithLayoutSize:repeatingSubitem:count:", ^id(Class<EncoreGroups> self, NSCollectionLayoutSize *size, NSCollectionLayoutItem *item, NSInteger count) {
        return [self verticalGroupWithLayoutSize:size subitem:item count:count];
    }, "@@:@@q", YES);
    // UITextView: the newer text engine is asked for and got; there is no find bar.
    add("UITextView", "textViewUsingTextLayoutManager:", ^id(Class self, BOOL newer) { return [[(Class)self alloc] initWithFrame:CGRectZero textContainer:nil]; }, "@@:B", YES);
    add("UITextView", "textLayoutManager", ^id(UITextView *self) { return newerManagerForView(self); }, "@@:", NO);
    olderTextEngine();
    installAttachmentViews15(newerManagerForView);
    add("UIImage", "animationRepeatCount", ^NSInteger(id self) { return 0; }, "q@:", NO);
}

// A list tells its delegate about several rows at once on iOS 16, and has a second word for a row that was chosen. A delegate that
// has only the newer methods gets the older ones, which ask them.
static void bridgeDelegate(id delegate, BOOL table) {
    Class cls = object_getClass(delegate);
    SEL menus = table ? NULL : @selector(collectionView:contextMenuConfigurationForItemsAtIndexPaths:point:), menu = @selector(collectionView:contextMenuConfigurationForItemAtIndexPath:point:);
    if (menus && class_getInstanceMethod(cls, menus) && !class_getInstanceMethod(cls, menu))
        class_addMethod(cls, menu, imp_implementationWithBlock(^id(id self, id list, id path, CGPoint point) {
            return ((id (*)(id, SEL, id, id, CGPoint))objc_msgSend)(self, menus, list, path ? @[path] : @[], point);
        }), "@@:@@{CGPoint=dd}");
    SEL acts = table ? @selector(tableView:performPrimaryActionForRowAtIndexPath:) : @selector(collectionView:performPrimaryActionForItemAtIndexPath:);
    SEL may = table ? @selector(tableView:canPerformPrimaryActionForRowAtIndexPath:) : @selector(collectionView:canPerformPrimaryActionForItemAtIndexPath:);
    SEL chosen = table ? @selector(tableView:didSelectRowAtIndexPath:) : @selector(collectionView:didSelectItemAtIndexPath:);
    if (!class_getInstanceMethod(cls, acts)) return;
    Method older = class_getInstanceMethod(cls, chosen);
    static char bridged;
    for (Class c = cls; c; c = class_getSuperclass(c)) if (objc_getAssociatedObject(c, &bridged)) return;
    objc_setAssociatedObject(cls, &bridged, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    IMP before = older ? method_getImplementation(older) : NULL;
    IMP now = imp_implementationWithBlock(^(id self, id list, NSIndexPath *path) {
        if (before) ((void (*)(id, SEL, id, id))before)(self, chosen, list, path);
        BOOL editing = [list isEditing];
        if (!editing && (![self respondsToSelector:may] || ((BOOL (*)(id, SEL, id, id))objc_msgSend)(self, may, list, path)))
            ((void (*)(id, SEL, id, id))objc_msgSend)(self, acts, list, path);
    });
    if (!class_addMethod(cls, chosen, now, "v@:@@")) method_setImplementation(older, now);
}
static void installDelegates(void) {
    static BOOL done; if (done) return; done = YES;
    for (NSString *name in @[@"UITableView", @"UICollectionView"]) {
        Class cls = NSClassFromString(name); BOOL table = [name isEqualToString:@"UITableView"]; SEL set = @selector(setDelegate:);
        Method method = class_getInstanceMethod(cls, set); if (!method) continue;
        void (*original)(id, SEL, id) = (void *)method_getImplementation(method);
        IMP mine = imp_implementationWithBlock(^(id self, id delegate) { if (delegate) bridgeDelegate(delegate, table); original(self, set, delegate); });
        if (!class_addMethod(cls, set, mine, method_getTypeEncoding(method))) method_setImplementation(method, mine);
    }
}

// ---- other frameworks ------------------------------------------------------------------------------------------------------------
static void installOthers(void) {
    installHapticPatternURL(objc_getClass("CHHapticPattern"));
    add("UNUserNotificationCenter", "setBadgeCount:withCompletionHandler:", ^(id self, NSInteger count, void (^done)(NSError *)) {
        dispatch_async(dispatch_get_main_queue(), ^{
            Class app = objc_getClass("UIApplication");
            id shared = [app respondsToSelector:@selector(sharedApplication)] ? ((id (*)(id, SEL))objc_msgSend)(app, @selector(sharedApplication)) : nil;
            [shared setApplicationIconBadgeNumber:count];
            if (done) done(nil);
        });
    }, "v@:q@?", NO);
    // Ad networks: what the older method cannot say is left out, and the caller hears that it went well.
    void (^conversion)(Class, NSInteger, void (^)(NSError *)) = ^(Class network, NSInteger value, void (^done)(NSError *)) {
        SEL older = sel_registerName("updateConversionValue:");
        if ([(id)network respondsToSelector:older]) ((void (*)(id, SEL, NSInteger))objc_msgSend)(network, older, value);
        if (done) dispatch_async(dispatch_get_main_queue(), ^{ done(nil); });
    };
    add("SKAdNetwork", "updatePostbackConversionValue:completionHandler:", ^(Class self, NSInteger value, id done) { conversion(self, value, done); }, "v@:q@?", YES);
    add("SKAdNetwork", "updatePostbackConversionValue:coarseValue:completionHandler:", ^(Class self, NSInteger value, id coarse, id done) { conversion(self, value, done); }, "v@:q@@?", YES);
    add("SKAdNetwork", "updatePostbackConversionValue:coarseValue:lockWindow:completionHandler:", ^(Class self, NSInteger value, id coarse, BOOL lock, id done) { conversion(self, value, done); }, "v@:q@B@?", YES);

    add("AVAssetImageGenerator", "generateCGImageAsynchronouslyForTime:completionHandler:", ^(AVAssetImageGenerator *self, CMTime time, void (^done)(CGImageRef, CMTime, NSError *)) {
        [self generateCGImagesAsynchronouslyForTimes:@[[NSValue valueWithCMTime:time]] completionHandler:^(CMTime asked, CGImageRef image, CMTime actual, AVAssetImageGeneratorResult result, NSError *error) {
            if (done) done(image, actual, image ? nil : error ?: [NSError errorWithDomain:AVFoundationErrorDomain code:AVErrorUnknown userInfo:nil]);
        }];
    }, "v@:{?=qiIq}@?", NO);
    // Signing in only with what is on the phone already (option 1). iOS 15 cannot ask for just that; the app hears what it hears when there
    // is nothing, and shows its own page. Other than that it is the ordinary request.
    add("ASAuthorizationController", "performRequestsWithOptions:", ^(id self, NSUInteger options) {
        if (!(options & 1)) { ((void (*)(id, SEL))objc_msgSend)(self, sel_registerName("performRequests")); return; }
        dispatch_async(dispatch_get_main_queue(), ^{
            id delegate = ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("delegate")); SEL failed = sel_registerName("authorizationController:didCompleteWithError:");
            NSError *none = [NSError errorWithDomain:@"com.apple.AuthenticationServices.AuthorizationError" code:1001 userInfo:nil];       // canceled
            if ([delegate respondsToSelector:failed]) ((void (*)(id, SEL, id, id))objc_msgSend)(delegate, failed, self, none);
        });
    }, "v@:Q", NO);
    static const char rateKey = 0;
    add("AVPlayer", "defaultRate", ^float(id self) { NSNumber *rate = objc_getAssociatedObject(self, &rateKey); return rate ? rate.floatValue : 1; }, "f@:", NO);
    add("AVPlayer", "setDefaultRate:", ^(id self, float rate) { objc_setAssociatedObject(self, &rateKey, @(rate), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }, "v@:f", NO);
    // The largest photo: iOS 15 has one size, turned on or off.
    add("AVCaptureDeviceFormat", "supportedMaxPhotoDimensions", ^id(AVCaptureDeviceFormat *self) {
        CMVideoDimensions size = self.highResolutionStillImageDimensions;
        return @[[NSValue value:&size withObjCType:@encode(CMVideoDimensions)]];
    }, "@@:", NO);
    add("AVCaptureDeviceFormat", "secondaryNativeResolutionZoomFactors", ^id(id self) { return @[]; }, "@@:", NO);
    CMVideoDimensions (^largest)(AVCapturePhotoOutput *) = ^CMVideoDimensions(AVCapturePhotoOutput *output) {
        for (AVCaptureInputPort *port in output.connections.firstObject.inputPorts)
            if ([port.input isKindOfClass:AVCaptureDeviceInput.class]) return ((AVCaptureDeviceInput *)port.input).device.activeFormat.highResolutionStillImageDimensions;
        return (CMVideoDimensions){0, 0};
    };
    add("AVCapturePhotoOutput", "maxPhotoDimensions", ^CMVideoDimensions(AVCapturePhotoOutput *self) { return largest(self); }, "{?=ii}@:", NO);
    add("AVCapturePhotoOutput", "setMaxPhotoDimensions:", ^(AVCapturePhotoOutput *self, CMVideoDimensions size) { if (size.width) self.highResolutionCaptureEnabled = YES; }, "v@:{?=ii}", NO);
    static const char sizeKey = 0;
    add("AVCapturePhotoSettings", "maxPhotoDimensions", ^CMVideoDimensions(id self) { CMVideoDimensions size = {0, 0}; [objc_getAssociatedObject(self, &sizeKey) getValue:&size size:sizeof size]; return size; }, "{?=ii}@:", NO);
    add("AVCapturePhotoSettings", "setMaxPhotoDimensions:", ^(id self, CMVideoDimensions size) {
        objc_setAssociatedObject(self, &sizeKey, [NSValue value:&size withObjCType:@encode(CMVideoDimensions)], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }, "v@:{?=ii}", NO);
    add("AVCaptureSession", "isMultitaskingCameraAccessSupported", ^BOOL(id self) { return NO; }, "B@:", NO);
    add("AVCaptureSession", "isMultitaskingCameraAccessEnabled", ^BOOL(id self) { return NO; }, "B@:", NO);
    add("AVCaptureSession", "setMultitaskingCameraAccessEnabled:", ^(id self, BOOL on) {}, "v@:B", NO);
    // Maps: the kind of map, told by a configuration.
    static const char mapKey = 0;
    add("MKMapView", "preferredConfiguration", ^id(id self) { return objc_getAssociatedObject(self, &mapKey); }, "@@:", NO);
    add("MKMapView", "setPreferredConfiguration:", ^(id self, id configuration) {
        objc_setAssociatedObject(self, &mapKey, configuration, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSString *kind = NSStringFromClass([configuration class]);
        NSUInteger type = [kind hasPrefix:@"MKHybrid"] ? 2 : [kind hasPrefix:@"MKImagery"] ? 1 : 0;       // MKMapType
        ((void (*)(id, SEL, NSUInteger))objc_msgSend)(self, sel_registerName("setMapType:"), type);
    }, "v@:@", NO);
    add("CLGeocoder", "isGeocoding", ^BOOL(id self) { return NO; }, "B@:", NO);
}

// iOS 15's SwiftUI updates its views from a timer with no transaction of Core Animation around it. An app that begins and commits one of its own
// while a view is made (Antigravity) then lays the whole screen out in the middle of being laid out, and Swift ends it. Inside of
// one of ours the app's waits for the end, as on iOS 16.
static void installTransaction(void) {
    static dispatch_once_t once;
    Class timer = objc_getClass("_TtC7SwiftUI11DisplayLink") ?: objc_getClass("SwiftUI.DisplayLink");
    SEL tick = sel_registerName("displayLinkTimer:");
    Method method = timer ? class_getInstanceMethod(timer, tick) : NULL;
    if (!method) return;
    dispatch_once(&once, ^{
        void (*original)(id, SEL, id) = (void (*)(id, SEL, id))method_getImplementation(method);
        method_setImplementation(method, imp_implementationWithBlock(^(id self, id link) {
            const BOOL main = pthread_main_np();
            if (main) [CATransaction begin];
            original(self, tick, link);
            if (main) [CATransaction commit];
        }));
    });
}

#import "ItemProviderTypes15.h"

@protocol EncoreSheetEditorEvents <NSObject>
+ (void)observeSheetEditors;
+ (void)checkSheet:(UIViewController *)sheet;
@end

static Class<EncoreSheetEditorEvents> sheetObserver;
__attribute__((visibility("hidden"))) void encoreSheetDidAttach(UIViewController *sheet) {
    [sheetObserver checkSheet:sheet];
}

__attribute__((constructor)) static void installOlderMethods(void) {
    installProviderTypes();
    dispatch_async(dispatch_get_main_queue(), ^{
        Class observer = objc_lookUpClass("EncoreHostedInputObserver");
        if ([observer respondsToSelector:@selector(observeSheetEditors)] &&
            [observer respondsToSelector:@selector(checkSheet:)]) {
            sheetObserver = observer;
            [sheetObserver observeSheetEditors];
        }
    });
    dispatch_block_t install = ^{
        installInitialFlowLayout(NSProcessInfo.processInfo.operatingSystemVersion);
        installVisibleItems();
        installInputReload(NSProcessInfo.processInfo.operatingSystemVersion);
        if (objc_getClass("UIView")) { installOrientation(); installBars(); installSheets(); installViews(); installDelegates(); }
        installOthers();
        installTransaction();
    };
    install();
    dispatch_async(dispatch_get_main_queue(), install);         // the app's own frameworks load after this library
}
