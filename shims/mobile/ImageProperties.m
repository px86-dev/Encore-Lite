// Before iOS 17, -[CIImage imageBySettingProperties:] copies the dictionary together with its values. The metadata of an HDR gain map is a
// Core Foundation object that cannot be copied, although Core Image itself put it into the properties of the image it read: giving an
// image the properties of another one ended the app (MediaStormCamera, issue 283). Such a value goes in behind an object whose copy it is.
#import <CoreImage/CoreImage.h>
#import <objc/runtime.h>

@interface EncoreKeptValue : NSObject <NSCopying> { @public id value; }
@end
@implementation EncoreKeptValue
- (id)copyWithZone:(NSZone *)zone { return value; }
@end

static CIImage *(*original)(CIImage *, SEL, NSDictionary *);
static CIImage *setProperties(CIImage *self, SEL command, NSDictionary *properties) {
    NSMutableDictionary *kept = nil;
    for (id key in properties) {
        id value = properties[key];
        if ([value respondsToSelector:@selector(copyWithZone:)]) continue;
        if (!kept) kept = [properties mutableCopy];
        EncoreKeptValue *holder = [EncoreKeptValue new];
        holder->value = value;
        kept[key] = holder;
    }
    return original(self, command, kept ?: properties);
}

__attribute__((constructor)) static void install(void) {
    if (@available(iOS 17.0, *)) return;
    Method method = class_getInstanceMethod(objc_getClass("CIImage"), @selector(imageBySettingProperties:));
    if (method) original = (void *)method_setImplementation(method, (IMP)setProperties);
}
