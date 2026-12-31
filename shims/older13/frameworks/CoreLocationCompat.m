// iOS 14 CoreLocation constant for the isolated iOS 13.1 build.
// iOS 13 has no reduced-accuracy mode; use a coarse three-kilometer fallback.
typedef double CLLocationAccuracy;

__attribute__((visibility("default")))
const CLLocationAccuracy kCLLocationAccuracyReduced = 3000.0;
