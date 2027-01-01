// -[UIControl performPrimaryAction] (iOS 17.4), for versions without it. A control that shows its menu as the primary action
// opens the menu; any other sends its event. ChatGPT's row "Start screen" in its settings asks a menu button this way.
#pragma once
#import <UIKit/UIKit.h>
#import <objc/message.h>

static void encorePerformPrimaryAction(UIControl *control, SEL command) {
    if (!control.enabled) return;
    SEL present = sel_registerName("_presentMenuAtLocation:");
    UIContextMenuInteraction *menu = control.showsMenuAsPrimaryAction && control.contextMenuInteractionEnabled ? control.contextMenuInteraction : nil;
    if ([menu respondsToSelector:present]) {
        const CGRect bounds = control.bounds;
        ((void (*)(id, SEL, CGPoint))objc_msgSend)(menu, present, CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds)));
        return;
    }
    [control sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
}
