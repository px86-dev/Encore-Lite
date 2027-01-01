#!/usr/bin/env python3
"""Exercise library-only findings in both rewriters without an app or a device."""
import subprocess
import tempfile
from pathlib import Path

from parity_macho import COMPAT, TOOL, macho, ra


def dylib(out, name, source, *links):
    subprocess.run(['clang', '-target', 'arm64-apple-macos13', '-dynamiclib',
                    '-Wl,-fixup_chains,-headerpad,0x400', '-install_name', name, *links, '-x', 'c', '-',
                    '-o', out], input=source, text=True, check=True)


def test(work):
    app = work / 'Example.app'
    app.mkdir()
    ra.IOS16_TBDS = str(work)
    for filename in ('catalog.tsv', 'forced.txt', 'split-overlays.txt'):
        (work / filename).write_text('')
    source = 'int covered, uncovered; int moved __asm__("_$s5Later5moved");'
    client = 'extern int covered, uncovered; extern int moved __asm__("_$s5Later5moved"); void *refs[] = {&covered, &uncovered, &moved};'
    dylib(work / 'compat.dylib', COMPAT, 'int covered;')
    (work / 'libswiftEarlier.dylib.tbd').write_text('_$s5Later5moved\n')
    for label, path in [('system', '/System/Library/Frameworks/Later.framework/Later'),
                        ('bundled', '@rpath/Later.framework/Later')]:
        dylib(work / 'provider.dylib', path, source)
        dylib(app / label, '@rpath/' + label, client, work / 'provider.dylib')
    for case in ('present', 'missing', 'listed', 'forced', 'collision'):
        unavailable = case in ('missing', 'listed')
        if case == 'listed':
            # A saved finding must not supersede known system exports.
            (work / 'Later.tbd').write_text('_covered _uncovered _$s5Later5moved\n')
            ra._tbd_cache.clear()
        findings = work / 'findings.tsv'
        findings.write_text('unavailable\tLater\t\n' if unavailable else '')
        forced = case == 'forced'
        (work / 'forced.txt').write_text('_covered\n' if forced else '')
        collision = case == 'collision'
        if collision:
            findings.write_text('unresolved\tLater\t_covered\noverlay\tLater\t_$s5Later5moved\n')
            (work / 'catalog.tsv').write_text('Later\t_uncovered\n')
        out = work / case
        subprocess.run([TOOL, 'rewrite', app, out, work, work / 'compat.dylib', '--tbds', work,
                        '--findings', findings], check=True)
        for label in ('system', 'bundled'):
            ra.rewrite_macho(app / label, work / 'reference',
                             {('Later', '_uncovered')} if collision else set(),
                             {'Later': {'_covered'}} if collision else {}, {'_covered'}, {'_covered'} if forced else set(), COMPAT,
                             overlay_symbols={'Later': {'_$s5Later5moved'}} if collision else {},
                             unavailable_libs={'Later'} if unavailable else set())
            native = (out / label).read_bytes()
            assert native == (work / 'reference').read_bytes(), (label, unavailable)
            entries = {e['name']: (e['leaf'], e['weak']) for e in macho.parse_imports(native)['entries']}
            if (case == 'missing' or collision) and label == 'system':
                assert entries['_covered'] == ('EncoreApps16', 0), entries
                assert entries['_uncovered'] == ('Later', 1), entries
                assert entries['_$s5Later5moved'] == ('libswiftLater' if collision else 'libswiftEarlier', 0), entries
            elif forced and label == 'system':
                assert entries.pop('_covered') == ('EncoreApps16', 0)
                assert set(entries.values()) == {('Later', 0)}, entries
            else:
                assert '/usr/lib/swift/libswiftLater.dylib' not in macho.parse_imports(native)['ord_libs']
                assert len(entries) == 3 and set(entries.values()) == {('Later', 0)}, entries


