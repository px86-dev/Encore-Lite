#!/usr/bin/env python3
"""Stage Xcode's iOS 13 Swift concurrency back-deployment library.

Apple's iOS 13.1 system has no libswift_Concurrency.dylib, but the Swift 5.5
back-deployment copy in Xcode provides the imports the iOS 15 reference needs.
stage(out) puts a thin arm64 copy at out/libswift_Concurrency.dylib after
checking its @rpath install name, deployment target and classic fixups.
The binary is derived from Xcode, so it belongs under build/ (gitignored), not
in the repository.
"""
from __future__ import annotations

import os
import struct
import subprocess
import tempfile
from pathlib import Path

LIBRARY_NAME = 'libswift_Concurrency.dylib'
DYLIB_ID = '@rpath/' + LIBRARY_NAME
TOOLCHAIN_LIBRARY = Path('lib/swift-5.5/iphoneos') / LIBRARY_NAME
ENV_OVERRIDE = 'ENCORE_IOS13_CONCURRENCY'
MAX_MINIMUM = (13 << 16) | (1 << 8)  # 13.1

MH_MAGIC_64 = 0xFEEDFACF
FAT_MAGIC = 0xCAFEBABE
FAT_CIGAM = 0xBEBAFECA
FAT_MAGIC_64 = 0xCAFEBABF
FAT_CIGAM_64 = 0xBFBAFECA
CPU_TYPE_ARM64 = 0x0100000C
CPU_SUBTYPE_MASK = 0x00FFFFFF
CPU_SUBTYPE_ARM64_ALL = 0
MH_DYLIB = 6
LC_ID_DYLIB = 0x0D
LC_DYLD_INFO = 0x22
LC_VERSION_MIN_IPHONEOS = 0x25
LC_BUILD_VERSION = 0x32
LC_DYLD_INFO_ONLY = 0x80000022
LC_DYLD_CHAINED_FIXUPS = 0x80000034
PLATFORM_IOS = 2


def _version_text(value):
    return '%d.%d.%d' % (value >> 16, (value >> 8) & 0xFF, value & 0xFF)


def arm64_slice(data, source='<memory>'):
    """Return the thin arm64 bytes from a thin or fat Mach-O."""
    if len(data) < 4:
        raise ValueError(f'{source}: not a Mach-O file')
    magic_be, = struct.unpack_from('>I', data, 0)
    if magic_be in (FAT_MAGIC, FAT_MAGIC_64, FAT_CIGAM, FAT_CIGAM_64):
        if magic_be in (FAT_MAGIC, FAT_MAGIC_64):
            endian, is64 = '>', magic_be == FAT_MAGIC_64
        else:
            endian, is64 = '<', magic_be == FAT_CIGAM_64
        if len(data) < 8:
            raise ValueError(f'{source}: truncated fat header')
        count, = struct.unpack_from(endian + 'I', data, 4)
        entry_size = 32 if is64 else 20
        if count == 0 or count > 64 or 8 + count * entry_size > len(data):
            raise ValueError(f'{source}: malformed fat header')
        for index in range(count):
            at = 8 + index * entry_size
            if is64:
                cputype, subtype, offset, size = struct.unpack_from(
                    endian + 'IIQQ', data, at)
            else:
                cputype, subtype, offset, size = struct.unpack_from(
                    endian + 'IIII', data, at)
            if offset > len(data) or size > len(data) - offset:
                raise ValueError(f'{source}: fat slice {index} lies outside the file')
            if (cputype == CPU_TYPE_ARM64 and
                    (subtype & CPU_SUBTYPE_MASK) == CPU_SUBTYPE_ARM64_ALL):
                return data[offset:offset + size]
        raise ValueError(f'{source}: no arm64 slice in fat Mach-O')
    magic, = struct.unpack_from('<I', data, 0)
    if magic != MH_MAGIC_64:
        raise ValueError(f'{source}: not a thin 64-bit Mach-O')
    return bytes(data)


