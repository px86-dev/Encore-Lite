#import "UIKitList17.h"

@interface EncoreListStyle17 ()
@property (nonatomic, strong) UIColor *source;
@property (nonatomic) CGFloat opacity;
@property (nonatomic) CGFloat lineWidth;
@property (nonatomic, strong) UIColor *lineColor;
@property (nonatomic, copy) EncoreListTransform17 transformer;
@end
@implementation EncoreListStyle17
@end

static char listStyleKey17, listStrokeKey17;
static void prepareList17(void);
EncoreListStyle17 *EncoreReadList17(UIColor *color) {
    return color ? objc_getAssociatedObject(color, &listStyleKey17) : nil;
}

static UIColor *markedColor17(EncoreListStyle17 *style) {
    // Never annotate shared system or app-owned colors. A second change
    // unwraps the previous color instead of stacking provider closures.
    UIColor *base = style.source ?: UIColor.tintColor;
    UIColor *carrier = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return [base resolvedColorWithTraitCollection:traits];
    }];
    objc_setAssociatedObject(carrier, &listStyleKey17, style, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    prepareList17();
    return carrier;
}

UIColor *EncoreListOpacity17(UIColor *color, CGFloat opacity) {
    if (!isfinite(opacity)) return color;
    EncoreListStyle17 *old = EncoreReadList17(color);
    UIColor *base = old ? (old.source ?: UIColor.tintColor) : color;
    if (opacity >= 1) return base;
    if (old && old.opacity == MAX(0, opacity)) return color;
    EncoreListStyle17 *style = [EncoreListStyle17 new];
    style.source = base;
    style.opacity = MAX(0, opacity);
    return markedColor17(style);
}

static EncoreListStyle17 *strokeStyle17(CGFloat width, UIColor *color, EncoreListTransform17 transform) {
    if (width <= 0 && !color && !transform) return nil;
    EncoreListStyle17 *style = [EncoreListStyle17 new];
    style.opacity = 1;
    style.lineWidth = MAX(0, width);
    style.lineColor = color;
    style.transformer = transform;
    return style;
}
UIColor *EncoreListStroke17(UIColor *tint, CGFloat width, UIColor *color, EncoreListTransform17 transform) {
    if (!isfinite(width)) return tint;
    EncoreListStyle17 *old = EncoreReadList17(tint);
    UIColor *base = old ? old.source : tint;
    EncoreListStyle17 *style = strokeStyle17(width, color, transform);
    if (!style) return base;
    style.source = base;
    return markedColor17(style);
}

static EncoreListStyle17 *listImageStyle17(UIListContentImageProperties *properties) {
    return objc_getAssociatedObject(properties, &listStrokeKey17) ?: EncoreReadList17(properties.tintColor);
}
static void setListImageStyle17(id properties, CGFloat width, UIColor *color, EncoreListTransform17 transform) {
    if (!isfinite(width)) return;
    EncoreListStyle17 *style = strokeStyle17(width, color, transform);
    if (style) prepareList17();
    objc_setAssociatedObject(properties, &listStrokeKey17, style, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static CGFloat listStrokeWidth17(id properties, SEL cmd) {
    return listImageStyle17(properties).lineWidth;
}
static void setListStrokeWidth17(id properties, SEL cmd, CGFloat width) {
    EncoreListStyle17 *style = listImageStyle17(properties);
    setListImageStyle17(properties, width, style.lineColor, style.transformer);
}
static UIColor *listStrokeColor17(id properties, SEL cmd) {
    return listImageStyle17(properties).lineColor;
}
static void setListStrokeColor17(id properties, SEL cmd, UIColor *color) {
    EncoreListStyle17 *style = listImageStyle17(properties);
    setListImageStyle17(properties, style.lineWidth, color, style.transformer);
}
static EncoreListTransform17 listStrokeTransform17(id properties, SEL cmd) {
    return listImageStyle17(properties).transformer;
}
static void setListStrokeTransform17(id properties, SEL cmd, EncoreListTransform17 transform) {
    EncoreListStyle17 *style = listImageStyle17(properties);
    setListImageStyle17(properties, style.lineWidth, style.lineColor, transform);
}
static UIColor *resolveListStroke17(id properties, SEL cmd, UIColor *tint) {
    EncoreListStyle17 *style = listImageStyle17(properties);
    UIColor *base = style.lineColor ?: tint;
    return style.transformer ? (style.transformer(base) ?: base) : base;
}
static NSNumber *listTextOpacity17(UIListContentConfiguration *configuration) {
    if (![configuration isKindOfClass:UIListContentConfiguration.class]) return nil;
    EncoreListStyle17 *style = EncoreReadList17(configuration.textProperties.color)
                            ?: EncoreReadList17(configuration.secondaryTextProperties.color);
    return style ? @(style.opacity) : nil;
}
static void copyListStyle17(UIListContentConfiguration *source, UIListContentConfiguration *result) {
    if (!result || source == result || ![result isKindOfClass:UIListContentConfiguration.class]) return;
    EncoreListStyle17 *style = listImageStyle17(source.imageProperties);
    if (style && source.imageProperties != result.imageProperties)
        objc_setAssociatedObject(result.imageProperties, &listStrokeKey17, style, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

#ifndef ENCORE_LIST_TEST
static char listRimKey17;
static void updateListRim17(UIListContentView *row, UIListContentConfiguration *configuration) {
    CALayer *rim = objc_getAssociatedObject(row, &listRimKey17);
    UIListContentImageProperties *properties = configuration.imageProperties;
    CGFloat width = listStrokeWidth17(properties, NULL);
    UILayoutGuide *guide = width > 0 && configuration.image ? row.imageLayoutGuide : nil;
    CGRect rect = guide.owningView ? [row convertRect:guide.layoutFrame fromView:guide.owningView] : CGRectZero;
    if (CGRectIsEmpty(rect) || !isfinite(rect.size.width) || !isfinite(rect.size.height)) {
        if (rim) {
            [rim removeFromSuperlayer];
            objc_setAssociatedObject(row, &listRimKey17, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    UIColor *color = resolveListStroke17(properties, NULL, row.tintColor ?: UIColor.tintColor);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!rim) {
        rim = [CALayer layer];
        rim.cornerCurve = kCACornerCurveContinuous;
        [row.layer addSublayer:rim];
        objc_setAssociatedObject(row, &listRimKey17, rim, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat half = MIN(rect.size.width, rect.size.height) / 2;
    rim.frame = rect;
    rim.borderWidth = MIN(half, width);
    rim.borderColor = [color resolvedColorWithTraitCollection:row.traitCollection].CGColor;
    rim.cornerRadius = MIN(half, MAX(0, properties.cornerRadius));
    [CATransaction commit];
}
#endif
