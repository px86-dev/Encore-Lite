#pragma once
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "../../../shims/common/RequiredVersion.h"

// Only the app's original deployment floor opts into automatic chrome.
// An app compiled with a recent SDK may still target 17.x or 18.x.
static inline BOOL encoreWantsGlass17(NSDictionary *info) {
    id legacy = info[@"UIDesignRequiresCompatibility"];
    if ([legacy respondsToSelector:@selector(boolValue)] && [legacy boolValue]) return NO;
    // A damaged saved floor must not silently fall back to a patched
    // MinimumOSVersion or a later SDK version.
    if (info[@"EncoreMinimumOSVersion"] && ![info[@"EncoreMinimumOSVersion"] isKindOfClass:NSString.class]) return NO;
    NSString *minimum = encoreRequiredVersion(info);
    if (!minimum.length) return NO;
    NSArray<NSString *> *parts = [minimum componentsSeparatedByString:@"."];
    if (parts.count > 3) return NO;
    NSCharacterSet *invalid = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet;
    for (NSString *part in parts) {
        if (!part.length || [part rangeOfCharacterFromSet:invalid].location != NSNotFound ||
            part.integerValue > UINT16_MAX) return NO;
    }
    return parts.firstObject.integerValue >= 26;
}

// A genuine full-screen effect may occupy just the safe-area rectangle.
// Sheet edges, on the other hand, need the actual window as their reference.
static inline BOOL encoreGlassCovers17(CGRect frame, CGRect region, CGFloat scale) {
    if (CGRectIsEmpty(frame) || CGRectIsInfinite(frame) || CGRectIsEmpty(region) ||
        CGRectIsInfinite(region) || !isfinite(scale)) return NO;
    CGFloat pixel = 1.0 / MAX(1, scale);
    return CGRectContainsRect(CGRectInset(frame, -pixel, -pixel), region);
}

// A page-sized effect can be installed offscreen and then translated or
// scaled without another layout pass. Keep the backing throughout that
// transition. This only applies to an explicit effect, never to a sheet.
static inline BOOL encoreGlassPage17(CGRect frame, CGSize local, CGRect region, CGFloat scale) {
    if (encoreGlassCovers17(frame, region, scale)) return YES;
    return encoreGlassCovers17((CGRect){region.origin, local}, region, scale);
}

// Compare in window coordinates. A compact detent, a floating form and a
// popover may each fill their own container without filling the window.
static inline BOOL encorePanelHasEdge17(CGRect frame, CGRect window, CGFloat scale) {
    if (CGRectIsEmpty(window) || CGRectIsEmpty(frame) || CGRectIsInfinite(frame) ||
        !CGRectIntersectsRect(frame, window)) return NO;
    return !encoreGlassCovers17(frame, window, scale);
}

// Sheet and bar painting follows visible geometry, never a selected detent.
// Backing and rim are separate so that the page behind cannot shine through
// between cells. The dark and light ramp endpoints are fully opaque.
typedef struct {
    CGFloat top, center, bottom, bright, shade;
} EncoreSheetPalette17;
static inline EncoreSheetPalette17 encoreSheetPalette17(BOOL dark, BOOL high, BOOL reduced) {
    CGFloat base = dark ? 0.132 : 0.963;
    return (EncoreSheetPalette17){
        reduced ? base : (dark ? 0.198 : 0.995), base, reduced ? base : (dark ? 0.155 : 0.937),
        high ? 0.78 : (dark ? 0.43 : 0.28), high ? 0.40 : (dark ? 0.12 : 0.10)
    };
}

// Fade the side glints with the corner arc. A sheet rooted at the
// bottom of the display has no exposed lower rim.
typedef struct {
    CGFloat width, shoulder, end, sideAlpha, lowerAlpha;
} EncoreSheetEdge17;
static inline EncoreSheetEdge17 encoreSheetEdge17(CGFloat height, CGFloat radius, CGFloat scale,
                                                  BOOL floating, BOOL high) {
    CGFloat pixel = 1 / MAX(1, scale);
    CGFloat shoulder = MIN(0.22, MAX(pixel, radius) / MAX(pixel, height));
    return (EncoreSheetEdge17){
        high ? 1 : pixel, shoulder, MIN(0.48, shoulder * 2.8),
        high ? 0.9 : (floating ? 0.26 : 0), floating ? (high ? 1 : 0.54) : 0
    };
}

