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

static char EncoreRejectedHandler;

// iOS 17.0 cannot return an https redirect to the app. Fail when the session is
// started, through the completion handler only, so callers resume once.
static BOOL EncoreRejectedStart(id self, SEL command) {
    void (^handler)(NSURL *, NSError *) = objc_getAssociatedObject(self, &EncoreRejectedHandler);
    objc_setAssociatedObject(self, &EncoreRejectedHandler, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (handler) {
        dispatch_async(dispatch_get_main_queue(), ^{
            handler(nil, EncoreError(@"com.apple.AuthenticationServices.WebAuthenticationSession", 3,
                                     @"Signing in with an https callback needs a newer version of iOS."));
        });
    }
    return YES;
}

static Class EncoreRejectedClass(Class base) {
    static Class rejected;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        rejected = objc_allocateClassPair(base, "EncoreRejectedWebAuthenticationSession", 0);
        class_addMethod(rejected, sel_registerName("start"), (IMP)EncoreRejectedStart, "B@:");
        objc_registerClassPair(rejected);
    });
    return rejected;
}

__attribute__((ns_returns_retained))
static id EncoreInitWithCallback(__attribute__((ns_consumed)) id self, SEL command, NSURL *url,
                                 ASWebAuthenticationSessionCallback *callback,
                                 void (^handler)(NSURL *, NSError *)) {
    NSString *scheme = [callback encoreScheme];
    ASWebAuthenticationSession *session =
        [(ASWebAuthenticationSession *)self initWithURL:url callbackURLScheme:scheme completionHandler:handler];
    if (session && !scheme) {
        objc_setAssociatedObject(session, &EncoreRejectedHandler, handler, OBJC_ASSOCIATION_COPY_NONATOMIC);
        object_setClass(session, EncoreRejectedClass(object_getClass(session)));
    }
    return session;
}

static char EncoreAdditionalHeaderFieldsKey;

// iOS 17.0's ASWebAuthenticationSession cannot inject custom HTTP headers into
// the system authentication browser, but preserve the property value so callers
// reading session.additionalHeaderFields get back what they set.
static void EncoreSetHeaders(id self, SEL command, NSDictionary<NSString *, NSString *> *headers) {
    objc_setAssociatedObject(self, &EncoreAdditionalHeaderFieldsKey, headers, OBJC_ASSOCIATION_COPY_NONATOMIC);
}
static NSDictionary<NSString *, NSString *> *EncoreHeaders(id self, SEL command) {
    return objc_getAssociatedObject(self, &EncoreAdditionalHeaderFieldsKey);
}

__attribute__((constructor)) static void EncoreInstallWebCallback(void) {
    Class session = objc_getClass("ASWebAuthenticationSession");
    if (!session) return;
    class_addMethod(session, sel_registerName("initWithURL:callback:completionHandler:"), (IMP)EncoreInitWithCallback, "@@:@@@?");
    class_addMethod(session, sel_registerName("setAdditionalHeaderFields:"), (IMP)EncoreSetHeaders, "v@:@");
    class_addMethod(session, sel_registerName("additionalHeaderFields"), (IMP)EncoreHeaders, "@@:");
}
