#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/runtime.h>
#import <assert.h>
#import <math.h>

// Exercise the actual forwarding functions without UIKit hardware.
typedef NSInteger UINotificationFeedbackType;
@interface Feedback17 : NSObject
@property int calls;
@property CGFloat intensity;
@property NSInteger type;
@end
@implementation Feedback17
- (void)impactOccurred { self.calls++; }
- (void)impactOccurredWithIntensity:(CGFloat)value { self.intensity = value; self.calls++; }
- (void)selectionChanged { self.calls++; }
- (void)notificationOccurred:(NSInteger)type { self.type = type; self.calls++; }
@end
typedef Feedback17 UIImpactFeedbackGenerator, UISelectionFeedbackGenerator, UINotificationFeedbackGenerator;
@interface CADisplayLink : NSObject
@end
@implementation CADisplayLink
+ (instancetype)displayLinkWithTarget:(id)obj selector:(SEL)sel { return [self new]; }
- (instancetype)displayLinkWithTarget:(id)obj selector:(SEL)sel { return self; }
@end
@interface UIWindowScene : NSObject
@property (strong) CADisplayLink *screen;
@end
@implementation UIWindowScene
@end
@interface UIView : NSObject
@property CGFloat alpha;
@end
@implementation UIView
@end
@interface UIListContentView : UIView
@property (copy) id configuration;
@end
@implementation UIListContentView
@end
#define ENCORE_LIST_TEST 1
@class UITraitCollection;
@interface UIColor : NSObject
+ (instancetype)tintColor;
@property (nonatomic, copy) UIColor *(^provider)(UITraitCollection *);
@end
@implementation UIColor
+ (instancetype)tintColor { static UIColor *tint; return tint ?: (tint = [self new]); }
+ (instancetype)colorWithDynamicProvider:(UIColor *(^)(UITraitCollection *))provider {
    UIColor *color = [self new];
    color.provider = provider;
    return color;
}
- (UIColor *)resolvedColorWithTraitCollection:(UITraitCollection *)traits { return _provider ? _provider(traits) : self; }
@end
@interface UIListContentImageProperties : NSObject
@property (nonatomic, strong) UIColor *tintColor;
@end
@implementation UIListContentImageProperties
@end
@interface TextProperties17 : NSObject
@property (nonatomic, strong) UIColor *color;
@end
@implementation TextProperties17
@end
@interface UIListContentConfiguration : NSObject <NSCopying>
@property (nonatomic, strong) TextProperties17 *textProperties, *secondaryTextProperties;
@property (nonatomic, strong) UIListContentImageProperties *imageProperties;
@end
@implementation UIListContentConfiguration
- (instancetype)init {
    if ((self = [super init])) {
        _textProperties = [TextProperties17 new];
        _secondaryTextProperties = [TextProperties17 new];
        _imageProperties = [UIListContentImageProperties new];
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    UIListContentConfiguration *copy = [UIListContentConfiguration new];
    copy.textProperties.color = _textProperties.color;
    copy.secondaryTextProperties.color = _secondaryTextProperties.color;
    copy.imageProperties.tintColor = _imageProperties.tintColor;
    return copy;
}
- (id)updatedConfigurationForState:(id)state { return [self copy]; }
- (UIListContentView *)makeContentView {
    UIListContentView *view = [UIListContentView new];
    view.alpha = 0.8;
    view.configuration = self;
    return view;
}
@end

#include "../../shims/mobile/UIKitInteraction17.inc"

int main(void) {
    @autoreleasepool {
        Feedback17 *feedback = [Feedback17 new];
        impact17(feedback, NULL, CGPointZero);
        impactIntensity17(feedback, NULL, 0.6, CGPointZero);
        selection17(feedback, NULL, CGPointZero);
        notification17(feedback, NULL, 2, CGPointZero);
        assert(feedback.calls == 4 && feedback.intensity == 0.6 && feedback.type == 2);
        UIWindowScene *scene = [UIWindowScene new];
        scene.screen = [CADisplayLink new];
        assert(sceneLink17(scene, NULL, feedback, @selector(selectionChanged)) == scene.screen);
        scene.screen = nil;
        assert(sceneLink17(scene, NULL, feedback, @selector(selectionChanged)) != nil);
        UIListContentConfiguration *source = [UIListContentConfiguration new];
        assert(listAlpha17(source, NULL) == 1);
        setListAlpha17(source, NULL, 0.5);
        UIListContentConfiguration *config = [[source copy] updatedConfigurationForState:nil];
        assert(listAlpha17(config, NULL) == 0.5);
        UIListContentView *row = [config makeContentView];
        assert(row.alpha == 0.4);
        row.configuration = config;
        assert(row.alpha == 0.4);
        row.configuration = [UIListContentConfiguration new];
        assert(row.alpha == 0.8);
        setListAlpha17(config, NULL, -1);
        row.configuration = config;
        assert(row.alpha == 0);
        row.alpha = 0.6;
        row.configuration = [UIListContentConfiguration new];
        assert(row.alpha == 0.6);
        UIColor *label = [UIColor new], *stroke = [UIColor new];
        UIListContentConfiguration *other = [UIListContentConfiguration new];
        UIColor *marked = EncoreListOpacity17(label, 0.25);
        assert(EncoreReadList17(label) == nil);
        assert([marked resolvedColorWithTraitCollection:nil] == label);
        other.textProperties.color = marked;
        UIListContentConfiguration *clone = [other copy];
        assert(listAlpha17(clone, NULL) == 0.25);
        other.textProperties.color = EncoreListOpacity17(marked, 1.0);
        assert(other.textProperties.color == label && listAlpha17(other, NULL) == 1);
        assert(listAlpha17(clone, NULL) == 0.25);
        UIListContentImageProperties *props = other.imageProperties;
        setListStrokeWidth17(props, NULL, 2.5);
        setListStrokeWidth17(props, NULL, NAN);
        assert(listStrokeWidth17(props, NULL) == 2.5);
        assert(resolveListStroke17(props, NULL, label) == label);
        setListStrokeColor17(props, NULL, stroke);
        setListStrokeTransform17(props, NULL, ^UIColor *(UIColor *color) { return color == stroke ? label : stroke; });
        clone = [[other copy] updatedConfigurationForState:nil];
        assert(listStrokeColor17(clone.imageProperties, NULL) == stroke);
        assert(resolveListStroke17(clone.imageProperties, NULL, label) == label);
        setListStrokeWidth17(props, NULL, -1);
        assert(listStrokeWidth17(props, NULL) == 0 && listStrokeWidth17(clone.imageProperties, NULL) == 2.5);
        other = [UIListContentConfiguration new];
        other.imageProperties.tintColor = EncoreListStroke17(nil, 1, stroke, nil);
        assert(listStrokeWidth17(other.imageProperties, NULL) == 1);
        assert(resolveListStroke17(other.imageProperties, NULL, label) == stroke);
        assert([other.imageProperties.tintColor resolvedColorWithTraitCollection:nil] == UIColor.tintColor);
        assert(EncoreListStroke17(other.imageProperties.tintColor, 0, nil, nil) == nil);
        NSLog(@"Display links, haptics, list color resolution, configuration copies and reuse passed");
    }
    return 0;
}
