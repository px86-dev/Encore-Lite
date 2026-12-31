"""Tests for the read-only iOS 13.1.2 IPA compatibility scanner."""
import json
import os
import plistlib
import stat
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / 'scripts'
sys.path.insert(0, str(SCRIPTS))
import scan_ios13

FOUNDATION = '/System/Library/Frameworks/Foundation.framework/Foundation'
MISSING = '/System/Library/Frameworks/Missing.framework/Missing'
CONCURRENCY = '/usr/lib/swift/libswift_Concurrency.dylib'
CONCURRENCY_RPATH = '@rpath/libswift_Concurrency.dylib'
ENCORE = '@rpath/EncoreApps16.dylib'

FAKE_MODULE = '''import json

def inspect_image(data):
    if not data.startswith(b'IMG:'):
        raise ValueError('not a synthetic image')
    return json.loads(data[4:].decode('utf-8'))
'''


def inspect_synthetic(data):
    if not data.startswith(b'IMG:'):
        raise ValueError('not a synthetic image')
    return json.loads(data[4:].decode('utf-8'))


def encode_image(info):
    return b'IMG:' + json.dumps(info, sort_keys=True).encode('utf-8')


def image(**overrides):
    value = {
        'min_os': '13.1',
        'encrypted': False,
        'fixups': 'classic',
        'pointer_formats': [],
        'loads': [],
        'imports': [],
        'warnings': [],
    }
    value.update(overrides)
    return value


def plist_bytes(data):
    return plistlib.dumps(data, fmt=plistlib.FMT_XML, sort_keys=True)


def write_ipa(path, entries):
    with zipfile.ZipFile(path, 'w', zipfile.ZIP_DEFLATED) as archive:
        for name, data in entries.items():
            archive.writestr(name, data)


def write_stub(path, install_name, symbols):
    path.write_text(
        "--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\n"
        "install-name: '%s'\nexports:\n  - targets: [ arm64-ios ]\n"
        "    symbols: [ %s ]\n...\n" %
        (install_name, ', '.join("'%s'" % symbol for symbol in symbols)))


