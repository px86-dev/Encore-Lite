// clang -fobjc-arc -Wall -Werror -framework Foundation tweak/tests/StoreVersion.m -o /tmp/version && /tmp/version
// Exercise the two appstored entry points without loading Apple's private framework or sending requests.
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <objc/runtime.h>
#import "../DecryptDayMode.h"
static BOOL compatibility = YES;
static ELDecryptDayMode mode = ELDecryptDayOff;
#define dlopen(path, flags) ((void)0)
#define objc_getClass(name) NSClassFromString([@"Mock" stringByAppendingString:@(name)])
#define access(path, flags) (compatibility ? -1 : 0)
#define ELDecryptDay() mode
#import "../installer/EncoreInstaller.m"
#undef ELDecryptDay
#undef access
#undef objc_getClass
#undef dlopen
#include <assert.h>
#import "../../shims/common/SystemVersion.h"

@interface MockAMSDevice : NSObject
@end
@implementation MockAMSDevice
+ (NSString *)productVersion { return @"16.3.1"; }
+ (NSString *)buildVersion { return @"20D67"; }
@end

@interface MockAMSURLSession : NSObject
@end
@implementation MockAMSURLSession
- (id)dataTaskWithRequest:(NSURLRequest *)request { return request; }
- (id)dataTaskWithRequest:(NSURLRequest *)request completionHandler:(id)handler { return request; }
@end

static NSString *const agent = @"appstored/1 iOS/16.3.1 model/iPhone10,6 build/20D67";
static NSString *const newer = @"appstored/1 iOS/18.7 model/iPhone10,6 build/22H20";

static NSMutableURLRequest *makeRequest(NSString *url) {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
    request.HTTPMethod = @"POST";
    [request setValue:agent forHTTPHeaderField:@"User-Agent"];
    return request;
}

static NSDictionary *asked(NSString *url, NSDictionary *body, NSPropertyListFormat format) {
    NSMutableURLRequest *request = makeRequest(url);
    request.HTTPBody = [NSPropertyListSerialization dataWithPropertyList:body format:format options:0 error:nil];
    NSURLRequest *result = withStoreVersion(request); NSPropertyListFormat actual;
    assert([[request valueForHTTPHeaderField:@"User-Agent"] isEqual:agent]);
    assert([[result valueForHTTPHeaderField:@"User-Agent"] isEqual:newer]);
    NSDictionary *parsed = [NSPropertyListSerialization propertyListWithData:result.HTTPBody options:0 format:&actual error:nil];
    assert(actual == format);
    if (result != request) assert([result valueForHTTPHeaderField:@"Content-Length"].integerValue == (NSInteger)result.HTTPBody.length);
    return parsed;
}

int main(void) {
    @autoreleasepool {
        hookStore();
        MockAMSURLSession *session = [MockAMSURLSession new];
        assert([[MockAMSDevice productVersion] isEqual:@"16.3.1"] && [[MockAMSDevice buildVersion] isEqual:@"20D67"]);
        NSString *buy = @"https://p25-buy.itunes.apple.com/WebObjects/MZBuy.woa/wa/buyProduct";
        NSDictionary *body = @{@"osVersion": @"16.3.1", @"mtOsVersion": @"16.3.1", @"osBuildNumber": @"20D67", @"salableAdamId": @1};
        for (NSString *url in @[
            @"https://p25-buy.itunes.apple.com/WebObjects/MZFinance.woa/wa/authenticate",
            @"https://buy.itunes.apple.com/WebObjects/MZBuy.woa/wa/authenticate?next=buyProduct",
            @"https://idmsa.apple.com/appleauth/auth/signin",
            @"https://amp-api-updates.apps.apple.com/v1/me/account",
            @"https://example.invalid/?next=https://buy.itunes.apple.com/WebObjects/MZBuy.woa/wa/buyProduct",
            @"https://buy.itunes.apple.com.invalid/WebObjects/MZBuy.woa/wa/buyProduct",
            @"https://notbuy.itunes.apple.com/WebObjects/MZBuy.woa/wa/buyProduct",
            @"http://buy.itunes.apple.com/WebObjects/MZBuy.woa/wa/buyProduct"
        ]) {
            NSMutableURLRequest *request = makeRequest(url);
            request.HTTPBody = [NSPropertyListSerialization dataWithPropertyList:body format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
            NSURLRequest *before = [request copy];
            assert([session dataTaskWithRequest:request] == request);
            assert([session dataTaskWithRequest:request completionHandler:nil] == request);
            assert([request.allHTTPHeaderFields isEqual:before.allHTTPHeaderFields] && [request.HTTPBody isEqual:before.HTTPBody]);
        }
        NSMutableURLRequest *updates = makeRequest(@"https://amp-api-updates.apps.apple.com/v1/catalog/cn/updates?l=zh-Hans");
        updates.HTTPBody = [@"{}" dataUsingEncoding:NSUTF8StringEncoding];
        NSURLRequest *result = [session dataTaskWithRequest:updates];
        assert([[result valueForHTTPHeaderField:@"User-Agent"] isEqual:newer] && [result.HTTPBody isEqual:updates.HTTPBody]);
        assert([[[session dataTaskWithRequest:updates completionHandler:nil] valueForHTTPHeaderField:@"User-Agent"] isEqual:newer]);
        for (NSNumber *format in @[@(NSPropertyListXMLFormat_v1_0), @(NSPropertyListBinaryFormat_v1_0)]) {
            NSDictionary *sent = asked(buy, body, format.unsignedIntegerValue);
            assert([sent[@"osVersion"] isEqual:@"18.7"] && [sent[@"mtOsVersion"] isEqual:@"18.7"] && [sent[@"osBuildNumber"] isEqual:@"22H20"]);
            assert(!sent[@"mtOsBuildNumber"] && [sent[@"salableAdamId"] isEqual:@1]);
            assert([asked(@"https://buy.itunes.apple.com/WebObjects/MZBuy.woa/wa/buyProduct?x=1", body, format.unsignedIntegerValue) isEqual:sent]);
        }
        compatibility = NO;
        NSURLRequest *purchase = makeRequest(buy);
        assert(withStoreVersion(purchase) == purchase && withStoreVersion(updates) == updates);
        mode = ELDecryptDayAll;
        assert([[withStoreVersion(updates) valueForHTTPHeaderField:@"User-Agent"] containsString:@"iOS/27.2"]);
        NSURLRequest *login = makeRequest(@"https://buy.itunes.apple.com/WebObjects/MZFinance.woa/wa/authenticate");
        assert(withStoreVersion(login) == login);
        mode = ELDecryptDayNewest;
        assert(withStoreVersion(updates) == updates);
        compatibility = YES;
        assert([[withStoreVersion(updates) valueForHTTPHeaderField:@"User-Agent"] isEqual:newer]);
        assert(ELAppleIdentifier(@"com.apple.AppStoreConnect") && ELAppleIdentifier(@"COM.Apple.x") && !ELAppleIdentifier(@"com.apples.reader") && !ELAppleIdentifier(@1));
        assert(ELVersionNumber(@"16.4") > ELVersionNumber(@"16.3.1") && ELVersionNumber(@"16.3.2") > ELVersionNumber(@"16.3.1") && !ELVersionNumber(@"16.bad"));
        puts("Store version passed");
    }
}
