// UITraitListEnvironment, the one trait class iOS 18 added, and those of iOS 26 and 27. An app that registers for changes of every trait passes it too, and iOS 17 ends an app
// whose trait has no name (Chrome). Here it is a trait like an app's own: nothing sets it, so everybody reads the default, "unspecified".
#import <UIKit/UIKit.h>

__attribute__((visibility("default"), objc_runtime_name("UITraitListEnvironment")))
@interface EncoreListEnvironmentTrait : NSObject <UINSIntegerTraitDefinition>
@end
@implementation EncoreListEnvironmentTrait
+ (NSInteger)defaultValue { return 0; }
+ (NSString *)name { return @"ListEnvironment"; }
+ (NSString *)identifier { return @"UITraitListEnvironment"; }
@end

#define TRAIT(NAME, PROTOCOL, TYPE, DEFAULT) \
    __attribute__((visibility("default"), objc_runtime_name("UITrait" #NAME))) @interface EncoreTrait##NAME : NSObject <PROTOCOL> @end \
    @implementation EncoreTrait##NAME \
    + (TYPE)defaultValue { return DEFAULT; } \
    + (NSString *)name { return @#NAME; } \
    + (NSString *)identifier { return @"UITrait" #NAME; } \
    @end
TRAIT(TabAccessoryEnvironment, UINSIntegerTraitDefinition, NSInteger, 0)
TRAIT(ResolvesNaturalAlignmentWithBaseWritingDirection, UIObjectTraitDefinition, id, nil)
TRAIT(SystemPrefersReducedResourceUsage, UINSIntegerTraitDefinition, NSInteger, 0)
TRAIT(HDRHeadroomUsageLimit, UINSIntegerTraitDefinition, NSInteger, 0)
TRAIT(NavigationTitleAlignment, UINSIntegerTraitDefinition, NSInteger, 0)
TRAIT(SplitViewControllerLayoutEnvironment, UINSIntegerTraitDefinition, NSInteger, 0)
