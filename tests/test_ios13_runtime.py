"""Tests for staging Xcode's iOS 13 Swift concurrency runtime."""
import os
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts'))
import ios13_runtime

MH_MAGIC_64 = 0xFEEDFACF
FAT_MAGIC = 0xCAFEBABE
CPU_TYPE_ARM64 = 0x0100000C
CPU_TYPE_X86_64 = 0x01000007
CPU_SUBTYPE_ARM64E = 2
LC_ID_DYLIB = 0x0D
LC_BUILD_VERSION = 0x32
LC_VERSION_MIN_IPHONEOS = 0x25
LC_DYLD_INFO = 0x22
LC_DYLD_INFO_ONLY = 0x80000022
LC_DYLD_CHAINED_FIXUPS = 0x80000034


def align(value, boundary=8):
    return (value + boundary - 1) & ~(boundary - 1)


def id_command(name='@rpath/libswift_Concurrency.dylib'):
    raw = name.encode() + b'\0'
    raw += b'\0' * (align(len(raw)) - len(raw))
    return struct.pack('<IIIIII', LC_ID_DYLIB, 24 + len(raw), 24, 0,
                       0x10000, 0x10000) + raw


def build_version_command(minimum=0x000D0100, platform=2):
    return struct.pack('<IIIIII', LC_BUILD_VERSION, 24, platform,
                       minimum, 0x000D0100, 0)


def version_min_command(minimum=0x000D0100):
    return struct.pack('<IIII', LC_VERSION_MIN_IPHONEOS, 16, minimum,
                       0x000D0100)


def classic_command(only=True):
    return struct.pack('<12I', LC_DYLD_INFO_ONLY if only else LC_DYLD_INFO, 48,
                       *([0] * 10))


def chained_command():
    return struct.pack('<IIII', LC_DYLD_CHAINED_FIXUPS, 16, 0, 0)


def make_macho(*, ident='@rpath/libswift_Concurrency.dylib',
               minimum=0x000D0100, build_version=True, version_min=False,
               platform=2, classic=True, classic_only=True, chained=False,
               cputype=CPU_TYPE_ARM64, subtype=0, filetype=6, extra=()):
    commands = []
    if ident is not None:
        commands.append(id_command(ident))
    if build_version:
        commands.append(build_version_command(minimum, platform))
    if version_min:
        commands.append(version_min_command(minimum))
    if classic:
        commands.append(classic_command(classic_only))
    if chained:
        commands.append(chained_command())
    commands.extend(extra)
    payload = b''.join(commands)
    header = struct.pack('<8I', MH_MAGIC_64, cputype, subtype, filetype,
                         len(commands), len(payload), 0, 0)
    return header + payload


def make_fat(slices):
    count = len(slices)
    header = struct.pack('>II', FAT_MAGIC, count)
    entries = b''
    cursor = align(8 + 20 * count, 0x1000)
    blobs = []
    for cputype, subtype, data in slices:
        entries += struct.pack('>IIIII', cputype, subtype, cursor, len(data), 12)
        blobs.append((cursor, data))
        cursor = align(cursor + len(data), 0x1000)
    output = bytearray(cursor)
    output[:len(header)] = header
    output[len(header):len(header) + len(entries)] = entries
    for offset, data in blobs:
        output[offset:offset + len(data)] = data
    return bytes(output)


