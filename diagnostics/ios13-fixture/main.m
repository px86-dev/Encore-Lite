#import <UIKit/UIKit.h>

#import <string.h>
#import <sys/utsname.h>

#import "Fixture.h"

#ifndef FIXTURE_VARIANT_ID
#define FIXTURE_VARIANT_ID "Unknown"
#endif
#ifndef FIXTURE_RESULT_FILE
#define FIXTURE_RESULT_FILE "EncoreIOS13Fixture.json"
#endif
#ifndef FIXTURE_EXPECTED_FORMAT
#define FIXTURE_EXPECTED_FORMAT "unknown"
#endif

static const char kAppRebaseMarker[] = "ios13-fixture-app-rebase-" FIXTURE_VARIANT_ID;

// All three pointers stay in writable data and are read through volatile.
const char *volatile EncoreIOS13AppRebasePointer = kAppRebaseMarker;
NSString *(*volatile EncoreIOS13AppExternalBind)(Class) = NSStringFromClass;
typedef NSDictionary *(*FixtureDylibCheckFunction)(void);
FixtureDylibCheckFunction volatile EncoreIOS13AppDylibBind = EncoreIOS13DylibRunChecks;

static NSDictionary *CheckResult(BOOL passed, NSString *kind, NSString *detail) {
    return @{@"passed": @(passed), @"kind": kind, @"detail": detail};
}

static NSDictionary *CheckAppRebase(void) {
    const char *value = EncoreIOS13AppRebasePointer;
    BOOL addressMatches = value == kAppRebaseMarker;
    BOOL textMatches = addressMatches && strcmp(value, kAppRebaseMarker) == 0;
    BOOL passed = addressMatches && textMatches;
    NSString *detail = passed
        ? @"executable pointer resolved to local marker"
        : [NSString stringWithFormat:@"executable pointer mismatch (address=%d text=%d)", addressMatches, textMatches];
    return CheckResult(passed, @"rebased_global_pointer", detail);
}

static NSDictionary *CheckAppExternalBind(void) {
    NSString *(*function)(Class) = EncoreIOS13AppExternalBind;
    Class cls = NSClassFromString(@"NSString");
    BOOL addressMatches = function != NULL && function == NSStringFromClass;
    NSString *name = (addressMatches && cls != nil) ? function(cls) : nil;
    BOOL textMatches = [name isEqualToString:@"NSString"];
    BOOL passed = addressMatches && textMatches;
    NSString *detail = passed
        ? @"executable NSStringFromClass pointer returned NSString"
        : [NSString stringWithFormat:@"executable external bind mismatch (address=%d text=%d)", addressMatches, textMatches];
    return CheckResult(passed, @"external_bind_pointer", detail);
}

static NSDictionary *CheckDylibBinding(NSMutableDictionary *checks) {
    FixtureDylibCheckFunction function = EncoreIOS13AppDylibBind;
    BOOL bound = function != NULL && function == EncoreIOS13DylibRunChecks;
    NSDictionary *payload = bound ? function() : nil;
    BOOL called = [payload isKindOfClass:NSDictionary.class];
    NSDictionary *rebase = nil;
    NSDictionary *external = nil;
    if (called) {
        id value = payload[@"rebase_pointer"];
        if ([value isKindOfClass:NSDictionary.class]) rebase = value;
        value = payload[@"external_bind"];
        if ([value isKindOfClass:NSDictionary.class]) external = value;
    }
    checks[@"dylib_rebase_pointer"] = rebase ?: CheckResult(NO, @"rebased_global_pointer",
                                                           @"embedded dylib did not return a rebase check");
    checks[@"dylib_external_bind"] = external ?: CheckResult(NO, @"external_bind_pointer",
                                                             @"embedded dylib did not return an external bind check");
    BOOL passed = bound && called && rebase != nil && external != nil;
    return CheckResult(passed, @"dylib_bind_pointer",
                       passed ? @"@rpath dylib pointer callable" : @"@rpath dylib bind or call failed");
}

static NSString *HardwareModel(void) {
    struct utsname info;
    if (uname(&info) == 0 && info.machine[0] != '\0') {
        return [NSString stringWithUTF8String:info.machine] ?: @"unknown";
    }
    return @"unknown";
}

static NSDictionary *MakePayload(NSDictionary *checks, BOOL passed, NSString *jsonError) {
    return @{
        @"fixture": @"encore-ios13-fixup",
        @"variant": @FIXTURE_VARIANT_ID,
        @"bundle_identifier": NSBundle.mainBundle.bundleIdentifier ?: @"",
        @"expected_fixup_format": @FIXTURE_EXPECTED_FORMAT,
        @"minimum_os": @"13.1",
        @"hardware_model": HardwareModel(),
        @"device_model": UIDevice.currentDevice.model ?: @"",
        @"ios_version": UIDevice.currentDevice.systemVersion ?: @"",
        @"status": passed ? @"PASS" : @"FAIL",
        @"passed": @(passed),
        @"checks": checks,
        @"json_file": @FIXTURE_RESULT_FILE,
        @"json_write_error": jsonError ?: @"",
        @"timestamp": @([[NSDate date] timeIntervalSince1970]),
    };
}

