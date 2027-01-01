// An app that asks an object for the target of a message hears the truth; a message that the system lacks still goes to the stand-in (shims/mobile/AppSelectorGaps.m).
//   clang -fobjc-arc tests/mobile/ForwardQuery.m -framework Foundation -framework CoreGraphics -o /tmp/forward-query && /tmp/forward-query
#import "../../shims/mobile/AppSelectorGaps.m"

@interface Plain : NSObject @end
@implementation Plain @end
@interface Passing : NSObject @end                          // asks its superclass, as wrappers do
@implementation Passing
- (id)forwardingTargetForSelector:(SEL)selector { return [super forwardingTargetForSelector:selector]; }
@end

int main(void) {
    @autoreleasepool {
        sOlder = YES;                                       // iOS 15: whatever is missing gets an answer
        SEL missing = sel_registerName("somethingThatNoSystemHas:");
        Plain *plain = [Plain new]; Passing *passing = [Passing new]; int failed = 0;
#define CHECK(what, ok) do { BOOL yes = (ok); failed += !yes; printf("%s %s\n", yes ? "ok  " : "FAIL", what); } while (0)
        CHECK("asked, it has no target", [plain forwardingTargetForSelector:missing] == nil);
        CHECK("asked, its class has none", [(id)Plain.class forwardingTargetForSelector:missing] == nil);
        CHECK("a message is answered", ((id (*)(id, SEL, id))objc_msgSend)(plain, missing, plain) == nil);
        CHECK("also by a class", ((id (*)(id, SEL, id))objc_msgSend)(Plain.class, missing, plain) == nil);
        CHECK("also past an override", ((id (*)(id, SEL, id))objc_msgSend)(passing, missing, plain) == nil);
        return failed != 0;
    }
}
