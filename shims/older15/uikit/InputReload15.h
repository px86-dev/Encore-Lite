#pragma once
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <pthread.h>

// On iOS 15, showing or hiding the keyboard lays out the hosting view synchronously. If updateUIView
// reloads the same editor's input views, UIKit lays it out again inside that update and
// AttributeGraph can get stuck in a cycle. Keep the first reload synchronous.
typedef struct InputReload {
    __unsafe_unretained UITextView *editor;
    struct InputReload *previous;
    BOOL requestedAgain;
} InputReload;

static InputReload *activeInputReload; // main thread only
static void (*originalInputReload)(UITextView *, SEL);
static BOOL (*originalInputResign)(UITextView *, SEL);
static const char pendingInputReload;

// Resigning goes straight to UIKit's keyboard controller, bypassing reloadInputViews.
// A reload requested as focus is leaving has no work left once the editor resigns.
static BOOL changeEditorInput(UITextView *editor, SEL selector, BOOL mayDefer) {
    InputReload current = {editor, activeInputReload, NO};
    activeInputReload = &current;
    BOOL resigned = NO;
    @try {
        if (selector == @selector(resignFirstResponder))
            resigned = originalInputResign(editor, selector);
        else
            originalInputReload(editor, selector);
    } @finally {
        activeInputReload = current.previous;
    }
    if (!mayDefer || !current.requestedAgain || resigned || !editor.window) return resigned;

    NSObject *ticket = [NSObject new];
    objc_setAssociatedObject(editor, &pendingInputReload, ticket, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UITextView *field = editor;
    __weak UIWindow *window = editor.window;
    dispatch_async(dispatch_get_main_queue(), ^{
        UITextView *view = field;
        if (!view || objc_getAssociatedObject(view, &pendingInputReload) != ticket) return;
        objc_setAssociatedObject(view, &pendingInputReload, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIWindow *originalWindow = window;
        if (originalWindow && view.window == originalWindow && view.isFirstResponder)
            changeEditorInput(view, @selector(reloadInputViews), NO);
    });
    return resigned;
}

static void cancelInputReload(UITextView *editor) {
    if (objc_getAssociatedObject(editor, &pendingInputReload))
        objc_setAssociatedObject(editor, &pendingInputReload, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL resignEditor(UITextView *editor, SEL selector) {
    if (!pthread_main_np()) return originalInputResign(editor, selector);
    BOOL resigned = changeEditorInput(editor, selector, YES);
    if (resigned) cancelInputReload(editor);
    return resigned;
}

static void reloadEditor(UITextView *editor, SEL selector) {
    if (!pthread_main_np()) {
        originalInputReload(editor, selector);
        return;
    }
    for (InputReload *item = activeInputReload; item; item = item->previous) {
        if (item->editor == editor) {
            item->requestedAgain = YES;
            return;
        }
    }

    // An independent reload before the next turn supersedes the queued one.
    cancelInputReload(editor);
    changeEditorInput(editor, selector, YES);
}

static void installInputReload(NSOperatingSystemVersion version) {
    if (version.majorVersion != 15) return;
    Class editor = objc_getClass("UITextView");
    SEL selector = @selector(reloadInputViews);
    Method method = class_getInstanceMethod(editor, selector);
    SEL resign = @selector(resignFirstResponder);
    Method dismissal = class_getInstanceMethod(editor, resign);
    if (!method || !dismissal) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // The method is normally inherited from UIResponder. Install only on UITextView.
        originalInputReload = (void *)method_getImplementation(method);
        originalInputResign = (void *)method_getImplementation(dismissal);
        class_replaceMethod(editor, selector, (IMP)reloadEditor, method_getTypeEncoding(method));
        class_replaceMethod(editor, resign, (IMP)resignEditor, method_getTypeEncoding(dismissal));
    });
}
