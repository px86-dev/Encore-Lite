// AVIF pictures on iOS 15. iOS reads them since version 16; before that ImageIO takes the file for a HEIF one with no picture in it. YouTube's server sends
// nearly all of its previews that way, and they stayed gray (issue 314). Here libavif and dav1d (scripts/build_avif.sh) decode the picture, and ImageIO gets
// it as a TIFF without compression: what an app does with it afterwards is up to the system again. Of a moving picture this is the first one.
//
// An app's calls to CGImageSource... come here by name (../forced.txt). UIImage calls ImageIO from inside of the system, so its initializers are replaced.
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <avif/avif.h>
#include <dlfcn.h>
#include "../../common/CrashNote.h"

#define EXPORT __attribute__((visibility("default"), used))

static BOOL isAvif(const uint8_t *b, size_t length) {           // `ftyp` with the brand avif or avis, as the main one or in the list
    if (length < 16 || memcmp(b + 4, "ftyp", 4)) return NO;
    size_t end = (size_t)b[0] << 24 | b[1] << 16 | b[2] << 8 | b[3];
    if (end > length) end = length;
    for (size_t at = 8; at + 4 <= end && at < 128; at += at == 8 ? 8 : 4) if (!memcmp(b + at, "avif", 4) || !memcmp(b + at, "avis", 4)) return YES;
    return NO;
}

static CGColorSpaceRef colorSpaceOf(const avifImage *image) {
    if (image->icc.size) {
        NSData *profile = [NSData dataWithBytes:image->icc.data length:image->icc.size];
        CGColorSpaceRef own = CGColorSpaceCreateWithICCData((__bridge CFDataRef)profile);
        if (own && CGColorSpaceGetModel(own) == kCGColorSpaceModelRGB) return own;
        CGColorSpaceRelease(own);
    }
    const BOOL pq = image->transferCharacteristics == AVIF_TRANSFER_CHARACTERISTICS_PQ, hlg = image->transferCharacteristics == AVIF_TRANSFER_CHARACTERISTICS_HLG;
    CFStringRef name = kCGColorSpaceSRGB;
    if (image->colorPrimaries == AVIF_COLOR_PRIMARIES_SMPTE432) name = pq ? kCGColorSpaceDisplayP3_PQ : hlg ? kCGColorSpaceDisplayP3_HLG : kCGColorSpaceDisplayP3;
    else if (image->colorPrimaries == AVIF_COLOR_PRIMARIES_BT2020) name = pq ? kCGColorSpaceITUR_2100_PQ : hlg ? kCGColorSpaceITUR_2100_HLG : kCGColorSpaceITUR_2020;
    return CGColorSpaceCreateWithName(name);
}

// The place of the first pixel, as Exif has it: libavif gives the file's quarter turns (against the clock) and mirror.
static int orientationOf(const avifImage *image) {
    const int turns = image->transformFlags & AVIF_TRANSFORM_IROT ? image->irot.angle & 3 : 0;
    static const int plain[] = {1, 8, 3, 6}, mirrored[2][4] = {{4, 5, 2, 7}, {2, 7, 4, 5}};      // axis 0: top to bottom, 1: left to right
    return image->transformFlags & AVIF_TRANSFORM_IMIR ? mirrored[image->imir.axis & 1][turns] : plain[turns];
}

// The picture as a TIFF, or nil: then the caller goes on with the data it has.
static NSData *decoded(NSData *data) {
    if (![data isKindOfClass:NSData.class] || !isAvif(data.bytes, data.length)) return nil;
    NSMutableData *result = nil;
    avifDecoder *decoder = avifDecoderCreate();
    if (!decoder) return nil;
    decoder->maxThreads = 2; decoder->strictFlags = AVIF_STRICT_DISABLED; decoder->ignoreXMP = AVIF_TRUE; decoder->ignoreExif = AVIF_TRUE;
    decoder->imageSizeLimit = 8192 * 8192; decoder->imageDimensionLimit = 16384;
    avifResult state = avifDecoderSetIOMemory(decoder, data.bytes, data.length);
    if (state == AVIF_RESULT_OK) state = avifDecoderParse(decoder);
    if (state == AVIF_RESULT_OK) state = avifDecoderNextImage(decoder);
    if (state == AVIF_RESULT_OK) {
        const avifImage *image = decoder->image;
        avifRGBImage rgb; avifRGBImageSetDefaults(&rgb, image);
        rgb.depth = image->depth > 8 ? 16 : 8; rgb.format = AVIF_RGB_FORMAT_RGBA; rgb.alphaPremultiplied = AVIF_TRUE;
        state = avifRGBImageAllocatePixels(&rgb);
        if (state == AVIF_RESULT_OK) {
            state = avifImageYUVToRGB(image, &rgb);
            if (state == AVIF_RESULT_OK) {
                const CGBitmapInfo info = (image->alphaPlane ? kCGImageAlphaPremultipliedLast : kCGImageAlphaNoneSkipLast) | (rgb.depth == 16 ? kCGBitmapByteOrder16Little : kCGBitmapByteOrderDefault);
                CGColorSpaceRef space = colorSpaceOf(image);
                CGContextRef context = CGBitmapContextCreate(rgb.pixels, rgb.width, rgb.height, rgb.depth, rgb.rowBytes, space, info);
                CGImageRef picture = context ? CGBitmapContextCreateImage(context) : NULL;
                if (picture) {
                    NSMutableData *file = [NSMutableData data];
                    CGImageDestinationRef out = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)file, CFSTR("public.tiff"), 1, NULL);
                    if (out) {
                        CGImageDestinationAddImage(out, picture, (__bridge CFDictionaryRef)@{(id)kCGImagePropertyOrientation: @(orientationOf(image)),
                            (id)kCGImagePropertyTIFFDictionary: @{(id)kCGImagePropertyTIFFCompression: @1}});
                        if (CGImageDestinationFinalize(out)) result = file;
                        CFRelease(out);
                    }
                    CGImageRelease(picture);
                }
                CGContextRelease(context); CGColorSpaceRelease(space);
            }
            avifRGBImageFreePixels(&rgb);
        }
    }
    if (!result) encore_crash_note("AVIF not decoded: %s", avifResultToString(state));
    avifDecoderDestroy(decoder);
    return result;
}