def test_unmapped_present(work):
    """Unmapped iOS 16 libraries (Symbols, libswiftObservation) that a newer host ships stay bound when listed."""
    app = work / 'Unmapped.app'
    app.mkdir()
    ra.IOS16_TBDS = str(work)
    for filename in ('catalog.tsv', 'forced.txt', 'split-overlays.txt'):
        (work / filename).write_text('')
    (work / 'findings.tsv').write_text('')
    dylib(work / 'compat.dylib', COMPAT, 'int _sym_added;')
    dylib(work / 'symbols.dylib', '/System/Library/Frameworks/Symbols.framework/Symbols', 'int _sym_existing, _sym_added, _sym_missing;')
    client = 'extern int _sym_existing, _sym_added, _sym_missing; void *refs[] = {&_sym_existing, &_sym_added, &_sym_missing};'
    dylib(app / 'Main', '@rpath/Main', client, work / 'symbols.dylib')
    for has_tbd in (False, True):
        tbd = work / 'Symbols.tbd'
        if has_tbd:
            tbd.write_text('__sym_existing\n')
        elif tbd.exists():
            tbd.unlink()
        ra._tbd_cache.clear()
        out = work / ('unmapped_present' if has_tbd else 'unmapped_absent')
        subprocess.run([TOOL, 'rewrite', app, out, work, work / 'compat.dylib', '--tbds', work,
                        '--findings', work / 'findings.tsv'], check=True)
        ra.rewrite_macho(app / 'Main', work / 'reference', set(), {}, {'__sym_added'}, set(), COMPAT)
        native = (out / 'Main').read_bytes()
        assert native == (work / 'reference').read_bytes(), has_tbd
        entries = {e['name']: (e['leaf'], e['weak']) for e in macho.parse_imports(native)['entries']}
        if has_tbd:
            assert entries['__sym_existing'] == ('Symbols', 0), entries
            assert entries['__sym_added'] == ('EncoreApps16', 0), entries
            assert entries['__sym_missing'] == ('Symbols', 1), entries
        else:
            assert entries['__sym_existing'] == ('Symbols', 1), entries
            assert entries['__sym_added'] == ('EncoreApps16', 0), entries
            assert entries['__sym_missing'] == ('Symbols', 1), entries


def test_uikit_to_swiftui_moved(work):
    """Symbols iOS 26 moved from SwiftUI to UIKit (such as UITraitBridgedEnvironmentKey) resolve back to SwiftUI on iOS 17."""
    app = work / 'Moved.app'
    app.mkdir()
    ra.IOS16_TBDS = str(work)
    for filename in ('catalog.tsv', 'forced.txt', 'split-overlays.txt'):
        (work / filename).write_text('')
    (work / 'findings.tsv').write_text('')
    sym = '_$s7SwiftUI28UITraitBridgedEnvironmentKeyMp'
    dylib(work / 'compat.dylib', COMPAT, 'int _unused;')
    dylib(work / 'uikit.dylib', '/System/Library/Frameworks/UIKit.framework/UIKit',
          'int _ui_ok; int moved __asm__("%s");' % sym)
    client = 'extern int _ui_ok; extern int moved __asm__("%s"); void *refs[] = {&_ui_ok, &moved};' % sym
    dylib(app / 'Main', '@rpath/Main', client, work / 'uikit.dylib')
    (work / 'UIKit.tbd').write_text('__ui_ok\n')
    for in_swiftui in (False, True):
        (work / 'SwiftUI.tbd').write_text((sym + '\n') if in_swiftui else '_other\n')
        ra._tbd_cache.clear()
        out = work / ('moved_ios17' if in_swiftui else 'moved_ios16')
        subprocess.run([TOOL, 'rewrite', app, out, work, work / 'compat.dylib', '--tbds', work,
                        '--findings', work / 'findings.tsv'], check=True)
        ra.rewrite_macho(app / 'Main', work / 'reference', set(), {}, {'__unused'}, set(), COMPAT)
        native = (out / 'Main').read_bytes()
        assert native == (work / 'reference').read_bytes(), in_swiftui
        entries = {e['name']: (e['leaf'], e['weak']) for e in macho.parse_imports(native)['entries']}
        assert entries['__ui_ok'] == ('UIKit', 0), entries
        if in_swiftui:
            assert entries[sym] == ('SwiftUI', 0), entries
            # Re-running against an already-weakened binary also redirects back to SwiftUI.
            (app / 'MainWeak').write_bytes((work / 'moved_ios16/Main').read_bytes())
            out2 = work / 'moved_ios17_again'
            subprocess.run([TOOL, 'rewrite', app, out2, work, work / 'compat.dylib', '--tbds', work,
                            '--findings', work / 'findings.tsv'], check=True)
            ra.rewrite_macho(app / 'MainWeak', work / 'reference_again', set(), {}, {'__unused'}, set(), COMPAT)
            native2 = (out2 / 'MainWeak').read_bytes()
            assert native2 == (work / 'reference_again').read_bytes()
            entries2 = {e['name']: (e['leaf'], e['weak']) for e in macho.parse_imports(native2)['entries']}
            assert entries2[sym][0] == 'SwiftUI', entries2
            (app / 'MainWeak').unlink()
        else:
            assert entries[sym] == ('UIKit', 1), entries


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as folder:
        test(Path(folder))
    with tempfile.TemporaryDirectory() as folder:
        test_unmapped_present(Path(folder))
    with tempfile.TemporaryDirectory() as folder:
        test_uikit_to_swiftui_moved(Path(folder))
    print('Unavailable provider tests passed')
