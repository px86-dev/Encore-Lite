#!/usr/bin/env python3
"""Names that EncoreApps16 and an iOS 16 library both have. Those that it only has for phones before iOS 16.4 are the system's where that
has them, also in an app that was given ours before. The listed ones are ours in every program."""
import subprocess
import sys
import tempfile
from pathlib import Path
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import build  # noqa: E402
from moved_names import TOOL, build as library, tbd  # noqa: E402
from parity_macho import COMPAT, macho  # noqa: E402

LATER = '_$s8MusicKit0A7LibraryC5ErrorOMa'                  # MusicLibrary.Error, shims/older16/MusicError.s
TYPE = '_$s8PhotosUI14PHPickerFilterVMa'
SYSTEM = '/System/Library/Frameworks/MusicKit.framework/MusicKit'

build.dsc = SimpleNamespace(Cache=lambda path: SimpleNamespace(by_path={SYSTEM: None}))
build.rewrite_app = SimpleNamespace(load_exports=lambda path: {LATER, TYPE, '_ours'}, ios16_exports=lambda path: {'_known'})
build.build_ios16_tbds = SimpleNamespace(CACHE='', wanted=lambda path: True, exports=lambda cache, path: {LATER, TYPE, '_known'})
names = build.own_versions().decode()
assert names == '%s\t%s\n' % (SYSTEM, TYPE), names


def test(work):
    """An app patched while the list still had MusicLibrary.Error in it."""
    listed = '_$s8MusicKit6ListedVMa'
    declare = ''.join('extern int v%d __asm__("%s");' % x for x in enumerate((LATER, listed)))
    define = declare.replace('extern ', '').replace(');', ') = 1;')
    library(work / 'music.dylib', SYSTEM, 'int other = 1;')
    library(work / 'compat.dylib', COMPAT, define)
    library(work / 'app/Main', '@rpath/Main', declare + 'extern int other; int *use[] = {&v0, &v1, &other};', work / 'compat.dylib', work / 'music.dylib')
    for name in ('forced.txt', 'split-overlays.txt'):
        (work / name).write_text('')
    (work / 'catalog.tsv').write_text('%s\t%s\n' % (SYSTEM, listed))
    (work / 'tbds').mkdir()
    tbd(work / 'tbds/MusicKit.tbd', SYSTEM, ['_other', LATER, listed])
    subprocess.run([TOOL, 'rewrite', work / 'app', work / 'output', work, work / 'compat.dylib', '--tbds', work / 'tbds', '--again', 'yes'], check=True, capture_output=True)
    found = {e['name']: e['leaf'] for e in macho.parse_imports((work / 'output/Main').read_bytes())['entries']}
    assert found == {LATER: 'MusicKit', listed: 'EncoreApps16', '_other': 'MusicKit'}, found


with tempfile.TemporaryDirectory() as tmp:
    test(Path(tmp))
print('Names that both have passed')
