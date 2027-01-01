// System symbols that newer iOS renamed (mic -> microphone, doc -> document, the arrow.trianglehead set, ...):
// iOS 16's catalog only has the old names, so an app asking for a new one draws nothing. Both UIKit and SwiftUI
// look system symbols up through CUICatalog; answer a failed lookup with the old name's glyph.
// iOS 27's own catalog cannot be used: iOS 16's CoreUI lists its names but cannot decode its glyphs.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>

static const struct { const char *name, *older; } EncoreSymbolNames[] = {
#include "SymbolNames.inc"
};

// Symbols that are new: one that says about the same instead of nothing, which would leave a button without a face.
// One text with offsets into it, so that it needs no memory of its own in each app.
#include "SymbolFallbacks.inc"

static const char *EncoreNearestSymbol(const char *name) {
    size_t low = 0, high = sizeof EncoreFallbacks / sizeof *EncoreFallbacks;
    while (low < high) {
        size_t middle = (low + high) / 2;
        const char *entry = EncoreFallbackText + EncoreFallbacks[middle];
        int order = strcmp(name, entry);
        if (!order) return entry + strlen(entry) + 1;
        if (order < 0) high = middle; else low = middle + 1;
    }
    return NULL;
}

static int EncoreSymbolCompare(const void *key, const void *entry) {
    return strcmp(key, *(const char *const *)entry);
}

// NULL for a name iOS 16 has, or one with no older equivalent.
const char *encore_older_symbol_name(const char *name) {
    const char *const *found = name ? bsearch(name, EncoreSymbolNames, sizeof EncoreSymbolNames / sizeof *EncoreSymbolNames,
                                              sizeof *EncoreSymbolNames, EncoreSymbolCompare) : NULL;
    return found ? found[1] : name ? EncoreNearestSymbol(name) : NULL;
}

#if ENCORE_SYSTEM >= 17
extern void *encore_nearest_symbol17(const char *source, const char *hint);
#endif

static NSString *EncoreOlderSymbolName(NSString *name) {
    const char *older = [name isKindOfClass:NSString.class] ? encore_older_symbol_name(name.UTF8String) : NULL;
#if ENCORE_SYSTEM >= 17
    if ([name isKindOfClass:NSString.class] && name.length && name.UTF8String) {
        // Try the on-device base after the requested glyph failed. Do not
        // disturb a renamed symbol's exact match.
        const char *key = name.UTF8String;
        if (!bsearch(key, EncoreSymbolNames, sizeof EncoreSymbolNames / sizeof *EncoreSymbolNames,
                     sizeof *EncoreSymbolNames, EncoreSymbolCompare)) {
            NSString *candidate = (__bridge_transfer NSString *)encore_nearest_symbol17(key, older);
            if (candidate) return candidate;
        }
    }
#endif
    return older ? @(older) : nil;
}

// -namedVectorGlyphWithName:scaleFactor:deviceIdiom:[layoutDirection:]glyphSize:glyphWeight:glyphPointSize:appearanceName:
static id (*EncoreGlyph)(id, SEL, NSString *, CGFloat, NSInteger, NSInteger, NSInteger, CGFloat, NSString *);
static id (*EncoreDirectedGlyph)(id, SEL, NSString *, CGFloat, NSInteger, NSUInteger, NSInteger, NSInteger, CGFloat, NSString *);
static id (*EncoreBaseGlyph)(id, SEL, NSString *);
// iOS 17 also asks with a locale.
static id (*EncoreLocalGlyph)(id, SEL, NSString *, CGFloat, NSInteger, NSUInteger, NSInteger, NSInteger, CGFloat, NSString *, id);

static id EncoreGlyphNamed(id catalog, SEL selector, NSString *name, CGFloat scale, NSInteger idiom, NSInteger size,
                           NSInteger weight, CGFloat points, NSString *appearance) {
    id glyph = EncoreGlyph(catalog, selector, name, scale, idiom, size, weight, points, appearance);
    NSString *older = glyph ? nil : EncoreOlderSymbolName(name);
    return older ? EncoreGlyph(catalog, selector, older, scale, idiom, size, weight, points, appearance) : glyph;
}

