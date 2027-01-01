#!/usr/bin/env python3
"""Apps as the App Store sends them to a phone that reports iOS 26 or later, and apps that link everything weakly.

Swift's Span is in a library of the app's own for older systems, and the App Store leaves that out (Gemini, Grok, ChatGPT's widgets: "Library not
loaded: @rpath/libswiftCompatibilitySpan.dylib"). And a name we replace although iOS has it is replaced for a weak import too (Coursera).
"""
import struct
import subprocess
import tempfile
from pathlib import Path

from parity_macho import COMPAT, TOOL, macho, ra
from unavailable import dylib

SPAN = '@rpath/libswiftCompatibilitySpan.dylib'
WEAK = 0x80000018
ROOT = Path(__file__).resolve().parents[2]


def loads(data):
    at, out = 32, {}
    for _ in range(struct.unpack_from('<I', data, 16)[0]):
        cmd, size = struct.unpack_from('<II', data, at)
        if cmd in macho.DYLIB_CMDS:
            out[data[at + struct.unpack_from('<I', data, at + 8)[0]:at + size].split(b'\0')[0].decode()] = cmd
        at += size
    return out


def rewritten(work, app, out, *more):
    subprocess.run([TOOL, 'rewrite', app, out, work, work / 'compat.dylib', '--tbds', work, *more], check=True, capture_output=True)
    data = (out / 'Main').read_bytes()
    return data, {e['name']: (e['leaf'], e['weak']) for e in macho.parse_imports(data)['entries']}


def test(work):
    app = work / 'Example.app'
    (app / 'Frameworks').mkdir(parents=True)
    ra.IOS16_TBDS = str(work)
    for name in ('catalog.tsv', 'split-overlays.txt'):
        (work / name).write_text('')
    (work / 'forced.txt').write_text('_type\n')
    (work / 'SwiftUI.tbd').write_text('_type _other\n')                  # iOS has both
    span = 'int span __asm__("_$ss4SpanVMn"), text __asm__("_$ss8UTF8SpanVMn");'
    dylib(work / 'compat.dylib', COMPAT, 'int span __asm__("_$ss4SpanVMn"), type;')
    dylib(work / 'span.dylib', SPAN, span)
    dylib(work / 'system.dylib', '/System/Library/Frameworks/SwiftUI.framework/SwiftUI', 'int type, other;')
    client = ('extern int span __asm__("_$ss4SpanVMn"), text __asm__("_$ss8UTF8SpanVMn");'
              'extern int type, other; void *refs[] = {&span, &text, &type, &other};')
    for links in ([], ['-Wl,-weak_library,%s' % (work / 'system.dylib')]):
        weak = int(bool(links))
        dylib(app / 'Main', '@rpath/Main', client, work / 'span.dylib', *(links or [work / 'system.dylib']))
        copy = app / 'Frameworks/libswiftCompatibilitySpan.dylib'
        copy.write_bytes((work / 'span.dylib').read_bytes())
        data, names = rewritten(work, app, work / 'with')
        assert names['_$ss4SpanVMn'][0] == names['_$ss8UTF8SpanVMn'][0] == 'libswiftCompatibilitySpan', names      # its own copy stays in use
        assert loads(data)[SPAN] == 0xC
        ra.rewrite_macho(app / 'Main', work / 'reference', set(), {}, {'_$ss4SpanVMn', '_type'}, {'_type'}, COMPAT)
        assert data == (work / 'reference').read_bytes(), 'not what scripts/rewrite_app.py makes'
        assert names['_type'] == ('EncoreApps16', weak) and names['_other'] == ('SwiftUI', weak), names
        copy.unlink()
        data, names = rewritten(work, app, work / 'without')
        assert names['_$ss4SpanVMn'] == ('EncoreApps16', 0), names
        assert names['_$ss8UTF8SpanVMn'][1] == 1, names                  # nobody has it: missing, not the end of the app
        assert loads(data)[SPAN] == WEAK, loads(data)
        # An app that was patched before this was known is put right too.
        (app / 'Main').write_bytes((work / 'with/Main').read_bytes())
        data, names = rewritten(work, app, work / 'again', '--again')
        assert names['_$ss4SpanVMn'] == ('EncoreApps16', 0) and loads(data)[SPAN] == WEAK, names


def test_names(work):
    """Reading newer type names: without a function hook (OverrideSlot.c), where the function has no name (HiddenLookup.c), and iOS 15's plain
    types for protocols (ExistentialNames.c)."""
    swift = subprocess.check_output(['xcrun', '--show-sdk-path'], text=True).strip() + '/usr/lib/swift'
    for name in ('OverrideSlot', 'HiddenLookup', 'ExistentialNames'):
        subprocess.run(['clang', '-w', '-O1', '-I', ROOT / 'shims/common', ROOT / 'tests/mobile' / (name + '.c'), '-L', swift, '-lswiftCore',
                        '-framework', 'Foundation', '-lobjc', '-o', work / name], check=True)
        result = subprocess.run([work / name], capture_output=True, text=True)
        assert not result.returncode, result.stdout


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as folder:
        test(Path(folder))
        test_names(Path(folder))
    print('Left out libraries, weak imports and names without a hook passed')
