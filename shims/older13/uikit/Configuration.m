// Standalone iOS 14 UIKit configuration value objects for the isolated iOS 13.1 build.
// Narrow imports keep the newer SDK's configuration headers out of this translation unit.
#import <Foundation/Foundation.h>
#import <UIKit/UIColor.h>
#import <UIKit/UIFont.h>
#import <UIKit/UIImage.h>
#import <UIKit/UIView.h>
#import <UIKit/UIAccessibility.h>
#import <UIKit/UILabel.h>
#import <UIKit/UIImageView.h>
#import <QuartzCore/CALayer.h>

@class UIVisualEffect;
@class UIListContentView;

@protocol UIContentConfiguration <NSObject, NSCopying>
- (instancetype)updatedConfigurationForState:(id)state;
- (UIView *)makeContentView;
@end

@protocol UIContentView <NSObject>
@property (nonatomic, copy) id<UIContentConfiguration> configuration;
@optional
- (BOOL)supportsConfiguration:(id<UIContentConfiguration>)configuration;
@end

typedef NS_ENUM(NSInteger, UIListContentTextAlignment) {
    UIListContentTextAlignmentNatural = 0,
    UIListContentTextAlignmentCenter = 1,
    UIListContentTextAlignmentJustified = 2,
};

typedef NS_ENUM(NSInteger, UIListContentTextTransform) {
    UIListContentTextTransformNone = 0,
    UIListContentTextTransformUppercase = 1,
    UIListContentTextTransformLowercase = 2,
};

@interface UIListContentTextProperties : NSObject <NSCopying>
@property (nonatomic, strong) UIFont *font;
@property (nonatomic, strong) UIColor *color;
@property (nonatomic) UIListContentTextAlignment alignment;
@property (nonatomic) UIListContentTextTransform textTransform;
@property (nonatomic) NSLineBreakMode lineBreakMode;
@property (nonatomic) NSInteger numberOfLines;
@property (nonatomic) BOOL adjustsFontSizeToFitWidth;
@property (nonatomic) CGFloat minimumScaleFactor;
@property (nonatomic) BOOL allowsDefaultTighteningForTruncation;
@end

@interface UIListContentImageProperties : NSObject <NSCopying>
@property (nonatomic, strong) UIImageSymbolConfiguration *preferredSymbolConfiguration;
@property (nonatomic, strong) UIColor *tintColor;
@property (nonatomic) CGSize maximumSize;
@property (nonatomic) CGSize reservedLayoutSize;
@property (nonatomic) CGFloat cornerRadius;
@property (nonatomic) BOOL accessibilityIgnoresInvertColors;
@property (nonatomic, strong) UIColor *strokeColor;
@property (nonatomic) CGFloat strokeWidth;
- (UIColor *)resolvedStrokeColorForTintColor:(UIColor *)tintColor;
@end

@interface UIBackgroundConfiguration : NSObject <NSCopying>
+ (instancetype)listPlainCellConfiguration;
+ (instancetype)listGroupedCellConfiguration;
+ (instancetype)listPlainHeaderFooterConfiguration;
+ (instancetype)listGroupedHeaderFooterConfiguration;
+ (instancetype)listCellConfiguration;
+ (instancetype)listHeaderConfiguration;
+ (instancetype)listFooterConfiguration;
+ (instancetype)clearConfiguration;
@property (nonatomic, strong) UIColor *backgroundColor;
@property (nonatomic, copy) UIVisualEffect *visualEffect;
@property (nonatomic, strong) UIView *customView;
@property (nonatomic) CGFloat cornerRadius;
@property (nonatomic) NSDirectionalEdgeInsets backgroundInsets;
@property (nonatomic) NSDirectionalEdgeInsets contentInsets;
@property (nonatomic, strong) UIColor *strokeColor;
@property (nonatomic) CGFloat strokeWidth;
@property (nonatomic) CGFloat strokeOutset;
- (instancetype)updatedConfigurationForState:(id)state;
@end

