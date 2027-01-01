#pragma once
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#include <math.h>

// Pick the smallest strike that covers the attachment in device pixels.
// HEICS ordering is not necessarily increasing. Ask ImageIO for a bounded,
// orientation-correct thumbnail instead of decoding a full sized image.
static CGImageRef encoreCreateGlyphImage17(NSData *content, CGFloat points, CGFloat scale) CF_RETURNS_RETAINED;
static CGImageRef encoreCreateGlyphImage17(NSData *content, CGFloat points, CGFloat scale) {
    if (![content isKindOfClass:NSData.class] || !content.length ||
        !isfinite(points) || points <= 0 || !isfinite(scale) || scale <= 0) return NULL;
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)content, NULL);
    if (!src) return NULL;
    const size_t n = CGImageSourceGetCount(src);
    const CGFloat pixels = MIN(4096, MAX(1, ceil(points * scale)));
    size_t best = 0;
    double bestSize = 0;
    for (size_t i = 0; i < n; ++i) {
        NSDictionary *info = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src, i, NULL));
        double side = MAX([info[(__bridge NSString *)kCGImagePropertyPixelWidth] doubleValue],
                          [info[(__bridge NSString *)kCGImagePropertyPixelHeight] doubleValue]);
        if (!isfinite(side) || side <= 0) continue;
        if (bestSize < pixels ? side > bestSize : (side >= pixels && side < bestSize)) {
            best = i;
            bestSize = side;
        }
    }
    NSDictionary *options = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways : @YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform : @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize : @((NSInteger)pixels)
    };
    CGImageRef result = n ? CGImageSourceCreateThumbnailAtIndex(src, best, (__bridge CFDictionaryRef)options) : NULL;
    CFRelease(src);
    return result;
}

static CGRect encoreGlyphBounds17(CGSize image, CGFloat lineHeight, CGFloat baseline) {
    if (image.width <= 0 || image.height <= 0 || lineHeight <= 0 ||
        !isfinite(image.width) || !isfinite(image.height) || !isfinite(lineHeight)) return CGRectZero;
    CGFloat ratio = lineHeight / MAX(image.width, image.height);
    CGFloat h = image.height * ratio;
    return CGRectMake(0, (isfinite(baseline) ? baseline : 0) + (lineHeight - h) / 2,
                      image.width * ratio, h);
}

static NSString *encoreGlyphDescription17(NSData *data) {
    if (!data.length) return @"";
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) return @"";
    BOOL valid = CGImageSourceGetCount(src) > 0;
    CGImageMetadataRef metadata = valid ? CGImageSourceCopyMetadataAtIndex(src, 0, NULL) : NULL;
    NSString *value = nil;
    if (metadata) {
        value = CFBridgingRelease(CGImageMetadataCopyStringValueWithPath(metadata, NULL, CFSTR("dc:description")));
        CFRelease(metadata);
    }
    if (!value.length && valid) {
        NSDictionary *props = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src, 0, NULL));
        id candidate = props[(__bridge NSString *)kCGImagePropertyTIFFDictionary][(__bridge NSString *)kCGImagePropertyTIFFImageDescription];
        if ([candidate isKindOfClass:NSString.class]) value = candidate;
    }
    CFRelease(src);
    return value ?: @"";
}
