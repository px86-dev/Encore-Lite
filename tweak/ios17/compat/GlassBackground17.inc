// Live mirrored edges for UIKit's explicit background extension view.
// Replicate only this container's content. No window snapshots and
// no duplicate accessibility elements or controls.
@interface EncoreMirrorPlane17 : UIView
@end
@implementation EncoreMirrorPlane17
+ (Class)layerClass { return CAReplicatorLayer.class; }
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}
@end

@interface EncoreEdgeStencil17 : UIView
@end
@implementation EncoreEdgeStencil17
+ (Class)layerClass { return CAShapeLayer.class; }
@end

// Manual constraints can resolve the content's frame after its parent
// completed layout. Invalidate on geometry changes only. This avoids
// observing private UIKit properties or running a display link.
@interface EncoreEdgeCrop17 : UIView
@property (nonatomic, weak) UIView *owner;
@property (nonatomic, weak) UIView *source;
@end

@implementation EncoreEdgeCrop17 {
    CGRect _lastFrame;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect frame = self.source.superview == self ? self.source.frame : CGRectZero;
    if (CGRectEqualToRect(frame, _lastFrame)) return;
    _lastFrame = frame;
    [self.owner setNeedsLayout];
}
- (void)willRemoveSubview:(UIView *)subview {
    [super willRemoveSubview:subview];
    if (subview == self.source) [self.owner setNeedsLayout];
}
@end

// Keep the SDK's declaration and UIKit's iOS 17 superclass intact. A
// distinct source name avoids redeclaring Apple's class on newer SDKs.
__attribute__((visibility("default"), objc_runtime_name("UIBackgroundExtensionView")))
@interface EncoreBackgroundExtension17 : UIView
@property (nonatomic, strong) UIView *contentView;
@property (nonatomic) BOOL automaticallyPlacesContentView;
@end

