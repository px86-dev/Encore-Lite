// iOS 14-16 UIKit classes and constants for the isolated iOS 13.1 runtime.
// Private class names take Apple's runtime/symbol names; no modern configuration headers are imported.
#import <Foundation/Foundation.h>
#import <UIKit/UIView.h>
#import <UIKit/UIColor.h>
#import <UIKit/UICollectionViewCell.h>
#import <UIKit/UILayoutGuide.h>
#import <UIKit/UIGeometry.h>
#import <objc/runtime.h>
#import <objc/message.h>

#pragma clang diagnostic ignored "-Wobjc-property-implementation"
#pragma clang diagnostic ignored "-Wobjc-designated-initializers"
#pragma clang diagnostic ignored "-Wincomplete-implementation"

#define ENCORE_RUNTIME_CLASS(name) __attribute__((objc_runtime_name(#name), visibility("default")))

// MARK: - URL open option and sheet detent identifiers

NSString *const UIApplicationOpenURLOptionsEventAttributionKey = @"UIApplicationOpenURLOptionsEventAttributionKey";
NSString *const UISheetPresentationControllerDetentIdentifierMedium = @"medium";
NSString *const UISheetPresentationControllerDetentIdentifierLarge = @"large";

// MARK: - UICollectionViewListCell

@class UIListContentConfiguration;

ENCORE_RUNTIME_CLASS(UICollectionViewListCell)
@interface EncoreCollectionViewListCell : UICollectionViewCell
@end

@implementation EncoreCollectionViewListCell {
    id _encoreContentConfiguration;
    id _encoreBackgroundConfiguration;
    NSArray *_encoreAccessories;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super initWithCoder:coder])) {
        self.backgroundColor = UIColor.clearColor;
    }
    return self;
}

- (id)contentConfiguration {
    return _encoreContentConfiguration;
}

- (void)setContentConfiguration:(id)configuration {
    _encoreContentConfiguration = configuration ? [configuration copy] : nil;
    [self setNeedsLayout];
}

- (id)backgroundConfiguration {
    return _encoreBackgroundConfiguration;
}

- (void)setBackgroundConfiguration:(id)configuration {
    _encoreBackgroundConfiguration = configuration ? [configuration copy] : nil;
    [self setNeedsLayout];
}

- (NSArray *)accessories {
    return _encoreAccessories ?: @[];
}

- (void)setAccessories:(NSArray *)accessories {
    _encoreAccessories = [accessories copy] ?: @[];
    [self setNeedsLayout];
}

- (id)defaultContentConfiguration {
    Class configurationClass = NSClassFromString(@"UIListContentConfiguration");
    SEL selector = NSSelectorFromString(@"cellConfiguration");
    if (configurationClass && [configurationClass respondsToSelector:selector]) {
        return ((id (*)(id, SEL))objc_msgSend)(configurationClass, selector);
    }
    return nil;
}

@end

// MARK: - UIEventAttribution

ENCORE_RUNTIME_CLASS(UIEventAttribution)
@interface EncoreEventAttribution : NSObject <NSCopying, NSSecureCoding>
@property (nonatomic, copy, readonly) NSString *sourceIdentifier;
@property (nonatomic, copy, readonly) NSString *destinationURL;
@property (nonatomic, readonly) NSUInteger sourceDescription;
@property (nonatomic, copy, readonly, nullable) NSString *purchaser;
@property (nonatomic, copy, readonly, nullable) NSString *impression;
@property (nonatomic, copy, readonly, nullable) NSURL *reportEndpoint;
- (instancetype)initWithSourceIdentifier:(NSString *)sourceIdentifier
                          destinationURL:(NSString *)destinationURL
                         sourceDescription:(NSUInteger)sourceDescription
                               purchaser:(nullable NSString *)purchaser;
- (instancetype)initWithSourceIdentifier:(NSString *)sourceIdentifier
                          destinationURL:(NSString *)destinationURL
                               purchaser:(nullable NSString *)purchaser
                              impression:(nullable NSString *)impression;
@end

@implementation EncoreEventAttribution {
    NSString *_encoreSourceIdentifier;
    NSString *_encoreDestinationURL;
    NSUInteger _encoreSourceDescription;
    NSString *_encorePurchaser;
    NSString *_encoreImpression;
    NSURL *_encoreReportEndpoint;
}

- (instancetype)init {
    return [self initWithSourceIdentifier:@"" destinationURL:@"" sourceDescription:0 purchaser:nil];
}

- (instancetype)initWithSourceIdentifier:(NSString *)sourceIdentifier
                          destinationURL:(NSString *)destinationURL
                         sourceDescription:(NSUInteger)sourceDescription
                               purchaser:(NSString *)purchaser {
    if ((self = [super init])) {
        _encoreSourceIdentifier = [sourceIdentifier copy] ?: @"";
        _encoreDestinationURL = [destinationURL copy] ?: @"";
        _encoreSourceDescription = sourceDescription;
        _encorePurchaser = [purchaser copy];
    }
    return self;
}

