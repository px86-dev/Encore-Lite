// clang -fobjc-arc -framework Foundation -framework CoreHaptics tests/mobile/HapticPattern.m -o /tmp/HapticPattern
// Run with optional paths to additional .ahap files. No haptic engine or playback is needed.
#import "../../shims/older15/uikit/HapticPattern15.h"
#include <assert.h>

static unsigned destroyed;
static unsigned decoded;

@interface TestPattern : NSObject
@property(nonatomic, copy) NSDictionary *definition;
@end

@implementation TestPattern
- (instancetype)initWithDictionary:(NSDictionary *)definition error:(NSError **)error {
    ++decoded;
    if (!definition[@"Pattern"]) {
        if (error) *error = [NSError errorWithDomain:@"TestPattern" code:42 userInfo:nil];
        return nil;
    }
    self = [super init];
    if (self) _definition = [definition copy];
    return self;
}
- (void)dealloc { ++destroyed; }
@end

@interface TestPattern (URL)
- (instancetype)initWithContentsOfURL:(NSURL *)url error:(NSError **)error;
@end

@interface NativePattern : TestPattern
@end
@implementation NativePattern
- (instancetype)initWithContentsOfURL:(NSURL *)url error:(NSError **)error {
    return [super init];
}
@end

static void checkFailure(NSURL *url, NSString *contents, NSInteger code) {
    if (contents) assert([contents writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
    unsigned before = destroyed;
    @autoreleasepool {
        NSError *error = nil;
        assert(![[TestPattern alloc] initWithContentsOfURL:url error:&error]);
        assert(error && (!code || error.code == code));
        assert(![[TestPattern alloc] initWithContentsOfURL:url error:NULL]);
    }
    assert(destroyed == before + 2);
}

static void checkAdapter(NSURL *url) {
    SEL selector = @selector(initWithContentsOfURL:error:);
    IMP native = class_getMethodImplementation(NativePattern.class, selector);
    installHapticPatternURL(NativePattern.class);
    assert(class_getMethodImplementation(NativePattern.class, selector) == native);
    installHapticPatternURL(TestPattern.class);
    IMP installed = class_getMethodImplementation(TestPattern.class, selector);
    installHapticPatternURL(TestPattern.class);
    assert(class_getMethodImplementation(TestPattern.class, selector) == installed);
    checkFailure([NSURL URLWithString:@"https://example.invalid/test.ahap"], nil, NSFileReadUnsupportedSchemeError);
    checkFailure(url, nil, NSFileReadNoSuchFileError);
    checkFailure(url, @"{", 0);
    checkFailure(url, @"[]", NSFileReadCorruptFileError);
    assert(decoded == 0);
    checkFailure(url, @"{}", 42);
    assert(decoded == 2);
    unsigned before = destroyed;
    @autoreleasepool {
        NSError *error = nil;
        NSDictionary *event = @{@"EventType": @"HapticContinuous", @"Time": @0, @"EventDuration": @0.25};
        NSDictionary *expected = @{@"Version": @1, @"Pattern": @[@{@"Event": event}]};
        NSData *data = [NSJSONSerialization dataWithJSONObject:expected options:0 error:&error];
        assert([data writeToURL:url options:0 error:&error]);
        TestPattern *pattern = [[TestPattern alloc] initWithContentsOfURL:url error:&error];
        assert(!error && [pattern.definition isEqual:expected]);
    }
    assert(destroyed == before + 1 && decoded == 3);
}

static CHHapticPattern *loadPattern(NSURL *url) {
    Class patternClass = CHHapticPattern.class;
    NSError *error = nil;
    id pattern = [[patternClass alloc] initWithContentsOfURL:url error:&error];
    if (![pattern isKindOfClass:patternClass] || error) {
        NSLog(@"Could not load %@ (%@)", url.lastPathComponent, error);
        return nil;
    }
    return pattern;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSString *name = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"ahap"];
        NSURL *url = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:name];
        checkAdapter(url);
        installHapticPatternURL(CHHapticPattern.class);
        assert(loadPattern(url).duration == 0.25);
        assert([NSFileManager.defaultManager removeItemAtURL:url error:NULL]);
        for (int index = 1; index < argc; ++index) {
            @autoreleasepool {
                if (!loadPattern([NSURL fileURLWithPath:@(argv[index])])) return 1;
            }
        }
        printf("AHAP loading, errors, native initializer, ownership and %d additional patterns passed\n", argc - 1);
    }
    return 0;
}
