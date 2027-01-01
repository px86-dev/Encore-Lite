// Kinds of health data that iOS 17 and 18 added. iOS 16's HealthKit ends an app that makes a type with a name it does not know (VirPulse:
// Time in Daylight and Physical Effort, issue 17).
//
// Such a type is an object of our own here: a subclass with the new name, and inside the code of a kind iOS 16 has (the "carrier"), which
// the initializers of queries need. What an app does with it must never touch the carrier's data. So
//   - a query for it asks for the carrier with a condition nothing meets, and finds no data;
//   - it is left out when the app asks for access, and may not be written;
//   - samples of it are not saved, and nothing is deleted.
// Stand-ins never leave the app: the system's health service does not know them.
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>

typedef struct { const char *name, *carrier, *unit; } NewType;
// The carrier has to be summed up the same way (cumulative or discrete), or statistics of it are refused.
#define SUM "HKQuantityTypeIdentifierStepCount"
#define AVERAGE "HKQuantityTypeIdentifierWalkingSpeed"
static const NewType kQuantities[] = {
    {"HKQuantityTypeIdentifierTimeInDaylight", SUM, "min"},
    {"HKQuantityTypeIdentifierDistanceCrossCountrySkiing", SUM, "m"},
    {"HKQuantityTypeIdentifierDistancePaddleSports", SUM, "m"},
    {"HKQuantityTypeIdentifierDistanceRowing", SUM, "m"},
    {"HKQuantityTypeIdentifierDistanceSkatingSports", SUM, "m"},
    {"HKQuantityTypeIdentifierPhysicalEffort", AVERAGE, "kcal/(kg*hr)"},
    {"HKQuantityTypeIdentifierCyclingSpeed", AVERAGE, "m/s"},
    {"HKQuantityTypeIdentifierCyclingPower", AVERAGE, "W"},
    {"HKQuantityTypeIdentifierCyclingCadence", AVERAGE, "count/min"},
    {"HKQuantityTypeIdentifierCyclingFunctionalThresholdPower", AVERAGE, "W"},
    {"HKQuantityTypeIdentifierCrossCountrySkiingSpeed", AVERAGE, "m/s"},
    {"HKQuantityTypeIdentifierPaddleSportsSpeed", AVERAGE, "m/s"},
    {"HKQuantityTypeIdentifierRowingSpeed", AVERAGE, "m/s"},
    {"HKQuantityTypeIdentifierEstimatedWorkoutEffortScore", AVERAGE, "count"},
    {"HKQuantityTypeIdentifierWorkoutEffortScore", AVERAGE, "count"},
    {"HKQuantityTypeIdentifierAppleSleepingBreathingDisturbances", AVERAGE, "count"},
};
static const NewType kCategories[] = {
    {"HKCategoryTypeIdentifierSleepApneaEvent", "HKCategoryTypeIdentifierHandwashingEvent", NULL},
    {"HKCategoryTypeIdentifierBleedingAfterPregnancy", "HKCategoryTypeIdentifierHandwashingEvent", NULL},
    {"HKCategoryTypeIdentifierBleedingDuringPregnancy", "HKCategoryTypeIdentifierHandwashingEvent", NULL},
};

static Class gQuantity, gCategory;                          // the subclasses
static char kNameKey, kCarrierKey, kUnitKey, kStandInKey;
static id (*gQuantityFor)(id, SEL, id), (*gCategoryFor)(id, SEL, id);

static BOOL isStandIn(id type) {
    Class cls = type ? object_getClass(type) : Nil;
    return cls && (cls == gQuantity || cls == gCategory);
}
static id carrierOf(id type) { return objc_getAssociatedObject(type, &kCarrierKey); }

