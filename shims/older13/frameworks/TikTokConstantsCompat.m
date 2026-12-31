// Misc iOS 14-15 C/ObjC constants and functions missing on iOS 13.1 (17A860).
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CGColorSpace.h>
#import <Foundation/Foundation.h>
#include <stdbool.h>

// CoreGraphics
__attribute__((visibility("default")))
bool CGColorSpaceUsesITUR_2100TF(CGColorSpaceRef space) {
    (void)space;
    return false;
}

__attribute__((visibility("default"))) const CFStringRef kCGColorSpaceDisplayP3_PQ = CFSTR("kCGColorSpaceDisplayP3_PQ");
__attribute__((visibility("default"))) const CFStringRef kCGColorSpaceITUR_2100_HLG = CFSTR("kCGColorSpaceITUR_2100_HLG");
__attribute__((visibility("default"))) const CFStringRef kCGColorSpaceITUR_2100_PQ = CFSTR("kCGColorSpaceITUR_2100_PQ");

// GameController
__attribute__((visibility("default"))) NSString *const GCKeyboardDidConnectNotification = @"GCKeyboardDidConnectNotification";
__attribute__((visibility("default"))) NSString *const GCKeyboardDidDisconnectNotification = @"GCKeyboardDidDisconnectNotification";
__attribute__((visibility("default"))) NSString *const GCMouseDidConnectNotification = @"GCMouseDidConnectNotification";
__attribute__((visibility("default"))) NSString *const GCMouseDidDisconnectNotification = @"GCMouseDidDisconnectNotification";

// ImageIO (WebP keys added in iOS 14)
__attribute__((visibility("default"))) const CFStringRef kCGImagePropertyWebPDictionary = CFSTR("{WebP}");
__attribute__((visibility("default"))) const CFStringRef kCGImagePropertyWebPDelayTime = CFSTR("DelayTime");
__attribute__((visibility("default"))) const CFStringRef kCGImagePropertyWebPLoopCount = CFSTR("LoopCount");
__attribute__((visibility("default"))) const CFStringRef kCGImagePropertyWebPUnclampedDelayTime = CFSTR("UnclampedDelayTime");

// CoreFoundation
__attribute__((visibility("default"))) NSURLResourceKey const NSURLContentTypeKey = @"NSURLContentTypeKey";

// CoreImage
__attribute__((visibility("default"))) const CFStringRef kCIImageToneMapHDRtoSDR = CFSTR("kCIImageToneMapHDRtoSDR");

// Foundation
__attribute__((visibility("default"))) NSString *const NSMultipleUnderlyingErrorsKey = @"NSMultipleUnderlyingErrorsKey";

// MapKit
__attribute__((visibility("default"))) NSString *const MKLaunchOptionsDirectionsModeCycling = @"MKLaunchOptionsDirectionsModeCycling";

// VideoToolbox
__attribute__((visibility("default"))) const CFStringRef kVTVideoEncoderSpecification_EnableLowLatencyRateControl = CFSTR("EnableLowLatencyRateControl");