@implementation EncoreBackgroundExtension17 {
    NSArray<EncoreMirrorPlane17 *> *_planes;
    EncoreEdgeCrop17 *_crop;
    UIVisualEffectView *_frost;
    EncoreEdgeStencil17 *_stencil;
    CGRect _previousBounds, _previousSource;
    BOOL _previousReduced;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) [self encoreConfigure];
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super initWithCoder:coder])) [self encoreConfigure];
    return self;
}
- (void)encoreConfigure {
    _automaticallyPlacesContentView = YES;
    self.clipsToBounds = YES;
    NSMutableArray *planes = [NSMutableArray arrayWithCapacity:4];
    UIView *parent = self;
    for (int side = 0; side < 4; ++side) {
        EncoreMirrorPlane17 *plane = [EncoreMirrorPlane17 new];
        plane.layer.anchorPoint = CGPointZero;
        [parent addSubview:plane];
        [planes addObject:plane];
        parent = plane;
    }
    _planes = planes.copy;
    _crop = [EncoreEdgeCrop17 new];
    _crop.owner = self;
    _crop.autoresizesSubviews = NO;
    _crop.clipsToBounds = YES;
    [parent addSubview:_crop];
    _frost = [[UIVisualEffectView alloc] initWithEffect:
              [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
    _frost.userInteractionEnabled = NO;
    _frost.accessibilityElementsHidden = YES;
    _frost.hidden = YES;
    _stencil = [EncoreEdgeStencil17 new];
    ((CAShapeLayer *)_stencil.layer).fillRule = kCAFillRuleEvenOdd;
    [self addSubview:_frost];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(encoreTransparencyChanged:)
        name:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (void)encoreTransparencyChanged:(NSNotification *)note { [self setNeedsLayout]; }
- (void)safeAreaInsetsDidChange {
    [super safeAreaInsetsDidChange];
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}
- (void)setAutomaticallyPlacesContentView:(BOOL)automatic {
    if (automatic == _automaticallyPlacesContentView) return;
    _automaticallyPlacesContentView = automatic;
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}
- (void)setContentView:(UIView *)view {
    if (view == _contentView && (!view || view.superview == _crop)) return;
    if (view && (view == self || view == _crop || [_crop isDescendantOfView:view])) return;
    if (_contentView.superview == _crop) [_contentView removeFromSuperview];
    _contentView = view;
    if (view) [_crop addSubview:view];
    _crop.source = view;
    _previousBounds = CGRectNull;
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}
- (CGSize)intrinsicContentSize {
    if (!_contentView || !_automaticallyPlacesContentView) return super.intrinsicContentSize;
    CGSize size = _contentView.intrinsicContentSize;
    UIEdgeInsets insets = self.safeAreaInsets;
    if (size.width != UIViewNoIntrinsicMetric) size.width += insets.left + insets.right;
    if (size.height != UIViewNoIntrinsicMetric) size.height += insets.top + insets.bottom;
    return size;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    if (_automaticallyPlacesContentView && _contentView.superview == _crop) {
        CGRect safe = UIEdgeInsetsInsetRect(bounds, self.safeAreaInsets);
        safe.size.width = MAX(0, safe.size.width);
        safe.size.height = MAX(0, safe.size.height);
        if (!CGRectEqualToRect(_contentView.frame,safe)) _contentView.frame = safe;
    }
    CGRect source = _contentView.superview == _crop ? CGRectIntersection(_contentView.frame,bounds) : CGRectZero;
    BOOL reduced = UIAccessibilityIsReduceTransparencyEnabled();
    if (CGRectEqualToRect(_previousBounds, bounds) && CGRectEqualToRect(_previousSource, source) &&
        reduced == _previousReduced) return;
    _previousSource = source;
    _previousBounds = bounds;
    _previousReduced = reduced;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    BOOL valid = !CGRectIsEmpty(source) && !CGRectIsInfinite(source);
    _crop.hidden = !valid;
    _frost.hidden = !valid || CGRectEqualToRect(source,bounds);
    if (!valid) {
        [CATransaction commit];
        return;
    }
    CGRect local = CGRectOffset(source,-bounds.origin.x,-bounds.origin.y);
    CGRect viewport = (CGRect){CGPointZero,bounds.size};
    // The crop's bounds preserve the caller's coordinate space, including
    // explicit frames supplied with automaticallyPlacesContentView = NO.
    _crop.bounds = source;
    _crop.center = CGPointMake(CGRectGetMidX(local), CGRectGetMidY(local));
    CGFloat edges[] = {CGRectGetMinX(local), CGRectGetMaxX(local), CGRectGetMinY(local), CGRectGetMaxY(local)};
    CGFloat gaps[] = {edges[0], bounds.size.width - edges[1], edges[2], bounds.size.height - edges[3]};
    for (int side = 0; side < 4; ++side) {
        BOOL horizontal = side < 2;
        EncoreMirrorPlane17 *plane = _planes[side];
        plane.frame = side == 0 ? bounds : viewport;
        CAReplicatorLayer *layer = (CAReplicatorLayer *)plane.layer;
        CGFloat length = horizontal ? local.size.width : local.size.height;
        EncoreReflection17 mirror = encoreReflection17(edges[side], length, reduced ? 0 : gaps[side]);
        layer.instanceCount = mirror.scale < 0 ? 2 : 1;
        CGAffineTransform transform = horizontal
            ? CGAffineTransformMake(mirror.scale,0,0,1,mirror.offset,0)
            : CGAffineTransformMake(1,0,0,mirror.scale,0,mirror.offset);
        layer.instanceTransform = CATransform3DMakeAffineTransform(transform);
    }
    if (!_frost.hidden) {
        _frost.frame = bounds;
        _frost.backgroundColor = reduced ? UIColor.systemBackgroundColor : UIColor.clearColor;
        // Only the extension is blurred. Reassign the public mask view as
        // UIVisualEffectView takes a copy of its mask for the backdrop.
        _frost.maskView = nil;
        _stencil.frame = viewport;
        UIBezierPath *path = [UIBezierPath bezierPathWithRect:viewport];
        [path appendPath:[UIBezierPath bezierPathWithRect:local]];
        ((CAShapeLayer *)_stencil.layer).path = path.CGPath;
        _frost.maskView = _stencil;
    }
    [CATransaction commit];
}
@end