def parse_macho(data, source='<memory>'):
    """Read the load commands used to validate the staged dylib."""
    if len(data) < 32:
        raise ValueError(f'{source}: truncated Mach-O header')
    magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds = \
        struct.unpack_from('<6I', data, 0)
    if magic != MH_MAGIC_64:
        raise ValueError(f'{source}: not a thin 64-bit Mach-O')
    if (cputype != CPU_TYPE_ARM64 or
            (cpusubtype & CPU_SUBTYPE_MASK) != CPU_SUBTYPE_ARM64_ALL):
        raise ValueError(f'{source}: not a thin arm64 Mach-O')
    if filetype != MH_DYLIB:
        raise ValueError(f'{source}: not a dylib (filetype {filetype})')
    if 32 + sizeofcmds > len(data):
        raise ValueError(f'{source}: load commands exceed the file')

    offset = 32
    end = 32 + sizeofcmds
    install_name = None
    versions = []
    classic = False
    chained = False
    for _ in range(ncmds):
        if offset + 8 > end:
            raise ValueError(f'{source}: truncated load command')
        command, size = struct.unpack_from('<II', data, offset)
        if size < 8 or offset + size > end:
            raise ValueError(f'{source}: malformed load command size {size}')
        if command == LC_ID_DYLIB:
            if size < 24:
                raise ValueError(f'{source}: malformed LC_ID_DYLIB')
            name_offset, = struct.unpack_from('<I', data, offset + 8)
            if name_offset < 24 or name_offset >= size:
                raise ValueError(f'{source}: malformed dylib name offset')
            raw = data[offset + name_offset:offset + size]
            zero = raw.find(b'\0')
            if zero < 0:
                raise ValueError(f'{source}: unterminated dylib install name')
            try:
                name = raw[:zero].decode('utf-8')
            except UnicodeDecodeError as exc:
                raise ValueError(f'{source}: invalid dylib install name') from exc
            if install_name is not None and install_name != name:
                raise ValueError(f'{source}: multiple dylib install names')
            install_name = name
        elif command == LC_BUILD_VERSION:
            if size < 24:
                raise ValueError(f'{source}: malformed LC_BUILD_VERSION')
            platform, minimum, _sdk = struct.unpack_from('<III', data, offset + 8)
            if platform != PLATFORM_IOS:
                raise ValueError(f'{source}: not an iOS dylib (platform {platform})')
            versions.append(('LC_BUILD_VERSION', minimum))
        elif command == LC_VERSION_MIN_IPHONEOS:
            if size < 16:
                raise ValueError(f'{source}: malformed LC_VERSION_MIN_IPHONEOS')
            minimum, _sdk = struct.unpack_from('<II', data, offset + 8)
            versions.append(('LC_VERSION_MIN_IPHONEOS', minimum))
        elif command in (LC_DYLD_INFO, LC_DYLD_INFO_ONLY):
            if size < 48:
                raise ValueError(f'{source}: malformed LC_DYLD_INFO')
            classic = True
        elif command == LC_DYLD_CHAINED_FIXUPS:
            chained = True
        offset += size

    if install_name != DYLIB_ID:
        raise ValueError(f'{source}: expected install name {DYLIB_ID}, got {install_name!r}')
    if not versions:
        raise ValueError(f'{source}: no iOS minimum deployment version')
    for command, version in versions:
        if version > MAX_MINIMUM:
            raise ValueError(f'{source}: {command} deployment target '
                             f'{_version_text(version)} is newer than 13.1')
    if chained:
        raise ValueError(f'{source}: has chained fixups; iOS 13.1 needs classic fixups')
    if not classic:
        raise ValueError(f'{source}: missing classic LC_DYLD_INFO fixups')
    minimum = min(version for _, version in versions)
    return {
        'install_name': install_name,
        'minimum': minimum,
        'minimum_text': _version_text(minimum),
        'classic_fixups': classic,
        'chained_fixups': chained,
    }


def validate_library(data, source='<memory>'):
    """Validate thin arm64 dylib bytes; accept a Path as well."""
    if isinstance(data, (str, os.PathLike)):
        path = Path(data)
        data = path.read_bytes()
        source = str(path)
    return parse_macho(data, source)


def locate(source=None, *, xcrun='xcrun'):
    """Find Xcode's iOS 13 concurrency library or return an explicit override."""
    selected = source if source is not None else (os.environ.get(ENV_OVERRIDE) or None)
    if selected is not None:
        path = Path(selected).expanduser()
        if not path.is_file():
            raise FileNotFoundError(f'iOS 13 Swift concurrency library not found: {path}')
        return path
    try:
        result = subprocess.run([xcrun, '--find', 'swiftc'],
                                capture_output=True, text=True)
    except OSError as exc:
        raise FileNotFoundError(f'cannot run {xcrun!r}: {exc}') from exc
    if result.returncode != 0:
        detail = result.stderr.strip() or f'exit status {result.returncode}'
        raise RuntimeError(f'{xcrun} --find swiftc failed: {detail}')
    swiftc = result.stdout.strip()
    if not swiftc:
        raise RuntimeError(f'{xcrun} --find swiftc returned nothing')
    path = Path(swiftc).parent.parent / TOOLCHAIN_LIBRARY
    if not path.is_file():
        raise FileNotFoundError(
            f'{path} does not exist; select a full Xcode, pass source= or set {ENV_OVERRIDE}')
    return path


def stage(out: Path, source: Path | None = None) -> Path:
    """Put a validated thin arm64 libswift_Concurrency.dylib in compat dir out."""
    library = locate(source)
    data = arm64_slice(library.read_bytes(), str(library))
    validate_library(data, str(library))
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    destination = out / LIBRARY_NAME
    handle, temporary = tempfile.mkstemp(dir=out, prefix='.' + LIBRARY_NAME + '.', suffix='.tmp')
    try:
        with os.fdopen(handle, 'wb') as stream:
            stream.write(data)
        os.chmod(temporary, 0o755)
        os.replace(temporary, destination)
    except BaseException:
        try:
            os.unlink(temporary)
        except FileNotFoundError:
            pass
        raise
    return destination