@interface UIListContentConfiguration : NSObject <NSCopying, UIContentConfiguration>
+ (instancetype)cellConfiguration;
+ (instancetype)subtitleCellConfiguration;
+ (instancetype)valueCellConfiguration;
+ (instancetype)headerConfiguration;
+ (instancetype)footerConfiguration;
+ (instancetype)plainHeaderConfiguration;
+ (instancetype)groupedHeaderConfiguration;
+ (instancetype)plainFooterConfiguration;
+ (instancetype)groupedFooterConfiguration;
+ (instancetype)sidebarHeaderConfiguration;
+ (instancetype)sidebarSubtitleCellConfiguration;
+ (instancetype)accentedSidebarCellConfiguration;
+ (instancetype)accentedSidebarSubtitleCellConfiguration;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSAttributedString *attributedText;
@property (nonatomic, copy) NSString *secondaryText;
@property (nonatomic, copy) NSAttributedString *secondaryAttributedText;
@property (nonatomic, strong) UIImage *image;
@property (nonatomic, strong, readonly) UIListContentTextProperties *textProperties;
@property (nonatomic, strong, readonly) UIListContentTextProperties *secondaryTextProperties;
@property (nonatomic, strong, readonly) UIListContentImageProperties *imageProperties;
@property (nonatomic) NSDirectionalEdgeInsets directionalLayoutMargins;
@property (nonatomic) CGFloat textToSecondaryTextHorizontalPadding;
@property (nonatomic) CGFloat textToSecondaryTextVerticalPadding;
@property (nonatomic) CGFloat imageToTextPadding;
@property (nonatomic) BOOL axesPreservingSuperviewLayoutMargins;
@property (nonatomic) BOOL prefersSideBySideTextAndSecondaryText;
- (instancetype)updatedConfigurationForState:(id)state;
- (UIView *)makeContentView;
@end

@interface UIListContentView : UIView <UIContentView>
- (instancetype)initWithConfiguration:(UIListContentConfiguration *)configuration;
@property (nonatomic, copy) id<UIContentConfiguration> configuration;
@end

@interface UIListContentView ()
- (void)encoreSetup;
- (void)encoreApplyConfiguration;
@end

#pragma mark - Text and image property objects

