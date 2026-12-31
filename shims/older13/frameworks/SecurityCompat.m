// iOS 15 Security API for the isolated iOS 13.1 build.
// Resolve the older Security functions dynamically so the library does not add a new framework load.
#import <CoreFoundation/CoreFoundation.h>
#import <dlfcn.h>

typedef struct __SecTrust *SecTrustRef;
typedef struct __SecCertificate *SecCertificateRef;
typedef CFIndex (*EncoreSecTrustGetCertificateCount)(SecTrustRef trust);
typedef SecCertificateRef (*EncoreSecTrustGetCertificateAtIndex)(SecTrustRef trust, CFIndex index);

__attribute__((visibility("default")))
CF_RETURNS_RETAINED CFArrayRef SecTrustCopyCertificateChain(SecTrustRef trust) {
    if (!trust) return NULL;
    EncoreSecTrustGetCertificateCount getCount =
        (EncoreSecTrustGetCertificateCount)dlsym(RTLD_DEFAULT, "SecTrustGetCertificateCount");
    EncoreSecTrustGetCertificateAtIndex getCertificate =
        (EncoreSecTrustGetCertificateAtIndex)dlsym(RTLD_DEFAULT, "SecTrustGetCertificateAtIndex");
    if (!getCount || !getCertificate) return NULL;

    CFIndex count = getCount(trust);
    if (count <= 0) {
        return CFArrayCreate(kCFAllocatorDefault, NULL, 0, &kCFTypeArrayCallBacks);
    }
    CFMutableArrayRef certificates =
        CFArrayCreateMutable(kCFAllocatorDefault, count, &kCFTypeArrayCallBacks);
    if (!certificates) return NULL;
    for (CFIndex index = 0; index < count; index++) {
        SecCertificateRef certificate = getCertificate(trust, index);
        if (certificate) CFArrayAppendValue(certificates, certificate);
    }
    return certificates;
}
