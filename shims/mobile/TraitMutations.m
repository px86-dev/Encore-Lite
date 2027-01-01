// Translate the Objective-C mutation block to iOS 16's immutable trait API.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

@interface EncoreTraitBuilder : NSObject
@property (nonatomic,strong) UITraitCollection *current;
@property (nonatomic,strong) NSMapTable *extra;
@property (nonatomic) NSInteger imageDynamicRange, sceneCaptureState, listEnvironment;
@property (nonatomic,copy) NSString *typesettingLanguage;
@end
@implementation EncoreTraitBuilder
#define TRAIT(Type, name, Name) \
- (Type)name { return self.current.name; } \
- (void)set##Name:(Type)x { \
    UITraitCollection *next = [UITraitCollection traitCollectionWith##Name:x]; \
    self.current = [UITraitCollection traitCollectionWithTraitsFromCollections:@[self.current,next]]; \
}
TRAIT(UIUserInterfaceIdiom, userInterfaceIdiom, UserInterfaceIdiom)
TRAIT(UIUserInterfaceStyle, userInterfaceStyle, UserInterfaceStyle)
TRAIT(UITraitEnvironmentLayoutDirection, layoutDirection, LayoutDirection)
TRAIT(CGFloat, displayScale, DisplayScale)
TRAIT(UIUserInterfaceSizeClass, horizontalSizeClass, HorizontalSizeClass)
TRAIT(UIUserInterfaceSizeClass, verticalSizeClass, VerticalSizeClass)
TRAIT(UIForceTouchCapability, forceTouchCapability, ForceTouchCapability)
TRAIT(UIContentSizeCategory, preferredContentSizeCategory, PreferredContentSizeCategory)
TRAIT(UIDisplayGamut, displayGamut, DisplayGamut)
TRAIT(UIAccessibilityContrast, accessibilityContrast, AccessibilityContrast)
TRAIT(UIUserInterfaceLevel, userInterfaceLevel, UserInterfaceLevel)
TRAIT(UILegibilityWeight, legibilityWeight, LegibilityWeight)
#undef TRAIT
- (void)setObject:(id)value forTrait:(id)trait {
    if (!trait) return;
    if (value) [self.extra setObject:value forKey:trait]; else [self.extra removeObjectForKey:trait];
}
- (id)objectForTrait:(id)trait { return [self.extra objectForKey:trait]; }
// A system trait's number belongs in its own property: UITraitUserInterfaceLevel is userInterfaceLevel, as its +encoreKey says
// (shims/missing/uikit/Traits.m). nil for an app's own trait, and for a property that does not hold this kind of number.
- (NSString *)keyOfTrait:(id)trait holding:(const char *)kinds {
    SEL keyOf = sel_registerName("encoreKey");
    if (!object_isClass(trait) || !class_getClassMethod(trait, keyOf)) return nil;
    NSString *key = ((NSString *(*)(id, SEL))objc_msgSend)(trait, keyOf);
    Method getter = key.length ? class_getInstanceMethod(self.class, NSSelectorFromString(key)) : NULL;
    if (!getter) return nil;
    char kind[8] = {0};
    method_getReturnType(getter, kind, sizeof kind);
    return kind[0] && strchr(kinds, kind[0]) ? key : nil;
}
- (void)setCGFloatValue:(CGFloat)value forTrait:(id)trait {
    NSString *key = [self keyOfTrait:trait holding:"df"];
    if (key) [self setValue:@(value) forKey:key]; else [self setObject:@(value) forTrait:trait];
}
- (CGFloat)valueForCGFloatTrait:(id)trait {
    NSString *key = [self keyOfTrait:trait holding:"df"];
    return [(key ? [self valueForKey:key] : [self objectForTrait:trait]) doubleValue];
}
- (void)setNSIntegerValue:(NSInteger)value forTrait:(id)trait {
    NSString *key = [self keyOfTrait:trait holding:"qQlLiI"];
    if (key) [self setValue:@(value) forKey:key]; else [self setObject:@(value) forTrait:trait];
}
- (NSInteger)valueForNSIntegerTrait:(id)trait {
    NSString *key = [self keyOfTrait:trait holding:"qQlLiI"];
    return [(key ? [self valueForKey:key] : [self objectForTrait:trait]) integerValue];
}
@end

typedef void (^Mutate)(EncoreTraitBuilder *);
static id modifyTraits(id receiver, SEL selector, Mutate mutate) {
    EncoreTraitBuilder *builder = [EncoreTraitBuilder new];
    builder.current = object_isClass(receiver) ? [UITraitCollection new] : receiver;
    builder.extra = [NSMapTable strongToStrongObjectsMapTable];
    if (mutate) mutate(builder);
    return builder.current;
}
// iOS 17's copies with one trait changed. As forwarded messages they answered nil, and UIKit raises an exception when a color is
// resolved without a trait collection: Fantastical's colors ask for the elevated level this way, in the first view it shows.
static id replaceInteger(UITraitCollection *self, SEL selector, NSInteger value, id trait) {
    return modifyTraits(self, selector, ^(EncoreTraitBuilder *builder) { [builder setNSIntegerValue:value forTrait:trait]; });
}
static id replaceFloat(UITraitCollection *self, SEL selector, CGFloat value, id trait) {
    return modifyTraits(self, selector, ^(EncoreTraitBuilder *builder) { [builder setCGFloatValue:value forTrait:trait]; });
}
__attribute__((constructor)) static void installTraitConstruction(void) {
    Class traits = objc_getClass("UITraitCollection");
    if (!traits) return;
    class_addMethod(traits, sel_registerName("traitCollectionByReplacingNSIntegerValue:forTrait:"), (IMP)replaceInteger, "@@:q@");
    class_addMethod(traits, sel_registerName("traitCollectionByReplacingCGFloatValue:forTrait:"), (IMP)replaceFloat, "@@:d@");
    // Not class_addMethod: AppSelectorGaps.m comes first with ones that change nothing, and those stayed. Shazam asked for a dark
    // color, got the light one, and stopped because it was out of range.
    class_replaceMethod(object_getClass(traits), sel_registerName("traitCollectionWithTraits:"), (IMP)modifyTraits, "@@:@?");
    class_replaceMethod(traits, sel_registerName("traitCollectionByModifyingTraits:"), (IMP)modifyTraits, "@@:@?");
}
