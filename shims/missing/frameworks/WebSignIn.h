// Signing in with an https callback (ASWebAuthenticationSession.Callback.https, iOS 17.4), for AuthenticationServicesCompat.m and iOS 17's
// WebCallback.m. The system's own sign-in window belongs to Safari and only gives redirects to a custom scheme back to the app, so these
// sessions show the page in a web view of the app, which sees every address before it is opened (Trakt, issue 248). The address bar says
// where one is. Cookies are the app's, not Safari's. Needs EncoreError and ASWebAuthenticationSessionCallback's -matchesURL: above it.
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#include <dlfcn.h>
#import <objc/message.h>

typedef void (^EncoreSignInHandler)(NSURL *, NSError *);
static NSString *const kEncoreSignInDomain = @"com.apple.AuthenticationServices.WebAuthenticationSession";
enum { kEncoreSignInCanceled = 1, kEncoreSignInNoContext = 2, kEncoreSignInBadContext = 3 };
static char EncoreSignInKey, EncoreHeadersKey;

@interface EncoreSignInPage : UIViewController <WKNavigationDelegate, WKUIDelegate, UIAdaptivePresentationControllerDelegate>
@property (nonatomic, copy) NSURLRequest *request;
@property (nonatomic, strong) ASWebAuthenticationSessionCallback *callback;
@property (nonatomic, copy) EncoreSignInHandler handler;
@property (nonatomic) BOOL ephemeral;
@property (nonatomic, strong) WKWebView *web;
@end

@implementation EncoreSignInPage
- (void)finish:(NSURL *)url error:(NSError *)error {
    EncoreSignInHandler handler = self.handler;
    self.handler = nil;                                     // once
    if (!handler) return;
    [self.web stopLoading];
    UIViewController *shown = self.navigationController.presentingViewController;
    if (shown && !self.navigationController.isBeingDismissed) [shown dismissViewControllerAnimated:YES completion:^{ handler(url, error); }];
    else dispatch_async(dispatch_get_main_queue(), ^{ handler(url, error); });
}
- (void)cancel { [self finish:nil error:EncoreError(kEncoreSignInDomain, kEncoreSignInCanceled, @"The sign-in was canceled.")]; }
- (void)presentationControllerDidDismiss:(UIPresentationController *)controller { [self cancel]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
    WKWebViewConfiguration *how = [objc_getClass("WKWebViewConfiguration") new];
    if (self.ephemeral) how.websiteDataStore = [objc_getClass("WKWebsiteDataStore") nonPersistentDataStore];
    // The page would open in Safari on a newer iOS, and some refuse anything else.
    how.applicationNameForUserAgent = [NSString stringWithFormat:@"Version/%@ Mobile/15E148 Safari/604.1", UIDevice.currentDevice.systemVersion];
    WKWebView *web = [[objc_getClass("WKWebView") alloc] initWithFrame:self.view.bounds configuration:how];
    web.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    web.navigationDelegate = self; web.UIDelegate = self; web.allowsBackForwardNavigationGestures = YES;
    [self.view addSubview:web];
    self.web = web; self.title = self.request.URL.host;
    [web loadRequest:self.request];
}
- (void)webView:(WKWebView *)web didCommitNavigation:(WKNavigation *)navigation { self.title = web.URL.host; }
- (void)webView:(WKWebView *)web decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    NSURL *url = action.request.URL; NSString *scheme = url.scheme.lowercaseString;
    if ((!action.targetFrame || action.targetFrame.mainFrame) && [self.callback matchesURL:url]) { decide(WKNavigationActionPolicyCancel); [self finish:url error:nil]; return; }
    if (scheme && ![@[@"http", @"https", @"about", @"blob", @"data"] containsObject:scheme]) {
        decide(WKNavigationActionPolicyCancel);
        if (action.navigationType == WKNavigationTypeLinkActivated) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
        return;
    }
    decide(WKNavigationActionPolicyAllow);
}
// A page that asks for a window of its own gets this one.
- (WKWebView *)webView:(WKWebView *)web createWebViewWithConfiguration:(WKWebViewConfiguration *)how forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features {
    if (action.request.URL) [web loadRequest:action.request];
    return nil;
}
@end

@interface EncoreSignIn : NSObject
@property (nonatomic, copy) NSURL *url;
@property (nonatomic, strong) ASWebAuthenticationSessionCallback *callback;
@property (nonatomic, copy) EncoreSignInHandler handler;
@property (nonatomic, strong) EncoreSignInPage *page;
@end
@implementation EncoreSignIn
@end

