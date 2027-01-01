// scripts/test_avif.sh: pictures as Avif15.m makes them. On a Mac each one is compared with what the system's own decoder makes of the file, turned and mirrored
// the same way; on a phone with iOS 15, where there is none, with the pixels the Mac wrote down (FILE.rgba).
#import "../../shims/older15/photos/Avif15.m"
#include <mach/mach_time.h>

static CGImageSourceRef systems(NSData *data) { return ((CGImageSourceRef (*)(CFDataRef, CFDictionaryRef))system15("CGImageSourceCreateWithData"))((__bridge CFDataRef)data, NULL); }
static NSData *pixels(CGImageSourceRef source, size_t *w, size_t *h) {
    if (!source || !CGImageSourceGetCount(source)) return nil;
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)@{(id)kCGImageSourceCreateThumbnailFromImageAlways: @YES, (id)kCGImageSourceCreateThumbnailWithTransform: @YES, (id)kCGImageSourceThumbnailMaxPixelSize: @4096});
    if (!image) return nil;
    *w = CGImageGetWidth(image); *h = CGImageGetHeight(image);
    NSMutableData *out = [NSMutableData dataWithLength:*w * *h * 4]; CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c = CGBitmapContextCreate(out.mutableBytes, *w, *h, 8, *w * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast); CGContextDrawImage(c, CGRectMake(0, 0, *w, *h), image);
    CGContextRelease(c); CGColorSpaceRelease(space); CGImageRelease(image); return out;
}
int main(int count, char **files) { @autoreleasepool {
    int wrong = 0; mach_timebase_info_data_t t; mach_timebase_info(&t);
    for (int i = 1; i < count; i++) @autoreleasepool {
        NSString *name = @(files[i]); NSData *data = [NSData dataWithContentsOfFile:name]; NSString *kept = [name stringByAppendingString:@".rgba"];
        const uint64_t began = mach_absolute_time(); NSData *picture = decoded(data); const double ms = (mach_absolute_time() - began) * t.numer / t.denom / 1e6;
        size_t w = 0, h = 0, ow = 0, oh = 0; CGImageSourceRef own = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL); NSData *a = pixels(own, &w, &h);
        CGImageSourceRef pieces = CGImageSourceCreateIncremental(NULL); CGImageSourceUpdateData(pieces, (__bridge CFDataRef)[data subdataWithRange:NSMakeRange(0, data.length / 2)], false); CGImageSourceUpdateData(pieces, (__bridge CFDataRef)data, true);
        const BOOL whole = CGImageSourceGetCount(pieces) == 1, url = CGImageSourceGetCount(CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:name], NULL)) == 1;
        CGDataProviderRef p = CGDataProviderCreateWithCFData((__bridge CFDataRef)data); const BOOL provided = CGImageSourceGetCount(CGImageSourceCreateWithDataProvider(p, NULL)) == 1;
#if TARGET_OS_OSX
        NSData *b = pixels(systems(data), &ow, &oh); uint32_t size[2] = {(uint32_t)ow, (uint32_t)oh}; NSMutableData *out = [NSMutableData dataWithBytes:size length:8]; [out appendData:b ?: NSData.data]; [out writeToFile:kept atomically:YES];
#else
        NSData *k = [NSData dataWithContentsOfFile:kept], *b = [k subdataWithRange:NSMakeRange(8, k.length - 8)]; ow = ((const uint32_t *)k.bytes)[0]; oh = ((const uint32_t *)k.bytes)[1];
#endif
        double sum = 0; int most = 0; const uint8_t *x = a.bytes, *y = b.bytes; const BOOL same = a && b && w == ow && h == oh;
        if (same) for (size_t n = 0; n < a.length; n++) { const int d = abs(x[n] - y[n]); sum += d; if (d > most) most = d; }
        const BOOL right = same && sum / a.length < 1.5 && whole && url && provided && picture; if (!right) wrong++;
        printf("%s %-18s %zux%zu (%zux%zu) differs by %.2f, at most %d; pieces %d url %d provider %d; %.1f ms\n", right ? "ok  " : "FAIL", name.lastPathComponent.UTF8String, w, h, ow, oh, same ? sum / a.length : -1, most, whole, url, provided, ms);
    }
    uint8_t broken[64] = {0, 0, 0, 32, 'f', 't', 'y', 'p', 'a', 'v', 'i', 'f'}; NSData *bad = [NSData dataWithBytes:broken length:64]; if (decoded(bad) || decoded(NSData.data) || decoded([@"text that is no picture" dataUsingEncoding:4])) { puts("FAIL something out of nothing"); wrong++; }
    return wrong;
} }