- (instancetype)initWithSourceIdentifier:(NSString *)sourceIdentifier
                          destinationURL:(NSString *)destinationURL
                               purchaser:(NSString *)purchaser
                              impression:(NSString *)impression {
    if ((self = [self initWithSourceIdentifier:sourceIdentifier destinationURL:destinationURL sourceDescription:0 purchaser:purchaser])) {
        _encoreImpression = [impression copy];
    }
    return self;
}

- (NSString *)sourceIdentifier { return _encoreSourceIdentifier ?: @""; }
- (NSString *)destinationURL { return _encoreDestinationURL ?: @""; }
- (NSUInteger)sourceDescription { return _encoreSourceDescription; }
- (NSString *)purchaser { return _encorePurchaser; }
- (NSString *)impression { return _encoreImpression; }
- (NSURL *)reportEndpoint { return _encoreReportEndpoint; }

- (id)copyWithZone:(NSZone *)zone {
    EncoreEventAttribution *copy = [[[self class] allocWithZone:zone] initWithSourceIdentifier:self.sourceIdentifier
                                                                                destinationURL:self.destinationURL
                                                                               sourceDescription:self.sourceDescription
                                                                                     purchaser:self.purchaser];
    copy->_encoreImpression = [_encoreImpression copy];
    copy->_encoreReportEndpoint = [_encoreReportEndpoint copy];
    return copy;
}

+ (BOOL)supportsSecureCoding { return YES; }

- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *source = [coder decodeObjectOfClass:NSString.class forKey:@"sourceIdentifier"] ?: @"";
    NSString *destination = [coder decodeObjectOfClass:NSString.class forKey:@"destinationURL"] ?: @"";
    NSInteger description = [coder decodeIntegerForKey:@"sourceDescription"];
    NSString *purchaser = [coder decodeObjectOfClass:NSString.class forKey:@"purchaser"];
    return [self initWithSourceIdentifier:source destinationURL:destination sourceDescription:(description > 0 ? (NSUInteger)description : 0) purchaser:purchaser];
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:self.sourceIdentifier forKey:@"sourceIdentifier"];
    [coder encodeObject:self.destinationURL forKey:@"destinationURL"];
    [coder encodeInteger:(NSInteger)self.sourceDescription forKey:@"sourceDescription"];
    [coder encodeObject:self.purchaser forKey:@"purchaser"];
    [coder encodeObject:self.impression forKey:@"impression"];
}

@end

// MARK: - UITrackingLayoutGuide

@class NSLayoutConstraint;

ENCORE_RUNTIME_CLASS(UITrackingLayoutGuide)
@interface EncoreTrackingLayoutGuide : UILayoutGuide
- (void)setConstraints:(NSArray<NSLayoutConstraint *> *)trackingConstraints activeWhenNearEdge:(UIRectEdge)edge;
- (void)setConstraints:(NSArray<NSLayoutConstraint *> *)trackingConstraints activeWhenAwayFromEdge:(UIRectEdge)edge;
- (NSArray<NSLayoutConstraint *> *)constraintsActiveWhenNearEdge:(UIRectEdge)edge;
- (NSArray<NSLayoutConstraint *> *)constraintsActiveWhenAwayFromEdge:(UIRectEdge)edge;
@end

@implementation EncoreTrackingLayoutGuide {
    NSMutableDictionary<NSNumber *, NSArray<NSLayoutConstraint *> *> *_near;
    NSMutableDictionary<NSNumber *, NSArray<NSLayoutConstraint *> *> *_away;
}

- (void)setConstraints:(NSArray<NSLayoutConstraint *> *)trackingConstraints activeWhenNearEdge:(UIRectEdge)edge {
    if (!_near) _near = [NSMutableDictionary dictionary];
    _near[@(edge)] = [trackingConstraints copy] ?: @[];
}

- (void)setConstraints:(NSArray<NSLayoutConstraint *> *)trackingConstraints activeWhenAwayFromEdge:(UIRectEdge)edge {
    if (!_away) _away = [NSMutableDictionary dictionary];
    _away[@(edge)] = [trackingConstraints copy] ?: @[];
}

- (NSArray<NSLayoutConstraint *> *)constraintsActiveWhenNearEdge:(UIRectEdge)edge {
    return _near[@(edge)] ?: @[];
}

- (NSArray<NSLayoutConstraint *> *)constraintsActiveWhenAwayFromEdge:(UIRectEdge)edge {
    return _away[@(edge)] ?: @[];
}

@end

// MARK: - UISheetPresentationControllerDetent

typedef CGFloat (^EncoreDetentResolver)(id context);

ENCORE_RUNTIME_CLASS(UISheetPresentationControllerDetent)
@interface EncoreSheetPresentationControllerDetent : NSObject
+ (instancetype)mediumDetent;
+ (instancetype)largeDetent;
+ (instancetype)customDetentWithIdentifier:(nullable NSString *)identifier
                                  resolver:(CGFloat (^)(id context))resolver;
@property (nonatomic, copy, readonly) NSString *identifier;
- (CGFloat)resolvedValueInContext:(id)context;
@end

@interface EncoreSheetPresentationControllerDetent ()
- (instancetype)initWithIdentifier:(NSString *)identifier resolver:(nullable EncoreDetentResolver)resolver medium:(BOOL)medium large:(BOOL)large;
@end