@implementation UIListContentTextProperties
- (instancetype)init {
    if ((self = [super init])) {
        _font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        _color = UIColor.labelColor;
        _alignment = UIListContentTextAlignmentNatural;
        _textTransform = UIListContentTextTransformNone;
        _lineBreakMode = NSLineBreakByTruncatingTail;
        _numberOfLines = 1;
        _adjustsFontSizeToFitWidth = NO;
        _minimumScaleFactor = 0;
        _allowsDefaultTighteningForTruncation = NO;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    UIListContentTextProperties *copy = [[[self class] allocWithZone:zone] init];
    copy.font = self.font;
    copy.color = self.color;
    copy.alignment = self.alignment;
    copy.textTransform = self.textTransform;
    copy.lineBreakMode = self.lineBreakMode;
    copy.numberOfLines = self.numberOfLines;
    copy.adjustsFontSizeToFitWidth = self.adjustsFontSizeToFitWidth;
    copy.minimumScaleFactor = self.minimumScaleFactor;
    copy.allowsDefaultTighteningForTruncation = self.allowsDefaultTighteningForTruncation;
    return copy;
}
@end

@implementation UIListContentImageProperties
- (instancetype)init {
    if ((self = [super init])) {
        _maximumSize = CGSizeZero;
        _reservedLayoutSize = CGSizeZero;
        _cornerRadius = 0;
        _accessibilityIgnoresInvertColors = NO;
        _strokeWidth = 0;
    }
    return self;
}
- (UIColor *)resolvedStrokeColorForTintColor:(UIColor *)tintColor {
    return self.strokeColor ?: tintColor;
}
- (id)copyWithZone:(NSZone *)zone {
    UIListContentImageProperties *copy = [[[self class] allocWithZone:zone] init];
    copy.preferredSymbolConfiguration = self.preferredSymbolConfiguration;
    copy.tintColor = self.tintColor;
    copy.maximumSize = self.maximumSize;
    copy.reservedLayoutSize = self.reservedLayoutSize;
    copy.cornerRadius = self.cornerRadius;
    copy.accessibilityIgnoresInvertColors = self.accessibilityIgnoresInvertColors;
    copy.strokeColor = self.strokeColor;
    copy.strokeWidth = self.strokeWidth;
    return copy;
}
@end

#pragma mark - Background configuration

@implementation UIBackgroundConfiguration
+ (instancetype)listPlainCellConfiguration { return [[self alloc] init]; }
+ (instancetype)listGroupedCellConfiguration { return [[self alloc] init]; }
+ (instancetype)listPlainHeaderFooterConfiguration { return [[self alloc] init]; }
+ (instancetype)listGroupedHeaderFooterConfiguration { return [[self alloc] init]; }
+ (instancetype)listCellConfiguration { return [self listPlainCellConfiguration]; }
+ (instancetype)listHeaderConfiguration { return [self listPlainHeaderFooterConfiguration]; }
+ (instancetype)listFooterConfiguration { return [self listPlainHeaderFooterConfiguration]; }
+ (instancetype)clearConfiguration { return [[self alloc] init]; }

- (instancetype)init {
    if ((self = [super init])) {
        _backgroundInsets = NSDirectionalEdgeInsetsZero;
        _contentInsets = NSDirectionalEdgeInsetsZero;
        _cornerRadius = 0;
        _strokeWidth = 0;
        _strokeOutset = 0;
    }
    return self;
}

- (instancetype)updatedConfigurationForState:(id)state {
    (void)state;
    return [self copy];
}

- (id)copyWithZone:(NSZone *)zone {
    UIBackgroundConfiguration *copy = [[[self class] allocWithZone:zone] init];
    copy.backgroundColor = self.backgroundColor;
    copy.visualEffect = self.visualEffect;
    copy.customView = self.customView;
    copy.cornerRadius = self.cornerRadius;
    copy.backgroundInsets = self.backgroundInsets;
    copy.contentInsets = self.contentInsets;
    copy.strokeColor = self.strokeColor;
    copy.strokeWidth = self.strokeWidth;
    copy.strokeOutset = self.strokeOutset;
    return copy;
}
@end

#pragma mark - List content configuration

@interface UIListContentConfiguration ()
@property (nonatomic, strong, readwrite) UIListContentTextProperties *textProperties;
@property (nonatomic, strong, readwrite) UIListContentTextProperties *secondaryTextProperties;
@property (nonatomic, strong, readwrite) UIListContentImageProperties *imageProperties;
@end

@implementation UIListContentConfiguration

- (instancetype)init {
    if ((self = [super init])) {
        _textProperties = [[UIListContentTextProperties alloc] init];
        _secondaryTextProperties = [[UIListContentTextProperties alloc] init];
        _imageProperties = [[UIListContentImageProperties alloc] init];
        _secondaryTextProperties.color = UIColor.secondaryLabelColor;
        _directionalLayoutMargins = NSDirectionalEdgeInsetsMake(8, 16, 8, 16);
        _textToSecondaryTextHorizontalPadding = 8;
        _textToSecondaryTextVerticalPadding = 2;
        _imageToTextPadding = 12;
        _axesPreservingSuperviewLayoutMargins = YES;
        _prefersSideBySideTextAndSecondaryText = NO;
    }
    return self;
}

+ (instancetype)cellConfiguration {
    return [[self alloc] init];
}

+ (instancetype)subtitleCellConfiguration {
    UIListContentConfiguration *configuration = [[self alloc] init];
    configuration.secondaryTextProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    configuration.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    return configuration;
}

+ (instancetype)valueCellConfiguration {
    UIListContentConfiguration *configuration = [[self alloc] init];
    configuration.prefersSideBySideTextAndSecondaryText = YES;
    configuration.textToSecondaryTextHorizontalPadding = 8;
    configuration.textToSecondaryTextVerticalPadding = 0;
    return configuration;
}

+ (instancetype)plainHeaderConfiguration {
    UIListContentConfiguration *configuration = [[self alloc] init];
    configuration.textProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    configuration.textProperties.color = UIColor.secondaryLabelColor;
    return configuration;
}

+ (instancetype)groupedHeaderConfiguration {
    return [self plainHeaderConfiguration];
}

+ (instancetype)headerConfiguration {
    return [self plainHeaderConfiguration];
}

+ (instancetype)plainFooterConfiguration {
    UIListContentConfiguration *configuration = [[self alloc] init];
    configuration.textProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    configuration.textProperties.color = UIColor.secondaryLabelColor;
    return configuration;
}

+ (instancetype)groupedFooterConfiguration {
    return [self plainFooterConfiguration];
}

+ (instancetype)footerConfiguration {
    return [self plainFooterConfiguration];
}

+ (instancetype)sidebarHeaderConfiguration {
    return [self plainHeaderConfiguration];
}

+ (instancetype)sidebarSubtitleCellConfiguration {
    return [self subtitleCellConfiguration];
}

+ (instancetype)accentedSidebarCellConfiguration {
    return [self cellConfiguration];
}

+ (instancetype)accentedSidebarSubtitleCellConfiguration {
    return [self subtitleCellConfiguration];
}

- (instancetype)updatedConfigurationForState:(id)state {
    (void)state;
    return [self copy];
}

- (UIView *)makeContentView {
    return [[UIListContentView alloc] initWithConfiguration:self];
}

- (id)copyWithZone:(NSZone *)zone {
    UIListContentConfiguration *copy = [[[self class] allocWithZone:zone] init];
    copy.text = self.text;
    copy.attributedText = self.attributedText;
    copy.secondaryText = self.secondaryText;
    copy.secondaryAttributedText = self.secondaryAttributedText;
    copy.image = self.image;
    copy.textProperties = [self.textProperties copy];
    copy.secondaryTextProperties = [self.secondaryTextProperties copy];
    copy.imageProperties = [self.imageProperties copy];
    copy.directionalLayoutMargins = self.directionalLayoutMargins;
    copy.textToSecondaryTextHorizontalPadding = self.textToSecondaryTextHorizontalPadding;
    copy.textToSecondaryTextVerticalPadding = self.textToSecondaryTextVerticalPadding;
    copy.imageToTextPadding = self.imageToTextPadding;
    copy.axesPreservingSuperviewLayoutMargins = self.axesPreservingSuperviewLayoutMargins;
    copy.prefersSideBySideTextAndSecondaryText = self.prefersSideBySideTextAndSecondaryText;
    return copy;
}
@end

#pragma mark - Content view

static NSTextAlignment EncoreTextAlignment(UIListContentTextAlignment alignment, BOOL naturalRight) {
    switch (alignment) {
        case UIListContentTextAlignmentCenter: return NSTextAlignmentCenter;
        case UIListContentTextAlignmentJustified: return NSTextAlignmentJustified;
        case UIListContentTextAlignmentNatural:
        default: return naturalRight ? NSTextAlignmentRight : NSTextAlignmentNatural;
    }
}

static NSString *EncoreTransformedText(NSString *text, UIListContentTextTransform transform) {
    if (!text.length) return text;
    switch (transform) {
        case UIListContentTextTransformUppercase: return text.uppercaseString;
        case UIListContentTextTransformLowercase: return text.lowercaseString;
        case UIListContentTextTransformNone:
        default: return text;
    }
}

static NSAttributedString *EncoreTransformedAttributedText(NSAttributedString *text, UIListContentTextTransform transform) {
    if (!text.length || transform == UIListContentTextTransformNone) return text;
    NSMutableAttributedString *copy = [text mutableCopy];
    NSString *changed = transform == UIListContentTextTransformUppercase ? copy.string.uppercaseString : copy.string.lowercaseString;
    [copy replaceCharactersInRange:NSMakeRange(0, copy.length) withString:changed];
    return copy;
}

static void EncoreApplyText(UILabel *label, NSString *text, NSAttributedString *attributedText,
                            UIListContentTextProperties *properties, BOOL naturalRight) {
    label.font = properties.font ?: [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    label.textColor = properties.color ?: UIColor.labelColor;
    label.textAlignment = EncoreTextAlignment(properties.alignment, naturalRight);
    label.lineBreakMode = properties.lineBreakMode;
    label.numberOfLines = properties.numberOfLines;
    label.adjustsFontSizeToFitWidth = properties.adjustsFontSizeToFitWidth;
    label.minimumScaleFactor = properties.minimumScaleFactor;
    label.allowsDefaultTighteningForTruncation = properties.allowsDefaultTighteningForTruncation;
    if (attributedText) {
        label.attributedText = EncoreTransformedAttributedText(attributedText, properties.textTransform);
    } else {
        label.attributedText = nil;
        label.text = EncoreTransformedText(text, properties.textTransform);
    }
    label.hidden = !(text.length || attributedText.length);
}

static void EncoreApplyImage(UIImageView *imageView, UIImage *image, UIListContentImageProperties *properties) {
    imageView.image = image;
    imageView.hidden = (image == nil);
    imageView.contentMode = UIViewContentModeScaleAspectFit;
    imageView.tintColor = properties.tintColor;
    imageView.preferredSymbolConfiguration = properties.preferredSymbolConfiguration;
    imageView.accessibilityIgnoresInvertColors = properties.accessibilityIgnoresInvertColors;
    imageView.layer.cornerRadius = properties.cornerRadius;
    imageView.clipsToBounds = (properties.cornerRadius > 0);
}

static CGSize EncoreScaleToFit(CGSize size, CGSize limit) {
    if (size.width <= 0 || size.height <= 0) return size;
    CGFloat scale = 1;
    if (limit.width > 0) scale = MIN(scale, limit.width / size.width);
    if (limit.height > 0) scale = MIN(scale, limit.height / size.height);
    if (scale < 1) {
        size.width *= scale;
        size.height *= scale;
    }
    return size;
}

static CGSize EncoreImageLayoutSize(UIImage *image, UIListContentImageProperties *properties) {
    if (!image) return CGSizeZero;
    CGSize size = image.size;
    CGSize reserved = properties.reservedLayoutSize;
    if (reserved.width > 0 && reserved.height > 0) {
        size = reserved;
    } else if (reserved.width > 0 && image.size.width > 0) {
        size = CGSizeMake(reserved.width, image.size.height * reserved.width / image.size.width);
    } else if (reserved.height > 0 && image.size.height > 0) {
        size = CGSizeMake(image.size.width * reserved.height / image.size.height, reserved.height);
    }
    size = EncoreScaleToFit(size, properties.maximumSize);
    return CGSizeMake(MAX(0, size.width), MAX(0, size.height));
}

@implementation UIListContentView {
    UIListContentConfiguration *_configuration;
    UILabel *_textLabel;
    UILabel *_secondaryTextLabel;
    UIImageView *_imageView;
}

- (void)encoreSetup {
    self.backgroundColor = UIColor.clearColor;
    self.opaque = NO;

    _imageView = [[UIImageView alloc] initWithFrame:CGRectZero];
    _imageView.contentMode = UIViewContentModeScaleAspectFit;
    _imageView.backgroundColor = UIColor.clearColor;

    _textLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _textLabel.backgroundColor = UIColor.clearColor;
    _textLabel.numberOfLines = 1;
    _textLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    _secondaryTextLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _secondaryTextLabel.backgroundColor = UIColor.clearColor;
    _secondaryTextLabel.numberOfLines = 1;
    _secondaryTextLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    [self addSubview:_imageView];
    [self addSubview:_textLabel];
    [self addSubview:_secondaryTextLabel];
}

- (instancetype)init {
    return [self initWithFrame:CGRectZero];
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self encoreSetup];
        self.configuration = [UIListContentConfiguration cellConfiguration];
    }
    return self;
}

