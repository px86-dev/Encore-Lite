// iOS 17 lays out standard attachments. Keep the original adaptive glyph
// and source bytes for archiving, then choose a strike at the font size.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "GlyphRendering17.h"

__attribute__((objc_runtime_name("NSAdaptiveImageGlyph")))
@interface EncoreAdaptiveGlyph : NSObject <NSSecureCoding, NSCopying>
@property (nonatomic, readonly, copy) NSData *imageContent;
@property (nonatomic, readonly, copy) NSString *contentIdentifier, *contentDescription;
- (instancetype)initWithImageContent:(NSData *)content;
@end

@implementation EncoreAdaptiveGlyph
- (instancetype)initWithImageContent:(NSData *)content {
    if (![content isKindOfClass:NSData.class]) return nil;
    if ((self = [super init])) {
        _imageContent = [content copy];
        _contentIdentifier = [NSString stringWithFormat:@"encore-%lx-%lu",
                              (unsigned long)_imageContent.hash, (unsigned long)_imageContent.length];
        _contentDescription = [encoreGlyphDescription17(_imageContent) copy];
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [self initWithImageContent:[coder decodeObjectOfClass:NSData.class forKey:@"imageContent"]])) {
        _contentIdentifier = [coder decodeObjectOfClass:NSString.class forKey:@"contentIdentifier"] ?: _contentIdentifier;
        _contentDescription = [coder decodeObjectOfClass:NSString.class forKey:@"contentDescription"] ?: _contentDescription;
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:_imageContent forKey:@"imageContent"];
    [coder encodeObject:_contentIdentifier forKey:@"contentIdentifier"];
    [coder encodeObject:_contentDescription forKey:@"contentDescription"];
}
+ (BOOL)supportsSecureCoding { return YES; }
- (id)copyWithZone:(NSZone *)zone { return self; }
+ (id)contentType { return [NSClassFromString(@"UTType") performSelector:@selector(typeWithIdentifier:) withObject:@"public.heic"]; }
- (NSUInteger)hash { return _imageContent.hash; }
- (BOOL)isEqual:(id)other {
    return other == self || ([other isKindOfClass:EncoreAdaptiveGlyph.class] && [_imageContent isEqual:[other imageContent]]);
}
- (instancetype)initWithCTAdaptiveImageGlyph:(EncoreAdaptiveGlyph *)glyph {
    return [self initWithImageContent:glyph.imageContent];
}
- (id)_CTAdaptiveImageGlyph { return self; }
- (CGImageRef)imageForProposedSize:(CGSize)size scaleFactor:(CGFloat)scale
                       imageOffset:(CGPoint *)offset imageSize:(CGSize *)actual {
    if (offset) *offset = CGPointZero;
    if (actual) *actual = CGSizeZero;
    CGFloat factor = scale > 0 && isfinite(scale) ? scale : 1;
    CGImageRef image = encoreCreateGlyphImage17(_imageContent, MAX(size.width, size.height), factor);
    if (!image) return NULL;
    if (actual) *actual = CGSizeMake(CGImageGetWidth(image) / factor, CGImageGetHeight(image) / factor);
    return (CGImageRef)CFAutorelease(image);
}
- (CGImageRef)imageForPointSize:(CGFloat)size scaleFactor:(CGFloat)scale
                    imageOffset:(CGPoint *)offset imageSize:(CGSize *)actual {
    return [self imageForProposedSize:CGSizeMake(size, size) scaleFactor:scale imageOffset:offset imageSize:actual];
}
@end

// AdaptiveImageGlyph.swift looks up this class even when the host has no
// CoreText glyph implementation. Do not register over a system class.
__attribute__((constructor)) static void installAdaptiveGlyph17(void) {
    if (!objc_getClass("CTAdaptiveImageGlyph")) {
        Class proxy = objc_allocateClassPair(EncoreAdaptiveGlyph.class, "CTAdaptiveImageGlyph", 0);
        if (proxy) objc_registerClassPair(proxy);
    }
}

#if defined(ENCORE_IOS26)
// ARC performs one balanced alloc/init, including when an initializer
// returns a different instance or rejects the input.
__attribute__((visibility("hidden")))
void *encore_native_glyph17(const void *data) {
    Class type = NSClassFromString(@"CTAdaptiveImageGlyph") ?: EncoreAdaptiveGlyph.class;
    return (__bridge_retained void *)[(EncoreAdaptiveGlyph *)[type alloc] initWithImageContent:(__bridge NSData *)data];
}

extern void *encore_ct_make_glyph(const void *glyph);
__attribute__((swiftcall,visibility("default")))
void *encore_convert_glyph17(const void *glyph, __attribute__((swift_context)) void *metatype)
    __asm__("_$sSo20CTAdaptiveImageGlyphC8CoreTextE09_adaptivebC014convertingFromAB10Foundation16AttributedStringVACE08AdaptivebC0V_tFZ");
__attribute__((swiftcall))
void *encore_convert_glyph17(const void *glyph, __attribute__((swift_context)) void *metatype) {
    return glyph ? encore_ct_make_glyph(glyph) : NULL;
}
#endif

