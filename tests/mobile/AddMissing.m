// Adding a method while an app is being loaded must not start its classes (Alibaba, issue 351).
// Build for Mac Catalyst with UIKit and Foundation.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <mach/mach_time.h>
#include <stdio.h>
#pragma clang diagnostic ignored "-Wunused-function"
#include "../../shims/uikit/Traits.h"

static int started;
@interface Quiet : NSObject @end
@implementation Quiet
+ (void)initialize { started++; }
- (long)known { return 7; }
@end
@interface QuietChild : Quiet @end
@implementation QuietChild
+ (void)initialize { started++; }
@end

static int failures;
static void check(const char *what, BOOL right) { printf("%s %s\n", right ? "ok  " : "FAIL", what); failures += !right; }

int main(void) {
    Class child = objc_getClass("QuietChild"); SEL added = sel_registerName("addedForTest");
    add_missing(child, "addedForTest", (IMP)standard_range, "q@:");
    add_missing(child, "known", (IMP)standard_range, "q@:");
    add_missing(object_getClass(child), "addedToTheClass", (IMP)standard_range, "q@:");
    check("no class was started", started == 0);
    check("a missing method is there", class_getInstanceMethod(child, added) != NULL);
    check("one of the class itself too", class_getClassMethod(child, sel_registerName("addedToTheClass")) != NULL);
    id object = [child new];
    check("an inherited method stays", [(Quiet *)object known] == 7);

    mach_timebase_info_data_t base; mach_timebase_info(&base); const uint64_t start = mach_absolute_time();
    for (int i = 0; i < 40; i++) has_method(UITextView.class, sel_registerName("noSuchMethodForTest"));
    printf("     40 questions about UITextView: %.2f ms\n", (double)(mach_absolute_time() - start) * base.numer / base.denom / 1e6);
    return failures != 0;
}
