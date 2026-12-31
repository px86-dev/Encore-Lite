#import "Fixture.h"

#import <string.h>

static const char kDylibRebaseMarker[] = "ios13-fixture-dylib-rebase";

// volatile keeps -O2 from folding these pointer loads away.
const char *volatile EncoreIOS13DylibRebasePointer = kDylibRebaseMarker;
NSString *(*volatile EncoreIOS13DylibExternalBind)(Class) = NSStringFromClass;

static NSDictionary *CheckDylibRebase(void) {
    const char *value = EncoreIOS13DylibRebasePointer;
    BOOL addressMatches = value == kDylibRebaseMarker;
    BOOL textMatches = addressMatches && strcmp(value, "ios13-fixture-dylib-rebase") == 0;
    BOOL passed = addressMatches && textMatches;
    NSString *detail = passed
        ? @"dylib pointer resolved to local marker"
        : [NSString stringWithFormat:@"dylib pointer mismatch (address=%d text=%d)", addressMatches, textMatches];
    return @{@"passed": @(passed), @"kind": @"rebased_global_pointer", @"detail": detail};
}

static NSDictionary *CheckDylibExternalBind(void) {
    NSString *(*function)(Class) = EncoreIOS13DylibExternalBind;
    Class cls = NSClassFromString(@"NSString");
    BOOL addressMatches = function != NULL && function == NSStringFromClass;
    NSString *name = (addressMatches && cls != nil) ? function(cls) : nil;
    BOOL textMatches = [name isEqualToString:@"NSString"];
    BOOL passed = addressMatches && textMatches;
    NSString *detail = passed
        ? @"dylib NSStringFromClass pointer returned NSString"
        : [NSString stringWithFormat:@"dylib external bind mismatch (address=%d text=%d)", addressMatches, textMatches];
    return @{@"passed": @(passed), @"kind": @"external_bind_pointer", @"detail": detail};
}

NSDictionary *EncoreIOS13DylibRunChecks(void) {
    return @{
        @"rebase_pointer": CheckDylibRebase(),
        @"external_bind": CheckDylibExternalBind(),
    };
}