static id EncoreDirectedGlyphNamed(id catalog, SEL selector, NSString *name, CGFloat scale, NSInteger idiom,
                                   NSUInteger direction, NSInteger size, NSInteger weight, CGFloat points, NSString *appearance) {
    id glyph = EncoreDirectedGlyph(catalog, selector, name, scale, idiom, direction, size, weight, points, appearance);
    NSString *older = glyph ? nil : EncoreOlderSymbolName(name);
    return older ? EncoreDirectedGlyph(catalog, selector, older, scale, idiom, direction, size, weight, points, appearance) : glyph;
}

static id EncoreLocalGlyphNamed(id catalog, SEL selector, NSString *name, CGFloat scale, NSInteger idiom, NSUInteger direction,
                                NSInteger size, NSInteger weight, CGFloat points, NSString *appearance, id locale) {
    id glyph = EncoreLocalGlyph(catalog, selector, name, scale, idiom, direction, size, weight, points, appearance, locale);
    NSString *older = glyph ? nil : EncoreOlderSymbolName(name);
    return older ? EncoreLocalGlyph(catalog, selector, older, scale, idiom, direction, size, weight, points, appearance, locale) : glyph;
}

static id EncoreBaseGlyphNamed(id catalog, SEL selector, NSString *name) {
    id glyph = EncoreBaseGlyph(catalog, selector, name);
    NSString *older = glyph ? nil : EncoreOlderSymbolName(name);
    return older ? EncoreBaseGlyph(catalog, selector, older) : glyph;
}

#if ENCORE_SYSTEM >= 17
// iOS 17's UIKit does not ask the catalog for a name it does not list.
static id (*EncoreManagedImage)(id, SEL, NSString *, id, NSUInteger, BOOL);
static id EncoreManagedImageNamed(id manager, SEL selector, NSString *name, id configuration, NSUInteger caching, BOOL attach) {
    id image = EncoreManagedImage(manager, selector, name, configuration, caching, attach);
    if (image || !((BOOL (*)(id, SEL))objc_msgSend)(manager, sel_registerName("_isSystemAssetManager"))) return image;
    NSString *older = EncoreOlderSymbolName(name);
    return older ? EncoreManagedImage(manager, selector, older, configuration, caching, attach) : nil;
}
static void EncoreInstallManagedImages(void) {
    Class manager = NSClassFromString(@"_UIAssetManager");
    Method method = manager ? class_getInstanceMethod(manager, sel_registerName("imageNamed:configuration:cachingOptions:attachCatalogImage:")) : NULL;
    if (method && class_getInstanceMethod(manager, sel_registerName("_isSystemAssetManager")))
        EncoreManagedImage = (void *)method_setImplementation(method, (IMP)EncoreManagedImageNamed);
}
#endif

__attribute__((constructor)) static void EncoreInstallSymbolNames(void) {
#if ENCORE_SYSTEM >= 17
    EncoreInstallManagedImages();
#endif
    dlopen("/System/Library/PrivateFrameworks/CoreUI.framework/CoreUI", RTLD_LAZY);
    Class catalog = NSClassFromString(@"CUICatalog");
    Method method = catalog ? class_getInstanceMethod(catalog, sel_registerName(
        "namedVectorGlyphWithName:scaleFactor:deviceIdiom:glyphSize:glyphWeight:glyphPointSize:appearanceName:")) : NULL;
    if (method) EncoreGlyph = (void *)method_setImplementation(method, (IMP)EncoreGlyphNamed);
    method = catalog ? class_getInstanceMethod(catalog, sel_registerName(
        "namedVectorGlyphWithName:scaleFactor:deviceIdiom:layoutDirection:glyphSize:glyphWeight:glyphPointSize:appearanceName:")) : NULL;
    if (method) EncoreDirectedGlyph = (void *)method_setImplementation(method, (IMP)EncoreDirectedGlyphNamed);
    method = catalog ? class_getInstanceMethod(catalog, sel_registerName(
        "namedVectorGlyphWithName:scaleFactor:deviceIdiom:layoutDirection:glyphSize:glyphWeight:glyphPointSize:appearanceName:locale:")) : NULL;
    if (method) EncoreLocalGlyph = (void *)method_setImplementation(method, (IMP)EncoreLocalGlyphNamed);
    method = catalog ? class_getInstanceMethod(catalog, sel_registerName("_baseVectorGlyphForName:")) : NULL;
    if (method) EncoreBaseGlyph = (void *)method_setImplementation(method, (IMP)EncoreBaseGlyphNamed);
}
