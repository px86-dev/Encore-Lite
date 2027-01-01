// An object that names only the collection reads one with plain types in it (shims/mobile/ArchivedCollections.m).
// Link this file with that one. Without it the first check fails on iOS 16.
#import <Foundation/Foundation.h>

@interface Attachment : NSObject <NSSecureCoding>
@property id items;
@property BOOL several;
@end
@implementation Attachment
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:self.items forKey:@"items"];
    [coder encodeBool:self.several forKey:@"several"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        _several = [coder decodeBoolForKey:@"several"];
        _items = _several ? [coder decodeObjectOfClasses:[NSSet setWithObjects:NSArray.class, NSDictionary.class, nil] forKey:@"items"]
                          : [coder decodeObjectOfClass:NSArray.class forKey:@"items"];
    }
    return self;
}
@end

static id readBack(id items, BOOL several) {
    Attachment *value = [Attachment new];
    value.items = items;
    value.several = several;
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:value requiringSecureCoding:YES error:NULL];
    return ((Attachment *)[NSKeyedUnarchiver unarchivedObjectOfClass:Attachment.class fromData:data error:NULL]).items;
}

int main(void) {
    @autoreleasepool {
        int failed = 0;
#define CHECK(name, ok) do { BOOL good = (ok); printf("%s: %s\n", good ? "ok" : "FAILED", name); failed += !good; } while (0)
        NSArray *plain = @[@1, @"two", [NSDate dateWithTimeIntervalSince1970:3], [NSData dataWithBytes:"4" length:1]];
        CHECK("plain types in an array", [readBack(plain, NO) isEqual:plain]);
        CHECK("one of several collections", [readBack(@{@"a": @1}, YES) isEqual:@{@"a": @1}]);
        CHECK("an empty array", [readBack(@[], NO) isEqual:@[]]);
        CHECK("a number is still no array", readBack(@1, NO) == nil);
        CHECK("a string is still no collection", readBack(@"one", YES) == nil);
        CHECK("other classes in an array are still refused", readBack(@[[NSURL URLWithString:@"https://example.com"]], NO) == nil);
        return failed != 0;
    }
}