class ParsingTests(unittest.TestCase):
    def test_accepts_classic_build_version_and_version_min(self):
        for minimum in (0x000D0000, 0x000D0100):
            info = ios13_runtime.validate_library(make_macho(minimum=minimum))
            self.assertEqual(info['install_name'], '@rpath/libswift_Concurrency.dylib')
            self.assertTrue(info['classic_fixups'])
            self.assertFalse(info['chained_fixups'])
        info = ios13_runtime.validate_library(
            make_macho(build_version=False, version_min=True, classic_only=False))
        self.assertEqual(info['minimum'], 0x000D0100)

    def test_rejects_wrong_identity_minimum_fixups_and_arch(self):
        cases = {
            'absolute id': (make_macho(ident='/usr/lib/swift/libswift_Concurrency.dylib'),
                            'install name'),
            'missing id': (make_macho(ident=None), 'install name'),
            '13.2 minimum': (make_macho(minimum=0x000D0200), '13.1'),
            '14.0 minimum': (make_macho(minimum=0x000E0000), '13.1'),
            'macOS platform': (make_macho(platform=1), 'iOS'),
            'no minimum': (make_macho(build_version=False), 'minimum'),
            'chained only': (make_macho(classic=False, chained=True), 'classic'),
            'no fixups': (make_macho(classic=False), 'classic'),
            'both fixup kinds': (make_macho(classic=True, chained=True), 'chained'),
            'x86_64': (make_macho(cputype=CPU_TYPE_X86_64, subtype=3), 'arm64'),
            'arm64e': (make_macho(subtype=CPU_SUBTYPE_ARM64E), 'arm64'),
            'executable': (make_macho(filetype=2), 'dylib'),
        }
        for name, (payload, message) in cases.items():
            with self.subTest(case=name):
                with self.assertRaises(ValueError) as caught:
                    ios13_runtime.validate_library(payload)
                self.assertIn(message, str(caught.exception))

    def test_rejects_truncated_and_malformed_load_commands(self):
        valid = make_macho()
        cases = {
            'empty': b'',
            'not Mach-O': b'not a mach-o file at all',
            'truncated header': valid[:20],
            'loads past end': struct.pack('<8I', MH_MAGIC_64, CPU_TYPE_ARM64, 0, 6,
                                          1, 0x1000, 0, 0),
        }
        zero_size = bytearray(valid)
        command_at = 32 + len(id_command())
        struct.pack_into('<II', zero_size, command_at, LC_BUILD_VERSION, 4)
        cases['undersized command'] = bytes(zero_size)
        overrun = bytearray(valid)
        struct.pack_into('<I', overrun, 20, len(valid))
        cases['bad sizeofcmds'] = bytes(overrun)
        for name, payload in cases.items():
            with self.subTest(case=name):
                with self.assertRaises(ValueError):
                    ios13_runtime.validate_library(payload)

    def test_fat_slice_selects_arm64_and_rejects_missing_or_bad_offsets(self):
        arm64 = make_macho()
        arm64e = make_macho(subtype=CPU_SUBTYPE_ARM64E)
        fat = make_fat([(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, arm64e),
                        (CPU_TYPE_ARM64, 0, arm64)])
        self.assertEqual(ios13_runtime.arm64_slice(fat), arm64)
        only_e = make_fat([(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, arm64e)])
        with self.assertRaises(ValueError) as caught:
            ios13_runtime.arm64_slice(only_e)
        self.assertIn('no arm64 slice', str(caught.exception))
        broken = bytearray(fat)
        struct.pack_into('>IIIII', broken, 8, CPU_TYPE_ARM64, 0,
                         len(fat) + 1, len(arm64), 12)
        with self.assertRaises(ValueError) as caught:
            ios13_runtime.arm64_slice(bytes(broken))
        self.assertIn('outside', str(caught.exception))
        with self.assertRaises(ValueError) as caught:
            ios13_runtime.arm64_slice(b'\xca\xfe\xba\xbe')
        self.assertIn('truncated fat', str(caught.exception))

    def test_host_swift_core_supports_unique_include(self):
        tbd = ROOT / 'build/ios13/17A860/tbds/libswiftCore.dylib.tbd'
        if not tbd.is_file():
            self.skipTest('iOS 13 host declarations not present')
        text = tbd.read_text(errors='ignore')
        for symbol in ('swift_isUniquelyReferencedNonObjC_nonNull',
                       'swift_isUniquelyReferencedNonObjC_nonNull_bridgeObject'):
            self.assertIn("'_" + symbol + "'", text)
        wrapper = ROOT / 'shims/older13/runtime/Unique.c'
        self.assertIn('../../older15/runtime/Unique.c', wrapper.read_text())


