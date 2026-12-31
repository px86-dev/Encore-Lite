// iOS 14 CoreMedia API for the isolated iOS 13.1 build.
// Do not import CoreMedia headers: the newer SDK declares this function static inline.
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>

typedef struct OpaqueCMClock *CMClockRef;
typedef struct OpaqueCMTimebase *CMTimebaseRef;
typedef OSStatus (*EncoreCMTimebaseCreateWithMasterClock)(
    CFAllocatorRef allocator, CMClockRef masterClock, CMTimebaseRef *timebaseOut);

__attribute__((visibility("default")))
OSStatus CMTimebaseCreateWithSourceClock(CFAllocatorRef allocator,
                                         CMClockRef sourceClock,
                                         CMTimebaseRef *timebaseOut) {
    if (!sourceClock || !timebaseOut) return -12748; // kCMTimebaseError_MissingRequiredParameter
    EncoreCMTimebaseCreateWithMasterClock create =
        (EncoreCMTimebaseCreateWithMasterClock)dlsym(RTLD_DEFAULT, "CMTimebaseCreateWithMasterClock");
    if (!create) {
        void *coremedia = dlopen("/System/Library/Frameworks/CoreMedia.framework/CoreMedia",
                                 RTLD_LAZY | RTLD_LOCAL);
        if (coremedia) {
            create = (EncoreCMTimebaseCreateWithMasterClock)dlsym(coremedia, "CMTimebaseCreateWithMasterClock");
        }
    }
    if (!create) return -12756; // kCMClockError_UnsupportedOperation
    return create(allocator, sourceClock, timebaseOut);
}

__attribute__((visibility("default")))
const CFStringRef kCMFormatDescriptionExtension_BitsPerComponent = CFSTR("BitsPerComponent");