// +[HKUnit unitFromString:] throws at a unit it does not know. iOS 15 does not know the watt, which is a joule in a second there; Muse asks
// for its units one by one in the first second (issue 220). A unit that is not to be had in other words becomes a plain number.
static id (*gUnitFrom)(id, SEL, id);
static id unitFrom(id units, NSString *text) {
    const SEL from = @selector(unitFromString:);
    @try { return gUnitFrom(units, from, text); }
    @catch (NSException *unknown) { if (![text isKindOfClass:NSString.class]) @throw; }
    // "W/kg" is "J/s*kg": what follows the first stroke is all below it.
    NSString *joules = [text stringByReplacingOccurrencesOfString:@"(?<![A-Za-z])([TGMkdcmnpfu]?)W/" withString:@"$1J/s*" options:NSRegularExpressionSearch range:NSMakeRange(0, text.length)];
    joules = [joules stringByReplacingOccurrencesOfString:@"(?<![A-Za-z])([TGMkdcmnpfu]?)W(?![A-Za-z])" withString:@"$1J/s" options:NSRegularExpressionSearch range:NSMakeRange(0, joules.length)];
    if (![joules isEqualToString:text]) {
        @try { return gUnitFrom(units, from, joules); } @catch (NSException *unknown) {}
    }
    return ((id (*)(id, SEL))objc_msgSend)(units, sel_registerName("countUnit"));
}
static id unitNamed(const char *name) { return ((id (*)(id, SEL, id))objc_msgSend)(objc_getClass("HKUnit"), @selector(unitFromString:), @(name)); }
static id wattUnit(id self, SEL _cmd) { return unitNamed("W"); }

static id standIn(NSString *identifier, BOOL category) {
    if (![identifier isKindOfClass:NSString.class]) return nil;
    static NSMutableDictionary *made; static dispatch_once_t once;
    dispatch_once(&once, ^{ made = [NSMutableDictionary dictionary]; });
    const NewType *list = category ? kCategories : kQuantities;
    const size_t count = category ? sizeof kCategories / sizeof *kCategories : sizeof kQuantities / sizeof *kQuantities;
    for (size_t i = 0; i < count; i++) {
        if (strcmp(identifier.UTF8String ?: "", list[i].name)) continue;
        @synchronized (made) {
            id type = made[identifier];
            if (type) return type;
            Class objects = objc_getClass("HKObjectType"), cls = category ? gCategory : gQuantity;
            id carrier = category ? gCategoryFor(objects, @selector(categoryTypeForIdentifier:), @(list[i].carrier))
                                  : gQuantityFor(objects, @selector(quantityTypeForIdentifier:), @(list[i].carrier));
            SEL code = sel_registerName("code"), init = sel_registerName("_initWithCode:");
            if (!carrier || ![carrier respondsToSelector:code] || !class_getInstanceMethod(cls, init)) return nil;
            void *raw = (void *)CFBridgingRetain([cls alloc]);
            void *ready = ((void *(*)(void *, SEL, NSInteger))objc_msgSend)(raw, init, ((NSInteger (*)(id, SEL))objc_msgSend)(carrier, code));
            type = (__bridge_transfer id)ready;
            if (!type) return nil;
            objc_setAssociatedObject(type, &kNameKey, [identifier copy], OBJC_ASSOCIATION_RETAIN);
            objc_setAssociatedObject(type, &kCarrierKey, carrier, OBJC_ASSOCIATION_RETAIN);
            if (list[i].unit) {
                id unit = unitNamed(list[i].unit);
                objc_setAssociatedObject(type, &kUnitKey, unit, OBJC_ASSOCIATION_RETAIN);
            }
            made[identifier] = type;
            return type;
        }
    }
    return nil;
}

// ---- what a stand-in answers

static NSString *standInIdentifier(id self, SEL _cmd) { return objc_getAssociatedObject(self, &kNameKey); }
static NSUInteger standInHash(id self, SEL _cmd) { return [standInIdentifier(self, _cmd) hash]; }
static BOOL standInEqual(id self, SEL _cmd, id other) { return self == other; }        // there is one of each
static id standInCopy(id self, SEL _cmd, NSZone *zone) { return self; }
static id standInUnit(id self, SEL _cmd) { return objc_getAssociatedObject(self, &kUnitKey); }
static BOOL standInFits(id self, SEL _cmd, id unit) {
    id own = standInUnit(self, _cmd), dimension = nil, other = nil;
    if (![own respondsToSelector:@selector(dimension)] || ![unit respondsToSelector:@selector(dimension)]) return NO;
    dimension = ((id (*)(id, SEL))objc_msgSend)(own, @selector(dimension)); other = ((id (*)(id, SEL))objc_msgSend)(unit, @selector(dimension));
    return [dimension isEqual:other];
}

// ---- hooks

static IMP swap(Class cls, SEL selector, id block) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return NULL;
    IMP old = method_getImplementation(method);
    class_replaceMethod(cls, selector, imp_implementationWithBlock(block), method_getTypeEncoding(method));
    return old;
}

