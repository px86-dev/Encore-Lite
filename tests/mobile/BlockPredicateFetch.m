// A Core Data fetch whose predicate holds a block predicate runs without the block leaves, and the original
// predicate is evaluated on the results here (shims/mobile/BlockPredicateFetch.m). Without it the first fetch
// throws "Problem with subpredicate BLOCKPREDICATE" on a SQLite store.
//   clang -fobjc-arc tests/mobile/BlockPredicateFetch.m shims/runtime/CrashNote.c -framework Foundation -framework CoreData -o /tmp/block-predicate-fetch && /tmp/block-predicate-fetch
#import "../../shims/mobile/BlockPredicateFetch.m"
#import <CoreData/CoreData.h>

static NSManagedObjectContext *storeWithRows(void) {
    NSEntityDescription *entity = [NSEntityDescription new];
    entity.name = @"Item";
    entity.managedObjectClassName = @"NSManagedObject";
    NSAttributeDescription *title = [NSAttributeDescription new];
    title.name = @"title"; title.attributeType = NSStringAttributeType;
    NSAttributeDescription *number = [NSAttributeDescription new];
    number.name = @"number"; number.attributeType = NSInteger32AttributeType;
    entity.properties = @[title, number];
    NSManagedObjectModel *model = [NSManagedObjectModel new];
    model.entities = @[entity];

    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"blockpredicate-" stringByAppendingString:NSUUID.UUID.UUIDString]];
    NSPersistentStoreCoordinator *coordinator = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    [coordinator addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:[NSURL fileURLWithPath:path] options:nil error:NULL];
    NSManagedObjectContext *context = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
    context.persistentStoreCoordinator = coordinator;
    NSArray<NSString *> *titles = @[@"a", @"b", @"c", @"d", @"e"];
    for (NSUInteger i = 0; i < titles.count; i++) {
        NSManagedObject *row = [NSEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:context];
        [row setValue:titles[i] forKey:@"title"];
        [row setValue:@(i + 1) forKey:@"number"];
    }
    [context save:NULL];
    return context;
}

static NSPredicate *numberBlock(int above) {
    return [NSPredicate predicateWithBlock:^BOOL(id object, NSDictionary *bindings) {
        (void)bindings;
        return [[object valueForKey:@"number"] integerValue] > above;
    }];
}

static NSArray<NSString *> *titlesOf(NSManagedObjectContext *context, NSPredicate *predicate) {
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Item"];
    request.predicate = predicate;
    request.sortDescriptors = @[[NSSortDescriptor sortDescriptorWithKey:@"number" ascending:YES]];
    return [[context executeFetchRequest:request error:NULL] valueForKey:@"title"];
}

int main(void) {
    @autoreleasepool {
        NSManagedObjectContext *context = storeWithRows();
        int failed = 0;
#define CHECK(what, ...) do { BOOL yes = (__VA_ARGS__); failed += !yes; printf("%s %s\n", yes ? "ok  " : "FAIL", what); } while (0)
        CHECK("block only", [titlesOf(context, numberBlock(2)) isEqual:@[@"c", @"d", @"e"]]);
        CHECK("and with a comparison", [titlesOf(context, [NSCompoundPredicate andPredicateWithSubpredicates:
            @[numberBlock(2), [NSPredicate predicateWithFormat:@"title != %@", @"d"]]]) isEqual:@[@"c", @"e"]]);
        CHECK("or with a comparison", [titlesOf(context, [NSCompoundPredicate orPredicateWithSubpredicates:
            @[numberBlock(4), [NSPredicate predicateWithFormat:@"title == %@", @"a"]]]) isEqual:@[@"a", @"e"]]);
        CHECK("not a block", [titlesOf(context, [NSCompoundPredicate notPredicateWithSubpredicate:numberBlock(2)]) isEqual:@[@"a", @"b"]]);

        NSFetchRequest *counted = [NSFetchRequest fetchRequestWithEntityName:@"Item"];
        counted.predicate = numberBlock(2);
        CHECK("count is the filtered count", [context countForFetchRequest:counted error:NULL] == 3);

        NSFetchRequest *limited = [NSFetchRequest fetchRequestWithEntityName:@"Item"];
        limited.predicate = numberBlock(0);
        limited.sortDescriptors = @[[NSSortDescriptor sortDescriptorWithKey:@"number" ascending:YES]];
        limited.fetchOffset = 1; limited.fetchLimit = 2;
        NSArray *limitedTitles = [[context executeFetchRequest:limited error:NULL] valueForKey:@"title"];
        CHECK("limit and offset after filtering", [limitedTitles isEqual:@[@"b", @"c"]]);

        NSFetchRequest *rows = [NSFetchRequest fetchRequestWithEntityName:@"Item"];
        rows.predicate = numberBlock(3);
        rows.resultType = NSDictionaryResultType;
        rows.propertiesToFetch = @[@"title"];
        rows.sortDescriptors = @[[NSSortDescriptor sortDescriptorWithKey:@"number" ascending:YES]];
        NSArray *rowTitles = [[context executeFetchRequest:rows error:NULL] valueForKey:@"title"];
        CHECK("dictionary rows of the passing objects", [rowTitles isEqual:@[@"d", @"e"]]);

        NSFetchRequest *ids = [NSFetchRequest fetchRequestWithEntityName:@"Item"];
        ids.predicate = numberBlock(3);
        ids.resultType = NSManagedObjectIDResultType;
        CHECK("ids of the passing objects", [context executeFetchRequest:ids error:NULL].count == 2);
        CHECK("a plain fetch is unchanged", [titlesOf(context, [NSPredicate predicateWithFormat:@"title == %@", @"c"]) isEqual:@[@"c"]]);
        return failed != 0;
    }
}
