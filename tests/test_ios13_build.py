"""Portable checks for the EXPERIMENTAL iOS 13.1 build and audit helpers."""
import contextlib
import io
from pathlib import Path
import struct
import sys
import tempfile
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts'))
import build_ios13
import build_lite
import check_lite_ios13
import ios13_diff

MH_MAGIC_64 = 0xFEEDFACF
LC_LOAD_DYLIB = 0xC
LC_LOAD_WEAK_DYLIB = 0x80000018
LC_ID_DYLIB = 0xD
LC_RPATH = 0x8000001C
LC_BUILD_VERSION = 0x32
LC_DYLD_INFO_ONLY = 0x80000022
LC_DYLD_CHAINED_FIXUPS = 0x80000034


def _pad(text):
    raw = text.encode() + b'\0'
    return raw + b'\0' * ((8 - len(raw) % 8) % 8)


def _dylib_command(command, path, header_size=24):
    raw = _pad(path)
    return struct.pack('<IIIIII', command, header_size + len(raw), header_size, 0,
                       0x10000, 0x10000) + raw


def _rpath_command(path):
    raw = _pad(path)
    return struct.pack('<III', LC_RPATH, 12 + len(raw), 12) + raw


def macho_bytes(*, minos=0x000d0100, platform=2, classic=True, chained=False,
                install='@rpath/EncoreApps16.dylib',
                rpaths=('@loader_path', '/usr/lib/swift'), loads=(), weak_loads=()):
    commands = [struct.pack('<IIIIII', LC_BUILD_VERSION, 24, platform, minos, minos, 0)]
    if classic:
        commands.append(struct.pack('<II10I', LC_DYLD_INFO_ONLY, 48, *([0] * 10)))
    if chained:
        commands.append(struct.pack('<IIII', LC_DYLD_CHAINED_FIXUPS, 16, 0, 0))
    if install is not None:
        commands.append(_dylib_command(LC_ID_DYLIB, install))
    for rpath in rpaths:
        commands.append(_rpath_command(rpath))
    for load in loads:
        commands.append(_dylib_command(LC_LOAD_DYLIB, load))
    for load in weak_loads:
        commands.append(_dylib_command(LC_LOAD_WEAK_DYLIB, load))
    body = b''.join(commands)
    header = struct.pack('<8I', MH_MAGIC_64, 0x0100000C, 0, 6, len(commands), len(body), 0, 0)
    return header + body


def stub(path, install_name, symbols):
    path.write_text(
        "--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\n"
        "install-name: '%s'\nexports:\n  - targets: [ arm64-ios ]\n"
        "    symbols: [ %s ]\n...\n"
        % (install_name, ', '.join("'%s'" % symbol for symbol in symbols)))