@implementation EncoreSheetPresentationControllerDetent {
    NSString *_encoreIdentifier;
    EncoreDetentResolver _encoreResolver;
    BOOL _encoreMedium;
    BOOL _encoreLarge;
}

- (instancetype)initWithIdentifier:(NSString *)identifier resolver:(EncoreDetentResolver)resolver medium:(BOOL)medium large:(BOOL)large {
    if ((self = [super init])) {
        _encoreIdentifier = [identifier copy] ?: @"";
        _encoreResolver = [resolver copy];
        _encoreMedium = medium;
        _encoreLarge = large;
    }
    return self;
}

+ (instancetype)mediumDetent {
    return [[self alloc] initWithIdentifier:UISheetPresentationControllerDetentIdentifierMedium resolver:nil medium:YES large:NO];
}

+ (instancetype)largeDetent {
    return [[self alloc] initWithIdentifier:UISheetPresentationControllerDetentIdentifierLarge resolver:nil medium:NO large:YES];
}

+ (instancetype)customDetentWithIdentifier:(NSString *)identifier resolver:(CGFloat (^)(id))resolver {
    NSString *name = [identifier copy] ?: NSUUID.UUID.UUIDString;
    return [[self alloc] initWithIdentifier:name resolver:resolver medium:NO large:NO];
}

- (NSString *)identifier {
    return _encoreIdentifier ?: @"";
}

- (CGFloat)resolvedValueInContext:(id)context {
    if (_encoreResolver) {
        if (!context) return 0;
        return _encoreResolver(context);
    }
    CGFloat maximum = 480;
    @try {
        SEL selector = NSSelectorFromString(@"maximumDetentValue");
        if (context && [context respondsToSelector:selector]) {
            maximum = ((CGFloat (*)(id, SEL))objc_msgSend)(context, selector);
        }
    } @catch (NSException *exception) {
        (void)exception;
    }
    if (_encoreMedium) return maximum / 2;
    return maximum;
}

@end

// MARK: - iOS 14/15 UIKit classes and accessibility helpers

ENCORE_RUNTIME_CLASS(UIButtonConfiguration)
@interface EncoreButtonConfiguration : NSObject <NSCopying>
@end
@implementation EncoreButtonConfiguration
+ (instancetype)plainButtonConfiguration { return [[self alloc] init]; }
+ (instancetype)grayButtonConfiguration { return [[self alloc] init]; }
+ (instancetype)tintedButtonConfiguration { return [[self alloc] init]; }
+ (instancetype)filledButtonConfiguration { return [[self alloc] init]; }
- (id)copyWithZone:(NSZone *)zone { return [[self.class alloc] init]; }
@end

ENCORE_RUNTIME_CLASS(UIPointerInteraction)
@interface EncorePointerInteraction : NSObject
@property (nonatomic, weak, readonly) id delegate;
@property (nonatomic, weak) UIView *view;
@property (nonatomic, getter=isEnabled) BOOL enabled;
- (instancetype)initWithDelegate:(nullable id)delegate;
- (void)invalidate;
@end
@implementation EncorePointerInteraction {
    __weak id _delegate;
}
- (instancetype)initWithDelegate:(id)delegate {
    if ((self = [super init])) { _delegate = delegate; _enabled = YES; }
    return self;
}
- (id)delegate { return _delegate; }
- (void)didMoveToView:(UIView *)view { _view = view; }
- (void)willMoveToView:(UIView *)view { (void)view; _view = nil; }
- (void)invalidate {}
@end

ENCORE_RUNTIME_CLASS(UIScribbleInteraction)
@interface EncoreScribbleInteraction : NSObject
@property (nonatomic, weak, readonly) id delegate;
@property (nonatomic, weak) UIView *view;
@property (nonatomic, readonly, getter=isHandlingWriting) BOOL handlingWriting;
- (instancetype)initWithDelegate:(nullable id)delegate;
@end
@implementation EncoreScribbleInteraction {
    __weak id _delegate;
}
- (instancetype)initWithDelegate:(id)delegate {
    if ((self = [super init])) { _delegate = delegate; }
    return self;
}
- (id)delegate { return _delegate; }
- (BOOL)isHandlingWriting { return NO; }
- (void)didMoveToView:(UIView *)view { _view = view; }
- (void)willMoveToView:(UIView *)view { (void)view; _view = nil; }
@end

__attribute__((visibility("default")))
BOOL UIAccessibilityButtonShapesEnabled(void) { return NO; }

__attribute__((visibility("default")))
BOOL UIAccessibilityPrefersCrossFadeTransitions(void) { return NO; }

__attribute__((visibility("default")))
NSString *const UIAccessibilityButtonShapesEnabledStatusDidChangeNotification =
    @"UIAccessibilityButtonShapesEnabledStatusDidChangeNotification";

__attribute__((visibility("default")))
NSString *const UIAccessibilityPrefersCrossFadeTransitionsStatusDidChangeNotification =
    @"UIAccessibilityPrefersCrossFadeTransitionsStatusDidChangeNotification";
