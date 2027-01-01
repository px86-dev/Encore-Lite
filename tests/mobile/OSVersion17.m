// Host unit tests for shims/mobile/OSVersion.m (iOS 17.0 version spoofing rules).
#define ENCORE_TEST_OSVERSION
#import "../../shims/mobile/OSVersion.m"
#include <assert.h>
#include <stdio.h>

static BOOL versionEquals(NSOperatingSystemVersion a, NSInteger major, NSInteger minor, NSInteger patch) {
    return a.majorVersion == major && a.minorVersion == minor && a.patchVersion == patch;
}

int main(void) {
    @autoreleasepool {
        // 1. parseVersion
        assert(versionEquals(parseVersion(@"17"), 17, 0, 0));
        assert(versionEquals(parseVersion(@"17.0"), 17, 0, 0));
        assert(versionEquals(parseVersion(@"17.4"), 17, 4, 0));
        assert(versionEquals(parseVersion(@"17.7.2"), 17, 7, 2));
        assert(versionEquals(parseVersion(@"26.1.3"), 26, 1, 3));
        assert(versionEquals(parseVersion(@""), 0, 0, 0));

        // 2. latestVersion
        assert([latestVersion(17) isEqualToString:@"17.7"]);
        assert([latestVersion(18) isEqualToString:@"18.7"]);
        assert([latestVersion(26) isEqualToString:@"26.7"]);
        assert([latestVersion(27) isEqualToString:@"27.2"]);
        assert([latestVersion(19) isEqualToString:@"19.9.9"]);

        // 3. formatVersion
        assert([formatVersion((NSOperatingSystemVersion){17, 7, 0}) isEqualToString:@"17.7"]);
        assert([formatVersion((NSOperatingSystemVersion){17, 7, 2}) isEqualToString:@"17.7.2"]);
        assert([formatVersion((NSOperatingSystemVersion){26, 0, 0}) isEqualToString:@"26.0"]);

        // 4. versionAtLeast
        assert(versionAtLeast((NSOperatingSystemVersion){17, 0, 0}, (NSOperatingSystemVersion){17, 0, 0}));
        assert(versionAtLeast((NSOperatingSystemVersion){17, 0, 0}, (NSOperatingSystemVersion){16, 9, 9}));
        assert(!versionAtLeast((NSOperatingSystemVersion){17, 0, 0}, (NSOperatingSystemVersion){17, 0, 1}));
        assert(!versionAtLeast((NSOperatingSystemVersion){17, 0, 0}, (NSOperatingSystemVersion){17, 1, 0}));
        assert(!versionAtLeast((NSOperatingSystemVersion){17, 0, 0}, (NSOperatingSystemVersion){18, 0, 0}));
        assert(versionAtLeast((NSOperatingSystemVersion){17, 4, 1}, (NSOperatingSystemVersion){17, 4, 0}));

        // 5. encoreRequiredVersion
        assert([encoreRequiredVersion(@{@"MinimumOSVersion": @"17.4"}) isEqualToString:@"17.4"]);
        assert([encoreRequiredVersion(@{@"EncoreMinimumOSVersion": @"18.0", @"MinimumOSVersion": @"17.0"}) isEqualToString:@"18.0"]);
        assert(encoreRequiredVersion(@{}) == nil);
        assert(encoreRequiredVersion(@{@"MinimumOSVersion": @17}) == nil);

        // 6. selectReportedVersion on an iOS 17.0 host
        const NSOperatingSystemVersion host170 = {17, 0, 0};
        NSOperatingSystemVersion target = {0, 0, 0};

        // Apps targeting <= 17.0 MUST NOT spoof on 17.0
        assert(!selectReportedVersion(host170, nil, nil, &target));
        assert(!selectReportedVersion(host170, @"", nil, &target));
        assert(!selectReportedVersion(host170, @"invalid", nil, &target));
        assert(!selectReportedVersion(host170, @"16.0", nil, &target));
        assert(!selectReportedVersion(host170, @"17.0", nil, &target));
        assert(!selectReportedVersion(host170, @"17.0.0", nil, &target));

        // Apps targeting 17.0.1 / 17.1 / 17.4 / 17.6 / 17.7 MUST spoof to 17.7 on 17.0
        for (NSString *min in @[@"17.0.1", @"17.1", @"17.4", @"17.6", @"17.7"]) {
            target = (NSOperatingSystemVersion){0, 0, 0};
            assert(selectReportedVersion(host170, min, nil, &target));
            assert(versionEquals(target, 17, 7, 0));
            assert([formatVersion(target) isEqualToString:@"17.7"]);
        }

        // Apps targeting a patch above 17.7 still report at least their MinimumOSVersion
        assert(selectReportedVersion(host170, @"17.7.2", nil, &target));
        assert(versionEquals(target, 17, 7, 2));

        // Apps targeting later majors spoof to that major's latest real release
        assert(selectReportedVersion(host170, @"18.0", nil, &target));
        assert(versionEquals(target, 18, 7, 0));
        assert(selectReportedVersion(host170, @"18.4", nil, &target));
        assert(versionEquals(target, 18, 7, 0));
        assert(selectReportedVersion(host170, @"26.0", nil, &target));
        assert(versionEquals(target, 26, 7, 0));
        assert(selectReportedVersion(host170, @"27.0", nil, &target));
        assert(versionEquals(target, 27, 2, 0));

        // Manual override takes precedence when above host, and is ignored when <= host
        assert(selectReportedVersion(host170, @"17.0", @"18.0", &target));
        assert(versionEquals(target, 18, 0, 0));
        assert(selectReportedVersion(host170, nil, @"17.4", &target));
        assert(versionEquals(target, 17, 4, 0));
        assert(!selectReportedVersion(host170, @"18.0", @"17.0", &target));
        assert(!selectReportedVersion(host170, @"18.0", @"16.6", &target));

        // Higher host versions (e.g. 17.4, 17.7) only spoof when host < minimum
        const NSOperatingSystemVersion host174 = {17, 4, 0};
        assert(!selectReportedVersion(host174, @"17.4", nil, &target));
        assert(selectReportedVersion(host174, @"17.5", nil, &target));
        assert(versionEquals(target, 17, 7, 0));

        const NSOperatingSystemVersion host177 = {17, 7, 0};
        assert(!selectReportedVersion(host177, @"17.4", nil, &target));
        assert(!selectReportedVersion(host177, @"17.7", nil, &target));
        assert(selectReportedVersion(host177, @"17.7.2", nil, &target));
        assert(versionEquals(target, 17, 7, 2));

        puts("OSVersion 17 compatibility passed");
    }
    return 0;
}
