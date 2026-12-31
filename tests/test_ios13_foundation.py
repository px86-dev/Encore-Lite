"""Check Foundation provider routing for iOS 13 reference imports."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / 'scripts/ios13_foundation.py'
sys.path.insert(0, str(ROOT / 'scripts'))
import ios13_foundation


def stub(path, install_name, symbols):
    path.write_text("--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\ninstall-name: '%s'\nexports:\n"
                    "  - targets: [ arm64-ios ]\n    symbols: [ %s ]\n...\n"
                    % (install_name, ', '.join("'%s'" % s for s in symbols)))


def listing(*imports):
    return ''.join('                 (undefined) external %s (from %s)\n' % pair for pair in imports)


class FoundationRoutingTests(unittest.TestCase):
    def run_cli(self, imports, tbds, exports, out):
        return subprocess.run([sys.executable, str(SCRIPT), '--imports', str(imports),
                               '--tbds', str(tbds), '--exports', str(exports), '--out', str(out)],
                              text=True, capture_output=True)

    def test_routes_with_precedence_and_filters_other_providers(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            tbds = root / 'tbds'
            tbds.mkdir()
            stub(tbds / 'Foundation.tbd', '/System/Library/Frameworks/Foundation.framework/Foundation',
                 ['_original_collision', '_other_foundation'])
            stub(tbds / 'libswiftFoundation.dylib.tbd', '/usr/lib/swift/libswiftFoundation.dylib',
                 ['_original_collision', '_other_swift'])
            stub(tbds / 'UIKit.tbd', '/System/Library/Frameworks/UIKit.framework/UIKit', ['_ignored'])
            imports = root / 'imports'
            imports.write_text(listing(
                ('_original_collision', 'Foundation'),
                ('_other_swift', 'Foundation'),
                ('_backport', 'Foundation'),
                ('_missing', 'Foundation'),
                ('_other_foundation', 'libswiftFoundation'),
                ('_original_collision', 'libswiftFoundation'),
                ('_ignored', 'UIKit'),
            ))
            exports = root / 'exports.txt'
            exports.write_text('_backport\n_original_collision\n')
            out = root / 'report.tsv'
            proc = self.run_cli(imports, tbds, exports, out)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertEqual(out.read_text(),
                             'provider\tsymbol\troute\n'
                             'Foundation\t_backport\tEncoreApps16\n'
                             'Foundation\t_missing\tmissing\n'
                             'Foundation\t_original_collision\toriginal\n'
                             'Foundation\t_other_swift\tother\n'
                             'libswiftFoundation\t_original_collision\toriginal\n'
                             'libswiftFoundation\t_other_foundation\tother\n')
            for line in ('original: 2', 'other: 2', 'EncoreApps16: 1',
                         'missing: 1', 'total: 6'):
                self.assertIn(line, proc.stdout)

    def test_output_is_deterministic_and_duplicate_imports_collapse(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            tbds = root / 'tbds'
            tbds.mkdir()
            stub(tbds / 'Foundation.tbd', '/System/Library/Frameworks/Foundation.framework/Foundation', ['_b'])
            stub(tbds / 'libswiftFoundation.dylib.tbd', '/usr/lib/swift/libswiftFoundation.dylib', ['_a'])
            imports = root / 'imports'
            imports.write_text(listing(('_b', 'Foundation'), ('_a', 'Foundation'), ('_a', 'Foundation')))
            exports = root / 'exports.txt'
            exports.write_text('')
            first, second = root / 'one.tsv', root / 'two.tsv'
            self.assertEqual(self.run_cli(imports, tbds, exports, first).returncode, 0)
            self.assertEqual(self.run_cli(imports, tbds, exports, second).returncode, 0)
            self.assertEqual(first.read_bytes(), second.read_bytes())
            self.assertEqual(first.read_text(),
                             'provider\tsymbol\troute\n'
                             'Foundation\t_a\tother\n'
                             'Foundation\t_b\toriginal\n')

    def test_rejects_missing_inputs_and_empty_stubs(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            tbds = root / 'tbds'
            tbds.mkdir()
            imports = root / 'imports'
            imports.write_text('')
            exports = root / 'exports.txt'
            exports.write_text('')
            proc = self.run_cli(imports, tbds, exports, root / 'report.tsv')
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn('no .tbd stubs', proc.stderr)
            proc = self.run_cli(imports, tbds, root / 'absent.txt', root / 'report.tsv')
            self.assertNotEqual(proc.returncode, 0)


if __name__ == '__main__':
    unittest.main()
