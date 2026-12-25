"""SDK platform support shared by the local builders for their own outputs."""
import re
import struct


def target_platform(path, device=False, *, preserve_minimum=False):
    """Normalize Catalyst object metadata and the final iOS framework paths."""
    data = bytearray(path.read_bytes())
    if struct.unpack_from('<II', data) != (0xfeedfacf, 0x100000c):
        raise ValueError(f'Expected a thin arm64 file at {path}')
    offset = 32
    for _ in range(struct.unpack_from('<I', data, 16)[0]):
        command, size = struct.unpack_from('<II', data, offset)
        if command == 0x32:  # LC_BUILD_VERSION
            platform, minimum = (2, 0x100000) if device else (1, 0xd0000)
            if preserve_minimum:
                minimum, = struct.unpack_from('<I', data, offset + 12)
            struct.pack_into('<II', data, offset + 8, platform, minimum)
        if device and command in (0xc, 0x80000018, 0x8000001f, 0x20, 0x80000023):
            start = offset + struct.unpack_from('<I', data, offset + 8)[0]
            end = offset + size
            old = data[start:data.index(0, start, end)].decode()
            new = re.sub(r'^(?:/System/iOSSupport)?(/System/Library/Frameworks/[^/]+\.framework)/Versions/[^/]+/', r'\1/', old)
            new = re.sub(r'^/System/iOSSupport(/usr/lib/swift/)', r'\1', new)   # Catalyst Swift overlays
            # Some symbols name UIKit a second time, the way older systems have it.
            new = re.sub(r'^/System/iOSSupport(/System/Library/Frameworks/[^/]+\.framework/[^/]+)$', r'\1', new)
            if '/AppKit.framework/' in new or '/iOSSupport/' in new:
                raise ValueError(f'Desktop dependency in phone build: {new}')
            if new != old:
                data[start:end] = (new.encode() + b'\0').ljust(end - start, b'\0')
        offset += size
    path.write_bytes(data)
