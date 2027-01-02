// A fetch whose predicate holds a block predicate cannot be translated to SQL, and NSSQLGenerator throws
// "Problem with subpredicate BLOCKPREDICATE(...)" (LINE 26.20.0, issue 431; the same on iOS 16.5 in issue 164).
// `NSPredicate(Predicate)` (NSInterop.swift, in both the iOS 15 and iOS 16 builds) is a block predicate, so an app
// that fetches with #Predicate over a SQLite store ends without catching anything. In-memory stores evaluate the
// predicate themselves and need none of this.
//
// For such a fetch the block leaves are taken out of the predicate, the store runs the rest (a result that is a
// superset of the answer, never a subset: see strippedPredicate), and the original predicate is then evaluated on
// each result here, on the context's own queue, so faults and pending changes behave as they do for any fetch.
// fetchLimit and fetchOffset are cleared for the store run and applied again after filtering; sort order is kept
// by the store. A count is the filtered fetch's count. Batch delete and update requests are left alone: running
// them on a superset predicate would delete or change rows the app never matched.
//
// Core Data is reached by name (objc_getClass and message sends), so no Core Data symbol is imported: the library
// still loads in a process that never loads Core Data, and installs nothing there.
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <stdatomic.h>
#include "../common/CrashNote.h"

typedef NSArray *(*EncoreFetchIMP)(id, SEL, id, NSError **);
typedef NSUInteger (*EncoreCountIMP)(id, SEL, id, NSError **);
typedef id (*EncoreStoreIMP)(id, SEL, id, id, NSError **);

static EncoreFetchIMP originalFetch;
static EncoreCountIMP originalCount;
static EncoreStoreIMP originalStoreExecute;

static Class encoreFetchRequestClass, encoreCompoundClass;
static Class blockPredicateClass;             // the class of a probe predicateWithBlock:, when it can be made
static SEL selPredicate, selSetPredicate, selCopy, selFetchLimit, selSetFetchLimit, selFetchOffset, selSetFetchOffset;
static SEL selResultType, selSetResultType, selDistinct, selSetDistinct, selPropertiesToFetch, selEntity;
static SEL selObjectWithID, selPropertiesByName, selExecuteFetch, selCountFetch, selStoreExecute, selConcurrencyType;

static _Thread_local int filtering;           // a block predicate that fetches while it is evaluated must not recur
static atomic_int blockNotes;

enum { EncoreResultObject = 0, EncoreResultID = 1, EncoreResultDictionary = 2, EncoreResultCount = 4 };   // NSFetchRequestResultType: an options mask, not a sequence

static void noteBlock(NSString *what) {
    if (atomic_fetch_add(&blockNotes, 1) < 5) encore_crash_note("blockpredicate %s", what.UTF8String ?: "?");
}

