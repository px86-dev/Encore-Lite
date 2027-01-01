#!/usr/bin/env python3
"""Build the app-neutral variant without private glyph assets or dummy symbol exports.

  build_mobile.py            iOS 16 library -> build/mobile/EncoreApps16.dylib
  build_mobile.py --ios15    iOS 15.6 (19G71) library -> build/ios15/19G71/compat/EncoreApps16.dylib
"""
from pathlib import Path
from hashlib import sha256
import subprocess
import tempfile
import sys
import build_local_compat as base
import compat_symbols



def read_through_slots(lib):
    """shims/mobile/SystemGesture.c: Apple's descriptions are read from the __got. One the linker took from the code would stay the placeholder."""
    slots = {int(line.split()[-1], 16) for line in subprocess.check_output(['xcrun', 'dyld_info', '-fixups', lib], text=True).splitlines()
             if ' __got ' in line and ' rebase ' in line}
    symbols = [line.split() for line in subprocess.check_output(['nm', '-gU', lib], text=True).splitlines()]
    places = {parts[2]: int(parts[0], 16) for parts in symbols if len(parts) == 3}
    for name in (n for names in compat_symbols.SYSTEM_NAMES.values() for n in names):
        kept = name.decode().replace('7SwiftUI', '7ENCOREU', 1) + 'QOMQ'
        if places.get(kept) not in slots:
            raise ValueError(f'{kept} is not read through the __got')


args = [a for a in sys.argv[1:] if a != '--ios15']
ios15 = '--ios15' in sys.argv[1:]
missing_inputs = base.missing_mobile_inputs()
if missing_inputs:
    raise SystemExit(f'Missing {len(missing_inputs)} local mobile build inputs\n' +
                     '\n'.join(str(path) for path in missing_inputs))
if args == ['--check-inputs']:
    print('Local mobile baseline present')
    sys.exit(0)

OUT = base.ROOT / ('build/ios15/19G71/compat' if ios15 else 'build/mobile')
OUT.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(dir=OUT) as tmp:
    lib = base.compile_all(Path(tmp), mobile=True, diagnostics=[Path(d).resolve() for d in args], ios15=ios15)
    exports = set(subprocess.check_output(['nm', '-gjU', lib], text=True).splitlines())
    folders = ('mobile',) if ios15 else ('intents', 'mobile', 'widgets')
    required = {line.split()[0] for folder in folders
                for line in (base.SHIMS / folder / 'aliases.txt').read_text().splitlines() if line.strip()}
    required.update((base.SHIMS / 'mobile/ui-imports.txt').read_text().split())
    if not args:
        # RepresentableTracking.swift goes by this name; the diagnostics look for the view inside it.
        data = lib.read_bytes().replace(b'MessageInputUITextViewRepresentable', b'')
        for marker in (b'EncoreApps unsupported', b'EncoreApps callback', b'EncoreViewTrace', b'LoginScaffold',
                       b'MessageInputUITextView', b'ChatCollectionViewCell', b'ELGraph ',
                       b'ELWindow ', b'ELScene ', b'ELAsset ', b'encoreNoteTrace'):
            if marker in data:
                raise ValueError(f'Diagnostic code in release build: {marker!r}')
    required.update({'_$ss20__StaticArrayStorageCN', '_swift_getTypeByMangledNameInContext2'})
    if not ios15:
        required.update({'_$s10AppIntents18LiveActivityIntentMp', '_$s10AppIntents18LiveActivityIntentPAA06SystemE0Tb'})
    missing = required - exports
    if missing:
        raise ValueError(sorted(missing))
    # A function that returns "some View" comes with a description of that type, under the same name. Without it an app has the
    # function and a null type, and ends when the view is shown.
    functions = sorted(n for n in exports if n.startswith('_$s') and n.endswith(('F', 'vg', 'FZ', 'vgZ')) and 'Q' in n)
    names = subprocess.run(['xcrun', 'swift-demangle', '--compact'], input='\n'.join(functions), capture_output=True, text=True, check=True).stdout.splitlines()
    system = (base.ROOT / 'build/sdk131/ios16_tbds/SwiftUI.tbd').read_text()
    typeless = []
    for name, text in zip(functions, names):
        if not text.endswith(('-> some', ': some')):
            continue
        described = {name + 'QOMQ', name.removesuffix('Z').removesuffix('vg') + 'vp' + ('Z' if name.endswith('Z') else '') + 'QOMQ'}
        if not described & exports and not any(d[1:] in system for d in described):
            typeless.append(text)
    if typeless:
        raise ValueError('Functions without their result type: ' + '; '.join(typeless))
    read_through_slots(lib)
    subprocess.run(['codesign', '--verify', '--strict', lib], check=True)
    print(sha256(lib.read_bytes()).hexdigest(), len(exports), 'exports')
    lib.replace(OUT / 'EncoreApps16.dylib')
