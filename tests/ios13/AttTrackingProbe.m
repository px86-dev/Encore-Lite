#import <Foundation/Foundation.h>
#import "../../shims/older13/frameworks/ATTrackingManager.h"

static BOOL waitFor(BOOL (^done)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];
    while (!done() && deadline.timeIntervalSinceNow > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    return done();
}

int main(void) {
    @autoreleasepool {
        if ([ATTrackingManager trackingAuthorizationStatus] != ATTrackingManagerAuthorizationStatusDenied) {
            fprintf(stderr, "FAIL: trackingAuthorizationStatus is not Denied\n");
            return 1;
        }

        __block BOOL called = NO;
        __block BOOL onMain = NO;
        __block ATTrackingManagerAuthorizationStatus result = ATTrackingManagerAuthorizationStatusNotDetermined;
        [ATTrackingManager requestTrackingAuthorizationWithCompletionHandler:^(ATTrackingManagerAuthorizationStatus status) {
            called = YES;
            onMain = [NSThread isMainThread];
            result = status;
        }];
        if (called) {
            fprintf(stderr, "FAIL: completion ran synchronously\n");
            return 1;
        }
        if (!waitFor(^BOOL { return called; }) || !onMain ||
            result != ATTrackingManagerAuthorizationStatusDenied) {
            fprintf(stderr, "FAIL: completion called=%d onMain=%d status=%ld\n",
                    called, onMain, (long)result);
            return 1;
        }

        [ATTrackingManager requestTrackingAuthorizationWithCompletionHandler:nil];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        printf("AttTrackingProbe passed\n");
        return 0;
    }
}
