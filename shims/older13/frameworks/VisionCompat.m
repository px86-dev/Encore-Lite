// iOS 14-15 Vision classes for iOS 13.1.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Vision/VNObservation.h>
#import <Vision/VNRequest.h>

#define ENCORE_RUNTIME_CLASS(name) __attribute__((objc_runtime_name(#name), visibility("default")))

ENCORE_RUNTIME_CLASS(VNContour)
@interface EncoreVNContour : NSObject <NSCopying>
@property (nonatomic, readonly) NSInteger pointCount;
@property (nonatomic, readonly) float aspectRatio;
@property (nonatomic, readonly) NSInteger childContourCount;
@property (nonatomic, readonly) NSArray *childContours;
@property (nonatomic, readonly) CGPathRef normalizedPath;
- (nullable EncoreVNContour *)childContourAtIndex:(NSUInteger)childIndex error:(NSError **)error;
@end
@implementation EncoreVNContour
- (NSInteger)pointCount { return 0; }
- (float)aspectRatio { return 1.0f; }
- (NSInteger)childContourCount { return 0; }
- (NSArray *)childContours { return @[]; }
- (CGPathRef)normalizedPath { return NULL; }
- (EncoreVNContour *)childContourAtIndex:(NSUInteger)childIndex error:(NSError **)error {
    (void)childIndex;
    if (error) *error = nil;
    return nil;
}
- (id)copyWithZone:(NSZone *)zone { (void)zone; return self; }
@end

ENCORE_RUNTIME_CLASS(VNContoursObservation)
@interface EncoreVNContoursObservation : VNObservation
@property (nonatomic, readonly) NSInteger contourCount;
@property (nonatomic, readonly) NSInteger topLevelContourCount;
@property (nonatomic, readonly) NSArray *topLevelContours;
@property (nonatomic, readonly) CGPathRef normalizedPath;
- (nullable EncoreVNContour *)contourAtIndex:(NSInteger)contourIndex error:(NSError **)error;
@end
@implementation EncoreVNContoursObservation
- (NSInteger)contourCount { return 0; }
- (NSInteger)topLevelContourCount { return 0; }
- (NSArray *)topLevelContours { return @[]; }
- (CGPathRef)normalizedPath { return NULL; }
- (EncoreVNContour *)contourAtIndex:(NSInteger)contourIndex error:(NSError **)error {
    (void)contourIndex;
    if (error) *error = nil;
    return nil;
}
@end

ENCORE_RUNTIME_CLASS(VNDetectContoursRequest)
@interface EncoreVNDetectContoursRequest : VNImageBasedRequest
@property (nonatomic, assign) float contrastAdjustment;
@property (nonatomic, assign) BOOL detectsDarkOnLight;
@property (nonatomic, assign) NSUInteger maximumImageDimension;
@end
@implementation EncoreVNDetectContoursRequest
- (instancetype)initWithCompletionHandler:(VNRequestCompletionHandler)completionHandler {
    if ((self = [super initWithCompletionHandler:completionHandler])) {
        _contrastAdjustment = 2.0f;
        _detectsDarkOnLight = YES;
        _maximumImageDimension = 512;
    }
    return self;
}
@end

ENCORE_RUNTIME_CLASS(VNDetectDocumentSegmentationRequest)
@interface EncoreVNDetectDocumentSegmentationRequest : VNImageBasedRequest
@end
@implementation EncoreVNDetectDocumentSegmentationRequest
@end
