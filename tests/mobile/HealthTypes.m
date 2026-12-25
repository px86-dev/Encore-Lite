// Runs on the phone with EncoreApps16 loaded (scripts/test_health_types.sh). Without it the first new type ends the program.
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <dlfcn.h>

#define CLS(name) objc_getClass(#name)
static int failures;
#define CHECK(what, ...) do { BOOL ok_ = (__VA_ARGS__); if (!ok_) failures++; printf("%s %s\n", ok_ ? "ok  " : "FAIL", what); } while (0)
static id one(id target, const char *selector, id argument) { return ((id (*)(id, SEL, id))objc_msgSend)(target, sel_registerName(selector), argument); }
// An initializer takes over what it is sent to, which ARC does not know of a call like this.
static id make(Class cls, NSString *name) {
    void *raw = (void *)CFBridgingRetain([cls alloc]);
    return (__bridge_transfer id)((void *(*)(void *, SEL, id))objc_msgSend)(raw, sel_registerName("initWithIdentifier:"), name);
}
static id quantity(NSString *name) { return make(CLS(HKQuantityType), name); }
#define NEW(cls, ...) (__bridge_transfer id)((void *(*)(void *, SEL, __VA_ARGS__))objc_msgSend)((void *)CFBridgingRetain([CLS(cls) alloc])

static NSSet *gShare, *gRead; static id gSaved; static int gAsked;

