// iOS 14 MetricKit diagnostic classes for the isolated iOS 13.1 build.
// Clients only import the class symbols; standalone NSObject classes satisfy that boundary.
#import <Foundation/Foundation.h>

@interface MXCPUExceptionDiagnostic : NSObject
@end

@interface MXCrashDiagnostic : NSObject
@end

@interface MXDiagnosticPayload : NSObject
@end

@interface MXDiskWriteExceptionDiagnostic : NSObject
@end

@interface MXHangDiagnostic : NSObject
@end

@implementation MXCPUExceptionDiagnostic
@end

@implementation MXCrashDiagnostic
@end

@implementation MXDiagnosticPayload
@end

@implementation MXDiskWriteExceptionDiagnostic
@end

@implementation MXHangDiagnostic
@end
