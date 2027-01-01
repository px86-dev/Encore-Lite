// Requested Objective-C methods that shims/missing/uikit (which owns UITab, AVAudioApplication and the rest) did
// not cover. Only additions: class_addMethod never replaces, and only two new class names are defined.
// Compiled with -fobjc-arc. Foundation only: the SDK's UIKit headers would redeclare these classes.
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>

#define RUNTIME(name) __attribute__((objc_runtime_name(#name), visibility("default")))

// MARK: - UISearchTab (iOS 17 uses tweak/ios17/compat/SearchTab17.m)

#if !defined(ENCORE_SYSTEM) || ENCORE_SYSTEM < 17
__attribute__((visibility("default")))
@interface UITab : NSObject                       // shims/missing/uikit/UIKitClasses.m
- (instancetype)initWithTitle:(NSString *)title image:(id)image identifier:(NSString *)identifier
       viewControllerProvider:(id)provider;
@end

__attribute__((visibility("default")))
@interface UISearchTab : UITab
@property (nonatomic) BOOL automaticallyActivatesSearch;
- (instancetype)initWithViewControllerProvider:(id)provider;
@end

@implementation UISearchTab
- (instancetype)initWithViewControllerProvider:(id)provider {
    Class images = objc_getClass("UIImage"), view = objc_getClass("UIView");
    id image = ((id (*)(Class, SEL, id))objc_msgSend)(images, sel_registerName("systemImageNamed:"), @"magnifyingglass");
    NSString *title = view ? [[NSBundle bundleForClass:view] localizedStringForKey:@"Search" value:@"Search" table:nil]
                           : @"Search";
    return [super initWithTitle:title image:image identifier:@"Tab.Search" viewControllerProvider:provider];
}
@end
#endif

// MARK: - AVCaptureEventInteraction
// iOS 16 and 17.0/17.1 deliver no capture button events: the interaction attaches to its view and never calls its handlers.

RUNTIME(AVCaptureEventInteraction)
@interface EncoreCaptureEventInteraction : NSObject
@property (nonatomic, weak, readonly) id view;
@property (nonatomic, getter=isEnabled) BOOL enabled;
@end

@implementation EncoreCaptureEventInteraction
- (instancetype)initWithEventHandler:(id)handler {
    if ((self = [super init])) _enabled = YES;
    return self;
}
- (instancetype)initWithPrimaryEventHandler:(id)primary secondaryEventHandler:(id)secondary {
    return [self initWithEventHandler:primary];
}
- (void)willMoveToView:(id)view {}
- (void)didMoveToView:(id)view { _view = view; }
@end

// MARK: - Methods on classes defined elsewhere

// An init: the receiver's reference passes to the result, so both travel as untyped pointers.
static void *encoreInitWithTabs(void *self, SEL _cmd, void *tabs) {
    void *made = ((void *(*)(void *, SEL, void *, void *))objc_msgSend)(self, sel_registerName("initWithNibName:bundle:"),
                                                                        NULL, NULL);
    // setTabs: is installed by the first UITab; without tabs there is nothing to set.
    if (made && ((BOOL (*)(void *, SEL, SEL))objc_msgSend)(made, sel_registerName("respondsToSelector:"),
                                                           sel_registerName("setTabs:")))
        ((void (*)(void *, SEL, void *))objc_msgSend)(made, sel_registerName("setTabs:"), tabs);
    return made;
}

__attribute__((constructor)) static void encoreAddMissingMethods(void) {
    Class tabBar = objc_getClass("UITabBarController");
    if (tabBar) class_addMethod(tabBar, sel_registerName("initWithTabs:"), (IMP)encoreInitWithTabs, "@@:@");

    // The API is a class method; the instance form forwards to it.
    Class audio = objc_getClass("AVAudioApplication");
    if (audio)
        class_addMethod(audio, sel_registerName("requestRecordPermissionWithCompletionHandler:"),
                        imp_implementationWithBlock(^(id self, void (^done)(BOOL)) {
            SEL request = sel_registerName("requestRecordPermissionWithCompletionHandler:");
            ((void (*)(Class, SEL, id))objc_msgSend)([self class], request, done);
        }), "v@:@?");
}