static NSSet *without(NSSet *types) {
    if (![types isKindOfClass:NSSet.class]) return types;
    return [types objectsPassingTest:^BOOL(id type, BOOL *stop) { return !isStandIn(type); }];
}
static void answer(void (^completion)(BOOL, NSError *)) {
    if (completion) dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{ completion(YES, nil); });
}

// An initializer takes over the object it is sent to: the pointers keep ARC out of that.
static void hookInitializer(const char *name, BOOL category) {
    Class cls = objc_getClass(name);
    SEL selector = @selector(initWithIdentifier:);
    __block void *(*old)(void *, SEL, void *) = (void *(*)(void *, SEL, void *))swap(cls, selector, ^void *(void *self, __unsafe_unretained NSString *identifier) {
        id known = category ? gCategoryFor(objc_getClass("HKObjectType"), @selector(categoryTypeForIdentifier:), identifier)
                            : gQuantityFor(objc_getClass("HKObjectType"), @selector(quantityTypeForIdentifier:), identifier);
        id type = known ? nil : standIn(identifier, category);
        if (!type) return old(self, selector, (__bridge void *)identifier);
        CFRelease(self);
        return (void *)CFBridgingRetain(type);
    });
}

static id nothing(void) {                                   // a condition that no sample meets
    return ((id (*)(id, SEL, id))objc_msgSend)(objc_getClass("HKQuery"), @selector(predicateForObjectWithUUID:), [NSUUID new]);
}
static void hookQuery(const char *name, SEL selector) {
    Class cls = objc_getClass(name);
    __block void *(*old)(void *, SEL, void *, void *) = (void *(*)(void *, SEL, void *, void *))swap(cls, selector,
        ^void *(void *self, __unsafe_unretained id type, __unsafe_unretained id predicate) {
            if (!isStandIn(type)) return old(self, selector, (__bridge void *)type, (__bridge void *)predicate);
            id none = nothing(), carrier = carrierOf(type);
            return old(self, selector, (__bridge void *)carrier, (__bridge void *)none);
        });
}

static void hookSamples(void) {                             // remembers which samples were made for a stand-in
    const char *const factories[][2] = {
        {"HKQuantitySample", "quantitySampleWithType:quantity:startDate:endDate:"},
        {"HKQuantitySample", "quantitySampleWithType:quantity:startDate:endDate:metadata:"},
        {"HKQuantitySample", "quantitySampleWithType:quantity:startDate:endDate:device:metadata:"},
        {"HKCategorySample", "categorySampleWithType:value:startDate:endDate:"},
        {"HKCategorySample", "categorySampleWithType:value:startDate:endDate:metadata:"},
        {"HKCategorySample", "categorySampleWithType:value:startDate:endDate:device:metadata:"},
    };
    for (size_t i = 0; i < sizeof factories / sizeof *factories; i++) {
        Class cls = objc_getClass(factories[i][0]);
        SEL selector = sel_registerName(factories[i][1]);
        if (!cls) continue;
        // All arguments are pointers or integers. The surplus ones of the shorter forms are passed on and ignored.
        __block id (*old)(id, SEL, id, void *, void *, void *, void *, void *) = (id (*)(id, SEL, id, void *, void *, void *, void *, void *))swap(
            object_getClass(cls), selector, ^id(id self, id type, void *value, void *start, void *end, void *a, void *b) {
                id sample = old(self, selector, type, value, start, end, a, b);
                if (sample && isStandIn(type)) objc_setAssociatedObject(sample, &kStandInKey, type, OBJC_ASSOCIATION_RETAIN);
                return sample;
            });
    }
}
static NSArray *savable(NSArray *objects) {
    if (![objects isKindOfClass:NSArray.class]) return objects;
    return [objects filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id object, NSDictionary *bindings) { return !objc_getAssociatedObject(object, &kStandInKey); }]];
}

// Which types may be shared or read is a list that grew as well: iOS 17.0 throws at a type that Grok Bot wants to share (issue 262). Only then each type
// is asked for by itself, with the question that shows nothing to the user, and the app gets access to the others.
static void (*gStatus)(id, SEL, id, id, id);
static NSSet *permitted(id store, NSSet *types, BOOL share) {
    if (![types isKindOfClass:NSSet.class]) return types;
    return [types objectsPassingTest:^BOOL(id type, BOOL *stop) {
        NSSet *one = [NSSet setWithObject:type];
        @try { gStatus(store, @selector(getRequestStatusForAuthorizationToShareTypes:readTypes:completion:), share ? one : nil, share ? nil : one, ^(NSInteger status, NSError *error) {}); return YES; }
        @catch (NSException *refused) { return NO; }
    }];
}

