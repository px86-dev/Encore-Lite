// NSAdaptiveImageGlyph (iOS 18), a picture inside a text. iOS 17 draws none: the object keeps what it was given.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

__attribute__((objc_runtime_name("NSAdaptiveImageGlyph"))) @interface EncoreAdaptiveGlyph : NSObject <NSSecureCoding, NSCopying>
@property (nonatomic, readonly, copy) NSData *imageContent;
@property (nonatomic, readonly, copy) NSString *contentIdentifier, *contentDescription;
- (instancetype)initWithImageContent:(NSData *)content;
@end
@implementation EncoreAdaptiveGlyph
- (instancetype)initWithImageContent:(NSData *)content {
    if ((self = [super init])) { _imageContent = [content copy] ?: NSData.data; _contentIdentifier = NSUUID.UUID.UUIDString; _contentDescription = @""; }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [self initWithImageContent:[coder decodeObjectOfClass:NSData.class forKey:@"imageContent"]])) {
        _contentIdentifier = [coder decodeObjectOfClass:NSString.class forKey:@"contentIdentifier"] ?: _contentIdentifier;
        _contentDescription = [coder decodeObjectOfClass:NSString.class forKey:@"contentDescription"] ?: @"";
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
+ (id)contentType { return [NSClassFromString(@"UTType") performSelector:@selector(typeWithIdentifier:) withObject:@"public.heics"]; }
- (NSUInteger)hash { return _contentIdentifier.hash; }
- (BOOL)isEqual:(id)other { return other == self || ([other isKindOfClass:EncoreAdaptiveGlyph.class] && [_imageContent isEqual:[other imageContent]]); }
@end

// AdaptiveImageGlyph.swift looks up this class even when the host has no
// CoreText glyph implementation. Do not register over a system class.
__attribute__((constructor)) static void installAdaptiveGlyph17(void) {
    if (!objc_getClass("CTAdaptiveImageGlyph")) {
        Class proxy = objc_allocateClassPair(EncoreAdaptiveGlyph.class, "CTAdaptiveImageGlyph", 0);
        if (proxy) objc_registerClassPair(proxy);
    }
}

__attribute__((visibility("hidden")))
void *encore_native_glyph17(const void *data) {
    Class type = NSClassFromString(@"CTAdaptiveImageGlyph") ?: EncoreAdaptiveGlyph.class;
    return (__bridge_retained void *)[(EncoreAdaptiveGlyph *)[type alloc] initWithImageContent:(__bridge NSData *)data];
}

extern void *encore_ct_make_glyph(const void *glyph);
__attribute__((swiftcall, visibility("default")))
void *encore_convert_glyph17(const void *glyph, __attribute__((swift_context)) void *metatype)
    __asm__("_$sSo20CTAdaptiveImageGlyphC8CoreTextE09_adaptivebC014convertingFromAB10Foundation16AttributedStringVACE08AdaptivebC0V_tFZ");
__attribute__((swiftcall))
void *encore_convert_glyph17(const void *glyph, __attribute__((swift_context)) void *metatype) {
    return glyph ? encore_ct_make_glyph(glyph) : NULL;
}
