#pragma once
#import <Foundation/Foundation.h>
#import <CoreHaptics/CHHapticPattern.h>
#import <objc/runtime.h>

// iOS 16 added the file initializer. An AHAP file is the JSON form of the dictionary iOS 15 already reads.
// Like an Objective-C initializer, this IMP consumes the receiver even if reading the file fails.
__attribute__((ns_returns_retained))
static id initHapticPatternFromURL(__attribute__((ns_consumed)) CHHapticPattern *pattern, SEL _cmd,
                                  NSURL *url, NSError **error) {
    if (!url.isFileURL) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnsupportedSchemeError userInfo:nil];
        return nil;
    }
    NSData *data = [NSData dataWithContentsOfURL:url options:0 error:error];
    if (!data) return nil;
    id dictionary = [NSJSONSerialization JSONObjectWithData:data options:0 error:error];
    if (!dictionary) return nil;
    if (![dictionary isKindOfClass:NSDictionary.class]) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError userInfo:nil];
        return nil;
    }
    return [pattern initWithDictionary:dictionary error:error];
}

static void installHapticPatternURL(Class patternClass) {
    SEL fromURL = @selector(initWithContentsOfURL:error:);
    if (!patternClass || class_getInstanceMethod(patternClass, fromURL)) return;
    Method fromDictionary = class_getInstanceMethod(patternClass, @selector(initWithDictionary:error:));
    if (fromDictionary)
        class_addMethod(patternClass, fromURL, (IMP)initHapticPatternFromURL, method_getTypeEncoding(fromDictionary));
}
