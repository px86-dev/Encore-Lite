"""Regression probe for Apple ld's iOS 13 dyld fixup format switch."""
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest

FIXUP_COMMANDS = {
    'LC_DYLD_INFO_ONLY',
    'LC_DYLD_CHAINED_FIXUPS',
    'LC_DYLD_EXPORTS_TRIE',
}
FIXUP_LINE = re.compile(
    r'^\s*(\S+)\s+(\S+)\s+0x[0-9A-Fa-f]+\s+(\S+)\s+(.*?)\s*$')
POINTER_FORMAT = re.compile(r'^\s*pointer_format:\s+(\d+)\s+\(')
SOURCE = '''
extern int puts(const char *);

static int local_target(void) { return 0; }

int (*exported_function_pointer)(void) = local_target;

int probe(void) { return puts("ios13-linker"); }
'''


@unittest.skipUnless(sys.platform == 'darwin',
                     'requires macOS with Xcode iOS SDK (xcrun)')
class IOS13LinkerTests(unittest.TestCase):
    def xcrun(self, *args):
        command = ['xcrun', *map(str, args)]
        result = subprocess.run(command, capture_output=True, text=True)
        if result.returncode:
            self.fail(f"{' '.join(command)} failed ({result.returncode}):\n"
                      f'{result.stderr.strip()}')
        return result.stdout

    def check_probe(self, version, expected_commands, extra_flags=(),
                    pointer_format=None):
        with tempfile.TemporaryDirectory(prefix='ios13-linker-') as tmp:
            folder = Path(tmp)
            source = folder / 'probe.c'
            source.write_text(SOURCE)
            library = folder / 'probe.dylib'
            self.xcrun('--sdk', 'iphoneos', 'clang',
                       '-target', f'arm64-apple-ios{version}', '-dynamiclib',
                       *extra_flags, str(source), '-o', str(library))

            listing = self.xcrun('otool', '-l', str(library))
            blocks = re.split(r'(?=^Load command \d+)', listing, flags=re.M)
            commands = set()
            minos = None
            for block in blocks:
                cmd = re.search(r'^\s*cmd (LC_\w+)\s*$', block, re.M)
                if not cmd:
                    continue
                commands.add(cmd.group(1))
                if cmd.group(1) == 'LC_BUILD_VERSION':
                    match = re.search(r'^\s*minos\s+(\S+)\s*$', block, re.M)
                    if match:
                        minos = match.group(1)
            self.assertEqual(minos, version, listing)
            self.assertEqual(commands & FIXUP_COMMANDS, set(expected_commands),
                             listing)

            fixups = self.xcrun('dyld_info', '-fixups', str(library))
            kinds = []
            for line in fixups.splitlines():
                match = FIXUP_LINE.match(line)
                if match:
                    kinds.append(match.group(3).replace('lazy-bind', 'bind'))
            self.assertIn('bind', kinds, fixups)
            self.assertIn('rebase', kinds, fixups)
            if pointer_format is not None:
                chains = self.xcrun('dyld_info', '-fixup_chains', str(library))
                formats = {int(m.group(1)) for line in chains.splitlines()
                           if (m := POINTER_FORMAT.match(line))}
                self.assertEqual(formats, {pointer_format}, chains)

    def test_ios13_1_uses_dyld_info(self):
        self.check_probe('13.1', {'LC_DYLD_INFO_ONLY'})

    def test_ios13_4_uses_chained_fixups(self):
        self.check_probe('13.4', {'LC_DYLD_CHAINED_FIXUPS',
                                  'LC_DYLD_EXPORTS_TRIE'},
                         pointer_format=2)

    def test_ios15_default_uses_chained_fixups(self):
        self.check_probe('15.0', {'LC_DYLD_CHAINED_FIXUPS',
                                  'LC_DYLD_EXPORTS_TRIE'},
                         pointer_format=6)

    def test_ios15_no_fixup_chains_uses_dyld_info(self):
        self.check_probe('15.0', {'LC_DYLD_INFO_ONLY'},
                         ('-Wl,-no_fixup_chains',))


if __name__ == '__main__':
    unittest.main()
