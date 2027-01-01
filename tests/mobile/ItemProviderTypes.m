#import <Foundation/Foundation.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#include <assert.h>

@interface PickerItem : NSObject
@property (copy) NSArray<NSString *> *registeredTypeIdentifiers;
@end
@implementation PickerItem
- (NSArray<NSString *> *)registeredTypeIdentifiersWithFileOptions:(NSItemProviderFileOptions)options {
    assert(options == NSItemProviderFileOptionOpenInPlace);
    return @[@"public.png"];
}
@end

@interface PickerItem (ContentTypes)
- (NSArray<UTType *> *)registeredContentTypes;
- (NSArray<UTType *> *)registeredContentTypesConformingToContentType:(UTType *)filter;
- (NSArray<UTType *> *)registeredContentTypesForOpenInPlace;
@end

static void add(const char *className, const char *selector, id block, const char *types, BOOL onClass) {
    assert(!strcmp(className, "NSItemProvider") && !onClass);
    BOOL added = class_addMethod(PickerItem.class, sel_registerName(selector), imp_implementationWithBlock(block), types);
    assert(added);
}

#import "../../shims/older15/uikit/ItemProviderTypes15.h"

int main(void) {
    @autoreleasepool {
        installProviderTypes();
        PickerItem *item = [PickerItem new];
        item.registeredTypeIdentifiers = @[];
        assert([item.registeredContentTypes isEqual:@[]]);
        item.registeredTypeIdentifiers = @[@"public.jpeg", @"invalid type", @"public.plain-text", @"public.png"];
        NSArray *all = @[UTTypeJPEG, UTTypePlainText, UTTypePNG];
        NSArray *images = @[UTTypeJPEG, UTTypePNG];
        assert([item.registeredContentTypes isEqual:all]);
        assert([[item registeredContentTypesConformingToContentType:UTTypeImage] isEqual:images]);
        assert([[item registeredContentTypesConformingToContentType:UTTypeMovie] isEqual:@[]]);
        assert([item.registeredContentTypesForOpenInPlace isEqual:@[UTTypePNG]]);
        puts("Item provider type checks passed");
    }
}
