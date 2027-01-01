// Import only Foundation so the SDK does not declare the iOS 26 class too.
#import <Foundation/Foundation.h>

__attribute__((visibility("default")))
@interface UISymbolContentTransition : NSObject <NSCopying, NSSecureCoding>
@property(nonatomic, readonly, strong, nullable) id encorePayload;
- (nonnull instancetype)initWithEncorePayload:(nonnull id)payload;
@end
