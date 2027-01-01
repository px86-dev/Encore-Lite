// Build this on macOS with the same generated script as the release library.
// The network policy cancels all external requests. Fixtures use only data: URLs.
#define ENCORE_GROK_TEST 1
#import <AppKit/AppKit.h>
#import "../../shims/mobile/grok/GrokWeb.m"
#include "Fixture.inc"

static BOOL waitFor(BOOL (^result)(void)) {
    NSDate *end=[NSDate dateWithTimeIntervalSinceNow:5];
    while (!result() && end.timeIntervalSinceNow>0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.04]];
    return result();
}

@interface Offline : NSObject<WKNavigationDelegate>
@property(nonatomic) unsigned count;
@end
@implementation Offline
- (void)webView:(WKWebView *)web decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))handler {
    self.count++;
    handler(WKNavigationActionPolicyCancel);
}
@end

static WKWebView *browser(void) {
    WKWebViewConfiguration *cfg=[WKWebViewConfiguration new];
    cfg.websiteDataStore=WKWebsiteDataStore.nonPersistentDataStore;
    return [[WKWebView alloc] initWithFrame:NSMakeRect(0,0,440,700) configuration:cfg];
}

static void request(WKWebView *web, NSString *url) {
    Offline *delegate=[Offline new];
    web.navigationDelegate=delegate;
    [web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:url]]];
    assert(waitFor(^BOOL{return delegate.count>0;}));
    web.navigationDelegate=nil;
}

static void scenarios(BOOL eligible, BOOL deny, BOOL adaptive) {
    WKWebView *web=browser();
    WKUserContentController *controller=web.configuration.userContentController;
    [controller addUserScript:[[WKUserScript alloc] initWithSource:(adaptive?NewMock:Mock) injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
    [controller addUserScript:[[WKUserScript alloc] initWithSource:(adaptive?NewFixture:Fixture) injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
    NSString *html=[NSString stringWithFormat:@"<!doctype html><meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none';connect-src data:;script-src %@ data:\">"
          "<script async src='data:text/javascript,)'></script><script async src='data:text/javascript,)'></script>",deny?@"":@"'unsafe-inline'"];
    NSURL *url=[NSURL URLWithString:eligible?@"https://grok.com/":@"https://grok.com.invalid/"];
    [web loadHTMLString:html baseURL:url];
    assert(waitFor(^BOOL{return !web.loading;}));
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.4]];
    __block id actual=nil;
    [web evaluateJavaScript:@"[window.runs||0,window.joinOK||false,window.originalOK||false,document.scripts.length,!!Promise.withResolvers,window.console.error===window.keepConsole]" completionHandler:^(id v,NSError *e){actual=v;}];
    assert(waitFor(^BOOL{return actual!=nil;}));
    BOOL success=eligible&&!deny;
    fprintf(stdout,"eligible=%d deny=%d %s\n",eligible,deny,[actual description].UTF8String); fflush(stdout);
    assert([actual[0] isEqual:@(success)] && [actual[1] isEqual:@(success)] && [actual[2] isEqual:@(success)]);
    assert([actual[3] isEqual:@2] && [actual[4] isEqual:@(eligible)] && [actual[5] isEqual:@YES]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];[NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        assert(acceptsGrok(@"ai.x.GrokApp",@"app"));
        assert(!acceptsGrok(@"ai.x.GrokApp",@"appex"));
        assert(!acceptsGrok(@"ai.x.GrokApp.Widget",@"app"));
        assert(!acceptsGrok(@"com.openai.chat",@"app"));
        assert(!acceptsGrok(nil,@"app"));
        assert(encoreGrokVersionMatches("16.3.1","22.3.0"));
        assert(encoreGrokVersionMatches("16.0","22.0.0"));
        assert(encoreGrokVersionMatches(NULL,"22.3.0"));
        assert(!encoreGrokVersionMatches("16.4","22.4.0"));
        assert(!encoreGrokVersionMatches("17.0","23.0.0"));
        assert(!encoreGrokVersionMatches("15.7","21.6.0"));
        assert(!encoreGrokVersionMatches(NULL,NULL));
        assert(installGrokWeb()); assert(installGrokWeb());
        WKWebView *web=browser();
        WKUserContentController *c=web.configuration.userContentController;
        [c addUserScript:[[WKUserScript alloc] initWithSource:@"window.kept=true;" injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
        request(web,@"http://example.invalid/");
        assert(c.userScripts.count==1);
        request(web,@"https://example.invalid/");
        assert(c.userScripts.count==2);
        NSString *template=[NSString stringWithUTF8String:EncoreGrokPage];
        NSUInteger mark=[template rangeOfString:@"__GROK_SESSION__"].location;
        NSString *injected=c.userScripts[1].source;
        NSString *nonce=[injected substringWithRange:NSMakeRange(mark,36)];
        assert([[NSUUID alloc] initWithUUIDString:nonce]);
        assert([injected isEqualToString:[template stringByReplacingOccurrencesOfString:@"__GROK_SESSION__" withString:nonce]]);
        assert(c.userScripts[1].isForMainFrameOnly && c.userScripts[1].injectionTime==WKUserScriptInjectionTimeAtDocumentStart);
        request(web,@"https://example.invalid/again");assert(c.userScripts.count==2);
        [c removeAllUserScripts];request(web,@"https://example.invalid/");assert(c.userScripts.count==1);
        puts("PASS identity, versions, preservation, dynamic method installation, no duplicate injection");
        scenarios(YES,NO,NO); scenarios(NO,NO,NO); scenarios(YES,YES,NO);
        scenarios(YES,NO,YES); scenarios(YES,YES,YES);
        puts("PASS renamed synthetic chunk with class static init and lookbehind in WebKit, CSP respected");
        puts("PASS offline WebKit fixture, exact case, original script identity, native restoration, unrelated page, CSP");
        Class old=objc_allocateClassPair(NSObject.class,"GWKCEntry",0);assert(old);objc_registerClassPair(old);
        WKWebView *legacy=browser();request(legacy,@"https://example.invalid/");
        assert(legacy.configuration.userContentController.userScripts.count==0);
        puts("PASS legacy standalone compatibility tweak takes precedence");
    }
    return 0;
}
