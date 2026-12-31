// iOS 15 OSLog classes for iOS 13.1.
#import <Foundation/Foundation.h>

#define ENCORE_RUNTIME_CLASS(name) __attribute__((objc_runtime_name(#name), visibility("default")))

ENCORE_RUNTIME_CLASS(OSLogEntryLog)
@interface EncoreOSLogEntryLog : NSObject
@property (nonatomic, copy, readonly) NSDate *date;
@property (nonatomic, copy, readonly) NSString *composedMessage;
@property (nonatomic, copy, readonly) NSString *subsystem;
@property (nonatomic, copy, readonly) NSString *category;
@property (nonatomic, readonly) NSInteger level;
@end
@implementation EncoreOSLogEntryLog
- (NSDate *)date { return [NSDate date]; }
- (NSString *)composedMessage { return @""; }
- (NSString *)subsystem { return @""; }
- (NSString *)category { return @""; }
- (NSInteger)level { return 0; }
@end

ENCORE_RUNTIME_CLASS(OSLogStore)
@interface EncoreOSLogStore : NSObject
+ (nullable instancetype)storeWithScope:(NSInteger)scope error:(NSError **)error;
+ (nullable instancetype)storeWithURL:(NSURL *)url error:(NSError **)error;
- (nullable NSEnumerator *)entriesEnumeratorWithOptions:(NSUInteger)options
                                               position:(nullable id)position
                                              predicate:(nullable NSPredicate *)predicate
                                                  error:(NSError **)error;
- (nullable NSEnumerator *)entriesEnumeratorAndReturnError:(NSError **)error;
@end
@implementation EncoreOSLogStore
+ (instancetype)storeWithScope:(NSInteger)scope error:(NSError **)error {
    (void)scope;
    if (error) *error = nil;
    return [[self alloc] init];
}
+ (instancetype)storeWithURL:(NSURL *)url error:(NSError **)error {
    (void)url;
    if (error) *error = nil;
    return [[self alloc] init];
}
- (NSEnumerator *)entriesEnumeratorWithOptions:(NSUInteger)options
                                      position:(id)position
                                     predicate:(NSPredicate *)predicate
                                         error:(NSError **)error {
    (void)options; (void)position; (void)predicate;
    if (error) *error = nil;
    return @[].objectEnumerator;
}
- (NSEnumerator *)entriesEnumeratorAndReturnError:(NSError **)error {
    if (error) *error = nil;
    return @[].objectEnumerator;
}
@end
