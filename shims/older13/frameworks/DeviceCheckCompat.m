// iOS 14 DeviceCheck App Attest surface for the isolated iOS 13.1 build.
// Never include the SDK DeviceCheck header here; the standalone class matches its selectors.
#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>

@interface DCAppAttestService : NSObject
+ (instancetype)sharedService;
- (BOOL)isSupported;
- (void)generateKeyWithCompletionHandler:
    (void (^)(NSString *keyId, NSError *error))completionHandler;
- (void)attestKey:(NSString *)keyId
    clientDataHash:(NSData *)clientDataHash
    completionHandler:(void (^)(NSData *attestationObject, NSError *error))completionHandler;
- (void)generateAssertion:(NSString *)keyId
    clientDataHash:(NSData *)clientDataHash
    completionHandler:(void (^)(NSData *assertionObject, NSError *error))completionHandler;
@end

static NSError *EncoreAppAttestUnsupportedError(void) {
    return [NSError errorWithDomain:@"DCErrorDomain"
                               code:1 // DCErrorFeatureUnsupported
                           userInfo:nil];
}

@implementation DCAppAttestService

+ (instancetype)sharedService {
    static DCAppAttestService *service;
    @synchronized(self) {
        if (!service) service = [[self alloc] init];
    }
    return service;
}

- (BOOL)isSupported {
    return NO;
}

- (void)generateKeyWithCompletionHandler:
    (void (^)(NSString *keyId, NSError *error))completionHandler {
    if (!completionHandler) return;
    NSError *error = EncoreAppAttestUnsupportedError();
    dispatch_async(dispatch_get_main_queue(), ^{
        completionHandler(nil, error);
    });
}

- (void)attestKey:(NSString *)keyId
    clientDataHash:(NSData *)clientDataHash
    completionHandler:(void (^)(NSData *attestationObject, NSError *error))completionHandler {
    if (!completionHandler) return;
    NSError *error = EncoreAppAttestUnsupportedError();
    dispatch_async(dispatch_get_main_queue(), ^{
        completionHandler(nil, error);
    });
}

- (void)generateAssertion:(NSString *)keyId
    clientDataHash:(NSData *)clientDataHash
    completionHandler:(void (^)(NSData *assertionObject, NSError *error))completionHandler {
    if (!completionHandler) return;
    NSError *error = EncoreAppAttestUnsupportedError();
    dispatch_async(dispatch_get_main_queue(), ^{
        completionHandler(nil, error);
    });
}

@end
