// Which engine paints the Liquid Glass an app asks for, and which iOS a patched app is told it runs on.
//
// The control app writes this file; encore-patch copies both values into each patched app's Info.plist, where EncoreGlass16.dylib
// (glass/GlassEngine.m) reads them. It travels as a file like every other request, so no sandbox has to be opened for it, and a patched app
// needs nothing but its own bundle to decide.
//
//   Engine   auto         the engine that is there: LiquidGlass first, then LiquidAss; none of them: the app keeps what Encore does itself
//            liquidglass  only LiquidGlass (com.nya.liquidglass): LGGlassView + LGGlassEffect
//            liquidass    only LiquidAss (LGLiveBackdropView)
//            off          no glass at all: an app on the iOS 26 path gets iOS 16's own blur back
//   Version  auto         the iOS the app says it needs, as before: 26-only apps are told iOS 16 so that they install and open
//            26.0         the app is told it runs on 26.0, so #available(iOS 26, *) and NSProcessInfo take the newer path
#pragma once
#import <Foundation/Foundation.h>
#include <errno.h>
#include <string.h>
#include <sys/stat.h>

static NSString *const kELGlassFolder = @"/private/var/tmp/encore-choices";        // kChoices in tweak/patcher/main.mm and in the app
static NSString *const kELGlassPath = @"/private/var/tmp/encore-choices/glass.plist";
static NSString *const kELGlassEngineKey = @"Engine";                              // auto, liquidglass, liquidass, off
static NSString *const kELGlassVersionKey = @"Version";                            // auto, or an iOS such as 26.0
static NSString *const kELGlassInfoEngine = @"EncoreGlassEngine";                  // in a patched app's Info.plist, read by EncoreGlass16
static NSString *const kELGlassInfoVersion = @"EncoreReportedVersion";

static inline NSDictionary *ELGlassChoice(void) {
    NSDictionary *choice = [NSDictionary dictionaryWithContentsOfFile:kELGlassPath];
    NSString *engine = [choice[kELGlassEngineKey] isKindOfClass:NSString.class] ? choice[kELGlassEngineKey] : @"auto";
    NSString *version = [choice[kELGlassVersionKey] isKindOfClass:NSString.class] ? choice[kELGlassVersionKey] : @"auto";
    return @{kELGlassEngineKey: engine.length ? engine : @"auto", kELGlassVersionKey: version.length ? version : @"auto"};
}
// Says why it could not be written, or nothing.
static inline NSString *ELGlassChoiceWrite(NSString *engine, NSString *version) {
    NSDictionary *choice = @{kELGlassEngineKey: engine.length ? engine : @"auto", kELGlassVersionKey: version.length ? version : @"auto"};
    NSError *error = nil;
    if (![NSFileManager.defaultManager createDirectoryAtPath:kELGlassFolder withIntermediateDirectories:YES attributes:nil error:&error])
        return error.localizedDescription;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:choice format:NSPropertyListXMLFormat_v1_0 options:0 error:&error];
    if (!data) return error.localizedDescription;
    // still part of a request, never half of one
    NSString *temporary = [kELGlassFolder stringByAppendingPathComponent:@".glass"];
    if (![data writeToFile:temporary atomically:NO]) return @"cannot write glass.plist";
    chmod(temporary.fileSystemRepresentation, 0666);
    if (rename(temporary.fileSystemRepresentation, kELGlassPath.fileSystemRepresentation)) return @(strerror(errno));
    chmod(kELGlassPath.fileSystemRepresentation, 0666);
    return nil;
}