- (instancetype)initWithConfiguration:(UIListContentConfiguration *)configuration {
    if ((self = [super initWithFrame:CGRectZero])) {
        [self encoreSetup];
        self.configuration = configuration ?: [UIListContentConfiguration cellConfiguration];
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super initWithCoder:coder])) {
        [self encoreSetup];
        self.configuration = [UIListContentConfiguration cellConfiguration];
    }
    return self;
}

- (id<UIContentConfiguration>)configuration {
    return _configuration;
}

- (void)setConfiguration:(id<UIContentConfiguration>)configuration {
    if (![configuration isKindOfClass:UIListContentConfiguration.class]) return;
    _configuration = [(UIListContentConfiguration *)configuration copy];
    [self encoreApplyConfiguration];
    [self setNeedsLayout];
}

- (BOOL)supportsConfiguration:(id<UIContentConfiguration>)configuration {
    return [configuration isKindOfClass:UIListContentConfiguration.class];
}

- (void)encoreApplyConfiguration {
    UIListContentConfiguration *configuration = _configuration;
    if (!configuration) return;
    BOOL sideBySide = configuration.prefersSideBySideTextAndSecondaryText;
    EncoreApplyText(_textLabel, configuration.text, configuration.attributedText, configuration.textProperties, NO);
    EncoreApplyText(_secondaryTextLabel, configuration.secondaryText, configuration.secondaryAttributedText,
                    configuration.secondaryTextProperties, sideBySide);
    EncoreApplyImage(_imageView, configuration.image, configuration.imageProperties);
}