static inline BOOL encorePanelBarVisible17(CGRect bar, CGRect sheet, CGRect window) {
    CGRect visible = CGRectIntersection(sheet, window);
    return !CGRectIsEmpty(bar) && !CGRectIsEmpty(visible) &&
        !CGRectIsEmpty(CGRectIntersection(bar, visible));
}

// Allow for the label's horizontal breathing room even when UIKit reports
// only its intrinsic size. Keep the original control and its hit rect intact.
static inline CGRect encoreBarPlateRect17(CGRect control, CGSize label, CGRect bounds) {
    if (CGRectIsEmpty(control) || !CGRectIntersectsRect(control, bounds)) return CGRectNull;
    CGFloat h = MIN(bounds.size.height, MAX(control.size.height, label.height * 1.8));
    CGFloat w = MAX(MAX(control.size.width, h), label.width > 0 ? label.width + h * 0.64 : h);
    w = MIN(w, bounds.size.width);
    CGFloat x = MIN(MAX(CGRectGetMidX(control) - w / 2, CGRectGetMinX(bounds)), CGRectGetMaxX(bounds) - w);
    CGFloat y = MIN(MAX(CGRectGetMidY(control) - h / 2, CGRectGetMinY(bounds)), CGRectGetMaxY(bounds) - h);
    return CGRectMake(x,y,w,h);
}

static inline CGRect encoreBarContents17(CGRect control, CGRect ink, CGRect bounds) {
    if (CGRectIsEmpty(ink) || CGRectIsNull(ink) || !CGRectIntersectsRect(ink,control))
        return encoreBarPlateRect17(control, CGSizeZero, bounds);
    CGRect padded = encoreBarPlateRect17(ink, ink.size, bounds);
    // An off-centre image and title need room on both sides, even when
    // a custom bar item reports the combined frame of its children.
    if (CGRectIsNull(padded)) return CGRectNull;
    return CGRectIntersection(CGRectUnion(padded,control),bounds);
}

extern int32_t encoreUsesGlass17(void);

// Insets and overlays share an origin. Taking their maximum avoids deducting
// the same toolbar twice when UIKit has already adjusted the scroll insets.
static inline CGRect encoreViewport17(CGRect bounds, CGFloat top, CGFloat left,
                                      CGFloat bottom, CGFloat right, CGFloat overlay) {
    CGFloat x = MAX(0,left), y = MAX(0,top);
    CGFloat w = bounds.size.width - x - MAX(0,right);
    CGFloat h = bounds.size.height - y - MAX(0,MAX(bottom,overlay));
    if (w <= 0 || h <= 0) return CGRectZero;
    return CGRectMake(bounds.origin.x+x,bounds.origin.y+y,w,h);
}

static inline CGFloat encoreStopOffset17(CGFloat value, CGFloat length, CGFloat viewport,
                                         CGFloat leading, CGFloat trailing, BOOL paging) {
    CGFloat start = -leading, end = MAX(start, length - viewport + trailing);
    if (paging && viewport > 0) value = round((value-start)/viewport)*viewport + start;
    return MAX(start,MIN(end,value));
}

static inline BOOL encoreSheetNeedsBacking17(BOOL custom, BOOL standard, BOOL ownMaterial) {
    return standard && !custom && !ownMaterial;
}

// Map the source image across an edge in local view coordinates. If a
// manually-positioned view is narrower than its gutter, extend the mirror
// to the outer edge. A single live replica suffices even for a tiny source.
typedef struct { CGFloat scale, offset; } EncoreReflection17;
static inline EncoreReflection17 encoreReflection17(CGFloat edge, CGFloat size, CGFloat gutter) {
    if (!isfinite(size) || !isfinite(gutter) || !isfinite(edge) || size <= 0 || gutter <= 0)
        return (EncoreReflection17){1, 0};
    CGFloat ratio = MAX(1, gutter / size);
    if (!isfinite(ratio) || !isfinite(edge * (1 + ratio))) return (EncoreReflection17){1, 0};
    return (EncoreReflection17){-ratio, edge * (1 + ratio)};
}
