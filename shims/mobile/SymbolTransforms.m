// Custom symbols built with newer asset tools keep their paths under a scaled and shifted group
// (`<g id="s" transform="matrix(...)">`). iOS 16's CoreSVG draws such a document correctly, but CoreUI takes the
// symbol's paths from it without that transform, so the symbol comes out blank or as a clipped corner. Apply the
// transform to the coordinates before the document is parsed.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>
#include <ctype.h>
#include <math.h>
#include <stdlib.h>
#ifndef ENCORE_SYMBOL_TEST
#include "../common/ElleKit.h"
#endif

#if ENCORE_SYSTEM >= 17
#include "CompactSymbol.h"
#endif

static void EncoreBakePath(NSString *d, const double m[6], NSMutableString *out) {
    const char *p = d.UTF8String;
    char command = 0;
    int index = 0;
    while (*p) {
        if (isspace((unsigned char)*p) || *p == ',') { p++; continue; }
        if (isalpha((unsigned char)*p) && *p != 'e' && *p != 'E') {
            command = *p++; index = 0;
            [out appendFormat:@"%c", command];
            continue;
        }
        char *end = NULL;
        double v = strtod(p, &end);
        if (end == p) { p++; continue; }
        p = end;
        int relative = islower((unsigned char)command);
        char kind = toupper((unsigned char)command);
        double a = m[0], scaleY = m[3], e = relative ? 0 : m[4], f = relative ? 0 : m[5];
        if (kind == 'H') v = a * v + e;
        else if (kind == 'V') v = scaleY * v + f;
        else if (kind == 'A') {            // rx ry rotation large sweep x y
            int slot = index % 7;
            if (slot == 0) v *= fabs(a);
            else if (slot == 1) v *= fabs(scaleY);
            else if (slot == 5) v = a * v + e;
            else if (slot == 6) v = scaleY * v + f;
        } else v = (index % 2 == 0) ? a * v + e : scaleY * v + f;
#if ENCORE_SYSTEM >= 17
        [out appendFormat:@" %.9g", v];
#else
        [out appendFormat:@" %.5g", v];
#endif
        index++;
    }
}

// nil when the document needs no change.
static NSData *EncoreBakedSymbol(NSData *data) {
    if (data.length < 64 || data.length > (1 << 20)) return nil;
    NSString *svg = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
#if ENCORE_SYSTEM >= 17
    // Match the compact, single-group symbol format across apps. Leave general
    // SVGs (including siblings, nested groups and relative paths) to CoreSVG.
    if (![svg containsString:@"<g id=\"s\""]) return nil;
    NSString *shape = @"\\A\\s*(?:<\\?xml[^>]*>\\s*)?<svg (?:version=\"1\\.1\" )?viewBox=\"0 0 [0-9.]+ [0-9.]+\">\\s*"
                      @"<g id=\"s\"\\s+transform=\"matrix\\([0-9., -]+\\)\">\\s*"
                      @"(?:<path d=\"M[MLCQZ0-9., -]+\"\\s*/>\\s*)+</g>\\s*</svg>\\s*\\z";
    if ([svg rangeOfString:shape options:NSRegularExpressionSearch].location == NSNotFound) return nil;
#else
    if (![svg containsString:@"-sfsymbols-"]) return nil;
#endif
    static NSRegularExpression *group;
    static NSRegularExpression *paths;
    static dispatch_once_t regexOnce;
    dispatch_once(&regexOnce, ^{
        group = [NSRegularExpression regularExpressionWithPattern:
            @"(<g id=\"s\")\\s+transform=\"matrix\\(([^)\"]+)\\)\"" options:0 error:NULL];
        paths = [NSRegularExpression regularExpressionWithPattern:@"\\sd=\"([^\"]*)\"" options:0 error:NULL];
    });
    NSTextCheckingResult *match = [group firstMatchInString:svg options:0 range:NSMakeRange(0, svg.length)];
    if (!match) return nil;
    double m[6] = {0};
    NSScanner *scanner = [NSScanner scannerWithString:[svg substringWithRange:[match rangeAtIndex:2]]];
    scanner.charactersToBeSkipped = [NSCharacterSet characterSetWithCharactersInString:@" ,"];
    for (int i = 0; i < 6; i++) if (![scanner scanDouble:&m[i]]) return nil;
    if (m[1] != 0 || m[2] != 0) return nil;       // only scale and translation
#if ENCORE_SYSTEM >= 17
    if (!scanner.isAtEnd || m[0] <= 0 || m[3] <= 0) return nil;
    for (int i = 0; i < 6; ++i) if (!isfinite(m[i])) return nil;
#endif
    // CoreUI then places the paths higher than their own canvas would; 0.09 of its height brings them level with a
    // system symbol (measured at 30 pt, regular and bold; below about 20 pt iOS 16 uses the stored bitmaps).
    NSRange box = [svg rangeOfString:@"viewBox=\"0 0 "];
    if (box.location == NSNotFound) return nil;
    NSScanner *sizes = [NSScanner scannerWithString:[svg substringFromIndex:NSMaxRange(box)]];
    double width = 0, height = 0;
    if (![sizes scanDouble:&width] || ![sizes scanDouble:&height]) return nil;
#if ENCORE_SYSTEM >= 17
    if (width <= 0 || height <= 0 || !isfinite(width) || !isfinite(height) || ![sizes scanString:@"\"" intoString:NULL]) return nil;
    EncoreSymbolBounds bounds = {INFINITY, INFINITY, -INFINITY, -INFINITY};
#else
    m[5] += 0.09 * height;
#endif
    NSMutableString *result = [svg mutableCopy];
    for (NSTextCheckingResult *path in [[paths matchesInString:svg options:0 range:NSMakeRange(0, svg.length)] reverseObjectEnumerator]) {
        if (path.range.location < match.range.location) continue;
        NSString *d = [svg substringWithRange:[path rangeAtIndex:1]];
#if ENCORE_SYSTEM >= 17
        if (!encoreMeasureSymbolPath(d.UTF8String, &bounds)) return nil;
#endif
        NSMutableString *baked = [NSMutableString new];
        EncoreBakePath(d, m, baked);
        [result replaceCharactersInRange:[path rangeAtIndex:1] withString:baked];
    }
#if ENCORE_SYSTEM >= 17
    if (!encoreNeedsSymbolTransform(bounds, m, width, height)) return nil;
#endif
    [result replaceCharactersInRange:match.range withString:@"<g id=\"s\""];
    return [result dataUsingEncoding:NSUTF8StringEncoding];
}

#ifndef ENCORE_SYMBOL_TEST
static CFTypeRef (*EncoreSVGDocument)(CFDataRef, CFDictionaryRef);

static CFTypeRef EncoreSymbolDocument(CFDataRef data, CFDictionaryRef options) {
    @autoreleasepool {
        NSData *baked = data ? EncoreBakedSymbol((__bridge NSData *)data) : nil;
        return EncoreSVGDocument(baked ? (__bridge CFDataRef)baked : data, options);
    }
}

__attribute__((constructor)) static void EncoreInstallSymbolTransforms(void) {
    void *svg = dlopen("/System/Library/PrivateFrameworks/CoreSVG.framework/CoreSVG", RTLD_LAZY);
    void *target = svg ? dlsym(svg, "CGSVGDocumentCreateFromData") : NULL;
    EncoreHookFunction hook = encoreHookFunction();
    if (target && hook) hook(target, (void *)EncoreSymbolDocument, (void **)&EncoreSVGDocument);
}
#endif
