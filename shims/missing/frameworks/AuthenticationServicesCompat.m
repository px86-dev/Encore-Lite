// iOS 17 AuthenticationServices classes and methods on iOS 16. iOS 16 hands
// passkeys to no third-party provider, so the passkey objects only hold what
// they are given. Methods on iOS 16's own classes are added at run time, so
// this file has no link dependency on the framework.
#import <AuthenticationServices/AuthenticationServices.h>
#import <objc/runtime.h>

#define ENCORE_CODE_OBJECT(c, key) _##key = [c decodeObjectOfClass:[NSData class] forKey:@#key]
#define ENCORE_CODE_STRING(c, key) _##key = [c decodeObjectOfClass:[NSString class] forKey:@#key]
#define ENCORE_STORE(c, key) [c encodeObject:_##key forKey:@#key]

static NSError *EncoreError(NSString *domain, NSInteger code, NSString *reason) {
    return [NSError errorWithDomain:domain code:code userInfo:@{NSLocalizedDescriptionKey: reason}];
}

#pragma mark - Credential identities and requests

@implementation ASPasskeyCredentialIdentity
@synthesize rank = _rank;

- (instancetype)initWithRelyingPartyIdentifier:(NSString *)relyingPartyIdentifier userName:(NSString *)userName
                                  credentialID:(NSData *)credentialID userHandle:(NSData *)userHandle
                              recordIdentifier:(NSString *)recordIdentifier {
    if ((self = [super init])) {
        _relyingPartyIdentifier = [relyingPartyIdentifier copy];
        _userName = [userName copy];
        _credentialID = [credentialID copy];
        _userHandle = [userHandle copy];
        _recordIdentifier = [recordIdentifier copy];
    }
    return self;
}

+ (instancetype)identityWithRelyingPartyIdentifier:(NSString *)relyingPartyIdentifier userName:(NSString *)userName
                                      credentialID:(NSData *)credentialID userHandle:(NSData *)userHandle
                                  recordIdentifier:(NSString *)recordIdentifier {
    return [[self alloc] initWithRelyingPartyIdentifier:relyingPartyIdentifier userName:userName
                                           credentialID:credentialID userHandle:userHandle
                                       recordIdentifier:recordIdentifier];
}

- (NSString *)user { return _userName; }

- (ASCredentialServiceIdentifier *)serviceIdentifier {
    return [[NSClassFromString(@"ASCredentialServiceIdentifier") alloc]
        initWithIdentifier:_relyingPartyIdentifier type:ASCredentialServiceIdentifierTypeDomain];
}

+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        ENCORE_CODE_STRING(coder, relyingPartyIdentifier);
        ENCORE_CODE_STRING(coder, userName);
        ENCORE_CODE_STRING(coder, recordIdentifier);
        ENCORE_CODE_OBJECT(coder, credentialID);
        ENCORE_CODE_OBJECT(coder, userHandle);
        _rank = [coder decodeIntegerForKey:@"rank"];
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    ENCORE_STORE(coder, relyingPartyIdentifier);
    ENCORE_STORE(coder, userName);
    ENCORE_STORE(coder, recordIdentifier);
    ENCORE_STORE(coder, credentialID);
    ENCORE_STORE(coder, userHandle);
    [coder encodeInteger:_rank forKey:@"rank"];
}
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

@implementation ASPasskeyCredentialRequest {
    ASPasskeyCredentialIdentity *_identity;
}
@synthesize userVerificationPreference = _userVerificationPreference;

