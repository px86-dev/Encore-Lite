// ASWebAuthenticationSession.Callback (iOS 17.4) for iOS 17.0: the web sign-in part of
// shims/missing/frameworks/AuthenticationServicesCompat.m, whose other classes iOS 17.0 has.
#import <AuthenticationServices/AuthenticationServices.h>
#import <objc/runtime.h>

static NSError *EncoreError(NSString *domain, NSInteger code, NSString *text) {
    return [NSError errorWithDomain:domain code:code userInfo:@{NSLocalizedDescriptionKey: text}];
}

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

#import "../../../shims/missing/frameworks/WebSignIn.h"

__attribute__((constructor)) static void EncoreInstallWebCallback(void) {
    Class session = objc_getClass("ASWebAuthenticationSession");
    if (!session) return;
    class_addMethod(session, sel_registerName("initWithURL:callback:completionHandler:"), (IMP)EncoreInitWithCallback, "@@:@@@?");
    class_addMethod(session, sel_registerName("setAdditionalHeaderFields:"), (IMP)EncoreSetHeaders, "v@:@");
    class_addMethod(session, sel_registerName("additionalHeaderFields"), (IMP)EncoreHeaders, "@@:");
}
