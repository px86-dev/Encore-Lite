#import "../../tweak/ios17/compat/GlassPolicy17.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        for (NSString *v in @[@"17.0", @"17.6.1", @"18.7", @"", @"26.x", @"26fake", @"26.", @"26.0.0.1", @"999999999999999999999", @"26.\uFF10"]) {
            assert(!encoreWantsGlass17((@{@"MinimumOSVersion":@"17.0",
                @"EncoreMinimumOSVersion":v, @"DTSDKName":@"iphoneos27.3"})));
        }
        assert(!encoreWantsGlass17((@{@"DTSDKName":@"iphoneos26.5"})));
        assert(!encoreWantsGlass17((@{@"MinimumOSVersion":@"26.0", @"EncoreMinimumOSVersion":@17})));
        assert(!encoreWantsGlass17((@{@"MinimumOSVersion":@"26.0", @"UIDesignRequiresCompatibility":@YES})));
        assert(encoreWantsGlass17((@{@"MinimumOSVersion":@"26.0"})));
        assert(encoreWantsGlass17((@{@"MinimumOSVersion":@"17.0", @"EncoreMinimumOSVersion":@"26.0"})));
        assert(encoreWantsGlass17((@{@"MinimumOSVersion":@"17.0", @"EncoreMinimumOSVersion":@"27.1"})));
        CGRect windows[] = {CGRectMake(0,0,428,926), CGRectMake(0,0,926,428), CGRectMake(0,0,180,348)};
        for (unsigned i = 0; i < sizeof(windows)/sizeof(windows[0]); ++i) {
            CGRect window = windows[i];
            CGRect safe = CGRectInset(window, 12, 30);
            assert(encoreGlassCovers17(window, safe, 3));
            assert(encoreGlassCovers17(safe, safe, 3));
            assert(encoreGlassCovers17(CGRectInset(safe, 0.3, 0.3), safe, 3));
            assert(!encoreGlassCovers17(CGRectInset(safe, 1, 0), safe, 3));
            assert(!encoreGlassCovers17(CGRectZero, safe, 3));
            assert(!encoreGlassCovers17(safe, CGRectNull, 3));
            CGRect entering = CGRectOffset(safe, 0, safe.size.height);
            assert(!encoreGlassCovers17(entering, safe, 3));
            assert(encoreGlassPage17(entering, safe.size, safe, 3));
            assert(!encoreGlassPage17(entering, CGSizeMake(44,44), safe, 3));
            assert(!encorePanelHasEdge17(window,window,3));
            assert(!encorePanelHasEdge17(CGRectInset(window,0.1,0.1),window,3));
            assert(!encorePanelHasEdge17(CGRectInset(window,-10,-10),window,3));
            assert(encorePanelHasEdge17(CGRectInset(window,12,18),window,3));
            assert(encorePanelHasEdge17(CGRectOffset(window,0,window.size.height/2),window,3));
        }
        for (CGFloat gutter = 0.5; gutter <= 256; gutter *= 2) {
            const CGFloat edge = 27, length = 17;
            EncoreReflection17 mirror = encoreReflection17(edge, length, gutter);
            assert(mirror.scale <= -1);
            assert(fabs(edge * mirror.scale + mirror.offset - edge) < 0.0001);
            assert((edge + length) * mirror.scale + mirror.offset <= edge - gutter + 0.0001);
            assert((edge - length) * mirror.scale + mirror.offset >= edge + gutter - 0.0001);
        }
        assert(encoreReflection17(0,0,10).scale == 1);
        assert(encoreReflection17(20,10,0).scale == 1);
        assert(encoreReflection17(20,NAN,10).scale == 1);
        assert(encoreReflection17(INFINITY,10,10).scale == 1);
        puts("Verified mirrored extension alignment and coverage across both axes");
        assert(encoreSheetNeedsBacking17(NO,YES,NO));
        assert(!encoreSheetNeedsBacking17(YES,YES,NO));
        assert(!encoreSheetNeedsBacking17(NO,YES,YES));
        assert(!encoreSheetNeedsBacking17(NO,NO,NO));
        for (int dark = 0; dark < 2; ++dark) {
            EncoreSheetPalette17 normal = encoreSheetPalette17(dark,NO,NO);
            EncoreSheetPalette17 reduced = encoreSheetPalette17(dark,YES,YES);
            assert(reduced.top == reduced.center && reduced.center == reduced.bottom);
            assert(normal.top > normal.center && normal.bright > normal.shade);
            assert(reduced.bright > normal.bright && reduced.shade > normal.shade);
        }
        // Drag from half to expanded and back, with two actions in the header.
        // No selected detent should be needed, including the first frame.
        CGRect display = CGRectMake(0,0,390,844);
        for (int tick = 0; tick <= 200; ++tick) {
            CGFloat y = 54 + fabs(100.0-tick)*3.68;
            CGRect panel = CGRectMake(0,y,390,844-y);
            assert(encorePanelHasEdge17(panel,display,3));
            for (int scale = 1; scale <= 3; ++scale) {
                EncoreSheetEdge17 line = encoreSheetEdge17(panel.size.height, 24, scale, NO, NO);
                assert(fabs(line.width * scale - 1) < 0.0001);
                assert(line.shoulder > 0 && line.shoulder < line.end && line.end < 0.5);
                assert(line.sideAlpha == 0 && line.lowerAlpha == 0);
                EncoreSheetEdge17 card = encoreSheetEdge17(panel.size.height, 24, scale, YES, NO);
                assert(card.sideAlpha > 0 && card.lowerAlpha > card.sideAlpha);
                EncoreSheetEdge17 high = encoreSheetEdge17(panel.size.height, 24, scale, NO, YES);
                assert(high.width >= line.width && high.sideAlpha > 0);
            }
            assert(encorePanelBarVisible17(CGRectMake(12,y+12,44,44),panel,display));
            assert(encorePanelBarVisible17(CGRectMake(334,y+12,44,44),panel,display));
            assert(!encorePanelBarVisible17(CGRectMake(20,y-45,44,44),panel,display));
        }
        assert(!encorePanelBarVisible17(CGRectZero,display,display));
        puts("Verified panel palette and both header actions through 201 intermediate positions");
        CGRect bar = CGRectMake(0,0,390,44);
        CGRect label = CGRectMake(16,12,30,20);
        CGRect capsule = encoreBarPlateRect17(label, label.size, bar);
        assert(CGRectContainsRect(capsule,label) && CGRectContainsRect(bar,capsule));
        assert(capsule.size.width > label.size.width && capsule.size.height > label.size.height);
        assert(CGRectIsNull(encoreBarPlateRect17(CGRectZero,CGSizeZero,bar)));
        CGRect symbol = CGRectMake(12,10,24,24);
        CGRect text = CGRectMake(40,12,34,20);
        CGRect row = CGRectUnion(symbol,text);
        CGRect joined = encoreBarContents17(row,row,bar);
        assert(CGRectContainsRect(joined,symbol) && CGRectContainsRect(joined,text));
        assert(CGRectGetMinX(joined) < CGRectGetMinX(row) && CGRectGetMaxX(joined) > CGRectGetMaxX(row));
        CGRect logo = CGRectMake(26,14,58,16);
        CGRect pill = encoreBarContents17(logo,logo,bar);
        assert(CGRectContainsRect(pill,logo) && pill.size.width > logo.size.width);
        assert(CGRectContainsRect(bar,encoreBarContents17(symbol,symbol,bar)));
        CGRect viewport = CGRectMake(3,120,320,640);
        CGRect visible = encoreViewport17(viewport,20,7,34,9,96);
        assert(CGRectEqualToRect(visible,CGRectMake(10,140,304,524)));
        assert(CGRectEqualToRect(visible,encoreViewport17(viewport,20,7,96,9,34)));
        assert(CGRectIsEmpty(encoreViewport17(viewport,20,7,34,9,620)));
        assert(encoreStopOffset17(-100,1000,320,20,0,NO) == -20);
        assert(encoreStopOffset17(810,1000,320,20,10,NO) == 690);
        assert(encoreStopOffset17(285,1000,320,20,10,YES) == 300);
        assert(encoreStopOffset17(50,100,320,0,0,YES) == 0);
        puts("Verified editor viewport, overlapping insets, paging and overscroll");
        puts("Verified minimum version, full-window exclusion and compact bar label padding");
    }
}