class StageTests(unittest.TestCase):
    def test_stage_copies_thin_library(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            source = root / 'source.dylib'
            source.write_bytes(make_macho())
            out = root / 'compat'
            destination = ios13_runtime.stage(out, source=source)
            self.assertEqual(destination, out / 'libswift_Concurrency.dylib')
            self.assertEqual(destination.read_bytes(), make_macho())
            self.assertEqual(stat.S_IMODE(destination.stat().st_mode), 0o755)
            self.assertEqual([p.name for p in out.iterdir()],
                             ['libswift_Concurrency.dylib'])

    def test_stage_thins_arm64_from_fat(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            arm64 = make_macho(minimum=0x000D0000)
            fat = make_fat([
                (CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, make_macho(subtype=CPU_SUBTYPE_ARM64E)),
                (CPU_TYPE_X86_64, 3, b'not arm64'),
                (CPU_TYPE_ARM64, 0, arm64),
            ])
            source = root / 'fat.dylib'
            source.write_bytes(fat)
            destination = ios13_runtime.stage(root / 'compat', source=source)
            self.assertEqual(destination.read_bytes(), arm64)

    def test_stage_uses_environment_override(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            source = root / 'override.dylib'
            source.write_bytes(make_macho())
            with mock.patch.dict(os.environ,
                                 {ios13_runtime.ENV_OVERRIDE: str(source)}):
                destination = ios13_runtime.stage(root / 'compat')
            self.assertEqual(destination.read_bytes(), source.read_bytes())

    def test_stage_rejects_bad_library_without_touching_existing_output(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            out = root / 'compat'
            out.mkdir()
            existing = out / 'libswift_Concurrency.dylib'
            existing.write_bytes(b'keep')
            source = root / 'bad.dylib'
            source.write_bytes(make_macho(minimum=0x000D0200))
            with self.assertRaises(ValueError):
                ios13_runtime.stage(out, source=source)
            self.assertEqual(existing.read_bytes(), b'keep')
            self.assertEqual([p.name for p in out.iterdir()],
                             ['libswift_Concurrency.dylib'])

    def test_locate_from_swiftc_and_errors(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            toolchain = root / 'XcodeDefault.xctoolchain'
            swiftc = toolchain / 'usr/bin/swiftc'
            swiftc.parent.mkdir(parents=True)
            swiftc.write_text('')
            library = toolchain / 'usr/lib/swift-5.5/iphoneos/libswift_Concurrency.dylib'
            library.parent.mkdir(parents=True)
            library.write_bytes(make_macho())
            xcrun = root / 'fake-xcrun'
            xcrun.write_text('#!/bin/sh\necho "%s"\n' % swiftc)
            xcrun.chmod(0o755)
            self.assertEqual(ios13_runtime.locate(xcrun=str(xcrun)), library)

            explicit = root / 'explicit.dylib'
            explicit.write_bytes(make_macho())
            with mock.patch.dict(os.environ, clear=False):
                os.environ.pop(ios13_runtime.ENV_OVERRIDE, None)
                self.assertEqual(ios13_runtime.locate(source=explicit), explicit)
            with self.assertRaises(FileNotFoundError):
                ios13_runtime.locate(source=root / 'missing.dylib')

            failing = root / 'failing-xcrun'
            failing.write_text('#!/bin/sh\necho no Xcode >&2\nexit 1\n')
            failing.chmod(0o755)
            with self.assertRaises(RuntimeError):
                ios13_runtime.locate(xcrun=str(failing))

            empty = root / 'empty-xcrun'
            empty.write_text('#!/bin/sh\nexit 0\n')
            empty.chmod(0o755)
            with self.assertRaises(RuntimeError):
                ios13_runtime.locate(xcrun=str(empty))

            missing_toolchain = root / 'no-lib-xcrun'
            missing_toolchain.write_text('#!/bin/sh\necho "%s"\n' % swiftc)
            missing_toolchain.chmod(0o755)
            library.unlink()
            with self.assertRaises(FileNotFoundError):
                ios13_runtime.locate(xcrun=str(missing_toolchain))


@unittest.skipUnless(sys.platform == 'darwin' and shutil.which('xcrun'),
                     'requires macOS with Xcode (xcrun)')
class MacBuildTests(unittest.TestCase):
    def test_stages_xcode_library_and_compiles_older13_shims(self):
        try:
            source = ios13_runtime.locate()
        except (FileNotFoundError, RuntimeError) as exc:
            self.skipTest(str(exc))
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            staged = ios13_runtime.stage(root / 'compat', source=source)
            info = ios13_runtime.validate_library(staged)
            self.assertLessEqual(info['minimum'], ios13_runtime.MAX_MINIMUM)
            sdk = subprocess.check_output(
                ['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'],
                text=True).strip()
            swift_obj = root / 'Smoke.o'
            subprocess.run([
                'xcrun', '--sdk', 'iphoneos', 'swiftc', '-sdk', sdk,
                '-target', 'arm64-apple-ios13.1', '-swift-version', '5',
                '-parse-as-library', '-module-name', 'EncoreIOS13Runtime',
                '-emit-object', str(ROOT / 'shims/older13/runtime/Smoke.swift'),
                '-o', str(swift_obj),
            ], check=True)
            symbols = subprocess.check_output(
                ['xcrun', 'nm', '-gU', str(swift_obj)], text=True)
            self.assertIn('_encore_ios13_async_smoke', symbols)
            c_obj = root / 'Unique.o'
            subprocess.run([
                'xcrun', '--sdk', 'iphoneos', 'clang', '-isysroot', sdk,
                '-target', 'arm64-apple-ios13.1', '-mcpu=apple-a9',
                '-O2', '-Wall', '-Werror', '-c',
                str(ROOT / 'shims/older13/runtime/Unique.c'),
                '-o', str(c_obj),
            ], check=True)


if __name__ == '__main__':
    unittest.main()