static CGSize EncoreLabelSize(UILabel *label, CGFloat width) {
    if (label.hidden || width <= 0) return CGSizeZero;
    CGSize fit = [label sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)];
    return CGSizeMake(MIN(width, ceil(fit.width)), ceil(fit.height));
}

- (void)layoutSubviews {
    [super layoutSubviews];
    UIListContentConfiguration *configuration = _configuration;
    if (!configuration) return;

    CGRect bounds = self.bounds;
    NSDirectionalEdgeInsets margins = configuration.directionalLayoutMargins;
    BOOL rightToLeft = (self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft);
    CGFloat leading = rightToLeft ? margins.trailing : margins.leading;
    CGFloat trailing = rightToLeft ? margins.leading : margins.trailing;
    CGFloat minX = leading;
    CGFloat maxX = CGRectGetWidth(bounds) - trailing;
    CGFloat minY = margins.top;
    CGFloat maxY = CGRectGetHeight(bounds) - margins.bottom;
    CGFloat availableWidth = MAX(0, maxX - minX);
    CGFloat availableHeight = MAX(0, maxY - minY);

    CGSize imageSize = EncoreImageLayoutSize(configuration.image, configuration.imageProperties);
    imageSize = EncoreScaleToFit(imageSize, CGSizeMake(availableWidth, availableHeight));
    BOOL hasImage = (configuration.image != nil);
    CGFloat imageWidth = hasImage ? imageSize.width : 0;
    CGFloat imageHeight = hasImage ? imageSize.height : 0;
    if (hasImage) {
        CGFloat imageX = rightToLeft ? maxX - imageWidth : minX;
        CGFloat imageY = minY + MAX(0, (availableHeight - imageHeight) / 2);
        _imageView.frame = CGRectMake(imageX, imageY, imageWidth, imageHeight);
    } else {
        _imageView.frame = CGRectZero;
    }

    CGFloat textMinX = minX;
    CGFloat textMaxX = maxX;
    if (hasImage) {
        CGFloat padding = MAX(0, configuration.imageToTextPadding);
        if (rightToLeft) textMinX = minX + imageWidth + padding;
        else textMaxX = maxX - imageWidth - padding;
    }
    CGFloat textWidth = MAX(0, textMaxX - textMinX);

    BOOL hasPrimary = !_textLabel.hidden;
    BOOL hasSecondary = !_secondaryTextLabel.hidden;
    if (!hasPrimary && !hasSecondary) {
        _textLabel.frame = CGRectZero;
        _secondaryTextLabel.frame = CGRectZero;
        return;
    }

    if (hasPrimary && hasSecondary && configuration.prefersSideBySideTextAndSecondaryText) {
        CGFloat horizontalPadding = MAX(0, configuration.textToSecondaryTextHorizontalPadding);
        CGSize secondaryFit = [_secondaryTextLabel sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)];
        CGFloat secondaryWidth = MIN(textWidth, ceil(secondaryFit.width));
        CGFloat primaryWidth = MAX(0, textWidth - secondaryWidth - horizontalPadding);
        CGSize primarySize = EncoreLabelSize(_textLabel, primaryWidth);
        CGSize secondarySize = EncoreLabelSize(_secondaryTextLabel, MAX(1, secondaryWidth));
        CGFloat rowHeight = MAX(primarySize.height, secondarySize.height);
        CGFloat rowY = minY + MAX(0, (availableHeight - rowHeight) / 2);
        if (rightToLeft) {
            _textLabel.frame = CGRectMake(textMinX, rowY, primaryWidth, primarySize.height);
            _secondaryTextLabel.frame = CGRectMake(textMinX + primaryWidth + horizontalPadding, rowY, secondaryWidth, secondarySize.height);
        } else {
            _secondaryTextLabel.frame = CGRectMake(textMaxX - secondaryWidth, rowY, secondaryWidth, secondarySize.height);
            _textLabel.frame = CGRectMake(textMinX, rowY, primaryWidth, primarySize.height);
        }
        return;
    }

    CGFloat verticalPadding = MAX(0, configuration.textToSecondaryTextVerticalPadding);
    if (hasPrimary && hasSecondary) {
        CGSize primarySize = EncoreLabelSize(_textLabel, textWidth);
        CGSize secondarySize = EncoreLabelSize(_secondaryTextLabel, textWidth);
        CGFloat totalHeight = primarySize.height + verticalPadding + secondarySize.height;
        CGFloat y = minY + MAX(0, (availableHeight - totalHeight) / 2);
        _textLabel.frame = CGRectMake(textMinX, y, textWidth, primarySize.height);
        _secondaryTextLabel.frame = CGRectMake(textMinX, y + primarySize.height + verticalPadding, textWidth, secondarySize.height);
    } else {
        UILabel *only = hasPrimary ? _textLabel : _secondaryTextLabel;
        UILabel *other = hasPrimary ? _secondaryTextLabel : _textLabel;
        CGSize fit = EncoreLabelSize(only, textWidth);
        CGFloat y = minY + MAX(0, (availableHeight - fit.height) / 2);
        only.frame = CGRectMake(textMinX, y, textWidth, fit.height);
        other.frame = CGRectZero;
    }
}