- (instancetype)initWithCredentialIdentity:(ASPasskeyCredentialIdentity *)credentialIdentity
                            clientDataHash:(NSData *)clientDataHash
                userVerificationPreference:(ASAuthorizationPublicKeyCredentialUserVerificationPreference)preference
                       supportedAlgorithms:(NSArray<NSNumber *> *)supportedAlgorithms {
    if ((self = [super init])) {
        _identity = credentialIdentity;
        _clientDataHash = [clientDataHash copy];
        _userVerificationPreference = [preference copy];
        _supportedAlgorithms = [supportedAlgorithms copy];
    }
    return self;
}
// iOS 18 variants; iOS 16 runs no WebAuthn extensions, so the inputs are dropped.
- (instancetype)initWithCredentialIdentity:(ASPasskeyCredentialIdentity *)credentialIdentity
                            clientDataHash:(NSData *)clientDataHash
                userVerificationPreference:(ASAuthorizationPublicKeyCredentialUserVerificationPreference)preference
                       supportedAlgorithms:(NSArray<NSNumber *> *)supportedAlgorithms
                   assertionExtensionInput:(ASPasskeyAssertionCredentialExtensionInput *)input {
    return [self initWithCredentialIdentity:credentialIdentity clientDataHash:clientDataHash
                 userVerificationPreference:preference supportedAlgorithms:supportedAlgorithms];
}
- (instancetype)initWithCredentialIdentity:(ASPasskeyCredentialIdentity *)credentialIdentity
                            clientDataHash:(NSData *)clientDataHash
                userVerificationPreference:(ASAuthorizationPublicKeyCredentialUserVerificationPreference)preference
                       supportedAlgorithms:(NSArray<NSNumber *> *)supportedAlgorithms
                registrationExtensionInput:(ASPasskeyRegistrationCredentialExtensionInput *)input {
    return [self initWithCredentialIdentity:credentialIdentity clientDataHash:clientDataHash
                 userVerificationPreference:preference supportedAlgorithms:supportedAlgorithms];
}
+ (instancetype)requestWithCredentialIdentity:(ASPasskeyCredentialIdentity *)credentialIdentity
                               clientDataHash:(NSData *)clientDataHash
                   userVerificationPreference:(ASAuthorizationPublicKeyCredentialUserVerificationPreference)preference
                          supportedAlgorithms:(NSArray<NSNumber *> *)supportedAlgorithms {
    return [[self alloc] initWithCredentialIdentity:credentialIdentity clientDataHash:clientDataHash
                         userVerificationPreference:preference supportedAlgorithms:supportedAlgorithms];
}
- (ASCredentialRequestType)type { return ASCredentialRequestTypePasskeyAssertion; }
- (id<ASCredentialIdentity>)credentialIdentity { return _identity; }

+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        _identity = [coder decodeObjectOfClass:[ASPasskeyCredentialIdentity class] forKey:@"identity"];
        ENCORE_CODE_OBJECT(coder, clientDataHash);
        ENCORE_CODE_STRING(coder, userVerificationPreference);
        _supportedAlgorithms = [coder decodeObjectOfClasses:[NSSet setWithObjects:[NSArray class], [NSNumber class], nil]
                                                     forKey:@"supportedAlgorithms"];
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:_identity forKey:@"identity"];
    ENCORE_STORE(coder, clientDataHash);
    ENCORE_STORE(coder, userVerificationPreference);
    ENCORE_STORE(coder, supportedAlgorithms);
}
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

@implementation ASPasswordCredentialRequest {
    ASPasswordCredentialIdentity *_identity;
}
- (instancetype)initWithCredentialIdentity:(ASPasswordCredentialIdentity *)credentialIdentity {
    if ((self = [super init])) _identity = credentialIdentity;
    return self;
}
+ (instancetype)requestWithCredentialIdentity:(ASPasswordCredentialIdentity *)credentialIdentity {
    return [[self alloc] initWithCredentialIdentity:credentialIdentity];
}
- (ASCredentialRequestType)type { return ASCredentialRequestTypePassword; }
- (id<ASCredentialIdentity>)credentialIdentity { return (id)_identity; }
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    Class identity = NSClassFromString(@"ASPasswordCredentialIdentity");
    return [self initWithCredentialIdentity:[coder decodeObjectOfClass:identity forKey:@"identity"]];
}
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeObject:_identity forKey:@"identity"]; }
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

#pragma mark - Passkey results

