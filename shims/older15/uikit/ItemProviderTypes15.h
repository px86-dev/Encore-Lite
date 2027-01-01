#pragma once
#import <Foundation/Foundation.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSArray<UTType *> *providerTypes(NSArray<NSString *> *identifiers, UTType *filter) {
    NSMutableArray<UTType *> *types = [NSMutableArray arrayWithCapacity:identifiers.count];
    for (NSString *identifier in identifiers) {
        UTType *type = [UTType typeWithIdentifier:identifier];
        if (type && (!filter || [type conformsToType:filter])) [types addObject:type];
    }
    return [types copy];
}

static void installProviderTypes(void) {
    add("NSItemProvider", "registeredContentTypes", ^id(NSItemProvider *provider) {
        return providerTypes(provider.registeredTypeIdentifiers, nil);
    }, "@@:", NO);
    add("NSItemProvider", "registeredContentTypesConformingToContentType:", ^id(NSItemProvider *provider, UTType *filter) {
        return providerTypes(provider.registeredTypeIdentifiers, filter);
    }, "@@:@", NO);
    add("NSItemProvider", "registeredContentTypesForOpenInPlace", ^id(NSItemProvider *provider) {
        return providerTypes([provider registeredTypeIdentifiersWithFileOptions:NSItemProviderFileOptionOpenInPlace], nil);
    }, "@@:", NO);
}
