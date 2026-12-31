// Objective-C UTType class symbol for iOS 13.1, over MobileCoreServices UTI functions.
// The UniformTypeIdentifiers framework header is deliberately not imported: it does not exist on iOS 13.
#import <Foundation/Foundation.h>
#import <MobileCoreServices/MobileCoreServices.h>

@interface UTType : NSObject <NSCopying, NSSecureCoding>
@property (nonatomic, copy, readonly) NSString *identifier;
@property (nonatomic, copy, readonly, nullable) NSString *preferredFilenameExtension;
@property (nonatomic, copy, readonly, nullable) NSString *preferredMIMEType;
@property (nonatomic, readonly, getter=isDeclared) BOOL declared;
@property (nonatomic, readonly, getter=isDynamic) BOOL dynamic;
+ (nullable instancetype)typeWithIdentifier:(NSString *)identifier;
+ (nullable instancetype)typeWithFilenameExtension:(NSString *)filenameExtension;
+ (nullable instancetype)typeWithFilenameExtension:(NSString *)filenameExtension
                                   conformingToType:(nullable UTType *)supertype;
+ (nullable instancetype)typeWithMIMEType:(NSString *)mimeType;
+ (nullable instancetype)typeWithMIMEType:(NSString *)mimeType
                         conformingToType:(nullable UTType *)supertype;
+ (nullable instancetype)typeWithTag:(NSString *)tag
                            tagClass:(NSString *)tagClass
                    conformingToType:(nullable UTType *)supertype;
+ (instancetype)exportedTypeWithIdentifier:(NSString *)identifier
                          conformingToType:(nullable UTType *)parentType;
+ (instancetype)importedTypeWithIdentifier:(NSString *)identifier
                          conformingToType:(nullable UTType *)parentType;
- (BOOL)conformsToType:(UTType *)type;
+ (UTType *)item;
+ (UTType *)content;
+ (UTType *)data;
+ (UTType *)text;
+ (UTType *)image;
+ (UTType *)jpeg;
+ (UTType *)png;
+ (UTType *)gif;
+ (UTType *)pdf;
+ (UTType *)url;
+ (UTType *)json;
+ (UTType *)plainText;
+ (UTType *)utf8PlainText;
@end

@interface UTType ()
- (NSArray<NSString *> *)encoreSupertypes;
- (instancetype)initWithIdentifier:(NSString *)identifier supertypes:(NSArray<NSString *> *)supertypes;
+ (instancetype)encore_typeWithIdentifier:(nullable NSString *)identifier supertypes:(nullable NSArray<NSString *> *)supertypes;
+ (instancetype)encore_typeWithTag:(nullable NSString *)tag tagClass:(CFStringRef)tagClass parent:(nullable UTType *)parent;
+ (UTType *)encore_constant:(NSString *)identifier;
@end

@implementation UTType {
    NSString *_encoreIdentifier;
    NSArray<NSString *> *_encoreSupertypes;
}

- (instancetype)initWithIdentifier:(NSString *)identifier supertypes:(NSArray<NSString *> *)supertypes {
    if ((self = [super init])) {
        _encoreIdentifier = [identifier copy] ?: @"";
        _encoreSupertypes = [supertypes copy] ?: @[];
    }
    return self;
}

+ (instancetype)encore_typeWithIdentifier:(NSString *)identifier supertypes:(NSArray<NSString *> *)supertypes {
    if (identifier.length == 0) return nil;
    return [[self alloc] initWithIdentifier:identifier supertypes:supertypes];
}

+ (instancetype)encore_typeWithTag:(NSString *)tag tagClass:(CFStringRef)tagClass parent:(nullable UTType *)parent {
    if (tag.length == 0) return nil;
    CFStringRef made = UTTypeCreatePreferredIdentifierForTag(tagClass, (__bridge CFStringRef)tag,
                                                              parent ? (__bridge CFStringRef)parent.identifier : NULL);
    if (!made) return nil;
    NSString *identifier = (__bridge_transfer NSString *)made;
    NSArray<NSString *> *supertypes = @[];
    if (parent) supertypes = [@[parent.identifier] arrayByAddingObjectsFromArray:parent.encoreSupertypes];
    return [self encore_typeWithIdentifier:identifier supertypes:supertypes];
}

