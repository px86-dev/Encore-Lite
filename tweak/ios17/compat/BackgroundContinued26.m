// BackgroundTasks added BGContinuedProcessingTaskRequest and BGContinuedProcessingTask in iOS 26.
// Pure Writer (com.drakeet.writer 1.0.34, minimum iOS 26) imports both classes. The patcher would
// make them weak imports; the project's MissingClasses/MissingData placeholders would then bind a
// zero-answer NSObject, whose request initializer returns nil and whose class makes an
// NSClassFromString check say the feature exists.
//
// This exports the real class names as subclasses of the iOS 13 API that does exist: the request
// is a BGProcessingTaskRequest and the task is a BGProcessingTask adopting NSProgressReporting.
// Constructing a request works and preserves the properties the app sets. Submitting it is still
// left to the system scheduler.
//
// What Pure Writer 1.0.34 (iOS 27.3 SDK, minimum iOS 26) actually does with them, from its binary:
//   * There is no `#available` check here. The whole binary has one __availability_version_check
//     call, and it is not in the cloud-sync code. There is also no NSClassFromString on either
//     class; all 31 of its NSClassFromString calls are elsewhere.
//   * The only xrefs to these two class objects are in CloudSyncContinuedProcessing: one function
//     allocates BGContinuedProcessingTaskRequest(identifier:title:subtitle:) and sets strategy
//     before submitTaskRequest:error:; another dynamically casts a launched BGTask to
//     BGContinuedProcessingTask and, on failure, calls setTaskCompletedWithSuccess:NO.
//   * The submission function is called only after registerForTaskWithIdentifier:usingQueue:
//     launchHandler: returns YES. Pure Writer registers an identifier built from
//     "com.drakeet.writer.cloud-sync.continued." (its Info.plist lists only the iOS 26 wildcard
//     form "com.drakeet.writer.cloud-sync.continued.*"). iOS 17 does not parse that wildcard, so
//     registration is expected to fail and the code takes its failure branch without submitting.
//   * If registration does succeed, the submission error is checked and handled; if iOS 17 were
//     to deliver a plain BGProcessingTask instead, the cast fails and the handler completes it
//     unsuccessfully rather than crashing.
// The system cannot deliver a BGContinuedProcessingTask here; its methods exist for type identity
// and bookkeeping, not to emulate the iOS 26 live-activity flow.
//
// The declarations are local because the iOS 26 SDK already declares these classes. The runtime
// superclasses are the system's BackgroundTasks classes, which iOS 17 does have.
#import <Foundation/Foundation.h>

@interface BGTaskRequest : NSObject <NSCopying>
@property (readonly, copy) NSString *identifier;
@property (copy, nullable) NSDate *earliestBeginDate;
@end

@interface BGProcessingTaskRequest : BGTaskRequest
- (instancetype)initWithIdentifier:(NSString *)identifier;
@property BOOL requiresNetworkConnectivity;
@property BOOL requiresExternalPower;
@end

@interface BGTask : NSObject
@property (readonly, copy) NSString *identifier;
@property (nullable, copy) void (^expirationHandler)(void);
- (void)setTaskCompletedWithSuccess:(BOOL)success;
@end

@interface BGProcessingTask : BGTask
@end

typedef NS_ENUM(NSInteger, BGContinuedProcessingTaskRequestSubmissionStrategy) {
    BGContinuedProcessingTaskRequestSubmissionStrategyFail = 0,
    BGContinuedProcessingTaskRequestSubmissionStrategyQueue = 1
};
typedef NS_OPTIONS(NSInteger, BGContinuedProcessingTaskRequestResources) {
    BGContinuedProcessingTaskRequestResourcesDefault = 0,
    BGContinuedProcessingTaskRequestResourcesGPU = (1 << 0)
};

@interface BGContinuedProcessingTaskRequest : BGProcessingTaskRequest
@property (copy, nonnull) NSString *title;
@property (copy, nonnull) NSString *subtitle;
@property (nonatomic) BGContinuedProcessingTaskRequestSubmissionStrategy strategy;
@property (nonatomic) BGContinuedProcessingTaskRequestResources requiredResources;
- (instancetype)initWithIdentifier:(NSString *)identifier title:(NSString *)title subtitle:(NSString *)subtitle;
@end

@implementation BGContinuedProcessingTaskRequest {
    NSString *_title;
    NSString *_subtitle;
}
- (instancetype)initWithIdentifier:(NSString *)identifier title:(NSString *)title subtitle:(NSString *)subtitle {
    if ((self = [super initWithIdentifier:identifier])) {
        _title = [title copy] ?: @"";
        _subtitle = [subtitle copy] ?: @"";
        _strategy = BGContinuedProcessingTaskRequestSubmissionStrategyQueue;
        _requiredResources = BGContinuedProcessingTaskRequestResourcesDefault;
    }
    return self;
}
- (instancetype)initWithIdentifier:(NSString *)identifier {
    return [self initWithIdentifier:identifier title:@"" subtitle:@""];
}
- (NSString *)title { return _title; }
- (void)setTitle:(NSString *)title { _title = [title copy] ?: @""; }
- (NSString *)subtitle { return _subtitle; }
- (void)setSubtitle:(NSString *)subtitle { _subtitle = [subtitle copy] ?: @""; }
- (id)copyWithZone:(NSZone *)zone {
    BGContinuedProcessingTaskRequest *copy = [[[self class] allocWithZone:zone] initWithIdentifier:self.identifier title:self.title subtitle:self.subtitle];
    copy.earliestBeginDate = self.earliestBeginDate;
    copy.strategy = self.strategy;
    copy.requiredResources = self.requiredResources;
    return copy;
}
@end

@interface BGContinuedProcessingTask : BGProcessingTask <NSProgressReporting>
@property (copy, readonly) NSString *title;
@property (copy, readonly) NSString *subtitle;
@property (strong, readonly) NSProgress *progress;
- (void)updateTitle:(NSString *)title subtitle:(NSString *)subtitle;
@end

@implementation BGContinuedProcessingTask {
    NSString *_title;
    NSString *_subtitle;
    NSProgress *_progress;
}
- (NSString *)title { return _title ?: @""; }
- (NSString *)subtitle { return _subtitle ?: @""; }
- (NSProgress *)progress {
    if (!_progress) _progress = [NSProgress progressWithTotalUnitCount:1];
    return _progress;
}
- (void)updateTitle:(NSString *)title subtitle:(NSString *)subtitle {
    _title = [title copy] ?: @"";
    _subtitle = [subtitle copy] ?: @"";
}
@end