- (CGSize)sizeThatFits:(CGSize)size {
    UIListContentConfiguration *configuration = _configuration;
    if (!configuration) return CGSizeZero;
    NSDirectionalEdgeInsets margins = configuration.directionalLayoutMargins;
    CGFloat horizontalInsets = margins.leading + margins.trailing;
    CGFloat verticalInsets = margins.top + margins.bottom;
    CGSize imageSize = EncoreImageLayoutSize(configuration.image, configuration.imageProperties);
    CGFloat imagePadding = configuration.image ? MAX(0, configuration.imageToTextPadding) : 0;
    BOOL constrained = (size.width > 0 && size.width < CGFLOAT_MAX / 2);
    CGFloat textWidth = constrained ? MAX(0, size.width - horizontalInsets - imageSize.width - imagePadding) : CGFLOAT_MAX;

    BOOL hasPrimary = (configuration.text.length > 0 || configuration.attributedText.length > 0);
    BOOL hasSecondary = (configuration.secondaryText.length > 0 || configuration.secondaryAttributedText.length > 0);
    CGSize primary = CGSizeZero;
    CGSize secondary = CGSizeZero;
    if (hasPrimary) {
        primary = constrained ? [_textLabel sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)] : _textLabel.intrinsicContentSize;
        primary.width = ceil(primary.width);
        primary.height = ceil(primary.height);
    }
    if (hasSecondary) {
        secondary = constrained ? [_secondaryTextLabel sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)] : _secondaryTextLabel.intrinsicContentSize;
        secondary.width = ceil(secondary.width);
        secondary.height = ceil(secondary.height);
    }

    CGFloat textHeight = 0;
    CGFloat naturalTextWidth = 0;
    if (hasPrimary && hasSecondary && configuration.prefersSideBySideTextAndSecondaryText) {
        textHeight = MAX(primary.height, secondary.height);
        naturalTextWidth = primary.width + MAX(0, configuration.textToSecondaryTextHorizontalPadding) + secondary.width;
    } else if (hasPrimary && hasSecondary) {
        textHeight = primary.height + MAX(0, configuration.textToSecondaryTextVerticalPadding) + secondary.height;
        naturalTextWidth = MAX(primary.width, secondary.width);
    } else if (hasPrimary) {
        textHeight = primary.height;
        naturalTextWidth = primary.width;
    } else if (hasSecondary) {
        textHeight = secondary.height;
        naturalTextWidth = secondary.width;
    }

    CGFloat naturalWidth = horizontalInsets + imageSize.width + imagePadding + naturalTextWidth;
    CGFloat naturalHeight = verticalInsets + MAX(imageSize.height, textHeight);
    CGFloat width = constrained ? MIN(size.width, naturalWidth) : naturalWidth;
    return CGSizeMake(ceil(width), ceil(naturalHeight));
}

- (CGSize)intrinsicContentSize {
    return [self sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
}

@end
