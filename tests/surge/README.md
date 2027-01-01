# Surge packet tunnel checks

Run these commands from the repository root on an Apple silicon Mac. They use a synthetic extension manifest, local UDP sockets and synthetic log lines. No phone, app archive or VPN is required.

```sh
mkdir -p build/test-surge
xcrun --sdk macosx clang -Wall -Wextra -Werror -O2 -fblocks -fobjc-arc \
  -DENCORE_SURGE_NE2=1 tests/surge/PacketTunnel.m -framework Foundation \
  -framework Network -o build/test-surge/tunnel
build/test-surge/tunnel
xcrun --sdk macosx clang -Wall -Wextra -Werror -std=gnu11 -O2 \
  tests/surge/Datagram.c -o build/test-surge/datagram
build/test-surge/datagram
python3 -B tests/surge/filter.py
```

The UDP receiver binds an ephemeral IPv4 loopback port. Its IP_RECVTOS check observes the delivered traffic class. Cellular and Wi-Fi labels are simulated, including a binding that disagrees with the default route. The compatibility code leaves checksum calculation to the OS.

The production match is specific to the iOS 16 packet tunnel in Surge 6.1.1 (4066). It uses the standard IPv4 WireGuard destination port 51820 and the 148-byte initiation shape. The first four bytes identify a candidate, not a verified peer. Unsupported controls, other packet types and unknown paths pass through. A device test should start a fresh tunnel on each network and record both the policy probe and an independent request through the tunnel. Loopback tests cannot establish where a cellular or Wi-Fi checksum error arose.