NSAttributedString *encoreStringWithGlyph17(id object, NSDictionary *attributes) {
    NSMutableDictionary *attrs = [attributes mutableCopy] ?: [NSMutableDictionary dictionary];
    [attrs removeObjectForKey:NSAttachmentAttributeName];
    EncoreAdaptiveGlyph *glyph = [object isKindOfClass:EncoreAdaptiveGlyph.class] ? object : nil;
    UIFont *font = [attrs[NSFontAttributeName] isKindOfClass:UIFont.class]
        ? attrs[NSFontAttributeName] : [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    CGFloat height = font.ascender - font.descender;
    if (!isfinite(height) || height <= 0) height = font.pointSize;
    CGFloat scale = UITraitCollection.currentTraitCollection.displayScale;
    if (!isfinite(scale) || scale <= 0) scale = [NSThread isMainThread] ? UIScreen.mainScreen.scale : 2;
    CGImageRef cg = encoreCreateGlyphImage17(glyph.imageContent, height, scale);
    if (glyph) attrs[@"CTAdaptiveImageProvider"] = glyph;
    if (!cg) {
        // Keep the text range and a readable alternative when a codec is
        // missing. The attributes still contain the original glyph.
        return [[NSAttributedString alloc] initWithString:glyph.contentDescription.length ? glyph.contentDescription : @"\uFFFD"
                                              attributes:attrs];
    }
    UIImage *image = [UIImage imageWithCGImage:cg scale:scale orientation:UIImageOrientationUp];
    CGImageRelease(cg);
    NSTextAttachment *attachment = [NSTextAttachment new];
    attachment.image = image;
    attachment.bounds = encoreGlyphBounds17(image.size, height, font.descender);
    if (glyph.contentDescription.length) attachment.accessibilityLabel = glyph.contentDescription;
    NSMutableAttributedString *string = [[NSAttributedString attributedStringWithAttachment:attachment] mutableCopy];
    [string addAttributes:attrs range:NSMakeRange(0, string.length)];
    return [string copy];
}

static char glyphEnabled17;
static BOOL acceptsGlyph17(UITextView *view, SEL cmd) {
    if (view.secureTextEntry) return NO;
    NSNumber *enabled = objc_getAssociatedObject(view, &glyphEnabled17);
    return enabled ? enabled.boolValue : view.allowsEditingTextAttributes;
}
static void enableGlyph17(UITextView *view, SEL cmd, BOOL enabled) {
    objc_setAssociatedObject(view, &glyphEnabled17, @(enabled), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void insertGlyph17(UITextView *view, SEL cmd, id glyph, UITextRange *range) {
    if (!view.editable || !acceptsGlyph17(view, NULL) || !glyph || view.markedTextRange) return;
    range = range ?: view.selectedTextRange;
    if (!range) return;
    NSInteger location = [view offsetFromPosition:view.beginningOfDocument toPosition:range.start];
    NSInteger length = [view offsetFromPosition:range.start toPosition:range.end];
    NSUInteger total = view.textStorage.length;
    if (location < 0 || length < 0 || (NSUInteger)location > total || (NSUInteger)length > total - location) return;
    NSRange replacement = NSMakeRange(location, length);
    NSMutableDictionary *attributes = [view.typingAttributes mutableCopy] ?: [NSMutableDictionary dictionary];
    if (!attributes[NSFontAttributeName] && view.font) attributes[NSFontAttributeName] = view.font;
    NSAttributedString *text = encoreStringWithGlyph17(glyph, attributes);
    id<UITextViewDelegate> delegate = view.delegate;
    if ([delegate respondsToSelector:@selector(textView:shouldChangeTextInRange:replacementText:)] &&
        ![delegate textView:view shouldChangeTextInRange:replacement replacementText:text.string]) return;
    if (view.textStorage.length != total) return;
    [view.textStorage replaceCharactersInRange:replacement withAttributedString:text];
    view.selectedRange = NSMakeRange(replacement.location + text.length, 0);
    if ([delegate respondsToSelector:@selector(textViewDidChange:)]) [delegate textViewDidChange:view];
    [NSNotificationCenter.defaultCenter postNotificationName:UITextViewTextDidChangeNotification object:view];
}
__attribute__((constructor)) static void installGlyphInsertion17(void) {
    Class cls = UITextView.class;
    const struct { const char *name; IMP imp; const char *encoding; } methods[] = {
        {"supportsAdaptiveImageGlyph", (IMP)acceptsGlyph17, "B@:"},
        {"setSupportsAdaptiveImageGlyph:", (IMP)enableGlyph17, "v@:B"},
        {"insertAdaptiveImageGlyph:replacementRange:", (IMP)insertGlyph17, "v@:@@"}
    };
    for (size_t i = 0; i < sizeof(methods) / sizeof(*methods); ++i) {
        SEL sel = sel_registerName(methods[i].name);
        if (!class_getInstanceMethod(cls, sel)) class_addMethod(cls, sel, methods[i].imp, methods[i].encoding);
    }
}
