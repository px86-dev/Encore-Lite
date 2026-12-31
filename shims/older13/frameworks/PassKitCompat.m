// iOS 15-16 PassKit classes and payment network constants for iOS 13.1.
#import <Foundation/Foundation.h>
#import <PassKit/PKPaymentRequest.h>

#pragma clang diagnostic ignored "-Wobjc-property-implementation"
#pragma clang diagnostic ignored "-Wincomplete-implementation"

#define ENCORE_RUNTIME_CLASS(name) __attribute__((objc_runtime_name(#name), visibility("default")))

ENCORE_RUNTIME_CLASS(PKDeferredPaymentSummaryItem)
@interface EncoreDeferredPaymentSummaryItem : PKPaymentSummaryItem
@property (nonatomic, copy) NSDate *deferredDate;
@end
@implementation EncoreDeferredPaymentSummaryItem
@end

ENCORE_RUNTIME_CLASS(PKRecurringPaymentSummaryItem)
@interface EncoreRecurringPaymentSummaryItem : PKPaymentSummaryItem
@property (nonatomic, copy, nullable) NSDate *startDate;
@property (nonatomic, assign) NSCalendarUnit intervalUnit;
@property (nonatomic, assign) NSInteger intervalCount;
@property (nonatomic, copy, nullable) NSDate *endDate;
@end
@implementation EncoreRecurringPaymentSummaryItem
@end

ENCORE_RUNTIME_CLASS(PKPaymentRequestMerchantSessionUpdate)
@interface EncorePaymentRequestMerchantSessionUpdate : NSObject
@property (nonatomic, assign) NSInteger status;
@property (nonatomic, strong, nullable) id session;
- (instancetype)initWithStatus:(NSInteger)status merchantSession:(nullable id)session;
@end
@implementation EncorePaymentRequestMerchantSessionUpdate
- (instancetype)initWithStatus:(NSInteger)status merchantSession:(id)session {
    if ((self = [super init])) {
        _status = status;
        _session = session;
    }
    return self;
}
@end

__attribute__((visibility("default"))) NSString *const PKPaymentNetworkBarcode = @"Barcode";
__attribute__((visibility("default"))) NSString *const PKPaymentNetworkGirocard = @"girocard";
__attribute__((visibility("default"))) NSString *const PKPaymentNetworkMir = @"Mir";
__attribute__((visibility("default"))) NSString *const PKPaymentNetworkNanaco = @"nanaco";
__attribute__((visibility("default"))) NSString *const PKPaymentNetworkWaon = @"WAON";
