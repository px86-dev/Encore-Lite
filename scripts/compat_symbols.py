"""Resolve local Swift implementations before linking fallback symbols."""
from pathlib import Path
import re
import struct
import subprocess


def swiftui_name(symbol):
    # Swift abbreviates repeated module/type names in conformances. Map only
    # known spellings, then require an exact match in the local import list.
    if re.match(r'^_\$s11EncoreViews(19ReplaceSymbolEffect|21AutomaticSymbolEffect|19SymbolEffectOptions)', symbol):
        return (symbol.replace('11EncoreViews', '7Symbols')
                .replace('VAA0dE0AAMc', 'VAA0cD0AAMc')
                .replace('05MagicC0', '05MagicB0').replace('05wholeD0', '05wholeC0'))
    for old, new in [
        ('7SwiftUI0C0AAMc', 'AA0C0AAMc'),
        ('7SwiftUI04ViewF0AAMc', 'AA04ViewF0AAMc'), ('7SwiftUI0E0AAMc', 'AA0E0AAMc'),
        ('7SwiftUI0F0AAMc', 'AA0F0AAMc'), ('7SwiftUI12ViewModifierAAMc', 'AA12ViewModifierAAMc'),
        ('7SwiftUI04ViewE0AAMc', 'AA04ViewE0AAMc'), ('11EncoreViews', '7SwiftUI'),
        ('7SwiftUI4ViewAAMc', 'AA4ViewAAMc'), ('V3key7SwiftUI0C10', 'V3keyAA0C10'),
        ('V9modifiers7SwiftUI14', 'V9modifiersAA14')
    ]:
        symbol = symbol.replace(old, new)
    return symbol


# Functions that iOS 16 has and the library replaces under the same name, while it still calls Apple's: by the object that does.
SYSTEM_NAMES = {'views.o': [b'_$s7SwiftUI4ViewPAAE19highPriorityGesture_9includingQrqd___AA0F4MaskVtAA0F0Rd__lF'],
                'swiftui.o': [b'_$s7SwiftUI4ViewPAAE12drawingGroup6opaque9colorModeQrSb_AA014ColorRenderingH0OtF']}

renamed_objects = set()


def keep_system_names(obj, names=None):
    """Rename the object's own uses of SYSTEM_NAMES, which shims/mobile/SystemGesture.c leads to SwiftUI."""
    names = names or SYSTEM_NAMES[Path(obj).name]
    data = bytearray(Path(obj).read_bytes())
    offset, count = 32, struct.unpack_from('<I', data, 16)[0]
    for _ in range(count):
        command, size = struct.unpack_from('<II', data, offset)
        if command == 2:        # LC_SYMTAB
            symbols, number, strings, length = struct.unpack_from('<4I', data, offset + 8)
        offset += size
    renamed = 0
    for i in range(number):
        name, kind = struct.unpack_from('<IB', data, symbols + 16 * i)
        start = strings + name
        text = bytes(data[start:data.index(0, start)])
        if kind & 0xe == 0 and any(text in (n, n + b'QOMQ') for n in names):
            data[start:start + len(text)] = text.replace(b'7SwiftUI', b'7ENCOREU', 1)
            renamed += 1
    if renamed != 2 * len(names):
        raise ValueError(f'{renamed} uses of system names, expected {2 * len(names)}')
    Path(obj).write_bytes(bytes(data))
    renamed_objects.add(Path(obj).name)


def check_system_names():
    """Each object of SYSTEM_NAMES was renamed. One that was not asks for its own replacement and calls itself without end (ChatGPT, JetBlue, McDonald's)."""
    if renamed_objects != set(SYSTEM_NAMES):
        raise ValueError(f'{sorted(set(SYSTEM_NAMES) - renamed_objects)} call their own replacements, not SwiftUI')


def resolve(shims, baseline, work, *, mobile=False):
    code = '\n'.join(path.read_text() for path in sorted((shims / 'subviews').glob('*.swift')))
    code += '\n' + (shims / 'extensions/ext.swift').read_text()
    opaque = re.findall(r'@_silgen_name\("([^"]+)"\)\s+public func (encore\w+)\b', code)
    overrides = re.findall(r'mapped_name\("([^"]+)"\)\s+public nonisolated func (encore\w+)\b', code)
    symbols = []
    for name in ['views.o', 'ext.o']:
        symbols.extend(subprocess.check_output(['nm', '-gjU', work / name], text=True).splitlines())
    symbols.extend(re.findall(r'__asm__\("([^"]+)"\)', (shims / 'subviews/Traits.c').read_text()))
    stubs = '' if mobile else (baseline / 'encorecompat/stubs.s').read_text()
    mobile_targets = set((shims / 'mobile/ui-imports.txt').read_text().split()) if mobile else set()
    aliases = []
    for symbol in symbols:
        target = swiftui_name(symbol)
        if symbol.endswith('QOMQ'):
            for original, function in opaque:
                if f'{len(function)}{function}' in symbol:
                    target = '_' + original + 'QOMQ'
        if symbol.endswith('lF'):
            for original, function in overrides:
                if function in symbol:
                    target = '_' + original
        start = stubs.find('.globl ' + target + '\n')
        if start < 0 and target not in mobile_targets and not target.endswith(('ContainerValueKeyP07defaultD00D0QzvgZTq', '09ContainerA3KeyPTl')):
            continue
        if target != symbol:
            aliases.append(f'.globl {target}\n.set {target}, {symbol}\n')
        if start >= 0:
            end = stubs.find('.p2align', start)
            stubs = stubs[:start] + (stubs[end:] if end >= 0 else '')
    (work / 'stubs.s').write_text(stubs)
    (work / 'aliases.s').write_text(''.join(aliases))
    print(f'Mapped {len(aliases)} compatibility symbols')
