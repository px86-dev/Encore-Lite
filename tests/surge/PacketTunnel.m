// macOS test for the production predicate and bounded reporting. Input
// uses synthetic metadata so no application or device is required.
#import "../../shims/mobile/surge/PacketTunnel.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        NSString *path = @"/private/var/containers/Bundle/Application/fixture/Surge-iOS.app/PlugIns/Surge-iOS-NE.appex/Surge-iOS-NE";
        NSDictionary *packet = @{
            @"CFBundleIdentifier": @"com.nssurge.inc.surge-ios.ne",
            @"CFBundleExecutable": @"Surge-iOS-NE",
            @"CFBundleShortVersionString": @"6.1.1",
            @"CFBundleVersion": @"4066",
            @"NSExtension": @{
                @"NSExtensionPointIdentifier": @"com.apple.networkextension.packet-tunnel",
                @"NSExtensionPrincipalClass": @"PacketTunnelProvider",
            },
        };
        assert(encoreSurgeTunnelMatches(packet, path, 16));
        assert(!encoreUseNativeSurgeVersion(NSBundle.mainBundle));
        for (NSNumber *other in @[@15, @17, @18, @26, @27]) {
            assert(!encoreSurgeTunnelMatches(packet, path, other.integerValue));
        }
        assert(!encoreSurgeTunnelMatches(packet, nil, 16));
        assert(!encoreSurgeTunnelMatches(packet, @"/app/Surge-iOS-NE.appex/Surge-iOS-NE", 16));
        assert(!encoreSurgeTunnelMatches(packet, @"/app/PlugIns/Surge-WE.appex/Surge-WE", 16));
        assert(!encoreSurgeTunnelMatches(packet, @"/app/Surge-iOS", 16));
        NSDictionary *mismatch = @{
            @"CFBundleIdentifier": @[@"com.nssurge.inc.surge-ios", @"com.nssurge.inc.surge-ios.we",
                                     @"com.nssurge.inc.surge-ios.ne.extra", @"unrelated.tunnel"],
            @"CFBundleExecutable": @[@"Surge-iOS", @"Surge-WE", @"Surge-Extension"],
            @"CFBundleShortVersionString": @[@"6.1", @"6.1.2"],
            @"CFBundleVersion": @[@"3831", @"4067", @"4066beta", @4066],
            @"NSExtension": @[@"invalid", @{}, NSNull.null],
        };
        for (NSString *field in mismatch) {
            NSMutableDictionary *bad = [packet mutableCopy];
            [bad removeObjectForKey:field];
            assert(!encoreSurgeTunnelMatches(bad, path, 16));
            for (id value in mismatch[field]) {
                bad[field] = value;
                assert(!encoreSurgeTunnelMatches(bad, path, 16));
            }
        }
        for (NSString *key in @[@"NSExtensionPointIdentifier", @"NSExtensionPrincipalClass"]) {
            NSMutableDictionary *bad = [packet mutableCopy];
            NSMutableDictionary *ext = [packet[@"NSExtension"] mutableCopy];
            bad[@"NSExtension"] = ext;
            ext[key] = @"com.apple.widgetkit-extension";
            assert(!encoreSurgeTunnelMatches(bad, path, 16));
            [ext removeObjectForKey:key];
            assert(!encoreSurgeTunnelMatches(bad, path, 16));
        }
        puts("PASS exact 4066 metadata, iOS 16 only, fail closed for other versions, executables, classes and malformed extension data");
        EncoreSurgePathHistory h = {0};
        unsigned int emitted = 0;
        for (unsigned int i=0; i<100; ++i) {
            if (encoreSurgeRecordPath(&h, i & 1)) emitted++;
            assert(!encoreSurgeRecordPath(&h, i & 1));
        }
        assert(emitted == 24 && h.count == 24);
        puts("PASS repeated path states suppressed, maximum 24 reports per process");
    }
    return 0;
}
