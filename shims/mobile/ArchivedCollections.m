// An archived collection may hold numbers, strings, dates and data although the app only names the collection.
//
// decodeObjectOfClass:NSArray.class of an array of numbers throws on iOS 16 ("value for key 'NS.objects' was of unexpected class 'NSNumber'").
// An app made for a newer iOS that decodes that way in initWithCoder: cannot read what it stored itself: TimeTree 15.41.0 ends when Core Data
// fetches such a row. Name the plain types as well, only when the app asks for a collection. The object itself still has to be of a class it asked for.
#import <Foundation/Foundation.h>
#include <objc/runtime.h>

static id (*originalClass)(NSKeyedUnarchiver *, SEL, Class, NSString *);
static id (*originalClasses)(NSKeyedUnarchiver *, SEL, NSSet<Class> *, NSString *);

// nil when there is nothing to add
static NSSet<Class> *withPlainTypes(NSSet<Class> *asked) {
    BOOL collection = NO;
    for (Class cls in asked)
        if (cls == NSArray.class || cls == NSDictionary.class || cls == NSSet.class || cls == NSOrderedSet.class) collection = YES;
    if (!collection) return nil;
    NSSet *plain = [NSSet setWithObjects:NSNumber.class, NSString.class, NSDate.class, NSData.class, nil];
    return [plain isSubsetOfSet:asked] ? nil : [asked setByAddingObjectsFromSet:plain];
}

static BOOL isOneOf(id object, NSSet<Class> *classes) {
    for (Class cls in classes)
        if ([object isKindOfClass:cls]) return YES;
    return NO;
}

static id decodeClass(NSKeyedUnarchiver *self, SEL _cmd, Class cls, NSString *key) {
    NSSet *more = cls && self.requiresSecureCoding ? withPlainTypes([NSSet setWithObject:cls]) : nil;
    if (more) {
        id object = originalClasses(self, @selector(decodeObjectOfClasses:forKey:), more, key);
        if (!object || [object isKindOfClass:cls]) return object;
    }
    return originalClass(self, _cmd, cls, key);     // also refuses an object of another class, as it always did
}

static id decodeClasses(NSKeyedUnarchiver *self, SEL _cmd, NSSet<Class> *classes, NSString *key) {
    NSSet *more = self.requiresSecureCoding ? withPlainTypes(classes) : nil;
    if (more) {
        id object = originalClasses(self, _cmd, more, key);
        if (!object || isOneOf(object, classes)) return object;
    }
    return originalClasses(self, _cmd, classes, key);
}

__attribute__((constructor))
static void installArchivedCollections(void) {
    if ([NSProcessInfo.processInfo isOperatingSystemAtLeastVersion:(NSOperatingSystemVersion){17, 0, 0}]) return;
    Class cls = NSKeyedUnarchiver.class;
    Method one = class_getInstanceMethod(cls, @selector(decodeObjectOfClass:forKey:));
    Method several = class_getInstanceMethod(cls, @selector(decodeObjectOfClasses:forKey:));
    if (!one || !several) return;
    originalClass = (void *)method_getImplementation(one);
    originalClasses = (void *)method_getImplementation(several);
    // class_replaceMethod: NSCoder may be the one that has the method
    class_replaceMethod(cls, @selector(decodeObjectOfClass:forKey:), (IMP)decodeClass, method_getTypeEncoding(one));
    class_replaceMethod(cls, @selector(decodeObjectOfClasses:forKey:), (IMP)decodeClasses, method_getTypeEncoding(several));
}
