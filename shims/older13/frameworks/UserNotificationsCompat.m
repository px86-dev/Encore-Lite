// UNNotificationActionIcon (iOS 15) for iOS 13.1.
// Import only Foundation so the SDK's iOS 15 class declaration does not conflict with this implementation.
#import <Foundation/Foundation.h>

@interface UNNotificationActionIcon : NSObject <NSCopying, NSSecureCoding>
@property (nonatomic, copy, readonly, nullable) NSString *systemImageName;
@property (nonatomic, copy, readonly, nullable) NSString *templateImageName;
+ (instancetype)iconWithSystemImageName:(NSString *)systemImageName;
+ (instancetype)iconWithTemplateImageName:(NSString *)templateImageName;
- (instancetype)initWithSystemImageName:(NSString *)systemImageName;
- (instancetype)initWithTemplateImageName:(NSString *)templateImageName;
@end

@implementation UNNotificationActionIcon {
    NSString *_encoreSystemImageName;
    NSString *_encoreTemplateImageName;
}

+ (instancetype)iconWithSystemImageName:(NSString *)systemImageName {
    return [[self alloc] initWithSystemImageName:systemImageName];
}

+ (instancetype)iconWithTemplateImageName:(NSString *)templateImageName {
    return [[self alloc] initWithTemplateImageName:templateImageName];
}

- (instancetype)initWithSystemImageName:(NSString *)systemImageName {
    if ((self = [super init])) {
        _encoreSystemImageName = [systemImageName copy];
    }
    return self;
}

- (instancetype)initWithTemplateImageName:(NSString *)templateImageName {
    if ((self = [super init])) {
        _encoreTemplateImageName = [templateImageName copy];
    }
    return self;
}

- (NSString *)systemImageName { return _encoreSystemImageName; }
- (NSString *)templateImageName { return _encoreTemplateImageName; }

- (id)copyWithZone:(NSZone *)zone {
    if (_encoreSystemImageName) return [[[self class] allocWithZone:zone] initWithSystemImageName:_encoreSystemImageName];
    return [[[self class] allocWithZone:zone] initWithTemplateImageName:_encoreTemplateImageName];
}

+ (BOOL)supportsSecureCoding { return YES; }

- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *system = [coder decodeObjectOfClass:NSString.class forKey:@"systemImageName"];
    if (system) return [self initWithSystemImageName:system];
    NSString *template = [coder decodeObjectOfClass:NSString.class forKey:@"templateImageName"];
    if (template) return [self initWithTemplateImageName:template];
    return [super init];
}

- (void)encodeWithCoder:(NSCoder *)coder {
    if (_encoreSystemImageName) [coder encodeObject:_encoreSystemImageName forKey:@"systemImageName"];
    if (_encoreTemplateImageName) [coder encodeObject:_encoreTemplateImageName forKey:@"templateImageName"];
}

@end
