// StoreKit classes and product keys introduced after iOS 13, provided as
// non-trapping data holders/no-op UI hooks for apps linked against newer SDKs.
#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>

NSString * const SKStoreProductParameterAdNetworkSourceAppStoreIdentifier = @"adNetworkSourceAppStoreIdentifier";
NSString * const SKStoreProductParameterAdNetworkVersion = @"adNetworkPayloadVersion";
NSString * const SKStoreProductParameterCustomProductPageIdentifier = @"ppid";

@interface SKAdImpression : NSObject
@property (nonatomic, strong) NSNumber *sourceAppStoreItemIdentifier;
@property (nonatomic, strong) NSNumber *advertisedAppStoreItemIdentifier;
@property (nonatomic, copy) NSString *adNetworkIdentifier;
@property (nonatomic, strong) NSNumber *adCampaignIdentifier;
@property (nonatomic, strong) NSNumber *sourceIdentifier;
@property (nonatomic, copy) NSString *adImpressionIdentifier;
@property (nonatomic, copy) NSString *adType;
@property (nonatomic, copy) NSString *adDescription;
@property (nonatomic, copy) NSString *adPurchaserName;
@property (nonatomic, strong) NSNumber *timestamp;
@property (nonatomic, copy) NSString *signature;
@property (nonatomic, copy) NSString *version;
- (instancetype)initWithSourceAppStoreItemIdentifier:(NSNumber *)sourceAppStoreItemIdentifier
                 advertisedAppStoreItemIdentifier:(NSNumber *)advertisedAppStoreItemIdentifier
                              adNetworkIdentifier:(NSString *)adNetworkIdentifier
                             adCampaignIdentifier:(NSNumber *)adCampaignIdentifier
                           adImpressionIdentifier:(NSString *)adImpressionIdentifier
                                       timestamp:(NSNumber *)timestamp
                                       signature:(NSString *)signature
                                         version:(NSString *)version;
- (NSNumber *)advertiserTimestamp;
- (void)setAdvertiserTimestamp:(NSNumber *)advertiserTimestamp;
@end

@implementation SKAdImpression
- (instancetype)initWithSourceAppStoreItemIdentifier:(NSNumber *)sourceAppStoreItemIdentifier
                 advertisedAppStoreItemIdentifier:(NSNumber *)advertisedAppStoreItemIdentifier
                              adNetworkIdentifier:(NSString *)adNetworkIdentifier
                             adCampaignIdentifier:(NSNumber *)adCampaignIdentifier
                           adImpressionIdentifier:(NSString *)adImpressionIdentifier
                                       timestamp:(NSNumber *)timestamp
                                       signature:(NSString *)signature
                                         version:(NSString *)version {
    self = [super init];
    if (self) {
        _sourceAppStoreItemIdentifier = sourceAppStoreItemIdentifier;
        _advertisedAppStoreItemIdentifier = advertisedAppStoreItemIdentifier;
        _adNetworkIdentifier = [adNetworkIdentifier copy];
        _adCampaignIdentifier = adCampaignIdentifier;
        _adImpressionIdentifier = [adImpressionIdentifier copy];
        _timestamp = timestamp;
        _signature = [signature copy];
        _version = [version copy];
    }
    return self;
}
- (NSNumber *)advertiserTimestamp { return self.timestamp; }
- (void)setAdvertiserTimestamp:(NSNumber *)advertiserTimestamp { self.timestamp = advertiserTimestamp; }
@end

@protocol SKOverlayDelegate <NSObject>
@optional
- (void)storeOverlay:(id)overlay didFailToLoadWithError:(NSError *)error;
@end

@interface SKOverlayAppConfiguration : NSObject <NSCopying>
@property (nonatomic, copy) NSString *appIdentifier;
@property (nonatomic, assign) NSInteger position;
@property (nonatomic, assign) BOOL userDismissible;
@property (nonatomic, copy) NSString *campaignToken;
@property (nonatomic, copy) NSString *providerToken;
@property (nonatomic, copy) NSString *customProductPageIdentifier;
@property (nonatomic, copy) NSString *latestReleaseID;
- (instancetype)initWithAppIdentifier:(NSString *)appIdentifier position:(NSInteger)position;
- (void)setAdditionalValue:(id)value forKey:(NSString *)key;
- (id)additionalValueForKey:(NSString *)key;
- (void)setAdImpression:(id)impression;
@end