static id getID(id object, SEL selector) {
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

static void setID(id object, SEL selector, id value) {
    ((void (*)(id, SEL, id))objc_msgSend)(object, selector, value);
}

static NSUInteger getInteger(id object, SEL selector) {
    return ((NSUInteger (*)(id, SEL))objc_msgSend)(object, selector);
}

static void setInteger(id object, SEL selector, NSUInteger value) {
    ((void (*)(id, SEL, NSUInteger))objc_msgSend)(object, selector, value);
}

static BOOL isBlockPredicate(NSPredicate *predicate) {
    if (!predicate) return NO;
    Class cls = object_getClass(predicate);
    if (blockPredicateClass && (cls == blockPredicateClass || [predicate isKindOfClass:blockPredicateClass])) return YES;
    if ([NSStringFromClass(cls) isEqualToString:@"NSBlockPredicate"]) return YES;
    return !blockPredicateClass && [[predicate description] hasPrefix:@"BLOCKPREDICATE("];   // only when no probe could be made
}

static BOOL containsBlock(NSPredicate *predicate) {
    if (!predicate) return NO;
    if (isBlockPredicate(predicate)) return YES;
    if (encoreCompoundClass && [predicate isKindOfClass:encoreCompoundClass])
        for (NSPredicate *sub in getID(predicate, sel_registerName("subpredicates")))
            if (containsBlock(sub)) return YES;
    return NO;
}

// The predicate the store may run instead: every row it returns is a candidate, and filtering with the original
// predicate afterwards gives the exact answer. AND keeps the stripped children, OR needs every child stripped
// (one unconstrained child makes the whole OR unconstrained) and NOT of anything holding a block becomes
// unconstrained, because NOT(stripped) would be a subset and filtering it would miss rows.
static NSPredicate *strippedPredicate(NSPredicate *predicate) {
    if (!predicate || !containsBlock(predicate)) return predicate;
    if (isBlockPredicate(predicate)) return nil;
    if (encoreCompoundClass && [predicate isKindOfClass:encoreCompoundClass]) {
        NSCompoundPredicateType type = (NSCompoundPredicateType)((NSUInteger (*)(id, SEL))objc_msgSend)(predicate, sel_registerName("compoundPredicateType"));
        if (type == NSNotPredicateType) return nil;
        NSMutableArray<NSPredicate *> *kept = [NSMutableArray array];
        for (NSPredicate *sub in getID(predicate, sel_registerName("subpredicates"))) {
            NSPredicate *stripped = strippedPredicate(sub);
            if (!stripped) {
                if (type == NSOrPredicateType) return nil;
            } else [kept addObject:stripped];
        }
        if (!kept.count) return nil;
        if (kept.count == 1) return kept.firstObject;
        return type == NSOrPredicateType ? [NSCompoundPredicate orPredicateWithSubpredicates:kept]
                                         : [NSCompoundPredicate andPredicateWithSubpredicates:kept];
    }
    return predicate;
}

static BOOL passesPredicate(NSPredicate *predicate, id object) {
    BOOL passes = NO;
    @try { passes = [predicate evaluateWithObject:object]; } @catch (id exception) { noteBlock(@"evaluate threw"); }
    return passes;
}

// The dictionary rows of a dictionary fetch, made from the objects that passed: the block was written against the
// managed object, so a row cannot be evaluated. Values come from the request's fetched properties, or every
// property of the entity when it names none. A key that cannot be read is left out rather than ending the fetch.
static NSDictionary *dictionaryRow(id request, id object) {
    NSArray *keys = getID(request, selPropertiesToFetch);
    if (!keys.count) {
        id entity = getID(request, selEntity);
        keys = entity ? [getID(entity, selPropertiesByName) allKeys] : nil;
    }
    NSMutableDictionary *row = [NSMutableDictionary dictionary];
    for (id key in keys) {
        if (![key isKindOfClass:NSString.class]) { noteBlock(@"dictionary fetch names a property that is not a key"); continue; }
        @try { id value = [object valueForKey:key]; if (value) row[key] = value; } @catch (id exception) { noteBlock(@"dictionary property unreadable"); }
    }
    return row;
}

static void sliceResults(NSMutableArray *results, NSUInteger offset, NSUInteger limit) {
    if (offset) [results removeObjectsInRange:NSMakeRange(0, MIN(offset, results.count))];
    if (limit && limit < results.count) [results removeObjectsInRange:NSMakeRange(limit, results.count - limit)];
}

// Runs the fetch without the block leaves and filters with the original predicate. copyFailed is set only when the
// request could not be copied, the one case the caller answers with the original call; a nil result otherwise is
// the store's own failure, already reported through error.
static NSArray *filteredFetch(id context, id request, NSUInteger resultType, BOOL applyLimitOffset, NSError **error, BOOL *copyFailed) {
    NSPredicate *predicate = getID(request, selPredicate);
    id copy = getID(request, selCopy);
    if (!copy) { *copyFailed = YES; return nil; }
    BOOL distinct = ((BOOL (*)(id, SEL))objc_msgSend)(request, selDistinct);
    @try {
        setID(copy, selSetPredicate, strippedPredicate(predicate));
        setInteger(copy, selSetFetchLimit, 0);
        setInteger(copy, selSetFetchOffset, 0);
        if (distinct) ((void (*)(id, SEL, BOOL))objc_msgSend)(copy, selSetDistinct, NO);       // distinct before filtering could drop the passing row
        if (resultType == EncoreResultDictionary) setInteger(copy, selSetResultType, EncoreResultObject);
    } @catch (id exception) { noteBlock(@"fetch request copy could not be configured"); *copyFailed = YES; return nil; }

    filtering++;
    NSArray *raw = originalFetch(context, selExecuteFetch, copy, error);
    filtering--;
    if (!raw) return nil;

    NSMutableArray *matched = [NSMutableArray arrayWithCapacity:raw.count];
    filtering++;
    for (id item in raw) {
        id object = item;
        if (resultType == EncoreResultID) {
            object = ((id (*)(id, SEL, id))objc_msgSend)(context, selObjectWithID, item);
            if (!object) continue;
        }
        if (passesPredicate(predicate, object)) [matched addObject:item];
    }
    filtering--;

    NSArray *results = matched;
    if (resultType == EncoreResultDictionary) {
        NSMutableArray *rows = [NSMutableArray arrayWithCapacity:matched.count];
        for (id object in matched) {
            NSDictionary *row = dictionaryRow(request, object);
            if (!distinct || ![rows containsObject:row]) [rows addObject:row];
        }
        results = rows;
    }
    noteBlock([NSString stringWithFormat:@"fetch filtered %lu of %lu rows in memory", (unsigned long)results.count, (unsigned long)raw.count]);
    if (applyLimitOffset) {
        NSMutableArray *sliced = [results mutableCopy];
        sliceResults(sliced, getInteger(request, selFetchOffset), getInteger(request, selFetchLimit));
        results = sliced;
    }
    return results;
}

// A copy with only the predicate stripped, for the reentrant and coordinator-without-context cases: a superset
// answer, never a crash. Changing nothing else keeps the shape of the result the caller asked for.
static id strippedCopy(id request) {
    id copy = getID(request, selCopy);
    if (copy) setID(copy, selSetPredicate, strippedPredicate(getID(request, selPredicate)));
    return copy ?: request;
}

static BOOL blockedFetch(id request) {
    return encoreFetchRequestClass && [request isKindOfClass:encoreFetchRequestClass] &&
           containsBlock(getID(request, selPredicate));
}

static NSArray *hookFetch(id self, SEL _cmd, id request, NSError **error) {
    if (!blockedFetch(request)) return originalFetch(self, _cmd, request, error);
    if (filtering) { noteBlock(@"fetch inside a block predicate evaluation ran unfiltered"); return originalFetch(self, _cmd, strippedCopy(request), error); }
    NSUInteger resultType = (NSUInteger)getInteger(request, selResultType);
    BOOL copyFailed = NO;
    NSArray *filtered = filteredFetch(self, request, resultType == EncoreResultCount ? EncoreResultObject : resultType,
                                      resultType != EncoreResultCount, error, &copyFailed);
    if (copyFailed) return originalFetch(self, _cmd, request, error);
    if (!filtered) return nil;
    // A count asked through executeRequest: comes back as a number; nothing reaches this from executeFetchRequest:.
    if (resultType == EncoreResultCount) return @[@(filtered.count)];
    return filtered;
}

static NSUInteger hookCount(id self, SEL _cmd, id request, NSError **error) {
    if (!blockedFetch(request)) return originalCount(self, _cmd, request, error);
    if (filtering) { noteBlock(@"count inside a block predicate evaluation ran unfiltered"); return originalCount(self, _cmd, strippedCopy(request), error); }
    BOOL copyFailed = NO;
    NSArray *filtered = filteredFetch(self, request, EncoreResultObject, NO, error, &copyFailed);
    if (copyFailed) return originalCount(self, _cmd, request, error);
    return filtered ? filtered.count : (NSUInteger)NSNotFound;   // a failed count is NSNotFound, as the original answers
}

// A fetch sent to the coordinator directly, with its context, is the context's fetch: answering through the
// context keeps one queue and one pending-changes merge. That is only safe where the caller already is on the
// context's queue, which is known only for a main-queue context on the main thread; anywhere else, and without
// a context, there is nothing safe to evaluate the block on, so the stripped copy runs and the answer is a
// superset. Batch requests are not fetch requests and pass through untouched either way.
static id hookStoreExecute(id self, SEL _cmd, id request, id context, NSError **error) {
    if (!blockedFetch(request)) return originalStoreExecute(self, _cmd, request, context, error);
    if (filtering) return originalStoreExecute(self, _cmd, strippedCopy(request), context, error);
    NSUInteger concurrency = context ? ((NSUInteger (*)(id, SEL))objc_msgSend)(context, selConcurrencyType) : 0;
    if (context && concurrency == 2 && NSThread.isMainThread) {         // NSMainQueueConcurrencyType, on its queue
        NSUInteger resultType = (NSUInteger)getInteger(request, selResultType);
        if (resultType == EncoreResultCount) {
            NSError *countError = nil;
            NSUInteger count = ((NSUInteger (*)(id, SEL, id, NSError **))objc_msgSend)(context, selCountFetch, request, &countError);
            if (error && countError) *error = countError;
            return @(count);
        }
        return hookFetch(context, selExecuteFetch, request, error);
    }
    noteBlock(@"fetch through the coordinator away from its context ran unfiltered");
    return originalStoreExecute(self, _cmd, strippedCopy(request), context, error);
}

__attribute__((constructor))
static void installBlockPredicateFetch(void) {
    static BOOL installed;
    if (installed) return;
    installed = YES;                    // Core Data loaded after this library would leave the fetches as they were

    encoreFetchRequestClass = objc_getClass("NSFetchRequest");
    encoreCompoundClass = objc_getClass("NSCompoundPredicate");
    Class contextClass = objc_getClass("NSManagedObjectContext");
    Class coordinatorClass = objc_getClass("NSPersistentStoreCoordinator");
    if (!encoreFetchRequestClass || !contextClass) return;

    selPredicate = sel_registerName("predicate");
    selSetPredicate = sel_registerName("setPredicate:");
    selCopy = sel_registerName("copy");
    selFetchLimit = sel_registerName("fetchLimit");
    selSetFetchLimit = sel_registerName("setFetchLimit:");
    selFetchOffset = sel_registerName("fetchOffset");
    selSetFetchOffset = sel_registerName("setFetchOffset:");
    selResultType = sel_registerName("resultType");
    selSetResultType = sel_registerName("setResultType:");
    selDistinct = sel_registerName("returnsDistinctResults");
    selSetDistinct = sel_registerName("setReturnsDistinctResults:");
    selPropertiesToFetch = sel_registerName("propertiesToFetch");
    selEntity = sel_registerName("entity");
    selObjectWithID = sel_registerName("objectWithID:");
    selPropertiesByName = sel_registerName("propertiesByName");
    selExecuteFetch = sel_registerName("executeFetchRequest:error:");
    selCountFetch = sel_registerName("countForFetchRequest:error:");
    selStoreExecute = sel_registerName("executeRequest:withContext:error:");
    selConcurrencyType = sel_registerName("concurrencyType");

    id probe = ((id (*)(id, SEL, id))objc_msgSend)(NSPredicate.class, sel_registerName("predicateWithBlock:"),
                                                  ^BOOL(id object, NSDictionary *bindings) { (void)object; (void)bindings; return YES; });
    if (probe) blockPredicateClass = object_getClass(probe);

    Method fetch = class_getInstanceMethod(contextClass, selExecuteFetch);
    Method count = class_getInstanceMethod(contextClass, selCountFetch);
    if (fetch && count) {
        originalFetch = (EncoreFetchIMP)method_getImplementation(fetch);
        originalCount = (EncoreCountIMP)method_getImplementation(count);
        class_replaceMethod(contextClass, selExecuteFetch, (IMP)hookFetch, method_getTypeEncoding(fetch));
        class_replaceMethod(contextClass, selCountFetch, (IMP)hookCount, method_getTypeEncoding(count));
    }
    if (coordinatorClass) {
        Method store = class_getInstanceMethod(coordinatorClass, selStoreExecute);
        if (store) {
            originalStoreExecute = (EncoreStoreIMP)method_getImplementation(store);
            class_replaceMethod(coordinatorClass, selStoreExecute, (IMP)hookStoreExecute, method_getTypeEncoding(store));
        }
    }
}
