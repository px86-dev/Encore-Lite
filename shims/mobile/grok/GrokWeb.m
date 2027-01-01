// Linked into the iOS 16 compatibility library. Resolve WebKit classes at
// runtime so unrelated apps and extensions never need to link or load it.
#import <Foundation/Foundation.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include "Version.h"
#include "GrokPage.inc"

static char attachedKey;
typedef WKNavigation *(*GrokRequest)(WKWebView *, SEL, NSURLRequest *);
static GrokRequest originalRequest;

static BOOL acceptsGrok(NSString *identifier, NSString *extension) {
    return [identifier isEqualToString:@"ai.x.GrokApp"] && [extension isEqualToString:@"app"];
}

static void addCompatibility(WKUserContentController *controller) {
    if (!controller || !NSThread.isMainThread) return;
    WKUserScript *script=objc_getAssociatedObject(controller,&attachedKey);
    if (script) {
        for (WKUserScript *item in controller.userScripts)
            if (item==script || [item.source isEqualToString:script.source]) return;
    } else {
        Class cls=objc_lookUpClass("WKUserScript");
        if (!cls) return;
        NSString *source=[NSString stringWithUTF8String:EncoreGrokPage];
        // Only this controller can reuse its signed cache entries after reload.
        source=[source stringByReplacingOccurrencesOfString:@"__GROK_SESSION__" withString:NSUUID.UUID.UUIDString];
        script=[[cls alloc] initWithSource:source injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                           forMainFrameOnly:YES];
        if (!script) return;
        objc_setAssociatedObject(controller,&attachedKey,script,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [controller addUserScript:script];
}

static WKNavigation *loadWithCompatibility(WKWebView *web, SEL selector, NSURLRequest *request) {
    // An installed standalone 0.1.x build owns the page until it is removed.
    @try {
        if (!objc_lookUpClass("GWKCEntry") && [request.URL.scheme.lowercaseString isEqualToString:@"https"])
            addCompatibility(web.configuration.userContentController);
    } @catch (__unused NSException *exception) {}
    return originalRequest(web,selector,request);
}

static BOOL installGrokWeb(void) {
    Class web=objc_lookUpClass("WKWebView");
    if (!web) return NO;
    Method load=class_getInstanceMethod(web,@selector(loadRequest:));
    if (!load || method_getNumberOfArguments(load)!=3) return NO;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        originalRequest=(GrokRequest)method_getImplementation(load);
        if (originalRequest)
            method_setImplementation(load,(IMP)loadWithCompatibility);
    });
    return originalRequest!=NULL;
}

#ifndef ENCORE_GROK_TEST
__attribute__((constructor))
static void installGrokIfNeeded(void) {
    @autoreleasepool {
        NSBundle *app=NSBundle.mainBundle;
        if (!acceptsGrok(app.bundleIdentifier,app.bundleURL.pathExtension) || !encoreGrokHostMatches()) return;
        if (!installGrokWeb()) {
            // Some hosts load WebKit after their embedded libraries.
            dispatch_async(dispatch_get_main_queue(),^{
                if (!installGrokWeb() && dlopen("/System/Library/Frameworks/WebKit.framework/WebKit",RTLD_LAZY|RTLD_LOCAL))
                    installGrokWeb();
            });
        }
    }
}
#endif
