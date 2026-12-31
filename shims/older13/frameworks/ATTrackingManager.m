#import "ATTrackingManager.h"
#import <dispatch/dispatch.h>

@implementation ATTrackingManager

+ (ATTrackingManagerAuthorizationStatus)trackingAuthorizationStatus {
    return ATTrackingManagerAuthorizationStatusDenied;
}

+ (void)requestTrackingAuthorizationWithCompletionHandler:
    (void (^ _Nullable)(ATTrackingManagerAuthorizationStatus))completion {
    if (!completion) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        completion(ATTrackingManagerAuthorizationStatusDenied);
    });
}

@end
