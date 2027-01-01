#pragma once
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <math.h>

// TextKit 1 reserves the glyph's space, but never asks for the view. The app's
// TextKit 2 container supplies the location; the older container supplies the frame.
static BOOL viewAttachment15(NSTextAttachment *attachment) {
    Class base = objc_getClass("NSTextAttachment");
    if (![attachment isKindOfClass:base] || !attachment.allowsTextAttachmentView) return NO;
    // An app can override the provider instead of registering one by file type.
    SEL make = @selector(viewProviderForParentView:location:textContainer:);
    BOOL custom = class_getInstanceMethod(object_getClass(attachment), make) != class_getInstanceMethod(base, make);
    return (custom || attachment.usesTextAttachmentView) && !attachment.image;
}

static CGRect attachmentFrame15(UITextView *view, NSTextAttachment *attachment, NSUInteger glyph) {
    NSLayoutManager *layout = view.layoutManager;
    // A visible attachment on iOS 15 can mark the placeholder glyph as not
    // shown. The attachment size and truncation range describe what was laid out.
    NSRange truncated = [layout truncatedGlyphRangeInLineFragmentForGlyphAtIndex:glyph];
    if (truncated.location != NSNotFound && NSLocationInRange(glyph, truncated)) return CGRectZero;
    CGSize size = [layout attachmentSizeForGlyphAtIndex:glyph];
    if (!(size.width > 0 && size.height > 0 && isfinite(size.width) && isfinite(size.height))) return CGRectZero;
    CGPoint point = [layout locationForGlyphAtIndex:glyph];
    CGRect line = [layout lineFragmentRectForGlyphAtIndex:glyph effectiveRange:NULL];
    UIEdgeInsets inset = view.textContainerInset;
    CGPoint delta = attachment.bounds.origin;
    return CGRectMake(inset.left + line.origin.x + point.x + delta.x,
                      inset.top + line.origin.y + point.y - size.height - delta.y, size.width, size.height);
}

@interface EncoreAttachmentViews15 : NSObject
@property(nonatomic) BOOL updating;
@property(nonatomic, strong) NSDictionary<NSNumber *, NSTextAttachmentViewProvider *> *providers;
@end

@implementation EncoreAttachmentViews15
- (void)update:(UITextView *)view manager:(NSTextLayoutManager *)manager content:(NSTextContentStorage *)content {
    NSMutableSet<UIView *> *remove = [NSMutableSet new];
    for (NSTextAttachmentViewProvider *provider in self.providers.objectEnumerator) {
        if (provider.view.superview == view) [remove addObject:provider.view];
    }

    NSMutableDictionary *current = [NSMutableDictionary new];
    NSTextStorage *storage = view.textStorage;
    NSLayoutManager *layout = view.layoutManager;
    UIEdgeInsets inset = view.textContainerInset;
    CGRect bounds = CGRectOffset(view.bounds, -inset.left, -inset.top);
    NSRange glyphs = [layout glyphRangeForBoundingRect:bounds inTextContainer:view.textContainer];
    NSRange chars = [layout characterRangeForGlyphRange:glyphs actualGlyphRange:NULL];
    NSUInteger end = NSMaxRange(chars);
    // One provider per occurrence, even if an attribute run covers adjacent copies.
    while (chars.length && end <= storage.length) {
        NSUInteger index = [storage.string rangeOfString:@"\uFFFC" options:NSLiteralSearch range:chars].location;
        if (index == NSNotFound) break;
        chars = NSMakeRange(index + 1, end - index - 1);
        NSTextAttachment *attachment = [storage attribute:@"NSAttachment" atIndex:index effectiveRange:NULL];     // NSAttachmentAttributeName: the Mac has it in AppKit
        if (!viewAttachment15(attachment)) continue;
        NSUInteger glyph = [layout glyphIndexForCharacterAtIndex:index];
        if (!NSLocationInRange(glyph, glyphs)) continue;
        CGRect frame = attachmentFrame15(view, attachment, glyph);
        if (CGRectIsEmpty(frame) || !isfinite(frame.origin.x) || !isfinite(frame.origin.y) ||
            !CGRectIntersectsRect(view.bounds, frame)) continue;

        NSNumber *key = @(index);
        NSTextAttachmentViewProvider *provider = self.providers[key];
        if (provider.textAttachment != attachment || provider.textLayoutManager != manager) {
            id<NSTextLocation> location = [content locationFromLocation:content.documentRange.location withOffset:(NSInteger)index];
            if (!location) continue;
            provider = [attachment viewProviderForParentView:view location:location textContainer:manager.textContainer];
        }
        UIView *child = provider.view;
        if (!child || (child.superview && ![remove containsObject:child]) || [view isDescendantOfView:child]) continue;
        [remove removeObject:child];
        current[key] = provider;
        if (!CGRectEqualToRect(child.frame, frame)) child.frame = frame;
        if (!child.superview) [view addSubview:child];
    }
    for (UIView *child in remove) if (child.superview == view) [child removeFromSuperview];
    self.providers = current;
}
@end

typedef NSTextLayoutManager *(*EncoreManagerForView15)(UITextView *);
static char attachmentViews15;

static void placeAttachmentViews15(UITextView *view, NSTextLayoutManager *manager) {
    EncoreAttachmentViews15 *state = objc_getAssociatedObject(view, &attachmentViews15);
    if (state.updating) return;
    NSTextContentStorage *content = (NSTextContentStorage *)manager.textContentManager;
    if (!manager && !state) return;
    if (!view.window || view.editable || CGRectIsEmpty(view.bounds) || !manager.textContainer ||
        ![content isKindOfClass:objc_getClass("NSTextContentStorage")] || content.textStorage != view.textStorage ||
        !view.textStorage.length) {
        if (state) {
            objc_setAssociatedObject(view, &attachmentViews15, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            for (NSTextAttachmentViewProvider *provider in state.providers.objectEnumerator)
                if (provider.view.superview == view) [provider.view removeFromSuperview];
        }
        return;
    }
    if (!state) {
        if (![view.textStorage containsAttachmentsInRange:NSMakeRange(0, view.textStorage.length)]) return;
        state = [EncoreAttachmentViews15 new];
        objc_setAssociatedObject(view, &attachmentViews15, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    state.updating = YES;
    @try {
        [state update:view manager:manager content:content];
    } @finally {
        state.updating = NO;
    }
}

static void installAttachmentViews15(EncoreManagerForView15 managerForView) {
    // The iOS 15 library is built with a Catalyst 16 SDK, then retargeted.
    // In a native build, use the real OS rather than the version reported to the app.
#if !TARGET_OS_MACCATALYST
    if (@available(iOS 16, *)) return;
#endif
    Class cls = objc_getClass("UITextView");
    SEL layout = @selector(layoutSubviews);
    Method method = class_getInstanceMethod(cls, layout);
    if (!method) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void (*original)(UITextView *, SEL) = (void *)method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^(UITextView *view) {
            original(view, layout);
            if ([NSThread isMainThread]) placeAttachmentViews15(view, managerForView(view));
        });
        if (!class_addMethod(cls, layout, replacement, method_getTypeEncoding(method))) method_setImplementation(method, replacement);
    });
}
