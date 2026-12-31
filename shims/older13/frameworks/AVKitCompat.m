// iOS 15 AVKit classes for iOS 13.1.
#import <Foundation/Foundation.h>
#import <UIKit/UIViewController.h>

#define ENCORE_RUNTIME_CLASS(name) __attribute__((objc_runtime_name(#name), visibility("default")))

ENCORE_RUNTIME_CLASS(AVPictureInPictureControllerContentSource)
@interface EncorePiPContentSource : NSObject
@property (nonatomic, strong, readonly, nullable) id playerLayer;
@property (nonatomic, strong, readonly, nullable) id sampleBufferDisplayLayer;
@property (nonatomic, strong, readonly, nullable) id activeVideoCallSourceView;
@property (nonatomic, strong, readonly, nullable) id activeVideoCallContentViewController;
- (instancetype)initWithPlayerLayer:(nullable id)playerLayer;
- (instancetype)initWithSampleBufferDisplayLayer:(nullable id)layer playbackDelegate:(nullable id)delegate;
- (instancetype)initWithActiveVideoCallSourceView:(nullable id)sourceView
                            contentViewController:(nullable id)contentViewController;
@end
@implementation EncorePiPContentSource
- (instancetype)initWithPlayerLayer:(id)playerLayer {
    if ((self = [super init])) { _playerLayer = playerLayer; }
    return self;
}
- (instancetype)initWithSampleBufferDisplayLayer:(id)layer playbackDelegate:(id)delegate {
    (void)delegate;
    if ((self = [super init])) { _sampleBufferDisplayLayer = layer; }
    return self;
}
- (instancetype)initWithActiveVideoCallSourceView:(id)sourceView contentViewController:(id)contentViewController {
    if ((self = [super init])) {
        _activeVideoCallSourceView = sourceView;
        _activeVideoCallContentViewController = contentViewController;
    }
    return self;
}
@end

ENCORE_RUNTIME_CLASS(AVPictureInPictureVideoCallViewController)
@interface EncorePiPVideoCallViewController : UIViewController
@end
@implementation EncorePiPVideoCallViewController
@end