static void hookStore(Class store) {
    {
        SEL s = @selector(requestAuthorizationToShareTypes:readTypes:completion:);
        __block void (*old)(id, SEL, id, id, id) = (void (*)(id, SEL, id, id, id))swap(store, s, ^(id self, NSSet *share, NSSet *read, void (^completion)(BOOL, NSError *)) {
            NSSet *sharing = without(share), *reading = without(read);
            if (!sharing.count && !reading.count) { answer(completion); return; }        // HealthKit ends an app that asks for nothing
            @try { old(self, s, sharing, reading, completion); return; } @catch (NSException *refused) { if (!gStatus) @throw; }
            sharing = permitted(self, sharing, YES); reading = permitted(self, reading, NO);
            if (!sharing.count && !reading.count) answer(completion);
            else old(self, s, sharing, reading, completion);
        });
    }
    {
        SEL s = @selector(getRequestStatusForAuthorizationToShareTypes:readTypes:completion:);
        __block void (*old)(id, SEL, id, id, id) = (void (*)(id, SEL, id, id, id))swap(store, s, ^(id self, NSSet *share, NSSet *read, void (^completion)(NSInteger, NSError *)) {
            NSSet *sharing = without(share), *reading = without(read);
            if (sharing.count || reading.count) {
                @try { old(self, s, sharing, reading, completion); return; } @catch (NSException *refused) {}
                sharing = permitted(self, sharing, YES); reading = permitted(self, reading, NO);
                if (sharing.count || reading.count) { old(self, s, sharing, reading, completion); return; }
            }
            if (completion) dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{ completion(2 /* unnecessary */, nil); });
        });
        gStatus = old;
    }
    {
        SEL s = @selector(authorizationStatusForType:);
        __block NSInteger (*old)(id, SEL, id) = (NSInteger (*)(id, SEL, id))swap(store, s, ^NSInteger(id self, id type) {
            return isStandIn(type) ? 1 /* sharing denied */ : old(self, s, type);
        });
    }
    {
        SEL s = @selector(saveObject:withCompletion:);
        __block void (*old)(id, SEL, id, id) = (void (*)(id, SEL, id, id))swap(store, s, ^(id self, id object, void (^completion)(BOOL, NSError *)) {
            if (object && objc_getAssociatedObject(object, &kStandInKey)) answer(completion);
            else old(self, s, object, completion);
        });
    }
    {
        SEL s = @selector(saveObjects:withCompletion:);
        __block void (*old)(id, SEL, id, id) = (void (*)(id, SEL, id, id))swap(store, s, ^(id self, NSArray *objects, void (^completion)(BOOL, NSError *)) {
            NSArray *left = savable(objects);
            if (objects.count && !left.count) answer(completion);
            else old(self, s, left, completion);
        });
    }
    {
        SEL s = @selector(deleteObjectsOfType:predicate:withCompletion:);
        __block void (*old)(id, SEL, id, id, id) = (void (*)(id, SEL, id, id, id))swap(store, s, ^(id self, id type, id predicate, void (^completion)(BOOL, NSUInteger, NSError *)) {
            if (!isStandIn(type)) { old(self, s, type, predicate, completion); return; }
            if (completion) dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{ completion(YES, 0, nil); });
        });
    }
    {
        SEL s = @selector(enableBackgroundDeliveryForType:frequency:withCompletion:);
        __block void (*old)(id, SEL, id, NSInteger, id) = (void (*)(id, SEL, id, NSInteger, id))swap(store, s, ^(id self, id type, NSInteger frequency, void (^completion)(BOOL, NSError *)) {
            if (isStandIn(type)) answer(completion); else old(self, s, type, frequency, completion);
        });
    }
    {
        SEL s = @selector(disableBackgroundDeliveryForType:withCompletion:);
        __block void (*old)(id, SEL, id, id) = (void (*)(id, SEL, id, id))swap(store, s, ^(id self, id type, void (^completion)(BOOL, NSError *)) {
            if (isStandIn(type)) answer(completion); else old(self, s, type, completion);
        });
    }
    {
        SEL s = @selector(preferredUnitsForQuantityTypes:completion:);
        __block void (*old)(id, SEL, id, id) = (void (*)(id, SEL, id, id))swap(store, s, ^(id self, NSSet *types, void (^completion)(NSDictionary *, NSError *)) {
            NSMutableDictionary *ours = [NSMutableDictionary dictionary];
            for (id type in types) if (isStandIn(type) && standInUnit(type, NULL)) ours[type] = standInUnit(type, NULL);
            if (!ours.count || !completion) { old(self, s, types, completion); return; }
            NSSet *left = without(types);
            if (!left.count) { dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{ completion(ours, nil); }); return; }
            old(self, s, left, ^(NSDictionary *units, NSError *error) {
                [ours addEntriesFromDictionary:units ?: @{}];
                completion(error ? units : ours, error);
            });
        });
    }
}

