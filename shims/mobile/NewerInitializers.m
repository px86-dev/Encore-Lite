// Initializers and class methods that iOS 17 and 18 added to classes iOS 16 has. The table of UIKitSelectors.m covers methods of objects
// only, and these have to return something that works. Stitch Fiddle ended at launch over the one for the Apple Pencil (issue 20).
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

// An initializer takes over the object it is sent to and gives it back: the pointers keep ARC out of that.
static void *pencilWithDelegate(void *self, SEL _cmd, __unsafe_unretained id delegate) {
    void *made = ((void *(*)(void *, SEL))objc_msgSend)(self, @selector(init));
    ((__bridge UIPencilInteraction *)made).delegate = delegate;
    return made;
}
static NSInteger pencilNoAction(id self, SEL _cmd) { return UIPencilPreferredActionIgnore; }
static BOOL pencilNoPreview(id self, SEL _cmd) { return NO; }

// iOS 18 finds out which kind of list it is in. The grouped look fits the lists of most apps.
static id listCell(id self, SEL _cmd) { return [UIBackgroundConfiguration listGroupedCellConfiguration]; }
static id listHeaderFooter(id self, SEL _cmd) { return [UIBackgroundConfiguration listGroupedHeaderFooterConfiguration]; }
static id contentHeader(id self, SEL _cmd) { return [UIListContentConfiguration groupedHeaderConfiguration]; }
static id contentFooter(id self, SEL _cmd) { return [UIListContentConfiguration groupedFooterConfiguration]; }

static id uniformDimension(id self, SEL _cmd, CGFloat estimate) {         // not by name: the Mac this is built on has the class in AppKit
    return ((id (*)(id, SEL, CGFloat))objc_msgSend)(self, @selector(estimatedDimension:), estimate);
}

// The view tells an iPad which display or accessory is meant.
static id feedbackForView(Class self, SEL _cmd, UIView *view) { return [self new]; }
static id impactForView(Class self, SEL _cmd, UIImpactFeedbackStyle style, UIView *view) { return [[self alloc] initWithStyle:style]; }

static id imageWithTraits(id self, SEL _cmd, UITraitCollection *traits) {
    return [[UIImageSymbolConfiguration unspecifiedConfiguration] configurationWithTraitCollection:traits];
}
static id imageWithLocale(id self, SEL _cmd, NSLocale *locale) { return [UIImageSymbolConfiguration unspecifiedConfiguration]; }

static id noTraitsForObject(Class self, SEL _cmd, id value) { return [UITraitCollection new]; }
static id noTraitsForInteger(Class self, SEL _cmd, NSInteger value) { return [UITraitCollection new]; }

#if ENCORE_SYSTEM == 17
extern NSAttributedString *encoreStringWithGlyph17(id object, NSDictionary *attributes);
static id stringWithGlyph(Class self, SEL _cmd, id glyph, NSDictionary *attributes) {
    return encoreStringWithGlyph17(glyph, attributes);
}
#else
// There are no glyphs of this kind before iOS 18.
static id stringWithGlyph(Class self, SEL _cmd, id glyph, NSDictionary *attributes) { return [[self alloc] initWithString:@"" attributes:attributes]; }
#endif

// The newer duration says how fast the spring feels, the older one when it has come to rest.
static void animateSpring(id self, SEL _cmd, NSTimeInterval duration, CGFloat bounce, CGFloat velocity, NSTimeInterval delay,
                          UIViewAnimationOptions options, void (^animations)(void), void (^completion)(BOOL)) {
    const CGFloat damping = MIN(MAX(1 - bounce, 0.05), 1);
    [UIView animateWithDuration:duration * MAX(1.47, 1.1 / damping) delay:delay usingSpringWithDamping:damping initialSpringVelocity:velocity
                        options:options animations:animations ?: ^{} completion:completion];
}

__attribute__((constructor))
static void installNewerInitializers(void) {
    static const struct { const char *className, *selector; IMP imp; const char *types; bool instance; } all[] = {
        {"UIPencilInteraction", "initWithDelegate:", (IMP)pencilWithDelegate, "@@:@", true},
        {"UIPencilInteraction", "preferredSqueezeAction", (IMP)pencilNoAction, "q@:"},
        {"UIPencilInteraction", "prefersHoverToolPreview", (IMP)pencilNoPreview, "B@:"},
        {"UIBackgroundConfiguration", "listCellConfiguration", (IMP)listCell, "@@:"},
        {"UIBackgroundConfiguration", "listHeaderConfiguration", (IMP)listHeaderFooter, "@@:"},
        {"UIBackgroundConfiguration", "listFooterConfiguration", (IMP)listHeaderFooter, "@@:"},
        {"UIListContentConfiguration", "headerConfiguration", (IMP)contentHeader, "@@:"},
        {"UIListContentConfiguration", "footerConfiguration", (IMP)contentFooter, "@@:"},
        {"NSCollectionLayoutDimension", "uniformAcrossSiblingsWithEstimate:", (IMP)uniformDimension, "@@:d"},
        {"UIFeedbackGenerator", "feedbackGeneratorForView:", (IMP)feedbackForView, "@@:@"},
        {"UIImpactFeedbackGenerator", "feedbackGeneratorWithStyle:forView:", (IMP)impactForView, "@@:q@"},
        {"UIImageConfiguration", "configurationWithTraitCollection:", (IMP)imageWithTraits, "@@:@"},
        {"UIImageConfiguration", "configurationWithLocale:", (IMP)imageWithLocale, "@@:@"},
        {"UITraitCollection", "traitCollectionWithTypesettingLanguage:", (IMP)noTraitsForObject, "@@:@"},
        {"UITraitCollection", "traitCollectionWithSceneCaptureState:", (IMP)noTraitsForInteger, "@@:q"},
        {"UITraitCollection", "traitCollectionWithListEnvironment:", (IMP)noTraitsForInteger, "@@:q"},
        {"NSAttributedString", "attributedStringWithAdaptiveImageGlyph:attributes:", (IMP)stringWithGlyph, "@@:@@"},
        {"UIView", "animateWithSpringDuration:bounce:initialSpringVelocity:delay:options:animations:completion:", (IMP)animateSpring, "v@:ddddQ@?@?"},
    };
    for (size_t i = 0; i < sizeof all / sizeof *all; i++) {
        Class cls = objc_getClass(all[i].className);
        SEL selector = sel_registerName(all[i].selector);
        if (!cls || (all[i].instance ? class_getInstanceMethod(cls, selector) : class_getClassMethod(cls, selector))) continue;
        class_addMethod(all[i].instance ? cls : object_getClass(cls), selector, all[i].imp, all[i].types);
    }
}
