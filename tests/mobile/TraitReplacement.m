// clang -target arm64-apple-ios16.0-macabi -isysroot "$(xcrun --show-sdk-path)" -iframework "$(xcrun --show-sdk-path)/System/iOSSupport/System/Library/Frameworks" \
//   -fobjc-arc -Wall -Werror -framework UIKit -framework Foundation tests/mobile/TraitReplacement.m -o /tmp/replacement && /tmp/replacement
#import "../../shims/mobile/TraitMutations.m"
#include <assert.h>

// As in shims/missing/uikit/Traits.m, whose names the Mac's UIKit has already.
@interface LevelTrait : NSObject @end
@implementation LevelTrait
+ (NSString *)encoreKey { return @"userInterfaceLevel"; }
@end
@interface ScaleTrait : NSObject @end
@implementation ScaleTrait
+ (NSString *)encoreKey { return @"displayScale"; }
@end
@interface SizeTrait : NSObject @end       // holds a string, not a number
@implementation SizeTrait
+ (NSString *)encoreKey { return @"preferredContentSizeCategory"; }
@end
@interface NewerTrait : NSObject @end
@implementation NewerTrait
+ (NSString *)encoreKey { return @"somethingOfALaterSystem"; }
@end
@interface OwnTrait : NSObject @end       // an app's
@implementation OwnTrait @end

int main(void) { @autoreleasepool {
    UITraitCollection *base = [UITraitCollection traitCollectionWithTraitsFromCollections:@[
        [UITraitCollection traitCollectionWithVerticalSizeClass:UIUserInterfaceSizeClassCompact],
        [UITraitCollection traitCollectionWithUserInterfaceLevel:UIUserInterfaceLevelBase],
        [UITraitCollection traitCollectionWithDisplayScale:2]]];

    // Fantastical: a system color for the elevated level, in the first view it shows. The copy was nil, and UIKit raised an exception.
    UITraitCollection *raised = replaceInteger(base, NULL, UIUserInterfaceLevelElevated, LevelTrait.class);
    assert(raised && raised.userInterfaceLevel == UIUserInterfaceLevelElevated);
    assert(raised.verticalSizeClass == UIUserInterfaceSizeClassCompact && raised.displayScale == 2);
    assert(base.userInterfaceLevel == UIUserInterfaceLevelBase);
    assert([UIColor.systemGroupedBackgroundColor resolvedColorWithTraitCollection:raised]);

    UITraitCollection *sharper = replaceFloat(base, NULL, 3, ScaleTrait.class);
    assert(sharper.displayScale == 3 && sharper.userInterfaceLevel == UIUserInterfaceLevelBase);

    // What has no place on this iOS, or holds another kind of value, leaves the collection as it was. It is never nil.
    for (id trait in @[SizeTrait.class, NewerTrait.class, OwnTrait.class, @"LevelTrait"]) {
        UITraitCollection *same = replaceInteger(base, NULL, 1, trait);
        assert(same && [same isEqual:base]);
        same = replaceFloat(base, NULL, 1, trait);
        assert(same && [same isEqual:base]);
    }
    assert([replaceInteger(base, NULL, 1, nil) isEqual:base] && [replaceFloat(base, NULL, 1, nil) isEqual:base]);
    assert([replaceFloat(base, NULL, 1, LevelTrait.class) isEqual:base] && [replaceInteger(base, NULL, 3, ScaleTrait.class) isEqual:base]);

    // The mutation block gets the same: a system trait that is set by its class reaches the collection.
    UITraitCollection *modified = modifyTraits(base, NULL, ^(EncoreTraitBuilder *builder) {
        [builder setNSIntegerValue:UIUserInterfaceLevelElevated forTrait:LevelTrait.class];
        assert([builder valueForNSIntegerTrait:LevelTrait.class] == UIUserInterfaceLevelElevated);
        [builder setCGFloatValue:3 forTrait:ScaleTrait.class];
        assert([builder valueForCGFloatTrait:ScaleTrait.class] == 3);
        [builder setNSIntegerValue:7 forTrait:OwnTrait.class];
        assert([builder valueForNSIntegerTrait:OwnTrait.class] == 7);
    });
    assert(modified.userInterfaceLevel == UIUserInterfaceLevelElevated && modified.displayScale == 3);
    assert(modified.verticalSizeClass == UIUserInterfaceSizeClassCompact);
    puts("Trait replacements passed");
} }