static BOOL WriteJSON(NSDictionary *payload, NSString **pathOut, NSError **errorOut) {
    NSURL *documents = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory
                                                            inDomains:NSUserDomainMask].firstObject;
    if (documents == nil) {
        if (errorOut) {
            *errorOut = [NSError errorWithDomain:@"EncoreIOS13Fixture" code:1
                                        userInfo:@{NSLocalizedDescriptionKey: @"Documents directory unavailable"}];
        }
        return NO;
    }
    NSURL *url = [documents URLByAppendingPathComponent:@FIXTURE_RESULT_FILE];
    if (pathOut) *pathOut = url.path;
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload
                                                   options:(NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys)
                                                     error:errorOut];
    if (data == nil) return NO;
    return [data writeToURL:url options:NSDataWritingAtomic error:errorOut];
}

static NSDictionary *FinishResult(NSDictionary *checks) {
    BOOL checksPassed = YES;
    for (NSString *key in checks) {
        if (![checks[key][@"passed"] boolValue]) {
            checksPassed = NO;
            break;
        }
    }
    NSDictionary *payload = MakePayload(checks, checksPassed, @"");
    NSError *error = nil;
    NSString *jsonPath = @"";
    BOOL wrote = WriteJSON(payload, &jsonPath, &error);
    if (!wrote) {
        payload = MakePayload(checks, NO, error.localizedDescription ?: @"failed to write JSON");
    }
    NSMutableDictionary *result = [payload mutableCopy];
    result[@"json_path"] = jsonPath ?: @"";
    result[@"json_written"] = @(wrote);
    return result;
}

static NSDictionary *RunAndWriteResult(void) {
    NSMutableDictionary *checks = [NSMutableDictionary dictionary];
    checks[@"executable_rebase_pointer"] = CheckAppRebase();
    checks[@"executable_external_bind"] = CheckAppExternalBind();
    checks[@"executable_dylib_bind"] = CheckDylibBinding(checks);
    return FinishResult(checks);
}

static NSString *ResultSummary(NSDictionary *result) {
    NSMutableString *text = [NSMutableString string];
    [text appendFormat:@"Variant: %@\n", result[@"variant"]];
    [text appendFormat:@"Bundle: %@\n", result[@"bundle_identifier"]];
    [text appendFormat:@"Expected fixups: %@; minimum iOS: %@\n", result[@"expected_fixup_format"], result[@"minimum_os"]];
    [text appendFormat:@"Device: %@ (%@), iOS %@\n", result[@"device_model"], result[@"hardware_model"], result[@"ios_version"]];
    [text appendFormat:@"JSON: %@\n\n", result[@"json_path"]];
    NSDictionary *checks = result[@"checks"];
    for (NSString *key in [checks.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSDictionary *check = checks[key];
        [text appendFormat:@"%@  %@: %@\n", [check[@"passed"] boolValue] ? @"OK" : @"FAIL", key, check[@"detail"]];
    }
    if (![result[@"json_written"] boolValue]) {
        [text appendFormat:@"\nJSON write error: %@\n", result[@"json_write_error"]];
    }
    return text;
}

@interface EncoreIOS13FixtureDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) UIWindow *window;
@end

@implementation EncoreIOS13FixtureDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    NSDictionary *result = nil;
    @try {
        result = RunAndWriteResult();
    } @catch (NSException *exception) {
        result = FinishResult(@{@"runtime_exception": CheckResult(NO, @"exception", exception.reason ?: @"exception")});
    }

    BOOL passed = [result[@"passed"] boolValue];
    CGRect bounds = UIScreen.mainScreen.bounds;
    self.window = [[UIWindow alloc] initWithFrame:bounds];
    UIViewController *controller = [[UIViewController alloc] init];
    controller.view.backgroundColor = UIColor.blackColor;

    UILabel *status = [[UILabel alloc] initWithFrame:CGRectMake(16, 64, bounds.size.width - 32, 72)];
    status.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    status.text = result[@"status"];
    status.textAlignment = NSTextAlignmentCenter;
    status.textColor = passed ? UIColor.greenColor : UIColor.redColor;
    status.font = [UIFont boldSystemFontOfSize:56];
    status.accessibilityIdentifier = @"ios13-fixture-status";
    [controller.view addSubview:status];

    UITextView *details = [[UITextView alloc] initWithFrame:CGRectMake(16, 148, bounds.size.width - 32, bounds.size.height - 180)];
    details.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    details.backgroundColor = UIColor.clearColor;
    details.textColor = UIColor.whiteColor;
    details.font = [UIFont systemFontOfSize:13];
    details.editable = NO;
    details.selectable = YES;
    details.textContainerInset = UIEdgeInsetsMake(8, 8, 8, 8);
    details.text = ResultSummary(result);
    details.accessibilityIdentifier = @"ios13-fixture-details";
    [controller.view addSubview:details];

    self.window.rootViewController = controller;
    [self.window makeKeyAndVisible];
    NSLog(@"[EncoreIOS13Fixture] %@ variant=%@ json=%@", result[@"status"], result[@"variant"], result[@"json_path"]);
    return YES;
}

@end

int main(int argc, char **argv) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(EncoreIOS13FixtureDelegate.class));
    }
}