class IOS13ScanTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.tbds = self.root / 'tbds'
        self.tbds.mkdir()
        write_stub(self.tbds / 'Foundation.tbd', FOUNDATION,
                   ['_present', '_hello'])
        self.exports = self.root / 'exports.txt'
        self.exports.write_text('_encore_only\n_shared_candidate\n')
        self.concurrency = self.root / 'concurrency.exports'
        self.concurrency.write_text('_concurrent\n_weak_concurrent\n')
        self.baseline = scan_ios13.load_baseline(
            self.tbds, self.exports, self.concurrency)
        self.fake_modules = self.root / 'fake_modules'
        self.fake_modules.mkdir()
        (self.fake_modules / 'ios13_image.py').write_text(FAKE_MODULE)
        self.patcher = mock.patch.object(scan_ios13, 'inspect_image',
                                         inspect_synthetic)
        self.patcher.start()
        self.addCleanup(self.patcher.stop)

    def run_cli(self, *args, cwd=None):
        code = (
            'import sys\n'
            'sys.path.insert(0, %r)\n'
            'sys.path.insert(1, %r)\n'
            'import scan_ios13\n'
            'raise SystemExit(scan_ios13.main(sys.argv[1:]))\n'
        ) % (str(self.fake_modules), str(SCRIPTS))
        env = dict(os.environ)
        env['PYTHONDONTWRITEBYTECODE'] = '1'
        return subprocess.run(
            [sys.executable, '-c', code, *map(str, args)],
            cwd=cwd or self.root, env=env, text=True, capture_output=True)

    def baseline_args(self):
        return ['--tbds', str(self.tbds), '--exports', str(self.exports),
                '--concurrency', str(self.concurrency)]

    def app_entries(self, main_info=None, *, executable='App',
                    bundle_min='13.1', identifier='dev.test.app', extra=None):
        info = {
            'CFBundleExecutable': executable,
            'CFBundleIdentifier': identifier,
            'MinimumOSVersion': bundle_min,
        }
        entries = {
            'Payload/Test.app/Info.plist': plist_bytes(info),
            'Payload/Test.app/' + executable: encode_image(main_info or image()),
        }
        if extra:
            entries.update(extra)
        return entries

    def scan_entries(self, name, entries):
        ipa = self.root / name
        write_ipa(ipa, entries)
        return scan_ios13.scan_archive(
            ipa, baseline=self.baseline, inspector=inspect_synthetic)

    def test_clean_nested_archive_json_human_and_read_only(self):
        entries = {
            'Payload/App.app/Info.plist': plist_bytes({
                'CFBundleExecutable': 'App',
                'CFBundleIdentifier': 'dev.test.app',
                'MinimumOSVersion': '13.1',
            }),
            'Payload/App.app/App': encode_image(image(
                loads=[{'path': FOUNDATION, 'weak': False}],
                imports=[{'symbol': '_present', 'provider': FOUNDATION,
                          'weak': False}])),
            'Payload/App.app/Frameworks/Kit.framework/Info.plist': plist_bytes({
                'CFBundleExecutable': 'KitBinary',
            }),
            'Payload/App.app/Frameworks/Kit.framework/KitBinary': encode_image(
                image(min_os='13.0', fixups='chained', pointer_formats=[2],
                      loads=[{'path': FOUNDATION, 'weak': False}],
                      imports=[{'symbol': '_hello', 'provider': FOUNDATION,
                                'weak': False}])),
            'Payload/App.app/PlugIns/Widget.appex/Info.plist': plist_bytes({
                'CFBundleExecutable': 'WidgetMain',
            }),
            'Payload/App.app/PlugIns/Widget.appex/WidgetMain': encode_image(image()),
            'Payload/App.app/Frameworks/libhelper.dylib': encode_image(image()),
            'Payload/App.app/Frameworks/Fallback.framework/Fallback':
                encode_image(image()),
            'Payload/App.app/Frameworks/._libhelper.dylib': b'AppleDouble',
            'Payload/App.app/Resource.txt': b'resource',
            '__MACOSX/Payload/App.app/._App': b'AppleDouble',
            '../escaped.txt': b'never extracted',
        }
        input_dir = self.root / 'input'
        input_dir.mkdir()
        ipa = input_dir / 'clean.ipa'
        write_ipa(ipa, entries)
        ipa.chmod(0o444)
        original = ipa.read_bytes()

        first = self.run_cli(ipa, '--json', *self.baseline_args())
        self.assertEqual(first.returncode, 0, first.stderr)
        self.assertEqual(first.stderr, '')
        second = self.run_cli(ipa, '--json', *self.baseline_args())
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertEqual(first.stdout, second.stdout)
        report = json.loads(first.stdout)
        self.assertEqual(report['status'], 'pass')
        self.assertEqual(report['exit_code'], 0)
        self.assertEqual(report['bundle']['min_os'], '13.1')
        self.assertEqual(report['bundle']['blockers'], [])
        paths = [image['path'] for image in report['images']]
        self.assertEqual(paths, [
            'Payload/App.app/App',
            'Payload/App.app/Frameworks/Fallback.framework/Fallback',
            'Payload/App.app/Frameworks/Kit.framework/KitBinary',
            'Payload/App.app/Frameworks/libhelper.dylib',
            'Payload/App.app/PlugIns/Widget.appex/WidgetMain',
        ])
        self.assertEqual([image['kind'] for image in report['images']],
                         ['main', 'framework', 'framework', 'dylib', 'extension'])
        self.assertEqual(report['totals']['images'], 5)
        self.assertEqual(report['totals']['blockers'], 0)
        self.assertEqual(report['totals']['blocked_images'], 0)
        self.assertEqual(report['totals']['missing_strong_frameworks'], 0)
        self.assertEqual(report['totals']['missing_strong_symbols'], 0)
        for image_report in report['images']:
            self.assertEqual(image_report['blockers'], [])

        human = self.run_cli(ipa, *self.baseline_args())
        self.assertEqual(human.returncode, 0, human.stderr)
        self.assertIn('Result: PASS', human.stdout)
        self.assertIn('Bundle minimum OS: 13.1', human.stdout)
        self.assertIn('Payload/App.app/Frameworks/Kit.framework/KitBinary', human.stdout)

        self.assertEqual([item.name for item in input_dir.iterdir()], ['clean.ipa'])
        self.assertEqual(ipa.read_bytes(), original)
        self.assertFalse((self.root / 'escaped.txt').exists())
        self.assertEqual(stat.S_IMODE(ipa.stat().st_mode), 0o444)

    def test_reports_missing_strong_items_weak_gaps_runtime_and_candidates(self):
        main = image(
            loads=[
                {'path': FOUNDATION, 'weak': False},
                {'path': MISSING, 'weak': False},
                {'path': CONCURRENCY_RPATH, 'weak': False},
                {'path': '@rpath/Embedded.framework/Embedded', 'weak': False},
                {'path': ENCORE, 'weak': False},
                {'path': '/usr/lib/libOptional.dylib', 'weak': True},
            ],
            imports=[
                {'symbol': '_present', 'provider': FOUNDATION, 'weak': False},
                {'symbol': '_absent', 'provider': FOUNDATION, 'weak': False},
                {'symbol': '_encore_only', 'provider': FOUNDATION, 'weak': False},
                {'symbol': '_shared_candidate', 'provider': FOUNDATION,
                 'weak': False},
                {'symbol': '_concurrent', 'provider': CONCURRENCY,
                 'weak': False},
                {'symbol': '_missing_provider_sym', 'provider': MISSING,
                 'weak': False},
                {'symbol': '_unpinned', 'provider': None, 'weak': False},
                {'symbol': '_weak_absent', 'provider': FOUNDATION, 'weak': True},
                {'symbol': '_weak_concurrent', 'provider': CONCURRENCY,
                 'weak': True},
            ])
        entries = self.app_entries(main, extra={
            'Payload/Test.app/Frameworks/Embedded.framework/Embedded':
                encode_image(image()),
        })
        report = self.scan_entries('blocked.ipa', entries)
        self.assertEqual(report['status'], 'blocked')
        self.assertEqual(report['exit_code'], 1)
        image_report = report['images'][0]
        self.assertEqual(image_report['path'], 'Payload/Test.app/App')
        self.assertTrue(image_report['blockers'])
        joined = '\n'.join(image_report['blockers'])
        self.assertIn('missing strong framework: ' + MISSING, joined)
        self.assertIn('missing strong framework: ' + CONCURRENCY_RPATH, joined)
        self.assertIn('missing strong framework: ' + ENCORE, joined)
        self.assertIn('missing strong symbol _absent from ' + FOUNDATION, joined)
        self.assertIn('missing strong symbol _unpinned from unknown provider', joined)
        self.assertIn('unverified embedded load: @rpath/Embedded.framework/Embedded',
                      joined)
        self.assertNotIn('_weak_absent', joined)

        self.assertEqual(image_report['missing_strong_frameworks'],
                         sorted([MISSING, CONCURRENCY_RPATH, ENCORE]))
        symbols = {(row['provider'], row['symbol'])
                   for row in image_report['missing_strong_symbols']}
        self.assertIn((FOUNDATION, '_absent'), symbols)
        self.assertIn((FOUNDATION, '_encore_only'), symbols)
        self.assertIn((CONCURRENCY, '_concurrent'), symbols)
        self.assertIn((None, '_unpinned'), symbols)
        self.assertNotIn((FOUNDATION, '_present'), symbols)
        self.assertNotIn((FOUNDATION, '_weak_absent'), symbols)

        self.assertEqual(image_report['unverified_embedded_loads'], [{
            'path': '@rpath/Embedded.framework/Embedded',
            'embedded': ['Payload/Test.app/Frameworks/Embedded.framework/Embedded'],
        }])

        weak = image_report['weak_gaps']
        self.assertEqual(len(weak), 3)
        weak_loads = [gap for gap in weak if gap['kind'] == 'load']
        weak_symbols = {(gap['provider'], gap['symbol'])
                        for gap in weak if gap['kind'] == 'symbol'}
        self.assertEqual(weak_loads[0]['path'], '/usr/lib/libOptional.dylib')
        self.assertIn((FOUNDATION, '_weak_absent'), weak_symbols)
        self.assertIn((CONCURRENCY, '_weak_concurrent'), weak_symbols)
        concurrency_weak = next(gap for gap in weak
                                if gap.get('symbol') == '_weak_concurrent')
        self.assertEqual(concurrency_weak['candidates'], ['companion'])

        runtime = image_report['swift_runtime_needs']
        self.assertEqual([(need['kind'], need['path']) for need in runtime], [
            ('load', CONCURRENCY_RPATH),
            ('provider', CONCURRENCY),
        ])
        for need in runtime:
            self.assertEqual(need['status'], 'candidate')
            self.assertEqual(need['candidates'], ['companion'])
            self.assertIn('weak', need)

        candidates = image_report['coverage_candidates']
        self.assertTrue(candidates)
        self.assertTrue(all(candidate['verified'] is False
                            for candidate in candidates))
        candidate_triples = {
            (candidate['kind'], candidate['candidate'],
             candidate.get('path') or candidate.get('provider'),
             candidate.get('symbol'))
            for candidate in candidates
        }
        self.assertIn(('load', 'encore', ENCORE, None), candidate_triples)
        self.assertIn(('load', 'companion', CONCURRENCY_RPATH, None),
                      candidate_triples)
        self.assertIn(('symbol', 'encore', FOUNDATION, '_encore_only'),
                      candidate_triples)
        self.assertIn(('symbol', 'companion', CONCURRENCY, '_concurrent'),
                      candidate_triples)
        self.assertIn('not verified', report['candidate_note'])
        self.assertNotIn('redirected', report['status'])

        self.assertEqual(report['totals']['images'], 2)
        self.assertEqual(report['totals']['blocked_images'], 1)
        self.assertEqual(report['totals']['missing_strong_frameworks'], 3)
        self.assertEqual(report['totals']['missing_strong_symbols'], 6)
        self.assertEqual(report['totals']['weak_gaps'], 3)
        self.assertEqual(report['totals']['swift_runtime_needs'], 2)
        self.assertEqual(report['totals']['unverified_embedded_loads'], 1)
        self.assertEqual(len(candidates), report['totals']['coverage_candidates'])
        self.assertEqual(report['totals']['blockers'],
                         len(image_report['blockers']))

    def test_optional_weak_gaps_do_not_block(self):
        main = image(
            loads=[
                {'path': FOUNDATION, 'weak': False},
                {'path': '/usr/lib/libOptional.dylib', 'weak': True},
            ],
            imports=[
                {'symbol': '_present', 'provider': FOUNDATION, 'weak': False},
                {'symbol': '_weak_absent', 'provider': FOUNDATION, 'weak': True},
            ])
        report = self.scan_entries('weak.ipa', self.app_entries(main))
        self.assertEqual(report['status'], 'pass')
        self.assertEqual(report['exit_code'], 0)
        self.assertEqual(report['images'][0]['blockers'], [])
        self.assertEqual(report['totals']['weak_gaps'], 2)
        self.assertEqual(report['images'][0]['missing_strong_symbols'], [])

    def test_min_os_encryption_fixups_warnings_and_failures_block(self):
        cases = [
            ('classic-131', image(min_os='13.1'), '13.1', True, None),
            ('classic-1312', image(min_os='13.1.2'), '13.1', True, None),
            ('chained-format2', image(fixups='chained', pointer_formats=[2]),
             '13.1', True, None),
            ('chained-format6', image(fixups='chained', pointer_formats=[6]),
             '13.1', False, 'format 6 requires conversion'),
            ('chained-mixed', image(fixups='chained', pointer_formats=[2, 6]),
             '13.1', False, 'format 6 requires conversion'),
            ('chained-unknown', image(fixups='chained', pointer_formats=[]),
             '13.1', False, 'pointer format unknown'),
            ('chained-unsupported', image(fixups='chained', pointer_formats=[1]),
             '13.1', False, 'unsupported chained fixups pointer format'),
            ('no-fixups', image(fixups='none'), '13.1', False, 'no fixups'),
            ('higher-image-os', image(min_os='13.2'), '13.1', False,
             'above iOS 13.1.2'),
            ('missing-image-os', image(min_os=None), '13.1', False,
             'image minimum OS unknown'),
            ('encrypted', image(encrypted=True), '13.1', False,
             'encrypted image'),
            ('warning', image(warnings=['partial bind table']), '13.1', False,
             'image inspection warning: partial bind table'),
            ('higher-bundle-os', image(), '13.2', False,
             'bundle minimum OS 13.2 is above iOS 13.1.2'),
            ('missing-bundle-os', image(), None, False,
             'bundle minimum OS unknown'),
        ]
        for name, info, bundle_min, should_pass, fragment in cases:
            with self.subTest(case=name):
                entries = self.app_entries(
                    info, bundle_min=(bundle_min if bundle_min is not None
                                      else '13.1'))
                if bundle_min is None:
                    plist = plistlib.loads(
                        entries['Payload/Test.app/Info.plist'])
                    del plist['MinimumOSVersion']
                    entries['Payload/Test.app/Info.plist'] = plist_bytes(plist)
                report = self.scan_entries(name + '.ipa', entries)
                if should_pass:
                    self.assertEqual(report['status'], 'pass', name)
                    self.assertEqual(report['exit_code'], 0, name)
                else:
                    self.assertEqual(report['status'], 'blocked', name)
                    self.assertEqual(report['exit_code'], 1, name)
                    text = '\n'.join(report['bundle']['blockers'] +
                                     report['images'][0]['blockers'])
                    self.assertIn(fragment, text, name)

        bad = self.app_entries()
        bad['Payload/Test.app/App'] = b'NOT_AN_IMAGE'
        report = self.scan_entries('inspect-error.ipa', bad)
        self.assertEqual(report['status'], 'blocked')
        self.assertIn('image inspection failed', report['images'][0]['blockers'][0])

        missing_fields = self.app_entries()
        missing_fields['Payload/Test.app/App'] = encode_image({
            'min_os': None, 'encrypted': True, 'fixups': 'classic',
            'pointer_formats': [], 'warnings': [],
        })
        report = self.scan_entries('missing-fields.ipa', missing_fields)
        self.assertEqual(report['status'], 'blocked')
        self.assertTrue(any('load list is missing' in blocker
                            for blocker in report['images'][0]['blockers']))

    def test_input_errors_and_bounded_reads(self):
        missing_archive = self.run_cli(self.root / 'absent.ipa', '--json',
                                       *self.baseline_args())
        self.assertEqual(missing_archive.returncode, 2)
        self.assertIn('not found', missing_archive.stderr)

        bad_zip = self.root / 'bad.ipa'
        bad_zip.write_bytes(b'not a zip')
        proc = self.run_cli(bad_zip, '--json', *self.baseline_args())
        self.assertEqual(proc.returncode, 2)
        self.assertIn('cannot open', proc.stderr)

        no_plist = self.root / 'no-plist.ipa'
        write_ipa(no_plist, {'Payload/Test.app/App': encode_image(image())})
        proc = self.run_cli(no_plist, *self.baseline_args())
        self.assertEqual(proc.returncode, 2)
        self.assertIn('no Payload/*.app/Info.plist', proc.stderr)

        bad_exe = self.root / 'bad-exe.ipa'
        write_ipa(bad_exe, {
            'Payload/Test.app/Info.plist': plist_bytes({
                'CFBundleExecutable': '../escape',
                'MinimumOSVersion': '13.1',
            }),
        })
        proc = self.run_cli(bad_exe, *self.baseline_args())
        self.assertEqual(proc.returncode, 2)
        self.assertIn('invalid CFBundleExecutable', proc.stderr)

        missing_exe = self.root / 'missing-exe.ipa'
        write_ipa(missing_exe, {
            'Payload/Test.app/Info.plist': plist_bytes({
                'CFBundleExecutable': 'App',
                'MinimumOSVersion': '13.1',
            }),
        })
        proc = self.run_cli(missing_exe, *self.baseline_args())
        self.assertEqual(proc.returncode, 2)
        self.assertIn('CFBundleExecutable not found', proc.stderr)

        huge_plist = self.root / 'huge-plist.ipa'
        write_ipa(huge_plist, {
            'Payload/Test.app/Info.plist':
                b'x' * (scan_ios13.MAX_PLIST_BYTES + 1),
        })
        proc = self.run_cli(huge_plist, *self.baseline_args())
        self.assertEqual(proc.returncode, 2)
        self.assertIn('exceeds read limit', proc.stderr)

        bad_baseline = self.root / 'bad-baseline'
        bad_baseline.mkdir()
        proc = self.run_cli(bad_exe, '--tbds', bad_baseline,
                            '--exports', self.exports,
                            '--concurrency', self.concurrency)
        self.assertEqual(proc.returncode, 2)
        self.assertIn('no .tbd stubs', proc.stderr)

        missing_exports = self.run_cli(
            no_plist, '--tbds', self.tbds, '--exports', self.root / 'missing.txt',
            '--concurrency', self.concurrency)
        self.assertEqual(missing_exports.returncode, 2)
        self.assertIn('cannot read Encore exports', missing_exports.stderr)

        ipa = self.root / 'bounded-image.ipa'
        write_ipa(ipa, self.app_entries())
        inspector = mock.Mock(side_effect=AssertionError('must not inspect'))
        with mock.patch.object(scan_ios13, 'MAX_IMAGE_BYTES', 8):
            report = scan_ios13.scan_archive(
                ipa, baseline=self.baseline, inspector=inspector)
        self.assertFalse(inspector.called)
        self.assertEqual(report['status'], 'blocked')
        self.assertIn('exceeds read limit', report['images'][0]['blockers'][0])

    def test_help_documents_exit_codes_and_deterministic_totals(self):
        proc = self.run_cli('--help')
        self.assertEqual(proc.returncode, 0)
        help_text = proc.stdout + proc.stderr
        self.assertIn('Exit codes: 0 clean, 1 blocked', help_text)
        self.assertIn('--tbds', help_text)
        self.assertIn('--exports', help_text)
        self.assertIn('--concurrency', help_text)

        first = self.scan_entries('one.ipa', self.app_entries())
        second = self.scan_entries('two.ipa', self.app_entries())
        self.assertEqual(first['totals'], second['totals'])
        self.assertEqual(first['status'], second['status'])
        self.assertEqual(first['images'], second['images'])
        self.assertEqual(first['bundle'], second['bundle'])
        normalized_one = dict(first, archive='same.ipa')
        normalized_two = dict(second, archive='same.ipa')
        self.assertEqual(json.dumps(normalized_one, sort_keys=True),
                         json.dumps(normalized_two, sort_keys=True))


if __name__ == '__main__':
    unittest.main()
