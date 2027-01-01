#!/usr/bin/env python3
"""A class that this iOS has in another library than the app expects is taken from there, if the app loads that library too: NSMachPort is in
CoreFoundation since iOS 16 and in Foundation before. What no library of the app has stays nothing."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]

TOOL = ROOT / 'build/tweak/host/encore-patch'
CF, FOUNDATION = ('/System/Library/Frameworks/%s.framework/%s' % (n, n) for n in ('CoreFoundation', 'Foundation'))


def build(path, install, source, *links):
    path.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(['clang', '-target', 'arm64-apple-macos13', '-dynamiclib', '-Wl,-fixup_chains,-headerpad,0x400',
                    '-install_name', install, *links, '-x', 'c', '-', '-o', path], input=source, text=True, check=True)


def tbd(path, name, symbols):
    path.write_text('--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\ninstall-name: "%s"\nexports:\n  - targets: [ arm64-ios ]\n    symbols: [ %s ]\n...\n' % (name, ', '.join(symbols)))


def test(work):
    names = ['_moved_here', '_gone_everywhere', '_still_there']
    declare = ''.join('extern int v%d __asm__("%s");' % x for x in enumerate(names))
    build(work / 'cf.dylib', CF, ''.join('int v%d __asm__("%s") = 1;' % x for x in enumerate(names)))
    build(work / 'fo.dylib', FOUNDATION, 'int other = 1;')
    build(work / 'compat.dylib', '/usr/lib/EncoreApps16.dylib', 'int compat = 1;')
    build(work / 'app/Main', '@rpath/Main', declare + 'extern int other; int *use[] = {&v0, &v1, &v2, &other};', work / 'cf.dylib', work / 'fo.dylib')
    for name in ('forced.txt', 'catalog.tsv', 'split-overlays.txt'):
        (work / name).write_text('')
    tbds = work / 'tbds'
    tbds.mkdir()
    tbd(tbds / 'CoreFoundation.tbd', CF, ['_still_there'])
    tbd(tbds / 'Foundation.tbd', FOUNDATION, ['_other', '_moved_here'])
    findings = work / 'findings.tsv'
    findings.write_text(''.join('unresolved\tCoreFoundation\t%s\n' % n for n in names[:2]))
    subprocess.run([TOOL, 'rewrite', work / 'app', work / 'output', work, work / 'compat.dylib', '--tbds', tbds, '--findings', findings], check=True, capture_output=True)
    out = subprocess.run(['xcrun', 'dyld_info', '-fixups', work / 'output/Main'], capture_output=True, text=True, check=True).stdout
    line = {n: next(l for l in out.splitlines() if '/' + n in l) for n in names}
    assert ' Foundation/_moved_here' in line['_moved_here'], out
    assert ' CoreFoundation/_still_there' in line['_still_there'], out
    assert '[weak-import]' in line['_gone_everywhere'], out


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        test(Path(tmp))
    print('Names that moved passed')
