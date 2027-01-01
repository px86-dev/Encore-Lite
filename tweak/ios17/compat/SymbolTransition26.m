#import "SymbolTransition26.h"

@implementation UISymbolContentTransition
- (instancetype)initWithEncorePayload:(id)payload {
    if ((self = [super init])) _encorePayload = payload;
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
+ (BOOL)supportsSecureCoding { return YES; }
// The Swift effect is transient. Never decode arbitrary payload classes.
// A decoded transition uses the default replacement and options.
- (void)encodeWithCoder:(NSCoder *)coder {}
- (instancetype)initWithCoder:(NSCoder *)coder { return [super init]; }
@end