int main(int argc, char **argv) {
    @autoreleasepool {
        setbuf(stdout, NULL);
        dlopen("/System/Library/Frameworks/HealthKit.framework/HealthKit", RTLD_NOW);
        // Stand in for the store's own methods before the library hooks them: nothing here talks to the health service.
        Class store = CLS(HKHealthStore);
        class_replaceMethod(store, sel_registerName("requestAuthorizationToShareTypes:readTypes:completion:"), imp_implementationWithBlock(^(id s, NSSet *a, NSSet *b, id c) { gShare = a; gRead = b; gAsked++; }), "v@:@@@?");
        class_replaceMethod(store, sel_registerName("saveObjects:withCompletion:"), imp_implementationWithBlock(^(id s, NSArray *a, id c) { gSaved = a; }), "v@:@@?");
        class_replaceMethod(store, sel_registerName("saveObject:withCompletion:"), imp_implementationWithBlock(^(id s, id a, id c) { gSaved = a; }), "v@:@@?");
        if (argc > 1 && !dlopen(argv[1], RTLD_NOW)) { printf("FAIL %s\n", dlerror()); return 1; }

        NSString *daylight = @"HKQuantityTypeIdentifierTimeInDaylight", *effort = @"HKQuantityTypeIdentifierPhysicalEffort";
        id steps = one(CLS(HKObjectType), "quantityTypeForIdentifier:", @"HKQuantityTypeIdentifierStepCount");
        CHECK("a type iOS 16 has is the system's", steps && object_getClass(steps) == CLS(HKQuantityType) && [[steps valueForKey:@"identifier"] isEqual:@"HKQuantityTypeIdentifierStepCount"]);
        CHECK("and made by name too", [quantity(@"HKQuantityTypeIdentifierHeartRate") isEqual:one(CLS(HKObjectType), "quantityTypeForIdentifier:", @"HKQuantityTypeIdentifierHeartRate")]);
        id a = quantity(daylight), b = quantity(effort);
        CHECK("a new type has its name", [[a valueForKey:@"identifier"] isEqual:daylight] && [a isKindOfClass:CLS(HKQuantityType)] && [a isKindOfClass:CLS(HKSampleType)]);
        CHECK("there is one of each", a == quantity(daylight) && a == one(CLS(HKObjectType), "quantityTypeForIdentifier:", daylight) && a != b);
        CHECK("it is not the carrier", ![a isEqual:steps] && ![steps isEqual:a] && [a hash] != [steps hash]);
        NSSet *all = [NSSet setWithObjects:a, b, steps, nil];
        CHECK("sets keep them apart", all.count == 3 && [all containsObject:a] && [all containsObject:steps]);
        id minutes = one(CLS(HKUnit), "unitFromString:", @"hr"), meters = one(CLS(HKUnit), "unitFromString:", @"m"), count = one(CLS(HKUnit), "unitFromString:", @"count");
        BOOL (*fits)(id, SEL, id) = (BOOL (*)(id, SEL, id))objc_msgSend; SEL fit = sel_registerName("isCompatibleWithUnit:");
        CHECK("its units", fits(a, fit, minutes) && !fits(a, fit, meters) && !fits(a, fit, count) && fits(steps, fit, count));
        const char *names[] = {"SleepApneaEvent", "BleedingAfterPregnancy", "BleedingDuringPregnancy"};
        for (int i = 0; i < 3; i++) {
            NSString *name = [@"HKCategoryTypeIdentifier" stringByAppendingString:@(names[i])];
            id type = make(CLS(HKCategoryType), name);
            CHECK(names[i], [[type valueForKey:@"identifier"] isEqual:name] && type == one(CLS(HKObjectType), "categoryTypeForIdentifier:", name));
        }
        BOOL threw = NO; @try { quantity(@"HKQuantityTypeIdentifierNoSuchThing"); } @catch (NSException *e) { threw = YES; }
        CHECK("a wrong name is still an error", threw);

        // Queries: of the carrier, with a condition of ours, and never what the app asked with.
        NSPredicate *asked = ((id (*)(id, SEL, id, id, NSUInteger))objc_msgSend)(CLS(HKQuery), sel_registerName("predicateForSamplesWithStartDate:endDate:options:"), [NSDate dateWithTimeIntervalSinceNow:-9e6], NSDate.date, 0);
        id (^sample)(id) = ^id(id type) { return NEW(HKSampleQuery, id, id, NSUInteger, id, id), sel_registerName("initWithSampleType:predicate:limit:sortDescriptors:resultsHandler:"), type, asked, 0, nil, ^(id q, id r, id e) {}); };
        id q = sample(a), real = sample(steps);
        CHECK("a query for a new type cannot match", [[[q valueForKey:@"predicate"] description] containsString:@"UUID"] && ![[q valueForKey:@"predicate"] isEqual:asked]);
        CHECK("nothing of ours leaves the app", object_getClass([q valueForKey:@"objectType"]) == CLS(HKQuantityType));
        CHECK("other queries are as before", [[real valueForKey:@"predicate"] isEqual:asked] && [[real valueForKey:@"objectType"] isEqual:steps]);
        for (int k = 0; k < 2; k++) {
            id type = k ? b : a; NSUInteger options = k ? 2 /* average */ : 16 /* sum */; id made = nil;
            @try { made = NEW(HKStatisticsQuery, id, id, NSUInteger, id), sel_registerName("initWithQuantityType:quantitySamplePredicate:options:completionHandler:"), type, asked, options, ^(id x, id r, id e) {}); } @catch (NSException *e) { printf("     %s\n", e.reason.UTF8String); }
            CHECK(k ? "an average of a new type" : "a sum of a new type", made && [[[made valueForKey:@"predicate"] description] containsString:@"UUID"]);
            @try { made = NEW(HKStatisticsCollectionQuery, id, id, NSUInteger, id, id), sel_registerName("initWithQuantityType:quantitySamplePredicate:options:anchorDate:intervalComponents:"), type, asked, options, NSDate.date, ({ NSDateComponents *c = [NSDateComponents new]; c.day = 1; c; })); } @catch (NSException *e) { made = nil; printf("     %s\n", e.reason.UTF8String); }
            CHECK("  and by day", made && [[[made valueForKey:@"predicate"] description] containsString:@"UUID"]);
        }
        id descriptor = NEW(HKQueryDescriptor, id, id), sel_registerName("initWithSampleType:predicate:"), a, asked);
        CHECK("a query descriptor too", [[[descriptor valueForKey:@"predicate"] description] containsString:@"UUID"] && object_getClass([descriptor valueForKey:@"sampleType"]) == CLS(HKQuantityType));

        id s = [store new]; SEL ask = sel_registerName("requestAuthorizationToShareTypes:readTypes:completion:");
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(s, ask, [NSSet setWithObject:a], all, ^(BOOL y, NSError *e) {});
        CHECK("access is asked for the others only", gAsked == 1 && gShare.count == 0 && [gRead isEqual:[NSSet setWithObject:steps]]);
        dispatch_semaphore_t done = dispatch_semaphore_create(0); __block BOOL granted = NO;
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(s, ask, nil, [NSSet setWithObjects:a, b, nil], ^(BOOL y, NSError *e) { granted = y && !e; dispatch_semaphore_signal(done); });
        CHECK("and not at all if none is left", !dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) && granted && gAsked == 1);
        CHECK("writing it is denied", ((NSInteger (*)(id, SEL, id))objc_msgSend)(s, sel_registerName("authorizationStatusForType:"), a) == 1);

        id (^recorded)(id, NSString *) = ^id(id type, NSString *unit) {
            id amount = ((id (*)(id, SEL, id, double))objc_msgSend)(CLS(HKQuantity), sel_registerName("quantityWithUnit:doubleValue:"), one(CLS(HKUnit), "unitFromString:", unit), 5);
            return ((id (*)(id, SEL, id, id, id, id))objc_msgSend)(CLS(HKQuantitySample), sel_registerName("quantitySampleWithType:quantity:startDate:endDate:"), type, amount, [NSDate dateWithTimeIntervalSinceNow:-60], NSDate.date);
        };
        id wrong = nil, right = nil;
        @try { right = recorded(steps, @"count"); wrong = recorded(a, @"min"); } @catch (NSException *e) { printf("     %s\n", e.reason.UTF8String); }
        CHECK("samples can be made", right && wrong);
        SEL save = sel_registerName("saveObjects:withCompletion:");
        if (wrong) {
            ((void (*)(id, SEL, id, id))objc_msgSend)(s, save, @[right, wrong], ^(BOOL y, NSError *e) {});
            CHECK("only the real one is saved", [gSaved isEqual:@[right]]);
            gSaved = nil; ((void (*)(id, SEL, id, id))objc_msgSend)(s, sel_registerName("saveObject:withCompletion:"), wrong, ^(BOOL y, NSError *e) {});
            CHECK("the other one never", gSaved == nil);
        }
        printf("%d failures\n", failures);
    }
    return failures ? 1 : 0;
}