static void EncoreSignInFails(EncoreSignIn *it, NSInteger code, NSString *why) {
    EncoreSignInHandler handler = it.handler; it.handler = nil;
    if (handler) dispatch_async(dispatch_get_main_queue(), ^{ handler(nil, EncoreError(kEncoreSignInDomain, code, why)); });
}

static BOOL EncoreSignInStart(ASWebAuthenticationSession *self, SEL command) {
    EncoreSignIn *it = objc_getAssociatedObject(self, &EncoreSignInKey);
    if (!it.handler || it.page) return NO;                  // a session starts once
    dispatch_block_t show = ^{
        id<ASWebAuthenticationPresentationContextProviding> provider = self.presentationContextProvider;
        UIWindow *window = provider ? [provider presentationAnchorForWebAuthenticationSession:self] : nil;
        UIViewController *from = window.rootViewController;
        while (from.presentedViewController && !from.presentedViewController.isBeingDismissed) from = from.presentedViewController;
        if (!from) { EncoreSignInFails(it, provider ? kEncoreSignInBadContext : kEncoreSignInNoContext, @"There is no window to sign in from."); return; }
        dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_LAZY);
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:it.url];
        [objc_getAssociatedObject(self, &EncoreHeadersKey) enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *value, BOOL *stop) { [request setValue:value forHTTPHeaderField:name]; }];
        EncoreSignInPage *page = [EncoreSignInPage new];
        page.request = request; page.callback = it.callback; page.ephemeral = self.prefersEphemeralWebBrowserSession;
        // The session lives until the answer is there, as the system's does.
        page.handler = ^(NSURL *url, NSError *error) { EncoreSignInHandler handler = it.handler; it.handler = nil; it.page = nil; (void)self; if (handler) handler(url, error); };
        it.page = page;
        UINavigationController *sheet = [[UINavigationController alloc] initWithRootViewController:page];
        sheet.presentationController.delegate = page;
        [from presentViewController:sheet animated:YES completion:nil];
    };
    if (NSThread.isMainThread) show(); else dispatch_async(dispatch_get_main_queue(), show);
    return YES;
}
static void EncoreSignInCancel(ASWebAuthenticationSession *self, SEL command) {
    EncoreSignIn *it = objc_getAssociatedObject(self, &EncoreSignInKey);
    dispatch_async(dispatch_get_main_queue(), ^{ [it.page cancel]; });
}
static BOOL EncoreSignInCanStart(id self, SEL command) {
    EncoreSignIn *it = objc_getAssociatedObject(self, &EncoreSignInKey);
    return it.handler && !it.page;
}

static Class EncoreSignInClass(Class base) {
    static Class ours;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        ours = objc_allocateClassPair(base, "EncoreWebAuthenticationSession", 0);
        class_addMethod(ours, @selector(start), (IMP)EncoreSignInStart, "B@:");
        class_addMethod(ours, @selector(cancel), (IMP)EncoreSignInCancel, "v@:");
        class_addMethod(ours, sel_registerName("canStart"), (IMP)EncoreSignInCanStart, "B@:");
        objc_registerClassPair(ours);
    });
    return ours;
}

__attribute__((ns_returns_retained))
static id EncoreInitWithCallback(__attribute__((ns_consumed)) id self, SEL command, NSURL *url,
                                 ASWebAuthenticationSessionCallback *callback, EncoreSignInHandler handler) {
    NSString *scheme = [callback encoreScheme];
    ASWebAuthenticationSession *session =
        [(ASWebAuthenticationSession *)self initWithURL:url callbackURLScheme:scheme completionHandler:handler];
    if (session && !scheme) {
        EncoreSignIn *it = [EncoreSignIn new];
        it.url = url; it.callback = callback; it.handler = handler;
        objc_setAssociatedObject(session, &EncoreSignInKey, it, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        object_setClass(session, EncoreSignInClass(object_getClass(session)));
    }
    return session;
}

// Extra headers for the first request (iOS 17.4). The system's window cannot send them, this one does.
static void EncoreSetHeaders(id self, SEL command, NSDictionary *headers) { objc_setAssociatedObject(self, &EncoreHeadersKey, headers, OBJC_ASSOCIATION_COPY_NONATOMIC); }
static id EncoreHeaders(id self, SEL command) { return objc_getAssociatedObject(self, &EncoreHeadersKey); }