+ (instancetype)typeWithIdentifier:(NSString *)identifier {
    if (identifier.length == 0) return nil;
    if (!UTTypeIsDeclared((__bridge CFStringRef)identifier) && !UTTypeIsDynamic((__bridge CFStringRef)identifier)) return nil;
    return [self encore_typeWithIdentifier:identifier supertypes:@[]];
}

+ (instancetype)typeWithFilenameExtension:(NSString *)filenameExtension {
    return [self typeWithFilenameExtension:filenameExtension conformingToType:nil];
}

+ (instancetype)typeWithFilenameExtension:(NSString *)filenameExtension conformingToType:(UTType *)supertype {
    return [self encore_typeWithTag:filenameExtension tagClass:kUTTagClassFilenameExtension parent:supertype];
}

+ (instancetype)typeWithMIMEType:(NSString *)mimeType {
    return [self typeWithMIMEType:mimeType conformingToType:nil];
}

+ (instancetype)typeWithMIMEType:(NSString *)mimeType conformingToType:(UTType *)supertype {
    return [self encore_typeWithTag:mimeType tagClass:kUTTagClassMIMEType parent:supertype];
}

+ (instancetype)typeWithTag:(NSString *)tag tagClass:(NSString *)tagClass conformingToType:(UTType *)supertype {
    CFStringRef cfClass = (__bridge CFStringRef)tagClass;
    if (!cfClass) return nil;
    return [self encore_typeWithTag:tag tagClass:cfClass parent:supertype];
}

+ (instancetype)exportedTypeWithIdentifier:(NSString *)identifier conformingToType:(UTType *)parentType {
    if (identifier.length == 0) return nil;
    NSArray<NSString *> *supertypes = parentType ? [@[parentType.identifier] arrayByAddingObjectsFromArray:parentType.encoreSupertypes] : @[];
    UTType *type = [self encore_typeWithIdentifier:identifier supertypes:supertypes];
    return type ?: [[self alloc] initWithIdentifier:identifier supertypes:supertypes];
}

+ (instancetype)importedTypeWithIdentifier:(NSString *)identifier conformingToType:(UTType *)parentType {
    return [self exportedTypeWithIdentifier:identifier conformingToType:parentType];
}

+ (UTType *)encore_constant:(NSString *)identifier {
    return [self encore_typeWithIdentifier:identifier supertypes:@[]] ?: [[self alloc] initWithIdentifier:identifier supertypes:@[]];
}

+ (UTType *)item { return [self encore_constant:@"public.item"]; }
+ (UTType *)content { return [self encore_constant:@"public.content"]; }
+ (UTType *)data { return [self encore_constant:@"public.data"]; }
+ (UTType *)text { return [self encore_constant:@"public.text"]; }
+ (UTType *)image { return [self encore_constant:@"public.image"]; }
+ (UTType *)jpeg { return [self encore_constant:@"public.jpeg"]; }
+ (UTType *)png { return [self encore_constant:@"public.png"]; }
+ (UTType *)gif { return [self encore_constant:@"com.compuserve.gif"]; }
+ (UTType *)pdf { return [self encore_constant:@"com.adobe.pdf"]; }
+ (UTType *)url { return [self encore_constant:@"public.url"]; }
+ (UTType *)json { return [self encore_constant:@"public.json"]; }
+ (UTType *)plainText { return [self encore_constant:@"public.plain-text"]; }
+ (UTType *)utf8PlainText { return [self encore_constant:@"public.utf8-plain-text"]; }

- (NSString *)identifier {
    return _encoreIdentifier ?: @"";
}

- (NSArray<NSString *> *)encoreSupertypes {
    return _encoreSupertypes ?: @[];
}

- (NSString *)preferredFilenameExtension {
    CFStringRef tag = UTTypeCopyPreferredTagWithClass((__bridge CFStringRef)self.identifier, kUTTagClassFilenameExtension);
    if (!tag) return nil;
    return (__bridge_transfer NSString *)tag;
}

- (NSString *)preferredMIMEType {
    CFStringRef tag = UTTypeCopyPreferredTagWithClass((__bridge CFStringRef)self.identifier, kUTTagClassMIMEType);
    if (!tag) return nil;
    return (__bridge_transfer NSString *)tag;
}

