// clang -target arm64-apple-ios16.0-macabi -isysroot "$(xcrun --show-sdk-path)" -iframework "$(xcrun --show-sdk-path)/System/iOSSupport/System/Library/Frameworks" \
//   -fobjc-arc -Wall -Werror -framework UIKit -framework Foundation tests/mobile/TraitRegistration.m -o /tmp/traits && /tmp/traits
#import "../../shims/mobile/TraitObserver.m"
#include <assert.h>

// As in shims/missing/uikit/Traits.m, whose names the Mac's UIKit has already.
@interface VerticalTrait : NSObject @end
@implementation VerticalTrait
+ (NSString *)encoreKey { return @"verticalSizeClass"; }
@end
@interface LevelTrait : NSObject @end
@implementation LevelTrait
+ (NSString *)encoreKey { return @"userInterfaceLevel"; }
@end
@interface NewerTrait : NSObject @end
@implementation NewerTrait
+ (NSString *)encoreKey { return @"somethingOfALaterSystem"; }
@end
@interface OwnTrait : NSObject @end       // an app's
@implementation OwnTrait @end

@interface Owner : UIPresentationController
@property (nonatomic, strong) UITraitCollection *traits;
@property int calls;
@end
@implementation Owner
- (UITraitCollection *)traitCollection { return self.traits; }
- (void)changed { self.calls++; }
@end

static UITraitCollection *traits(UIUserInterfaceSizeClass vertical, UIUserInterfaceLevel level) {
    return [UITraitCollection traitCollectionWithTraitsFromCollections:@[
        [UITraitCollection traitCollectionWithVerticalSizeClass:vertical], [UITraitCollection traitCollectionWithUserInterfaceLevel:level]]];
}

int main(void) { @autoreleasepool {
    UITraitCollection *base = traits(UIUserInterfaceSizeClassRegular, UIUserInterfaceLevelBase), *elevated = traits(UIUserInterfaceSizeClassRegular, UIUserInterfaceLevelElevated),
                      *turned = traits(UIUserInterfaceSizeClassCompact, UIUserInterfaceLevelBase);
    int (^calls)(NSArray *, UITraitCollection *) = ^(NSArray *asked, UITraitCollection *now) {
        Owner *owner = [[Owner alloc] initWithPresentedViewController:[UIViewController new] presentingViewController:nil];
        owner.traits = now;
        __block int blocks = 0;
        registerWithHandler(owner, NULL, asked, ^(id who, UITraitCollection *previous) { assert(who == owner && previous == base); blocks++; });
        id token = registerWithTarget(owner, NULL, asked, owner, @selector(changed));
        notifyRegistrations(owner, base);
        assert(blocks == owner.calls);
        unregisterTraitChanges(owner, NULL, token);
        notifyRegistrations(owner, base);
        assert(owner.calls <= 1 && blocks == 2 * owner.calls);
        return owner.calls;
    };
    Class vertical = VerticalTrait.class, level = LevelTrait.class;
    assert(calls(@[vertical], elevated) == 0);          // a sheet that appears (Microsoft Edge closed its menu then)
    assert(calls(@[vertical], turned) == 1);
    assert(calls(@[level], elevated) == 1 && calls(@[level], turned) == 0);
    assert(calls(@[vertical, level], elevated) == 1 && calls(@[vertical, level], turned) == 1);
    assert(calls(@[@"VerticalTrait"], elevated) == 0 && calls(@[@"VerticalTrait"], turned) == 1);        // from Swift
    assert(calls(@[NewerTrait.class], elevated) == 0);
    assert(calls(@[OwnTrait.class], elevated) == 1 && calls(@[@"NoSuchTrait"], elevated) == 1 && calls(@[], elevated) == 1 && calls(nil, elevated) == 1);
    assert(calls(@[vertical], base) == 0 && calls(@[], base) == 0);

    // -registerForTraitChanges:withAction: sends the action to the owner itself (Fantastical exchanges the method with its own).
    Owner *owner = [[Owner alloc] initWithPresentedViewController:[UIViewController new] presentingViewController:nil];
    owner.traits = turned;
    id token = registerWithAction(owner, NULL, @[vertical], @selector(changed));
    notifyRegistrations(owner, base);
    assert(owner.calls == 1);
    unregisterTraitChanges(owner, NULL, token);
    notifyRegistrations(owner, base);
    assert(owner.calls == 1);
    puts("Trait registrations passed");
} }
