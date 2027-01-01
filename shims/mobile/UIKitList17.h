#pragma once
#ifndef ENCORE_LIST_TEST
#import <UIKit/UIKit.h>
#endif

// The Swift overlay is a value type on 17. Its Objective-C counterpart is
// a copyable object. Carry immutable per-value state via a fresh dynamic
// color, preserving the original color, tint inheritance and transformers.
NS_ASSUME_NONNULL_BEGIN
typedef UIColor * _Nonnull (^EncoreListTransform17)(UIColor * _Nonnull);
@interface EncoreListStyle17 : NSObject
@property (nonatomic, readonly) CGFloat opacity;
@property (nonatomic, readonly) CGFloat lineWidth;
@property (nonatomic, readonly, nullable) UIColor *lineColor;
@property (nonatomic, readonly, nullable) EncoreListTransform17 transformer;
@end
EncoreListStyle17 * _Nullable EncoreReadList17(UIColor * _Nullable color);
UIColor *EncoreListOpacity17(UIColor *color, CGFloat opacity);
UIColor * _Nullable EncoreListStroke17(UIColor * _Nullable tint, CGFloat width,
                                       UIColor * _Nullable color, EncoreListTransform17 _Nullable transform);
NS_ASSUME_NONNULL_END