@implementation SKOverlayAppConfiguration {
    NSMutableDictionary<NSString *, id> *_additionalValues;
    id _adImpression;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _additionalValues = [NSMutableDictionary dictionary];
        _userDismissible = YES;
    }
    return self;
}

- (instancetype)initWithAppIdentifier:(NSString *)appIdentifier position:(NSInteger)position {
    self = [super init];
    if (self) {
        _appIdentifier = [appIdentifier copy];
        _position = position;
        _userDismissible = YES;
        _additionalValues = [NSMutableDictionary dictionary];
    }
    return self;
}

- (void)setAdditionalValue:(id)value forKey:(NSString *)key {
    if (!key || !_additionalValues) { return; }
    if (value) {
        _additionalValues[key] = value;
    } else {
        [_additionalValues removeObjectForKey:key];
    }
}

- (id)additionalValueForKey:(NSString *)key {
    if (!key) { return nil; }
    return _additionalValues[key];
}

- (void)setAdImpression:(id)impression {
    _adImpression = impression;
}

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    SKOverlayAppConfiguration *copy = [[[self class] alloc] initWithAppIdentifier:self.appIdentifier
                                                                       position:self.position];
    copy.userDismissible = self.userDismissible;
    copy.campaignToken = self.campaignToken;
    copy.providerToken = self.providerToken;
    copy.customProductPageIdentifier = self.customProductPageIdentifier;
    copy.latestReleaseID = self.latestReleaseID;
    if (_additionalValues.count > 0) {
        copy->_additionalValues = [_additionalValues mutableCopy];
    }
    copy->_adImpression = _adImpression;
    return copy;
}
@end

@interface SKOverlay : NSObject
@property (nonatomic, weak) id<SKOverlayDelegate> delegate;
@property (nonatomic, strong, readonly) id configuration;
- (instancetype)initWithConfiguration:(id)configuration;
- (void)presentInScene:(id)scene;
+ (void)dismissOverlayInScene:(id)scene;
+ (void)presentOverlay:(SKOverlay *)overlay inScene:(id)scene;
+ (instancetype)overlayWithConfiguration:(id)configuration;
@end

@implementation SKOverlay
- (instancetype)initWithConfiguration:(id)configuration {
    self = [super init];
    if (self) {
        _configuration = configuration;
    }
    return self;
}

- (void)presentInScene:(id)scene {
    (void)scene;
    id<SKOverlayDelegate> delegate = self.delegate;
    if (![delegate respondsToSelector:@selector(storeOverlay:didFailToLoadWithError:)]) { return; }
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        SKOverlay *strongSelf = weakSelf;
        if (!strongSelf) { return; }
        NSError *error = [NSError errorWithDomain:@"SKErrorDomain"
                                             code:0
                                         userInfo:@{NSLocalizedDescriptionKey: @"SKOverlay is unavailable on iOS 13."}];
        [delegate storeOverlay:strongSelf didFailToLoadWithError:error];
    });
}

+ (void)presentOverlay:(SKOverlay *)overlay inScene:(id)scene {
    [overlay presentInScene:scene];
}

+ (void)dismissOverlayInScene:(id)scene {
    (void)scene;
}

+ (instancetype)overlayWithConfiguration:(id)configuration {
    return [[self alloc] initWithConfiguration:configuration];
}
@end

@interface SKAdNetwork : NSObject
@end

@interface SKAdNetwork (EncoreLegacyImpressions)
+ (void)startImpression:(id)impression completionHandler:(void (^)(NSError *))completionHandler;
+ (void)endImpression:(id)impression completionHandler:(void (^)(NSError *))completionHandler;
@end

@implementation SKAdNetwork (EncoreLegacyImpressions)
+ (void)startImpression:(id)impression completionHandler:(void (^)(NSError *))completionHandler {
    (void)impression;
    if (completionHandler) {
        completionHandler([NSError errorWithDomain:@"SKErrorDomain"
                                              code:0
                                          userInfo:@{NSLocalizedDescriptionKey: @"SKAdNetwork impressions are unavailable on iOS 13."}]);
    }
}

+ (void)endImpression:(id)impression completionHandler:(void (^)(NSError *))completionHandler {
    (void)impression;
    if (completionHandler) {
        completionHandler([NSError errorWithDomain:@"SKErrorDomain"
                                              code:0
                                          userInfo:@{NSLocalizedDescriptionKey: @"SKAdNetwork impressions are unavailable on iOS 13."}]);
    }
}
@end