static Class subclass(const char *parent, const char *name) {
    Class above = objc_getClass(parent), cls = above ? objc_allocateClassPair(above, name, 0) : Nil;
    if (!cls) return Nil;
    class_addMethod(cls, @selector(identifier), (IMP)standInIdentifier, "@@:");
    class_addMethod(cls, @selector(hash), (IMP)standInHash, "Q@:");
    class_addMethod(cls, @selector(isEqual:), (IMP)standInEqual, "B@:@");
    class_addMethod(cls, @selector(copyWithZone:), (IMP)standInCopy, "@@:^{_NSZone=}");
    class_addMethod(cls, @selector(description), (IMP)standInIdentifier, "@@:");
    if (!strcmp(parent, "HKQuantityType")) {
        class_addMethod(cls, sel_registerName("canonicalUnit"), (IMP)standInUnit, "@@:");
        class_addMethod(cls, @selector(isCompatibleWithUnit:), (IMP)standInFits, "B@:@");
    }
    objc_registerClassPair(cls);
    return cls;
}

// HealthKit is always there: this library passes on the names of its Swift part.
__attribute__((constructor))
static void installHealthTypes(void) {
    Class objects = objc_getClass("HKObjectType"), store = objc_getClass("HKHealthStore"), query = objc_getClass("HKQuery");
    if (!objects || !store || !query || !class_getInstanceMethod(objects, sel_registerName("_initWithCode:")) ||
        !class_getInstanceMethod(query, sel_registerName("_initWithObjectType:predicate:"))) return;
    Class meta = object_getClass(objects);
    gQuantityFor = (id (*)(id, SEL, id))class_getMethodImplementation(meta, @selector(quantityTypeForIdentifier:));
    gCategoryFor = (id (*)(id, SEL, id))class_getMethodImplementation(meta, @selector(categoryTypeForIdentifier:));
    // A system that knows them needs nothing from here.
    if (gQuantityFor(objects, @selector(quantityTypeForIdentifier:), @"HKQuantityTypeIdentifierWorkoutEffortScore")) return;
    gUnitFrom = (id (*)(id, SEL, id))swap(object_getClass(objc_getClass("HKUnit")), @selector(unitFromString:), ^id(id self, NSString *text) { return unitFrom(self, text); });
    class_addMethod(object_getClass(objc_getClass("HKUnit")), sel_registerName("wattUnit"), (IMP)wattUnit, "@@:");       // iOS 16 has it
    gQuantity = subclass("HKQuantityType", "EncoreNewQuantityType");
    gCategory = subclass("HKCategoryType", "EncoreNewCategoryType");
    if (!gQuantity || !gCategory) return;

    hookQuery("HKQuery", sel_registerName("_initWithObjectType:predicate:"));
    if (objc_getClass("HKQueryDescriptor")) hookQuery("HKQueryDescriptor", @selector(initWithSampleType:predicate:));
    hookSamples();
    hookStore(store);
    // The system's types compare only the code, which a stand-in shares with its carrier.
    SEL equal = @selector(isEqual:);
    __block BOOL (*oldEqual)(id, SEL, id) = (BOOL (*)(id, SEL, id))swap(objects, equal, ^BOOL(id self, id other) {
        return isStandIn(other) ? self == other : oldEqual(self, equal, other);
    });
    // Last: from here on apps can get one.
    swap(meta, @selector(quantityTypeForIdentifier:), ^id(id self, NSString *identifier) {
        return gQuantityFor(self, @selector(quantityTypeForIdentifier:), identifier) ?: standIn(identifier, NO);
    });
    swap(meta, @selector(categoryTypeForIdentifier:), ^id(id self, NSString *identifier) {
        return gCategoryFor(self, @selector(categoryTypeForIdentifier:), identifier) ?: standIn(identifier, YES);
    });
    hookInitializer("HKQuantityType", NO);
    hookInitializer("HKCategoryType", YES);
}
