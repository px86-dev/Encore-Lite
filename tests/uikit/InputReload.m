// A keyboard transition lays out the editor, whose update requests another reload.
#import "../../shims/older15/uikit/InputReload15.h"
#include <assert.h>

@interface Editor : UITextView
@property (nonatomic) BOOL testFocus;
@property (nonatomic, weak) id host;
@property (nonatomic) int calls;
@property (nonatomic) BOOL allowResign;
@property (nonatomic, copy) void (^duringReload)(void);
@end
@implementation Editor
- (BOOL)isFirstResponder { return self.testFocus; }
- (UIWindow *)window { return self.host; }
@end

static void simulateKeyboard(Editor *editor, SEL selector) {
    assert(selector == @selector(reloadInputViews));
    editor.calls++;
    assert(editor.calls < 10);
    if (editor.duringReload) editor.duringReload();
}

static BOOL simulateDismissal(Editor *editor, SEL selector) {
    assert(selector == @selector(resignFirstResponder));
    [editor reloadInputViews];
    [editor reloadInputViews];
    editor.testFocus = !editor.allowResign;
    return editor.allowResign;
}

static void drain(void) {
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
}

int main(void) { @autoreleasepool {
    SEL selector = @selector(reloadInputViews);
    IMP inherited = [UIResponder instanceMethodForSelector:selector];
    Method method = class_getInstanceMethod(UITextView.class, selector);
    SEL resign = @selector(resignFirstResponder);
    IMP inheritedResign = [UIResponder instanceMethodForSelector:resign];
    Method dismissal = class_getInstanceMethod(UITextView.class, resign);
    method_setImplementation(method, (IMP)simulateKeyboard);
    method_setImplementation(dismissal, (IMP)simulateDismissal);
    IMP parent = [UIResponder instanceMethodForSelector:selector];
    installInputReload((NSOperatingSystemVersion){16, 0, 0});
    assert([UITextView instanceMethodForSelector:selector] == (IMP)simulateKeyboard);
    assert([UITextView instanceMethodForSelector:resign] == (IMP)simulateDismissal);
    installInputReload((NSOperatingSystemVersion){15, 7, 1});
    installInputReload((NSOperatingSystemVersion){15, 7, 1});
    assert([UIResponder instanceMethodForSelector:selector] == parent);
    if (parent != inherited) method_setImplementation(method, inherited);
    if ([UIResponder instanceMethodForSelector:resign] != inheritedResign)
        method_setImplementation(dismissal, inheritedResign);

    Editor *a = [Editor new], *b = [Editor new];
    NSObject *host = [NSObject new];
    a.host = b.host = host;
    a.testFocus = b.testFocus = YES;
    __weak Editor *weakA = a;
    b.duringReload = ^{ [weakA reloadInputViews]; };
    a.duringReload = ^{
        [b reloadInputViews];
        [weakA reloadInputViews];
    };
    [a reloadInputViews];
    assert(a.calls == 1 && b.calls == 1);
    drain();
    assert(a.calls == 2 && b.calls == 2);

    a.duringReload = ^{ [weakA reloadInputViews]; };
    [a reloadInputViews];
    a.testFocus = NO;
    drain();
    assert(a.calls == 3);
    a.testFocus = YES;
    [a reloadInputViews];
    a.host = b;
    drain();
    assert(a.calls == 4);

    [a reloadInputViews];
    a.duringReload = nil;
    [a reloadInputViews];
    assert(a.calls == 6);
    drain();
    assert(a.calls == 6);

    a.duringReload = ^{ [NSException raise:@"EditorError" format:@"test"]; };
    @try { [a reloadInputViews]; assert(0); }
    @catch (NSException *e) { assert([e.name isEqual:@"EditorError"]); }
    a.duringReload = nil;
    [a reloadInputViews];
    assert(a.calls == 8);
    // Dismissal starts a layout without calling reloadInputViews on the way in.
    // A successful resignation retires even a queued refresh from the previous focus.
    a.calls = 0;
    a.allowResign = YES;
    a.duringReload = ^{ [weakA reloadInputViews]; };
    [a reloadInputViews];
    BOOL didResign = [a resignFirstResponder];
    assert(didResign && !a.testFocus && a.calls == 1);
    a.testFocus = YES;
    drain();
    assert(a.calls == 1);

    // If the editor refuses to resign, deliver its pending request after the layout.
    a.allowResign = NO;
    didResign = [a resignFirstResponder];
    assert(!didResign && a.testFocus && a.calls == 1);
    drain();
    assert(a.calls == 2);
    a.duringReload = nil;
    a.testFocus = b.testFocus = NO;
    a.host = b.host = nil;
    puts("Input reload passed");
    return 0;
} }
