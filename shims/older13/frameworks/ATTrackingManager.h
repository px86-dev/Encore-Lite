// iOS 14 AppTrackingTransparency surface for the isolated iOS 13.1 build.
// Never include the SDK's AppTrackingTransparency header: it conflicts on newer SDKs.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, ATTrackingManagerAuthorizationStatus) {
    ATTrackingManagerAuthorizationStatusNotDetermined = 0,
    ATTrackingManagerAuthorizationStatusRestricted = 1,
    ATTrackingManagerAuthorizationStatusDenied = 2,
    ATTrackingManagerAuthorizationStatusAuthorized = 3,
};

@interface ATTrackingManager : NSObject
+ (ATTrackingManagerAuthorizationStatus)trackingAuthorizationStatus;
+ (void)requestTrackingAuthorizationWithCompletionHandler:
    (void (^ _Nullable)(ATTrackingManagerAuthorizationStatus))completion;
@end

NS_ASSUME_NONNULL_END
