"""Check the iOS 13 missing-symbol report against iOS 15 reference stubs."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / 'scripts/ios13_diff.py'
sys.path.insert(0, str(ROOT / 'scripts'))
import ios13_diff


def stub(path, install_name, symbols):
    path.write_text("--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\ninstall-name: '%s'\nexports:\n"
                    "  - targets: [ arm64-ios ]\n    symbols: [ %s ]\n...\n"
                    % (install_name, ', '.join("'%s'" % s for s in symbols)))


class DiffTests(unittest.TestCase):
    def run_cli(self, host, reference, out):
        return subprocess.run([sys.executable, str(SCRIPT), '--host', str(host),
                               '--reference', str(reference), '--out', str(out)],
                              text=True, capture_output=True)

    def test_compares_by_install_name_and_lists_other_providers(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            host, reference = root / 'host', root / 'reference'
            host.mkdir()
            reference.mkdir()
            stub(reference / 'Foundation.tbd',
                 '/System/Library/Frameworks/Foundation.framework/Foundation',
                 ['_present', '_moved', '_gone', '_absent_lib'])
            stub(host / 'renamed.tbd',
                 '/System/Library/Frameworks/Foundation.framework/Foundation',
                 ['_present'])
            stub(host / 'libswiftFoundation.dylib.tbd',
                 '/usr/lib/swift/libswiftFoundation.dylib', ['_moved'])
            stub(host / 'libswiftCore.dylib.tbd',
                 '/usr/lib/swift/libswiftCore.dylib', ['_moved'])
            stub(reference / 'UIKit.tbd',
                 '/System/Library/Frameworks/UIKit.framework/UIKit',
                 ['_ui_new', '_ui_old'])
            stub(host / 'UIKit.tbd',
                 '/System/Library/Frameworks/UIKit.framework/UIKit', ['_ui_old'])
            stub(reference / 'Missing.tbd',
                 '/System/Library/Frameworks/Missing.framework/Missing', ['_missing'])
            out = root / 'report.tsv'
            proc = self.run_cli(host, reference, out)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertEqual(out.read_text(),
                             'library\tsymbol\tother_host_providers\n'
                             '/System/Library/Frameworks/Foundation.framework/Foundation\t_absent_lib\t\n'
                             '/System/Library/Frameworks/Foundation.framework/Foundation\t_gone\t\n'
                             '/System/Library/Frameworks/Foundation.framework/Foundation\t_moved\t'
                             '/usr/lib/swift/libswiftCore.dylib,/usr/lib/swift/libswiftFoundation.dylib\n'
                             '/System/Library/Frameworks/Missing.framework/Missing\t_missing\t\n'
                             '/System/Library/Frameworks/UIKit.framework/UIKit\t_ui_new\t\n')
            self.assertIn('missing libraries: 1', proc.stdout)
            self.assertIn('including absent libraries): 3', proc.stdout)
            self.assertIn('missing symbols: 5', proc.stdout)

    def test_output_is_deterministic(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            host, reference = root / 'host', root / 'reference'
            host.mkdir()
            reference.mkdir()
            stub(reference / 'B.tbd', '/B', ['_b2', '_b1'])
            stub(reference / 'A.tbd', '/A', ['_a1'])
            stub(host / 'A.tbd', '/A', ['_a1'])
            first, second = root / 'one.tsv', root / 'two.tsv'
            self.assertEqual(self.run_cli(host, reference, first).returncode, 0)
            self.assertEqual(self.run_cli(host, reference, second).returncode, 0)
            self.assertEqual(first.read_bytes(), second.read_bytes())
            self.assertEqual(first.read_text(),
                             'library\tsymbol\tother_host_providers\n/B\t_b1\t\n/B\t_b2\t\n')

    def test_rejects_empty_and_malformed_input(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            host, reference = root / 'host', root / 'reference'
            host.mkdir()
            reference.mkdir()
            out = root / 'report.tsv'
            cases = [
                (host, reference),
            ]
            for h, r in cases:
                proc = self.run_cli(h, r, out)
                self.assertNotEqual(proc.returncode, 0)
                self.assertIn('no .tbd stubs', proc.stderr)
            malformed = {
                'empty.tbd': '',
                'old.tbd': "install-name: '/Old'\nsymbols: [ _a ]\n",
                'missing-end.tbd': "--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\n"
                                   "install-name: '/X'\nexports:\n  - targets: [ arm64-ios ]\n"
                                   "    symbols: [ '_a' ]\n",
                'no-symbols.tbd': "--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\n"
                                  "install-name: '/X'\nexports:\n  - targets: [ arm64-ios ]\n"
                                  "    symbols: [ ]\n...\n",
                'unquoted.tbd': "--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\n"
                                "install-name: /X\nexports:\n  - targets: [ arm64-ios ]\n"
                                "    symbols: [ '_a' ]\n...\n",
            }
            for name, text in malformed.items():
                folder = root / name.replace('.', '_')
                folder.mkdir()
                (folder / name).write_text(text)
                proc = self.run_cli(folder, reference, out)
                self.assertNotEqual(proc.returncode, 0, name)
                self.assertIn('malformed', proc.stderr, name)
            dup = root / 'dup'
            dup.mkdir()
            (dup / 'a.tbd').write_text("--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\n"
                                       "install-name: '/Dup'\nexports:\n  - targets: [ arm64-ios ]\n"
                                       "    symbols: [ '_a' ]\n...\n")
            (dup / 'b.tbd').write_text((dup / 'a.tbd').read_text())
            proc = self.run_cli(dup, reference, out)
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn('duplicate install name', proc.stderr)

    def test_parser_rejects_empty_file_and_accepts_generator_format(self):
        with self.assertRaises(ValueError):
            ios13_diff.parse_stub('')
        text = ("--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\n"
                "install-name: '/usr/lib/libx.dylib'\nexports:\n  - targets: [ arm64-ios ]\n"
                "    symbols: [ '_a', '_b' ]\n...\n")
        self.assertEqual(ios13_diff.parse_stub(text), ('/usr/lib/libx.dylib', {'_a', '_b'}))


if __name__ == '__main__':
    unittest.main()