@implementation ASPasskeyAssertionCredential
- (instancetype)initWithUserHandle:(NSData *)userHandle relyingParty:(NSString *)relyingParty
                         signature:(NSData *)signature clientDataHash:(NSData *)clientDataHash
                 authenticatorData:(NSData *)authenticatorData credentialID:(NSData *)credentialID {
    if ((self = [super init])) {
        _userHandle = [userHandle copy];
        _relyingParty = [relyingParty copy];
        _signature = [signature copy];
        _clientDataHash = [clientDataHash copy];
        _authenticatorData = [authenticatorData copy];
        _credentialID = [credentialID copy];
    }
    return self;
}
- (instancetype)initWithUserHandle:(NSData *)userHandle relyingParty:(NSString *)relyingParty
                         signature:(NSData *)signature clientDataHash:(NSData *)clientDataHash
                 authenticatorData:(NSData *)authenticatorData credentialID:(NSData *)credentialID
                   extensionOutput:(ASPasskeyAssertionCredentialExtensionOutput *)extensionOutput {
    return [self initWithUserHandle:userHandle relyingParty:relyingParty signature:signature
                     clientDataHash:clientDataHash authenticatorData:authenticatorData credentialID:credentialID];
}
+ (instancetype)credentialWithUserHandle:(NSData *)userHandle relyingParty:(NSString *)relyingParty
                               signature:(NSData *)signature clientDataHash:(NSData *)clientDataHash
                       authenticatorData:(NSData *)authenticatorData credentialID:(NSData *)credentialID {
    return [[self alloc] initWithUserHandle:userHandle relyingParty:relyingParty signature:signature
                             clientDataHash:clientDataHash authenticatorData:authenticatorData
                               credentialID:credentialID];
}
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        ENCORE_CODE_STRING(coder, relyingParty);
        ENCORE_CODE_OBJECT(coder, userHandle);
        ENCORE_CODE_OBJECT(coder, signature);
        ENCORE_CODE_OBJECT(coder, clientDataHash);
        ENCORE_CODE_OBJECT(coder, authenticatorData);
        ENCORE_CODE_OBJECT(coder, credentialID);
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    ENCORE_STORE(coder, relyingParty);
    ENCORE_STORE(coder, userHandle);
    ENCORE_STORE(coder, signature);
    ENCORE_STORE(coder, clientDataHash);
    ENCORE_STORE(coder, authenticatorData);
    ENCORE_STORE(coder, credentialID);
}
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

@implementation ASPasskeyRegistrationCredential
- (instancetype)initWithRelyingParty:(NSString *)relyingParty clientDataHash:(NSData *)clientDataHash
                        credentialID:(NSData *)credentialID attestationObject:(NSData *)attestationObject {
    if ((self = [super init])) {
        _relyingParty = [relyingParty copy];
        _clientDataHash = [clientDataHash copy];
        _credentialID = [credentialID copy];
        _attestationObject = [attestationObject copy];
    }
    return self;
}
- (instancetype)initWithRelyingParty:(NSString *)relyingParty clientDataHash:(NSData *)clientDataHash
                        credentialID:(NSData *)credentialID attestationObject:(NSData *)attestationObject
                     extensionOutput:(ASPasskeyRegistrationCredentialExtensionOutput *)extensionOutput {
    return [self initWithRelyingParty:relyingParty clientDataHash:clientDataHash credentialID:credentialID
                    attestationObject:attestationObject];
}
+ (instancetype)credentialWithRelyingParty:(NSString *)relyingParty clientDataHash:(NSData *)clientDataHash
                              credentialID:(NSData *)credentialID attestationObject:(NSData *)attestationObject {
    return [[self alloc] initWithRelyingParty:relyingParty clientDataHash:clientDataHash
                                 credentialID:credentialID attestationObject:attestationObject];
}
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        ENCORE_CODE_STRING(coder, relyingParty);
        ENCORE_CODE_OBJECT(coder, clientDataHash);
        ENCORE_CODE_OBJECT(coder, credentialID);
        ENCORE_CODE_OBJECT(coder, attestationObject);
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    ENCORE_STORE(coder, relyingParty);
    ENCORE_STORE(coder, clientDataHash);
    ENCORE_STORE(coder, credentialID);
    ENCORE_STORE(coder, attestationObject);
}
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

#pragma mark - Settings

// iOS 16 has no call that opens or turns on these settings.
@implementation ASSettingsHelper
static void EncoreSettingsUnavailable(void (^completion)(NSError *)) {
    if (!completion) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        completion(EncoreError(NSCocoaErrorDomain, NSFeatureUnsupportedError,
                               @"Open Settings > Passwords to change this."));
    });
}
+ (void)openCredentialProviderAppSettingsWithCompletionHandler:(void (^)(NSError *))completionHandler {
    EncoreSettingsUnavailable(completionHandler);
}
+ (void)openVerificationCodeAppSettingsWithCompletionHandler:(void (^)(NSError *))completionHandler {
    EncoreSettingsUnavailable(completionHandler);
}
+ (void)requestToTurnOnCredentialProviderExtensionWithCompletionHandler:(void (^)(BOOL))completionHandler {
    if (completionHandler) dispatch_async(dispatch_get_main_queue(), ^{ completionHandler(NO); });
}
@end