class BuildTests(unittest.TestCase):
    def test_source_discovery_covers_older13_areas(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp) / 'older13'
            for area in ('runtime', 'foundation', 'uikit', 'frameworks', 'swiftui', 'other'):
                (base / area).mkdir(parents=True)
            for name in ('runtime/B.m', 'runtime/A.c', 'foundation/C.swift',
                         'swiftui/View.swift', 'uikit/D.h', 'frameworks/F.m',
                         'other/E.c', 'runtime/sub/F.c'):
                path = base / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text('')
            names = [path.name for path in build_ios13.find_sources(base)]
            self.assertEqual(names, ['A.c', 'B.m', 'C.swift', 'View.swift', 'F.m'])

    def test_backports_use_separate_abi_modules(self):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            sources = [work / area / 'Input.swift' for area in build_ios13.SWIFT_AREAS]
            with mock.patch.object(build_ios13, 'run') as run, mock.patch.object(build_ios13, 'add_aliases'):
                build_ios13.compile_sources(work, 'SDK', sources)
            commands = [call.args[0] for call in run.call_args_list if '-module-name' in call.args[0]]
            modules = {cmd[cmd.index('-module-name') + 1]: cmd for cmd in commands}
            for areas, module, abi, _ in build_ios13.MODULES:
                command = modules[module]
                self.assertEqual(command[command.index('-module-abi-name') + 2], abi)
                expected = {str(src) for src in sources if src.parent.name in areas}
                self.assertEqual({str(arg) for arg in command if str(arg).endswith('.swift')}, expected)
            self.assertLess(list(modules).index('EncoreTypes13'), list(modules).index('EncoreUI13'))
            self.assertIn('-emit-module-path', modules['EncoreTypes13'])
            self.assertIn('-I', modules['EncoreUI13'])

    def test_aliases_only_strip_the_selected_extension_module(self):
        from modern.foundation import build_foundation_seam as seam
        names = {'_app': 'SwiftUI.Font.title2',
                 '_ours': '(extension in SwiftUI):SwiftUI.Font.title2',
                 '_other': '(extension in Foundation):SwiftUI.Font.title2'}
        with mock.patch.object(seam, 'nm_defined', return_value=['_ours', '_other']), \
                mock.patch.object(seam, 'demangle', return_value=names):
            swiftui, _, missing = seam.make_aliases('shim.o', ['_app'], extension_module='SwiftUI')
            self.assertEqual(missing, [])
            self.assertIn('.set _app, _ours', swiftui)
            foundation, _, missing = seam.make_aliases('shim.o', ['_app'])
            self.assertEqual(missing, [])
            self.assertIn('.set _app, _other', foundation)

    def test_swift_and_link_commands_have_required_flags(self):
        work = Path('/tmp/work')
        command = build_ios13.swift_compile_command('SDK', work / 'Encore13.o',
                                                    [Path('/src/A.swift'), Path('/src/B.swift')])
        joined = ' '.join(str(arg) for arg in command)
        for fragment in ('-swift-version 5', '-module-name Encore13', '-module-abi-name',
                         '-Xfrontend Foundation', '-parse-as-library',
                         '/src/A.swift', '/src/B.swift'):
            self.assertIn(fragment, joined)
        link = build_ios13.link_command('SDK', work / 'EncoreApps16.dylib',
                                        [work / 'a.o'], work / 'libswift_Concurrency.dylib')
        joined = ' '.join(str(arg) for arg in link)
        for fragment in ('-emit-library', 'arm64-apple-ios13.1', '-no_fixup_chains',
                         '-install_name', '@rpath/EncoreApps16.dylib',
                         '-rpath', '@loader_path', '-rpath', '/usr/lib/swift',
                         'libswift_Concurrency.dylib'):
            self.assertIn(fragment, joined)
        objc = ' '.join(build_ios13.clang_compile_command('SDK', Path('/src/A.m'), work / 'a.o'))
        self.assertIn('-fobjc-arc', objc)
        plain = ' '.join(build_ios13.clang_compile_command('SDK', Path('/src/A.c'), work / 'b.o'))
        self.assertNotIn('-fobjc-arc', plain)

    def test_stage_runtime_calls_ios13_runtime_and_requires_companion(self):
        calls = []

        class FakeRuntime:
            @staticmethod
            def stage(out):
                calls.append(Path(out))
                (Path(out) / 'libswift_Concurrency.dylib').write_bytes(b'companion')

        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / 'compat'
            companion = build_ios13.stage_runtime(out, module=FakeRuntime)
            self.assertEqual(calls, [out])
            self.assertEqual(companion, out / 'libswift_Concurrency.dylib')
            self.assertTrue(companion.is_file())

            class EmptyRuntime:
                @staticmethod
                def stage(out):
                    pass

            with self.assertRaises(SystemExit):
                build_ios13.stage_runtime(Path(tmp) / 'other', module=EmptyRuntime)

    def test_build_lite_ios13_is_isolated_and_mutually_exclusive(self):
        with mock.patch.object(build_lite.subprocess, 'run') as run, \
                mock.patch.object(sys, 'argv', ['build_lite.py', '--ios13']), \
                contextlib.redirect_stdout(io.StringIO()):
            build_lite.main()
        command = run.call_args[0][0]
        self.assertTrue(str(command[1]).endswith('build_ios13.py'))
        with mock.patch.object(sys, 'argv', ['build_lite.py', '--ios13', '--ios15']), \
                contextlib.redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit) as error:
                build_lite.main()
            self.assertNotEqual(error.exception.code, 0)

    def test_host_selection_is_compile_time_opt_in_with_zero_capabilities(self):
        main = (ROOT / 'tweak/System.h').read_text()
        guard = r'#if (?:defined\(ENCORE_EXPERIMENTAL_IOS13\) && ENCORE_EXPERIMENTAL_IOS13|defined\(ENCORE_EXPERIMENTAL_IOS13\)|ENCORE_EXPERIMENTAL_IOS13)\n'
        self.assertRegex(main, guard + r'#include "ios13/system\.h"\n#endif')
        self.assertRegex(main, guard + r'\s*&kSystem13,\n#endif')
        ios13 = (ROOT / 'tweak/ios13/system.h').read_text()
        self.assertIn('.major = 13, .oldestMinor = 1, .newestMinor = 1', ios13)
        self.assertIn('.capabilities = 0', ios13)
        self.assertIn('EXPERIMENTAL', ios13)


class AuditTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.tbds = self.root / 'tbds'
        self.tbds.mkdir()
        stub(self.tbds / 'Foundation.tbd',
             '/System/Library/Frameworks/Foundation.framework/Foundation',
             ['_required', '_Foundation_only'])
        stub(self.tbds / 'libswiftCore.dylib.tbd',
             '/usr/lib/swift/libswiftCore.dylib', ['__swift_retain'])
        self.providers = check_lite_ios13.normalize_exports(ios13_diff.load_folder(self.tbds))
        self.local = {'EncoreApps16': {'_own'}, 'libswift_Concurrency': {'_concurrency'}}

    def tearDown(self):
        self.tmp.cleanup()

    def audit(self, data, listing, *, main=True, providers=None, local=None):
        path = self.root / 'probe.dylib'
        path.write_bytes(data)
        return check_lite_ios13.audit_binary(
            path, self.providers if providers is None else providers,
            self.local if local is None else local, listing=listing, main=main)

    def test_valid_audit_ignores_weak_imports_and_accepts_local_exports(self):
        data = macho_bytes(
            loads=['/System/Library/Frameworks/Foundation.framework/Foundation',
                   '@rpath/libswift_Concurrency.dylib'],
            weak_loads=['/usr/lib/libUnknownWeak.dylib'])
        listing = '''
                 (undefined) external _required (from Foundation)
                 (undefined) external _Foundation_only (from Foundation)
                 (undefined) external _concurrency (from libswift_Concurrency)
                 (undefined) weak external _gone (from MissingFramework)
                 (undefined) weak external _missing (from Foundation)
'''
        result = self.audit(data, listing)
        self.assertEqual(result['errors'], [])
        self.assertEqual(result['minos'], 0x000d0100)
        self.assertIn('Minimum OS: 13.1', result['summary'])
        self.assertIn('Fixup format: classic', result['summary'])

    def test_audit_rejects_min_os_chained_fixups_and_missing_classic(self):
        listing = '(undefined) external _required (from Foundation)\n'
        for kwargs, fragment in (
            ({'minos': 0x000e0000}, 'above iOS 13.1'),
            ({'chained': True}, 'chained fixups'),
            ({'classic': False}, 'missing classic'),
            ({'platform': 1}, 'not iOS'),
        ):
            result = self.audit(macho_bytes(**kwargs), listing)
            self.assertTrue(any(fragment in error for error in result['errors']),
                            (kwargs, result['errors']))

    def test_main_linkage_and_strong_loads_fail_on_unknowns(self):
        listing = '(undefined) external _required (from Foundation)\n'
        result = self.audit(macho_bytes(install='@loader_path/wrong.dylib',
                                        rpaths=('@loader_path',)), listing)
        self.assertTrue(any('install name' in error for error in result['errors']))
        self.assertTrue(any('LC_RPATH /usr/lib/swift' in error for error in result['errors']))

        result = self.audit(macho_bytes(
            loads=['/System/Library/Frameworks/Foundation.framework/Foundation',
                   '/usr/lib/libNope.dylib']), listing)
        self.assertTrue(any('/usr/lib/libNope.dylib' in error for error in result['errors']))

        # Weak loads are optional and never fail the strong-load audit.
        result = self.audit(macho_bytes(
            loads=['/System/Library/Frameworks/Foundation.framework/Foundation'],
            weak_loads=['/usr/lib/libNope.dylib']), listing)
        self.assertEqual(result['errors'], [])

    def test_imports_are_checked_per_provider_and_unknowns_fail(self):
        data = macho_bytes()
        cases = [
            ('(undefined) external _absent (from Foundation)\n', 'required import _absent missing from Foundation'),
            ('(undefined) external _required (from Missing)\n', 'unknown import provider Missing'),
            ('(undefined) external _required\n', 'unknown import provider <flat>'),
            ('(undefined) external _nope (from libswift_Concurrency)\n',
             'required import _nope missing from libswift_Concurrency'),
        ]
        for listing, fragment in cases:
            result = self.audit(data, listing)
            self.assertTrue(any(fragment in error for error in result['errors']),
                            (listing, result['errors']))

    def test_only_weak_protocol_descriptors_are_optional(self):
        symbol = '_$s7FailureScITl'
        line = '(undefined) external ' + symbol + ' (from libswift_Concurrency)'
        self.assertTrue(self.audit(macho_bytes(), line)['missing'])
        self.assertFalse(self.audit(macho_bytes(), line.replace('external', 'weak external'))['missing'])

    def test_weak_concurrency_symbol_must_be_in_companion(self):
        result = self.audit(macho_bytes(), '(undefined) weak external _notProvided (from libswift_Concurrency)')
        self.assertIn(('_notProvided', 'libswift_Concurrency'), result['missing'])

    def test_opaque_and_weak_imports_are_ignored(self):
        listing = '''
                 (undefined) weak external _missing (from Missing)
                 (undefined) weak external _required (from Foundation)
                 (undefined) external _required (from Foundation)
'''
        self.assertEqual(self.audit(macho_bytes(), listing)['errors'], [])

    def test_parse_macho_rejects_bad_magic_and_truncated_data(self):
        with self.assertRaises(ValueError):
            check_lite_ios13.parse_macho(b'not a mach-o')
        valid = macho_bytes()
        with self.assertRaises(ValueError):
            check_lite_ios13.parse_macho(valid[:40])
        wrong_arch = bytearray(valid)
        struct.pack_into('<I', wrong_arch, 4, 0x01000007)
        with self.assertRaises(ValueError):
            check_lite_ios13.parse_macho(wrong_arch)

    def test_reference_gaps_are_separate_from_build_requirements(self):
        listing = '''
            (undefined) external _required (from Foundation)
            (undefined) external _provided (from Foundation)
            (undefined) external _task (from libswift_Concurrency)
            (undefined) external _task (from Other)
            (undefined) weak external _optional (from Foundation)
        '''
        gaps, remaining = check_lite_ios13.reference_gaps(
            listing, self.providers, {'_provided'}, {'_task'})
        self.assertEqual(len(gaps), 3)
        self.assertEqual(remaining, {('Other', '_task')})

    def test_check_outputs_missing_artifacts_and_tbds(self):
        with self.assertRaises(SystemExit):
            check_lite_ios13.check_outputs(self.root / 'missing', self.root / 'missing2', self.tbds)


if __name__ == '__main__':
    unittest.main()