- (BOOL)isDeclared {
    return UTTypeIsDeclared((__bridge CFStringRef)self.identifier) ? YES : NO;
}

- (BOOL)isDynamic {
    return UTTypeIsDynamic((__bridge CFStringRef)self.identifier) ? YES : NO;
}

- (BOOL)conformsToType:(UTType *)type {
    if (!type) return NO;
    if ([self.identifier isEqualToString:type.identifier]) return YES;
    if (UTTypeConformsTo((__bridge CFStringRef)self.identifier, (__bridge CFStringRef)type.identifier)) return YES;
    for (NSString *supertype in self.encoreSupertypes) {
        if ([supertype isEqualToString:type.identifier]) return YES;
        if (UTTypeConformsTo((__bridge CFStringRef)supertype, (__bridge CFStringRef)type.identifier)) return YES;
    }
    return NO;
}

- (id)copyWithZone:(NSZone *)zone {
    return self;
}

+ (BOOL)supportsSecureCoding { return YES; }

- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *identifier = [coder decodeObjectOfClass:NSString.class forKey:@"identifier"];
    if (identifier.length == 0) {
        identifier = [coder decodeObjectOfClass:NSString.class forKey:@"UTTypeIdentifier"];
    }
    if (identifier.length == 0) return nil;
    NSArray<NSString *> *supertypes = nil;
    @try {
        supertypes = [coder decodeObjectOfClasses:[NSSet setWithObjects:NSArray.class, NSString.class, nil] forKey:@"supertypes"];
    } @catch (NSException *exception) {
        (void)exception;
    }
    return [self initWithIdentifier:identifier supertypes:supertypes];
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:self.identifier forKey:@"identifier"];
    [coder encodeObject:self.encoreSupertypes forKey:@"supertypes"];
}

@end

// MARK: - UTType global constants (iOS 14+)

#define ENCORE_UTTYPE_CONST(sym, uti) \
    __attribute__((visibility("default"))) UTType *sym = nil;

ENCORE_UTTYPE_CONST(UTTypeBMP, @"com.microsoft.bmp")
ENCORE_UTTYPE_CONST(UTTypeGIF, @"com.compuserve.gif")
ENCORE_UTTYPE_CONST(UTTypeHEIC, @"public.heic")
ENCORE_UTTYPE_CONST(UTTypeHEIF, @"public.heif")
ENCORE_UTTYPE_CONST(UTTypeImage, @"public.image")
ENCORE_UTTYPE_CONST(UTTypeJPEG, @"public.jpeg")
ENCORE_UTTYPE_CONST(UTTypeLivePhoto, @"com.apple.live-photo")
ENCORE_UTTYPE_CONST(UTTypePDF, @"com.adobe.pdf")
ENCORE_UTTYPE_CONST(UTTypePNG, @"public.png")
ENCORE_UTTYPE_CONST(UTTypeRAWImage, @"public.camera-raw-image")
ENCORE_UTTYPE_CONST(UTTypeTIFF, @"public.tiff")
ENCORE_UTTYPE_CONST(UTTypeWebP, @"org.webmproject.webp")
ENCORE_UTTYPE_CONST(UTTypeZIP, @"public.zip-archive")

__attribute__((constructor))
static void encoreInitUTTypeConstants(void) {
    UTTypeBMP = [UTType encore_constant:@"com.microsoft.bmp"];
    UTTypeGIF = [UTType encore_constant:@"com.compuserve.gif"];
    UTTypeHEIC = [UTType encore_constant:@"public.heic"];
    UTTypeHEIF = [UTType encore_constant:@"public.heif"];
    UTTypeImage = [UTType encore_constant:@"public.image"];
    UTTypeJPEG = [UTType encore_constant:@"public.jpeg"];
    UTTypeLivePhoto = [UTType encore_constant:@"com.apple.live-photo"];
    UTTypePDF = [UTType encore_constant:@"com.adobe.pdf"];
    UTTypePNG = [UTType encore_constant:@"public.png"];
    UTTypeRAWImage = [UTType encore_constant:@"public.camera-raw-image"];
    UTTypeTIFF = [UTType encore_constant:@"public.tiff"];
    UTTypeWebP = [UTType encore_constant:@"org.webmproject.webp"];
    UTTypeZIP = [UTType encore_constant:@"public.zip-archive"];
}