#pragma mark - Web authentication callbacks

@implementation ASWebAuthenticationSessionCallback {
    NSString *_scheme;
    NSString *_host;
    NSString *_path;
}
- (instancetype)initEncoreScheme:(NSString *)scheme host:(NSString *)host path:(NSString *)path {
    if ((self = [super init])) {
        _scheme = [scheme copy];
        _host = [host copy];
        _path = [path copy];
    }
    return self;
}
+ (instancetype)callbackWithCustomScheme:(NSString *)customScheme {
    return [[self alloc] initEncoreScheme:customScheme host:nil path:nil];
}
+ (instancetype)callbackWithHTTPSHost:(NSString *)host path:(NSString *)path {
    return [[self alloc] initEncoreScheme:nil host:host path:path];
}
- (BOOL)matchesURL:(NSURL *)url {
    if (_scheme) return url.scheme && [url.scheme caseInsensitiveCompare:_scheme] == NSOrderedSame;
    NSString *wanted = [_path hasPrefix:@"/"] ? _path : [@"/" stringByAppendingString:_path ?: @""];
    NSString *path = url.path.length ? url.path : @"/";
    return url.scheme && [url.scheme caseInsensitiveCompare:@"https"] == NSOrderedSame
        && url.host && [url.host caseInsensitiveCompare:_host] == NSOrderedSame
        && [path isEqualToString:wanted];
}
- (NSString *)encoreScheme { return _scheme; }
@end

#import "WebSignIn.h"

#pragma mark - Credential identity store

// iOS 16 stores password identities only; other kinds are left out.
static NSArray *EncorePasswordIdentities(NSArray *entries) {
    Class password = NSClassFromString(@"ASPasswordCredentialIdentity");
    return [entries filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id entry, NSDictionary *bindings) {
        return [entry isKindOfClass:password];
    }]];
}

typedef void (^EncoreStoreCompletion)(BOOL, NSError *);

static void EncoreSaveEntries(ASCredentialIdentityStore *self, SEL command, NSArray *entries,
                              EncoreStoreCompletion completion) {
    [self saveCredentialIdentities:EncorePasswordIdentities(entries) completion:completion];
}
static void EncoreRemoveEntries(ASCredentialIdentityStore *self, SEL command, NSArray *entries,
                                EncoreStoreCompletion completion) {
    [self removeCredentialIdentities:EncorePasswordIdentities(entries) completion:completion];
}
static void EncoreReplaceEntries(ASCredentialIdentityStore *self, SEL command, NSArray *entries,
                                 EncoreStoreCompletion completion) {
    [self replaceCredentialIdentitiesWithIdentities:EncorePasswordIdentities(entries) completion:completion];
}
// iOS 16 cannot read identities back.
static void EncoreGetEntries(id self, SEL command, id service, NSInteger types, void (^completion)(NSArray *)) {
    if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(@[]); });
}

__attribute__((constructor)) static void EncoreInstallAuthenticationMethods(void) {
    // Apps using these classes link the framework, so it is loaded by now.
    Class session = objc_getClass("ASWebAuthenticationSession");
    if (session) {
        class_addMethod(session, sel_registerName("initWithURL:callback:completionHandler:"),
                        (IMP)EncoreInitWithCallback, "@@:@@@?");
        class_addMethod(session, sel_registerName("setAdditionalHeaderFields:"), (IMP)EncoreSetHeaders, "v@:@");
        class_addMethod(session, sel_registerName("additionalHeaderFields"), (IMP)EncoreHeaders, "@@:");
    }
    Class store = objc_getClass("ASCredentialIdentityStore");
    if (store) {
        class_addMethod(store, sel_registerName("saveCredentialIdentityEntries:completion:"),
                        (IMP)EncoreSaveEntries, "v@:@@?");
        class_addMethod(store, sel_registerName("removeCredentialIdentityEntries:completion:"),
                        (IMP)EncoreRemoveEntries, "v@:@@?");
        class_addMethod(store, sel_registerName("replaceCredentialIdentityEntries:completion:"),
                        (IMP)EncoreReplaceEntries, "v@:@@?");
        class_addMethod(store,
                        sel_registerName("getCredentialIdentitiesForService:credentialIdentityTypes:completionHandler:"),
                        (IMP)EncoreGetEntries, "v@:@q@?");
    }
}
