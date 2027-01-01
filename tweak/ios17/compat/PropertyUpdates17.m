// Run iOS 26 property overrides before layout on 17.0. Only subclasses
// implementing updateProperties participate. UIKit owns the layout pass.
#ifndef ENCORE_PROPERTY_TESTS
#import <UIKit/UIKit.h>
#endif
#import <objc/runtime.h>
#import <objc/message.h>

extern void encoreObserveProperties17(void (^apply)(void), void (^changed)(void));

@interface EncoreUpdateState17 : NSObject
@property (nonatomic) BOOL dirty, running;
@property (nonatomic) NSUInteger generation;
@property (nonatomic, strong) UITraitCollection *traits;
@end
@implementation EncoreUpdateState17
@end

static SEL update;
static char stateKey, installedKey;
static IMP baseView, baseController;

static void invalidate(id owner, SEL cmd);
static void flush(id owner, SEL cmd);

static void installLayout(Class cls, BOOL controller) {
    if (objc_getAssociatedObject(cls, &installedKey)) return;
    SEL layout = controller ? @selector(viewWillLayoutSubviews) : @selector(layoutSubviews);
    Method method = class_getInstanceMethod(cls, layout);
    if (!method) return;
    void (*original)(id,SEL) = (void (*)(id,SEL))method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^(id owner) {
        flush(owner, NULL);
        original(owner, layout);
    });
    // An inherited Method must never be changed on the superclass.
    class_replaceMethod(cls, layout, replacement, method_getTypeEncoding(method));
    objc_setAssociatedObject(cls, &installedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static EncoreUpdateState17 *ensureState(id owner, BOOL controller) {
    Class cls = object_getClass(owner);
    IMP impl = class_getMethodImplementation(cls, update);
    if (!impl || impl == (controller ? baseController : baseView)) return nil;
    EncoreUpdateState17 *state = objc_getAssociatedObject(owner, &stateKey);
    if (!state) {
        const char *path = class_getImageName(cls);
        if (path && !strncmp(path, "/System/Library/", 16)) return nil;
        state = [EncoreUpdateState17 new];
        state.dirty = YES;
        objc_setAssociatedObject(owner, &stateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        installLayout(cls, controller);
    }
    return state;
}

static void invalidate(id owner, SEL cmd) {
    if (!owner) return;
    BOOL controller = [owner isKindOfClass:UIViewController.class];
    EncoreUpdateState17 *state = ensureState(owner, controller);
    if (!state) return;
    state.dirty = YES;
    UIView *view = controller ? [(UIViewController *)owner viewIfLoaded] : owner;
    [view setNeedsLayout];
}

static void flush(id owner, SEL cmd) {
    EncoreUpdateState17 *state = ensureState(owner, [owner isKindOfClass:UIViewController.class]);
    if (!state || state.running) return;
    UITraitCollection *traits = [(id<UITraitEnvironment>)owner traitCollection];
    if (!state.dirty && [traits isEqual:state.traits]) return;
    state.dirty = NO;
    state.traits = traits;
    state.running = YES;
    NSUInteger generation = ++state.generation;
    __weak id weakOwner = owner;
    __weak EncoreUpdateState17 *weakState = state;
    @try {
        encoreObserveProperties17(^{
            ((void (*)(id, SEL))objc_msgSend)(owner, update);
        }, ^{
            if (weakState.generation == generation) invalidate(weakOwner, NULL);
        });
    } @finally {
        state.running = NO;
    }
}

static void emptyBase(id owner, SEL cmd) {
    // The base class has no application state. Subclasses may call super.
}

static IMP installUpdates(Class cls, BOOL controller) {
    class_addMethod(cls, update, (IMP)emptyBase, "v@:");
    IMP base = class_getMethodImplementation(cls, update);
    class_replaceMethod(cls, sel_registerName("setNeedsUpdateProperties"), (IMP)invalidate, "v@:");
    class_replaceMethod(cls, sel_registerName("updatePropertiesIfNeeded"), (IMP)flush, "v@:");
    SEL attach = controller ? @selector(viewDidLoad) : @selector(didMoveToWindow);
    Method m = class_getInstanceMethod(cls, attach);
    void (*original)(id, SEL) = (void (*)(id, SEL))method_getImplementation(m);
    class_replaceMethod(cls, attach, imp_implementationWithBlock(^(id owner) {
        original(owner, attach);
        if (class_getMethodImplementation(object_getClass(owner), update) != base &&
            (controller || [(UIView *)owner window])) invalidate(owner, NULL);
    }), method_getTypeEncoding(m));
    return base;
}

#ifndef ENCORE_PROPERTY_TESTS
__attribute__((constructor))
#endif
static void installProperties17(void) {
    update = sel_registerName("updateProperties");
    baseView = installUpdates(UIView.class, NO);
    baseController = installUpdates(UIViewController.class, YES);
}
