#pragma once
#import <Foundation/Foundation.h>
#include <notify.h>

// The apps whose updates are not to be offered: written by the control app, read by appstored (tweak/installer). In case that may not read
// the file, SpringBoard mirrors the bit of each app.
static NSString *const ELPolicyPath = @"/private/var/tmp/dev.px86.encorelite.updates.plist";
#define EL_POLICY_CHANGED "dev.px86.encorelite.updateSelection"
static inline NSDictionary *ELSnapshot(void) {
    NSDictionary *states = [NSDictionary dictionaryWithContentsOfFile:ELPolicyPath];
    return states.count <= 2048 ? states : nil;
}
static inline BOOL ELValidID(id bid) {
    return [bid isKindOfClass:NSString.class] && [bid length] && [bid length] <= 255;
}
static inline NSString *ELChannel(NSString *bid) {
    return [@"dev.px86.encorelite.hidden." stringByAppendingString:bid];
}
static inline BOOL ELHidden(NSString *bid, NSDictionary *states) {
    if (!ELValidID(bid)) return NO;
    if (states) return [states[bid] isEqual:@NO];
    int token; uint64_t hidden = 0;
    if (notify_register_check(ELChannel(bid).UTF8String, &token)) return NO;
    notify_get_state(token, &hidden);
    notify_cancel(token);
    return hidden == 1;
}
