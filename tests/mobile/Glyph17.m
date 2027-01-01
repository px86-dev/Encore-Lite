#import "../../tweak/ios17/compat/GlyphRendering17.h"
#include <assert.h>

static void addStrike(CGImageDestinationRef target, size_t width, CGFloat red) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, width, width / 2, 8, 0, space, kCGImageAlphaPremultipliedLast);
    assert(ctx);
    CGContextSetRGBFillColor(ctx, red, 0, 1 - red, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, width, width / 2));
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    NSDictionary *metadata = @{(__bridge NSString *)kCGImagePropertyTIFFDictionary:
        @{(__bridge NSString *)kCGImagePropertyTIFFImageDescription: @"Inline picture"}};
    CGImageDestinationAddImage(target, image, (__bridge CFDictionaryRef)metadata);
    CGImageRelease(image);
    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
}
static void assertStrike(NSData *data, CGFloat points, CGFloat scale, BOOL red) {
    CGImageRef image = encoreCreateGlyphImage17(data, points, scale);
    assert(image && CGImageGetWidth(image) > 0 && CGImageGetWidth(image) <= ceil(points * scale));
    assert(fabs(2.0 * CGImageGetHeight(image) - CGImageGetWidth(image)) <= 1);
    uint8_t pixel[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGContextDrawImage(ctx, CGRectMake(0,0,1,1), image);
    assert(red ? pixel[0] > pixel[2] : pixel[0] < pixel[2]);
    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
    CGImageRelease(image);
}

int main(void) {
    @autoreleasepool {
        NSMutableData *data = [NSMutableData data];
        CGImageDestinationRef dst = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data, CFSTR("public.tiff"), 2, NULL);
        assert(dst);
        addStrike(dst, 128, YES);
        addStrike(dst, 32, NO);
        assert(CGImageDestinationFinalize(dst));
        CFRelease(dst);
        assertStrike(data, 16, 2, NO);
        assertStrike(data, 24, 3, YES);
        assertStrike(data, 72, 3, YES);
        assert(encoreGlyphDescription17(data).length > 0);
        assert(!encoreCreateGlyphImage17([@"invalid" dataUsingEncoding:NSUTF8StringEncoding], 16, 3));
        assert(!encoreCreateGlyphImage17(data, NAN, 3));
        CGRect rect = encoreGlyphBounds17(CGSizeMake(128, 64), 24, -5);
        assert(CGRectEqualToRect(rect, CGRectMake(0, 1, 24, 12)));
        assert(CGRectIsEmpty(encoreGlyphBounds17(CGSizeZero, 12, -3)));
        NSLog(@"ImageIO strike selection, descriptions, inline sizing and corrupt payloads passed");
    }
    return 0;
}