// ---- ImageIO

static void *system15(const char *name) {
    static void *library; static dispatch_once_t once;
    dispatch_once(&once, ^{ library = dlopen("/System/Library/Frameworks/ImageIO.framework/ImageIO", RTLD_LAZY); });
    return dlsym(library, name);
}
#define SYSTEM(name) static __typeof__(&name) original; static dispatch_once_t once; dispatch_once(&once, ^{ original = (__typeof__(&name))system15(#name); })

EXPORT CGImageSourceRef CGImageSourceCreateWithData(CFDataRef data, CFDictionaryRef options) {
    SYSTEM(CGImageSourceCreateWithData);
    @autoreleasepool { NSData *picture = decoded((__bridge NSData *)data); return original(picture ? (__bridge CFDataRef)picture : data, options); }
}
EXPORT CGImageSourceRef CGImageSourceCreateWithURL(CFURLRef url, CFDictionaryRef options) {
    SYSTEM(CGImageSourceCreateWithURL);
    @autoreleasepool {
        NSURL *place = (__bridge NSURL *)url;
        if ([place isKindOfClass:NSURL.class] && place.isFileURL) {
            uint8_t start[128]; FILE *file = fopen(place.fileSystemRepresentation, "rb"); const size_t length = file ? fread(start, 1, sizeof start, file) : 0;
            if (file) fclose(file);
            if (isAvif(start, length)) {
                NSData *picture = decoded([NSData dataWithContentsOfURL:place options:NSDataReadingMappedIfSafe error:NULL]);
                if (picture) { static CGImageSourceRef (*fromData)(CFDataRef, CFDictionaryRef); if (!fromData) fromData = system15("CGImageSourceCreateWithData"); return fromData((__bridge CFDataRef)picture, options); }
            }
        }
        return original(url, options);
    }
}
EXPORT CGImageSourceRef CGImageSourceCreateWithDataProvider(CGDataProviderRef provider, CFDictionaryRef options) {
    SYSTEM(CGImageSourceCreateWithDataProvider);
    @autoreleasepool {
        CGImageSourceRef source = original(provider, options);
        if (!source || CGImageSourceGetCount(source)) return source;            // only the ones iOS sees nothing in are read as a whole
        NSData *data = CFBridgingRelease(CGDataProviderCopyData(provider)), *picture = decoded(data);
        if (!picture) return source;
        CFRelease(source);
        static CGImageSourceRef (*fromData)(CFDataRef, CFDictionaryRef); if (!fromData) fromData = system15("CGImageSourceCreateWithData");
        return fromData((__bridge CFDataRef)picture, options);
    }
}
// A picture that comes in pieces: `data` is always all that is there so far. It appears when it is complete.
EXPORT void CGImageSourceUpdateData(CGImageSourceRef source, CFDataRef data, bool final) {
    SYSTEM(CGImageSourceUpdateData);
    @autoreleasepool {
        if (data && isAvif(CFDataGetBytePtr(data), (size_t)CFDataGetLength(data))) {
            if (!final) return;
            NSData *picture = decoded((__bridge NSData *)data);
            if (picture) { original(source, (__bridge CFDataRef)picture, true); return; }
        }
        original(source, data, final);
    }
}

// ---- UIImage

static void replaceData(Class cls, const char *name, BOOL scaled) {
    SEL selector = sel_registerName(name); Method method = class_getInstanceMethod(cls, selector);
    if (!method) return;
    void *old = (void *)method_getImplementation(method);
    // An initializer takes over the object it is sent to: the pointers keep ARC out of that.
    id block = scaled ? (id)^void *(void *self, NSData *data, CGFloat scale) { NSData *picture = decoded(data); return ((void *(*)(void *, SEL, NSData *, CGFloat))old)(self, selector, picture ?: data, scale); }
                      : (id)^void *(void *self, NSData *data) { NSData *picture = decoded(data); return ((void *(*)(void *, SEL, NSData *))old)(self, selector, picture ?: data); };
    class_replaceMethod(cls, selector, imp_implementationWithBlock(block), method_getTypeEncoding(method));
}
__attribute__((constructor)) static void install(void) {
    Class image = objc_getClass("UIImage");
    if (!image) return;
    replaceData(image, "initWithData:", NO); replaceData(image, "initWithData:scale:", YES);
    replaceData(object_getClass(image), "imageWithData:", NO); replaceData(object_getClass(image), "imageWithData:scale:", YES);
}
