#pragma once
// Shared between the app-linked library and the guarded UIKit plug-in.
// This header has no constructor. The caller owns activation and scrolling.
#include <objc/runtime.h>
#include <stdbool.h>
#include <stdlib.h>

// The iOS 16 display pipeline used by these views only needs SDR.
static long standard_range(id object, SEL selector) { return 0; }
static void set_range(id object, SEL selector, long range) {}
// class_getInstanceMethod sends +initialize to the class when it finds nothing, and this runs while the app is still being loaded: Alibaba has an
// +initialize for a class of UIKit that asks for the screen, which waited for another thread, and that one for the loader (issue 351). Only read the lists.
static bool has_method(Class cls, SEL selector) {
    for (; cls; cls = class_getSuperclass(cls)) {
        unsigned count = 0; Method *methods = class_copyMethodList(cls, &count); bool found = false;
        for (unsigned i = 0; i < count && !found; i++) found = method_getName(methods[i]) == selector;
        free(methods);
        if (found) return true;
    }
    return false;
}
static void add_missing(Class cls, const char *name, IMP implementation, const char *types) {
    SEL selector = sel_registerName(name);
    if (cls && !has_method(cls, selector))
        class_addMethod(cls, selector, implementation, types);
}

static void install_image_traits(void) {
    add_missing(objc_getClass("UITraitCollection"), "imageDynamicRange", (IMP)standard_range, "q@:");
    Class image = objc_getClass("UIImageView");
    add_missing(image, "imageDynamicRange", (IMP)standard_range, "q@:");
    add_missing(image, "preferredImageDynamicRange", (IMP)standard_range, "q@:");
    add_missing(image, "setPreferredImageDynamicRange:", (IMP)set_range, "v@:q");
}

// These OS features are absent. Report disabled while allowing text controls
// to set their preferences as on later UIKit releases.
static long tools_none(id object, SEL selector) { return -1; }
static long prediction_no(id object, SEL selector) { return 1; }
static _Bool tools_inactive(id object, SEL selector) { return 0; }
static void input_traits(Class cls) {
    add_missing(cls, "writingToolsBehavior", (IMP)tools_none, "q@:");
    add_missing(cls, "setWritingToolsBehavior:", (IMP)set_range, "v@:q");
    add_missing(cls, "isWritingToolsActive", (IMP)tools_inactive, "B@:");
    add_missing(cls, "allowedWritingToolsResultOptions", (IMP)standard_range, "Q@:");
    add_missing(cls, "setAllowedWritingToolsResultOptions:", (IMP)set_range, "v@:Q");
    add_missing(cls, "inlinePredictionType", (IMP)prediction_no, "q@:");
    add_missing(cls, "setInlinePredictionType:", (IMP)set_range, "v@:q");
    add_missing(cls, "mathExpressionCompletionType", (IMP)prediction_no, "q@:");
    add_missing(cls, "setMathExpressionCompletionType:", (IMP)set_range, "v@:q");
}
static void install_input_traits(void) {
    input_traits(objc_getClass("UITextView"));
    input_traits(objc_getClass("UITextField"));
}

static void set_safe_area(id object, SEL selector, _Bool value) {}
static _Bool keyboard_safe_area(id object, SEL selector) { return 1; }
static double no_extra_padding(id object, SEL selector) { return 0; }
static void set_extra_padding(id object, SEL selector, double value) {}
static void install_keyboard_traits(void) {
    Class guide = objc_getClass("UIKeyboardLayoutGuide");
    add_missing(guide, "usesBottomSafeArea", (IMP)keyboard_safe_area, "B@:");
    add_missing(guide, "setUsesBottomSafeArea:", (IMP)set_safe_area, "v@:B");
    add_missing(guide, "keyboardDismissPadding", (IMP)no_extra_padding, "d@:");
    add_missing(guide, "setKeyboardDismissPadding:", (IMP)set_extra_padding, "v@:d");
}

#include <objc/message.h>
// Native iOS 16 UIKit has no UITraitDefinition objects. UIKit's standard
// traitCollectionDidChange: lifecycle remains in effect.
static id no_trait_definitions(id object, SEL selector, id previous) {
    return ((id (*)(Class,SEL))objc_msgSend)(objc_getClass("NSSet"),sel_registerName("set"));
}
static void install_changed_traits(void) {
    add_missing(objc_getClass("UITraitCollection"), "changedTraitsFromTraitCollection:", (IMP)no_trait_definitions, "@@:@");
}

extern _Bool encore_scroll_animating(id object, SEL selector);
extern _Bool encore_zoom_animating(id object, SEL selector);
extern void encore_stop_scrolling(id object, SEL selector);
static void install_scroll_traits(void) {
    Class scroll = objc_getClass("UIScrollView");
    add_missing(scroll, "isScrollAnimating", (IMP)encore_scroll_animating, "B@:");
    add_missing(scroll, "isZoomAnimating", (IMP)encore_zoom_animating, "B@:");
    add_missing(scroll, "stopScrollingAndZooming", (IMP)encore_stop_scrolling, "v@:");
}

// Use the existing UIKit attachment constructor, including its canonical
// replacement character. Add the caller's styles to the resulting text run.
typedef struct { unsigned long location; unsigned long length; } EncoreTextRange;
static id encore_attributed_attachment(Class cls, SEL selector, id attachment, id attributes) {
    id run = ((id (*)(Class, SEL, id))objc_msgSend)(
        cls, sel_registerName("attributedStringWithAttachment:"), attachment);
    if (!attributes || !run) return run;
    id (*send)(id, SEL) = (id (*)(id, SEL))objc_msgSend;
    id styled = send(run, sel_registerName("mutableCopy"));
    ((void (*)(id, SEL, id, EncoreTextRange))objc_msgSend)(
        styled, sel_registerName("addAttributes:range:"), attributes, (EncoreTextRange){0, 1});
    id result = send(styled, sel_registerName("copy"));
    ((void (*)(id, SEL))objc_msgSend)(styled, sel_registerName("release"));
    return send(result, sel_registerName("autorelease"));
}
static void install_text_attachment(void) {
    add_missing(objc_getMetaClass("NSAttributedString"), "attributedStringWithAttachment:attributes:",
                (IMP)encore_attributed_attachment, "@@:@@");
}

static void install_ui_traits(void) {
    install_image_traits();
    install_input_traits();
    install_keyboard_traits();
    install_changed_traits();
    install_scroll_traits();
    install_text_attachment();
}
