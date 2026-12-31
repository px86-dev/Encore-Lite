"""Synthetic and fixture smoke tests for scripts/ios13_image.py."""
from pathlib import Path
import struct
import sys
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts'))
import ios13_image
from ios13_image import inspect_image

MH_MAGIC_64 = 0xFEEDFACF
FAT_MAGIC = 0xCAFEBABE
FAT_MAGIC_64 = 0xCAFEBABF
CPU_TYPE_ARM64 = 0x0100000C
CPU_TYPE_X86_64 = 0x01000007
LC_SYMTAB = 0x02
LC_LOAD_DYLIB = 0x0C
LC_LOAD_WEAK_DYLIB = 0x80000018
LC_REEXPORT_DYLIB = 0x8000001F
LC_LAZY_LOAD_DYLIB = 0x20
LC_LOAD_UPWARD_DYLIB = 0x80000023
LC_SEGMENT_64 = 0x19
LC_ENCRYPTION_INFO_64 = 0x2C
LC_DYLD_INFO_ONLY = 0x80000022
LC_VERSION_MIN_MACOSX = 0x24
LC_VERSION_MIN_IPHONEOS = 0x25
LC_BUILD_VERSION = 0x32
LC_DYLD_CHAINED_FIXUPS = 0x80000034


def align(value, boundary):
    return (value + boundary - 1) & ~(boundary - 1)


def uleb(value):
    out = bytearray()
    while True:
        byte = value & 0x7F
        value >>= 7
        if value:
            out.append(byte | 0x80)
        else:
            out.append(byte)
            return bytes(out)


class Blob:
    def __init__(self):
        self.data = bytearray()
        self.rel = {}

    def add(self, name, data, boundary=8):
        self.data.extend(b'\0' * ((-len(self.data)) % boundary))
        self.rel[name] = len(self.data)
        self.data.extend(data)
        return self.rel[name]


def dylib_cmd(path, command=LC_LOAD_DYLIB):
    raw = path.encode('utf-8') + b'\0'
    raw += b'\0' * ((-len(raw)) % 8)
    return struct.pack('<IIIIII', command, 24 + len(raw), 24, 0, 0, 0) + raw


def build_version_cmd(minos=0x000D0100, platform=2, tools=0, size=None):
    if size is None:
        size = 24 + 8 * tools
    data = struct.pack('<IIIIII', LC_BUILD_VERSION, size, platform, minos, 0, tools)
    return data + b'\0' * max(0, size - len(data))


def version_min_cmd(version=0x000D0100, command=LC_VERSION_MIN_IPHONEOS, size=16):
    data = struct.pack('<IIII', command, size, version, 0)
    return data + b'\0' * max(0, size - len(data))


def encryption_cmd(cryptid):
    return struct.pack('<IIIIII', LC_ENCRYPTION_INFO_64, 24, 0, 0, cryptid, 0)


def segment_cmd(nsects=0, size=None):
    if size is None:
        size = 72 + 80 * nsects
    data = struct.pack('<II16sQQQQiiII', LC_SEGMENT_64, size, b'__TEXT',
                       0, 0, 0, 0, 0, 0, nsects, 0)
    return data + b'\0' * max(0, size - len(data))


def make_image(commands_builder, blob=b'', cputype=CPU_TYPE_ARM64, subtype=0):
    probe = commands_builder(0)
    ncmds = len(probe)
    sizeofcmds = sum(len(command) for command in probe)
    base = align(32 + sizeofcmds, 8)
    commands = commands_builder(base)
    if len(commands) != ncmds or sum(len(c) for c in commands) != sizeofcmds:
        raise AssertionError('command builder changed length with base offset')
    data = bytearray(struct.pack('<8I', MH_MAGIC_64, cputype, subtype, 2,
                                 ncmds, sizeofcmds, 0, 0))
    data.extend(b''.join(commands))
    data.extend(b'\0' * (base - len(data)))
    data.extend(blob)
    return bytes(data)


def make_fat(slices, fat64=False):
    entry_size = 32 if fat64 else 20
    count = len(slices)
    cursor = align(8 + count * entry_size, 8)
    entries = []
    out = bytearray(cursor)
    for cputype, subtype, payload in slices:
        offset = cursor
        out.extend(payload)
        entries.append((cputype, subtype, offset, len(payload)))
        cursor = len(out)
        out.extend(b'\0' * ((-cursor) % 8))
        cursor = len(out)
    out[:8] = struct.pack('>II', FAT_MAGIC_64 if fat64 else FAT_MAGIC, count)
    pos = 8
    for cputype, subtype, offset, size in entries:
        if fat64:
            out[pos:pos + 32] = struct.pack('>IIQQII', cputype, subtype,
                                            offset, size, 3, 0)
            pos += 32
        else:
            out[pos:pos + 20] = struct.pack('>IIIII', cputype, subtype,
                                            offset, size, 3)
            pos += 20
    return bytes(out)


def chained_blob(imports, imports_format=1, formats=(2,)):
    """Build a chained-fixup blob plus offsets used by malformed tests."""
    symbols = bytearray(b'\0')
    name_offsets = []
    for _libord, _weak, name in imports:
        name_offsets.append(len(symbols))
        symbols.extend(name.encode('utf-8') + b'\0')
    table = bytearray()
    for (libord, weak, _name), nameoff in zip(imports, name_offsets):
        if imports_format in (1, 2):
            word = libord | (int(bool(weak)) << 8) | (nameoff << 9)
            if imports_format == 1:
                table.extend(struct.pack('<I', word))
            else:
                table.extend(struct.pack('<Ii', word, 0))
        elif imports_format == 3:
            word = libord | (int(bool(weak)) << 16) | (nameoff << 32)
            table.extend(struct.pack('<Qq', word, 0))
        else:
            table.extend(struct.pack('<I', 1 | (nameoff << 9)))
    seg_count = len(formats)
    table_end = 4 + 4 * seg_count
    next_rel = align(table_end, 8)
    rels = []
    seg_data = bytearray()
    for pointer_format in formats:
        rels.append(next_rel)
        seg = struct.pack('<IHHQIH', 24, 0x4000, pointer_format, 0, 0, 1)
        seg += struct.pack('<H', 0)
        seg_data.extend(seg)
        next_rel += len(seg)
    starts_off = 32
    starts = bytearray(struct.pack('<I', seg_count))
    for rel in rels:
        starts.extend(struct.pack('<I', rel))
    starts.extend(b'\0' * (align(table_end, 8) - len(starts)))
    starts.extend(seg_data)
    imports_off = align(starts_off + len(starts), 8)
    symbols_off = imports_off + len(table)
    blob = bytearray(symbols_off + len(symbols))
    blob[:28] = struct.pack('<7I', 0, starts_off, imports_off, symbols_off,
                            len(imports), imports_format, 0)
    blob[starts_off:starts_off + len(starts)] = starts
    blob[imports_off:imports_off + len(table)] = table
    blob[symbols_off:] = symbols
    meta = {
        'starts_off': starts_off,
        'imports_off': imports_off,
        'symbols_off': symbols_off,
        'seg_abs': starts_off + rels[0] if rels else None,
    }
    return bytes(blob), meta


def chained_image(imports, imports_format=1, formats=(2,), loads=()):
    blob = Blob()
    fix_blob, _meta = chained_blob(imports, imports_format, formats)
    blob.add('fix', fix_blob)

    def commands(base):
        result = [dylib_cmd(path) for path in loads]
        result.append(struct.pack('<4I', LC_DYLD_CHAINED_FIXUPS, 16,
                                  base + blob.rel['fix'], len(fix_blob)))
        return result

    return make_image(commands, bytes(blob.data))


def make_symtab_entries(undefined, defined=()):
    strings = bytearray(b'\0')
    entries = []
    for item in undefined:
        name, weak = item[0], item[1]
        ordinal = item[2] if len(item) > 2 else 0
        offset = len(strings)
        strings.extend(name.encode('utf-8') + b'\0')
        n_desc = (0x40 if weak else 0) | ((ordinal & 0xFF) << 8)
        entries.append(struct.pack('<IBBHQ', offset, 0x01, 0, n_desc, 0))
    for name in defined:
        offset = len(strings)
        strings.extend(name.encode('utf-8') + b'\0')
        entries.append(struct.pack('<IBBHQ', offset, 0x0F, 1, 0, 0x1000))
    return len(entries), b''.join(entries), bytes(strings)


def bind_ops(ordinal, symbol, flags=0, ordinal_imm=False, do=b'\x90'):
    ops = b'\x70' + uleb(0)
    if ordinal_imm:
        ops += bytes([0x10 | (ordinal & 0x0F)])
    else:
        ops += b'\x20' + uleb(ordinal)
    ops += bytes([0x40 | flags]) + symbol.encode('utf-8') + b'\0'
    ops += do
    return ops


def classic_image(bind=b'', lazy=b'', loads=(), undefined=None, defined=(),
                  include_dyld_info=True):
    blob = Blob()
    if bind:
        blob.add('bind', bind)
    if lazy:
        blob.add('lazy', lazy)
    sym_count = 0
    if undefined is not None:
        sym_count, syms, strings = make_symtab_entries(undefined, defined)
        blob.add('syms', syms, 8)
        blob.add('strs', strings, 1)

    def commands(base):
        result = [dylib_cmd(path) for path in loads]
        if include_dyld_info:
            result.append(struct.pack(
                '<12I', LC_DYLD_INFO_ONLY, 48,
                0, 0,
                base + blob.rel['bind'] if bind else 0, len(bind),
                0, 0,
                base + blob.rel['lazy'] if lazy else 0, len(lazy),
                0, 0))
        if undefined is not None:
            result.append(struct.pack(
                '<6I', LC_SYMTAB, 24,
                base + blob.rel['syms'], sym_count,
                base + blob.rel['strs'], len(strings)))
        return result

    return make_image(commands, bytes(blob.data))


def import_tuples(result):
    return [(entry['symbol'], entry['provider'], entry['weak'])
            for entry in result['imports']]


class MetadataTests(unittest.TestCase):
    def test_exact_keys_metadata_loads_and_none_fixups(self):
        commands = [
            dylib_cmd('/System/Library/Frameworks/Foundation.framework/Foundation'),
            dylib_cmd('/System/Library/Frameworks/UIKit.framework/UIKit',
                      LC_LOAD_WEAK_DYLIB),
            dylib_cmd('@rpath/Extra.dylib', LC_REEXPORT_DYLIB),
            dylib_cmd('/usr/lib/libz.1.dylib', LC_LAZY_LOAD_DYLIB),
            dylib_cmd('/usr/lib/libSystem.B.dylib', LC_LOAD_UPWARD_DYLIB),
            build_version_cmd(0x000D0102),
            encryption_cmd(1),
            segment_cmd(),
        ]
        result = inspect_image(make_image(lambda base: commands))
        self.assertEqual(set(result), {
            'min_os', 'encrypted', 'fixups', 'pointer_formats',
            'loads', 'imports', 'warnings'})
        self.assertEqual(result['min_os'], '13.1.2')
        self.assertIs(result['encrypted'], True)
        self.assertEqual(result['fixups'], 'none')
        self.assertEqual(result['pointer_formats'], [])
        self.assertEqual(result['loads'], [
            {'path': '/System/Library/Frameworks/Foundation.framework/Foundation',
             'weak': False},
            {'path': '/System/Library/Frameworks/UIKit.framework/UIKit', 'weak': True},
            {'path': '@rpath/Extra.dylib', 'weak': False},
            {'path': '/usr/lib/libz.1.dylib', 'weak': False},
            {'path': '/usr/lib/libSystem.B.dylib', 'weak': False},
        ])
        self.assertEqual(result['imports'], [])
        self.assertEqual(result['warnings'], [])

    def test_version_min_missing_min_os_and_decrypted_flags(self):
        image = make_image(lambda base: [
            version_min_cmd(0x000E0000),
            encryption_cmd(0),
        ])
        result = inspect_image(image)
        self.assertEqual(result['min_os'], '14.0')
        self.assertIs(result['encrypted'], False)
        empty = inspect_image(make_image(lambda base: []))
        self.assertIsNone(empty['min_os'])
        self.assertIs(empty['encrypted'], False)
        self.assertEqual(empty['fixups'], 'none')
        self.assertEqual(empty['imports'], [])
        self.assertEqual(empty['warnings'], [])

    def test_no_input_mutation_for_bytearray(self):
        original = make_image(lambda base: [dylib_cmd('/usr/lib/libSystem.B.dylib')])
        mutable = bytearray(original)
        result = inspect_image(mutable)
        self.assertEqual(bytes(mutable), original)
        self.assertEqual(result['loads'][0]['path'], '/usr/lib/libSystem.B.dylib')

    def test_rejects_non_arm64_arm64e_and_unsupported_platforms(self):
        cases = [
            b'',
            b'\xcf\xfa\xed\xfe',
            struct.pack('<8I', 0xFEEDFACE, CPU_TYPE_ARM64, 0, 2, 0, 0, 0, 0),
            struct.pack('<8I', MH_MAGIC_64, CPU_TYPE_X86_64, 0, 2, 0, 0, 0, 0),
            struct.pack('<8I', MH_MAGIC_64, CPU_TYPE_ARM64, 2, 2, 0, 0, 0, 0),
            make_image(lambda base: [build_version_cmd(platform=1)]),
            make_image(lambda base: [version_min_cmd(command=LC_VERSION_MIN_MACOSX)]),
        ]
        for data in cases:
            with self.assertRaises(ValueError):
                inspect_image(data)
        with self.assertRaises(ValueError):
            inspect_image('not bytes')
        with self.assertRaises(ValueError):
            inspect_image(None)

    def test_fat_and_fat64_select_arm64_subtype_zero_not_arm64e(self):
        arm64e = make_image(
            lambda base: [dylib_cmd('/arm64e'), build_version_cmd(0x000F0000)],
            subtype=2)
        x86 = make_image(lambda base: [dylib_cmd('/x86')], cputype=CPU_TYPE_X86_64)
        arm64 = make_image(
            lambda base: [dylib_cmd('/arm64'), build_version_cmd(0x000D0100)])
        for fat64 in (False, True):
            fat = make_fat([
                (CPU_TYPE_ARM64, 2, arm64e),
                (CPU_TYPE_X86_64, 0, x86),
                (CPU_TYPE_ARM64, 0, arm64),
            ], fat64=fat64)
            result = inspect_image(fat)
            self.assertEqual(result['min_os'], '13.1')
            self.assertEqual(result['loads'], [{'path': '/arm64', 'weak': False}])
        only_e = make_fat([(CPU_TYPE_ARM64, 2, arm64e)], fat64=False)
        with self.assertRaises(ValueError):
            inspect_image(only_e)
        only_e64 = make_fat([(CPU_TYPE_ARM64, 2, arm64e)], fat64=True)
        with self.assertRaises(ValueError):
            inspect_image(only_e64)

    def test_malformed_fat_headers(self):
        valid = make_image(lambda base: [dylib_cmd('/a')])
        cases = [
            struct.pack('>II', FAT_MAGIC, 0) + b'\0' * 40,
            struct.pack('>II', FAT_MAGIC, 0xFFFFFFFF) + b'\0' * 40,
            struct.pack('>II', FAT_MAGIC, 1) +
            struct.pack('>IIIII', CPU_TYPE_ARM64, 0, 28, len(valid) + 1, 0) + valid,
            struct.pack('>II', FAT_MAGIC, 1) +
            struct.pack('>IIIII', CPU_TYPE_ARM64, 0, 64, 0, 0),
            struct.pack('>II', FAT_MAGIC_64, 1) +
            struct.pack('>IIQQII', CPU_TYPE_ARM64, 0, 64, 0, 0, 0),
        ]
        for data in cases:
            with self.assertRaises(ValueError):
                inspect_image(data)


class ChainedTests(unittest.TestCase):
    def test_formats_1_2_3_resolve_ordinals_and_weak(self):
        loads = [
            '/System/Library/Frameworks/Foundation.framework/Foundation',
            '/System/Library/Frameworks/UIKit.framework/UIKit',
            '/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation',
        ]
        imports = [
            (1, False, '_strong'),
            (2, True, '_weak'),
            (99, False, '_unknown_ordinal'),
            (0, True, '_self_lookup'),
        ]
        expected = [
            {'symbol': '_strong', 'provider': loads[0], 'weak': False},
            {'symbol': '_weak', 'provider': loads[1], 'weak': True},
            {'symbol': '_unknown_ordinal', 'provider': None, 'weak': False},
            {'symbol': '_self_lookup', 'provider': None, 'weak': True},
        ]
        for imports_format in (1, 2, 3):
            with self.subTest(imports_format=imports_format):
                image = chained_image(imports, imports_format=imports_format,
                                      formats=(2,), loads=loads)
                result = inspect_image(image)
                self.assertEqual(result['fixups'], 'chained')
                self.assertEqual(result['pointer_formats'], [2])
                self.assertEqual(result['loads'],
                                 [{'path': path, 'weak': False} for path in loads])
                self.assertEqual(result['imports'], expected)
                self.assertEqual(result['warnings'], [])

    def test_pointer_formats_are_sorted_and_unique_across_segments(self):
        image = chained_image([(1, False, '_one')], formats=(6, 2, 6),
                              loads=['/A'])
        result = inspect_image(image)
        self.assertEqual(result['pointer_formats'], [2, 6])
        self.assertEqual(result['imports'],
                         [{'symbol': '_one', 'provider': '/A', 'weak': False}])

    def test_chained_symtab_gap_warns_and_adds_fallback(self):
        blob = Blob()
        fix_blob, _meta = chained_blob([(1, False, '_present')], 1, (2,))
        blob.add('fix', fix_blob)
        sym_count, syms, strings = make_symtab_entries(
            [('_present', False), ('_missing', True)])
        blob.add('syms', syms, 8)
        blob.add('strs', strings, 1)

        def commands(base):
            return [
                dylib_cmd('/Framework'),
                struct.pack('<4I', LC_DYLD_CHAINED_FIXUPS, 16,
                            base + blob.rel['fix'], len(fix_blob)),
                struct.pack('<6I', LC_SYMTAB, 24,
                            base + blob.rel['syms'], sym_count,
                            base + blob.rel['strs'], len(strings)),
            ]

        result = inspect_image(make_image(commands, bytes(blob.data)))
        self.assertEqual(import_tuples(result), [
            ('_present', '/Framework', False),
            ('_missing', None, True),
        ])
        self.assertTrue(any('incomplete import coverage' in w
                            for w in result['warnings']))

    def test_symtab_fallback_uses_library_ordinal_for_provider(self):
        blob = Blob()
        fix_blob, _meta = chained_blob([(1, False, '_present')], 1, (2,))
        blob.add('fix', fix_blob)
        loads = ['/Framework', '/WeakFramework']
        sym_count, syms, strings = make_symtab_entries(
            [('_present', False), ('_weak_fallback', True, 2),
             ('_special_ordinal', False, 0xFE)])
        blob.add('syms', syms, 8)
        blob.add('strs', strings, 1)

        def commands(base):
            return [
                dylib_cmd(loads[0]),
                dylib_cmd(loads[1], LC_LOAD_WEAK_DYLIB),
                struct.pack('<4I', LC_DYLD_CHAINED_FIXUPS, 16,
                            base + blob.rel['fix'], len(fix_blob)),
                struct.pack('<6I', LC_SYMTAB, 24,
                            base + blob.rel['syms'], sym_count,
                            base + blob.rel['strs'], len(strings)),
            ]

        result = inspect_image(make_image(commands, bytes(blob.data)))
        self.assertEqual(import_tuples(result), [
            ('_present', loads[0], False),
            ('_weak_fallback', loads[1], True),
            ('_special_ordinal', None, False),
        ])

    def test_malformed_chained_headers_starts_imports_and_strings(self):
        valid_blob, meta = chained_blob([(1, False, '_one')], 1, (2,))
        imports_off = meta['imports_off']
        starts_off = meta['starts_off']
        seg_abs = meta['seg_abs']

        def replace(old, new, offset=0):
            return old[:offset] + new + old[offset + len(new):]

        def patch_blob(blob):
            return make_image(
                lambda base: [
                    dylib_cmd('/A'),
                    struct.pack('<4I', LC_DYLD_CHAINED_FIXUPS, 16,
                                base, len(blob)),
                ], blob)

        bad_blobs = []
        bad_blobs.append(('version', replace(valid_blob, struct.pack('<I', 1), 0)))
        bad_blobs.append(('symbols_format', replace(
            valid_blob, struct.pack('<I', 1), 24)))
        bad_blobs.append(('imports_format', replace(
            valid_blob, struct.pack('<I', 4), 20)))
        bad_blobs.append(('imports_count_huge', replace(
            valid_blob, struct.pack('<I', 0xFFFFFFFF), 16)))
        bad_blobs.append(('starts_offset_low', replace(
            valid_blob, struct.pack('<I', 4), 4)))
        bad_blobs.append(('starts_offset_high', replace(
            valid_blob, struct.pack('<I', len(valid_blob) + 4), 4)))
        bad_blobs.append(('seg_count_huge', replace(
            valid_blob, struct.pack('<I', 0xFFFFFFFF), starts_off)))
        bad_blobs.append(('seg_offset_out_of_range', replace(
            valid_blob, struct.pack('<I', len(valid_blob)), starts_off + 4)))
        bad_blobs.append(('seg_size_small', replace(
            valid_blob, struct.pack('<I', 10), seg_abs)))
        bad_blobs.append(('seg_size_large', replace(
            valid_blob, struct.pack('<I', len(valid_blob)), seg_abs)))
        bad_blobs.append(('page_count_huge', replace(
            valid_blob, struct.pack('<H', 100), seg_abs + 20)))
        bad_blobs.append(('page_size_zero', replace(
            valid_blob, struct.pack('<H', 0), seg_abs + 4)))
        bad_blobs.append(('page_start_out_of_page', replace(
            valid_blob, struct.pack('<H', 0x7FFF), seg_abs + 22)))
        bad_blobs.append(('import_name_offset', replace(
            valid_blob, struct.pack('<I', 1 | (0x7FFFFF << 9)), imports_off)))
        bad_blobs.append(('empty_symbol', replace(
            valid_blob, b'\0', meta['symbols_off'] + 1)))
        bad_blobs.append(('unterminated_symbol', valid_blob[:-1]))
        for label, blob in bad_blobs:
            with self.subTest(case=label):
                with self.assertRaises(ValueError):
                    inspect_image(patch_blob(blob))

    def test_malformed_chained_symbol_offset_and_table_bounds(self):
        valid_blob, meta = chained_blob([(1, False, '_one')], 1, (2,))
        # Point the symbol table at the end of the blob.
        blob = bytearray(valid_blob)
        struct.pack_into('<I', blob, 12, len(blob))
        image = make_image(lambda base: [
            dylib_cmd('/A'),
            struct.pack('<4I', LC_DYLD_CHAINED_FIXUPS, 16, base, len(blob)),
        ], bytes(blob))
        with self.assertRaises(ValueError):
            inspect_image(image)
        # Truncate the import table by claiming a larger width/count.
        blob = bytearray(valid_blob)
        struct.pack_into('<I', blob, 16, 2)
        image = make_image(lambda base: [
            dylib_cmd('/A'),
            struct.pack('<4I', LC_DYLD_CHAINED_FIXUPS, 16, base, len(blob)),
        ], bytes(blob))
        with self.assertRaises(ValueError):
            inspect_image(image)


class ClassicTests(unittest.TestCase):
    def test_regular_and_lazy_binds_resolve_ordinals_weak_and_special(self):
        loads = [
            '/System/Library/Frameworks/Foundation.framework/Foundation',
            '/System/Library/Frameworks/UIKit.framework/UIKit',
            '/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation',
        ]
        regular = bytearray()
        regular.extend(bind_ops(1, '_regular_a'))
        regular.extend(bind_ops(2, '_weak_b', flags=1))
        regular.extend(b'\x3E' + b'\x40' + b'_flat\0' + b'\x90')
        regular.extend(bind_ops(3, '_regular_c'))
        regular.extend(bind_ops(1, '_regular_a'))
        # ADD_ADDR and immediate-scaled variants exercise the remaining bind opcodes.
        regular.extend(b'\x11\x40' + b'_scaled\0' + b'\x90\xB1')
        regular.extend(b'\x11\x40' + b'_added\0' + b'\x90\xA0' + uleb(8))
        regular.extend(b'\xC0' + uleb(2) + uleb(8))
        regular.extend(b'\x00')
        lazy = bytearray()
        lazy.extend(bind_ops(2, '_lazy_d', ordinal_imm=True))
        lazy.extend(b'\x00')
        lazy.extend(bind_ops(1, '_lazy_weak', flags=1, ordinal_imm=True))
        lazy.extend(b'\x00')
        image = classic_image(bind=bytes(regular), lazy=bytes(lazy),
                              loads=loads)
        result = inspect_image(image)
        self.assertEqual(result['fixups'], 'classic')
        self.assertEqual(result['pointer_formats'], [])
        self.assertEqual(import_tuples(result), [
            ('_regular_a', loads[0], False),
            ('_weak_b', loads[1], True),
            ('_flat', None, False),
            ('_regular_c', loads[2], False),
            ('_scaled', loads[0], False),
            ('_added', loads[0], False),
            ('_lazy_d', loads[1], False),
            ('_lazy_weak', loads[0], True),
        ])
        self.assertEqual(result['warnings'], [])

    def test_classic_symtab_fallback_when_bind_streams_absent(self):
        loads = ['/System/Library/Frameworks/Foundation.framework/Foundation']
        image = classic_image(
            loads=loads,
            undefined=[('_fallback', False), ('_weak_fallback', True)],
            defined=['_defined_local'])
        result = inspect_image(image)
        self.assertEqual(result['fixups'], 'classic')
        self.assertEqual(import_tuples(result), [
            ('_fallback', None, False),
            ('_weak_fallback', None, True),
        ])
        self.assertTrue(any('incomplete import coverage' in w
                            for w in result['warnings']))

    def test_no_fixups_uses_symtab_fallback_with_warning(self):
        image = classic_image(
            loads=['/A'], include_dyld_info=False,
            undefined=[('_only_symtab', True)])
        result = inspect_image(image)
        self.assertEqual(result['fixups'], 'none')
        self.assertEqual(import_tuples(result), [('_only_symtab', None, True)])
        self.assertTrue(any('incomplete import coverage' in w
                            for w in result['warnings']))

    def test_classic_missing_bind_data_and_absent_symtab_warns(self):
        image = classic_image(loads=['/A'], include_dyld_info=True)
        result = inspect_image(image)
        self.assertEqual(result['fixups'], 'classic')
        self.assertEqual(result['imports'], [])
        self.assertTrue(any('incomplete import coverage' in w
                            for w in result['warnings']))

    def test_partial_classic_coverage_adds_symtab_missing(self):
        loads = ['/System/Library/Frameworks/Foundation.framework/Foundation']
        image = classic_image(
            bind=bind_ops(1, '_bound') + b'\x00', loads=loads,
            undefined=[('_bound', False), ('_missing', True)])
        result = inspect_image(image)
        self.assertEqual(import_tuples(result), [
            ('_bound', loads[0], False),
            ('_missing', None, True),
        ])
        self.assertTrue(any('incomplete import coverage' in w
                            for w in result['warnings']))

    def test_malformed_bind_opcodes_and_ranges_raise(self):
        loads = ['/A']
        bad_streams = [
            b'\x20\x80',                         # truncated ordinal ULEB
            b'\x40_bad',                         # unterminated symbol
            b'\x40\0\x90',                       # empty symbol
            b'\x90\x00',                         # bind without symbol
            b'\xE0',                             # unknown opcode
            b'\xD0',                             # unsupported threaded bind
            b'\x40_a\0\xC0' + uleb(10 ** 9) + uleb(0) + b'\x00',  # huge count
        ]
        for stream in bad_streams:
            with self.subTest(stream=stream):
                image = classic_image(bind=stream, loads=loads)
                with self.assertRaises(ValueError):
                    inspect_image(image)
        command = struct.pack(
            '<12I', LC_DYLD_INFO_ONLY, 48,
            0, 0, 4096, 4, 0, 0, 0, 0, 0, 0)
        image = make_image(lambda base: [command])
        with self.assertRaises(ValueError):
            inspect_image(image)

    def test_malformed_symtab_ranges_and_names_raise(self):
        bad_commands = [
            struct.pack('<6I', LC_SYMTAB, 24, 4096, 1, 0, 0),
            struct.pack('<6I', LC_SYMTAB, 24, 32, 1, 4096, 1),
        ]
        for command in bad_commands:
            with self.assertRaises(ValueError):
                inspect_image(make_image(lambda base, c=command: [c]))
        strings = b'\0_name'
        symbols = struct.pack('<IBBHQ', 1, 0x01, 0, 0, 0)
        blob = Blob()
        blob.add('syms', symbols, 8)
        blob.add('strs', strings, 1)
        image = make_image(lambda base: [
            struct.pack('<6I', LC_SYMTAB, 24,
                        base + blob.rel['syms'], 1,
                        base + blob.rel['strs'], len(strings)),
        ], bytes(blob.data))
        with self.assertRaises(ValueError):
            inspect_image(image)
        strings = b'\0_name\0'
        symbols = struct.pack('<IBBHQ', 99, 0x01, 0, 0, 0)
        blob = Blob()
        blob.add('syms', symbols, 8)
        blob.add('strs', strings, 1)
        image = make_image(lambda base: [
            struct.pack('<6I', LC_SYMTAB, 24,
                        base + blob.rel['syms'], 1,
                        base + blob.rel['strs'], len(strings)),
        ], bytes(blob.data))
        with self.assertRaises(ValueError):
            inspect_image(image)


class ValidationTests(unittest.TestCase):
    def test_malformed_load_command_table(self):
        valid = make_image(lambda base: [dylib_cmd('/A')])
        cases = []
        cases.append(valid[:16])
        bad = bytearray(valid)
        struct.pack_into('<I', bad, 16, 0xFFFFFFFF)  # ncmds
        cases.append(bytes(bad))
        bad = bytearray(valid)
        struct.pack_into('<I', bad, 20, 4)  # sizeofcmds too small
        cases.append(bytes(bad))
        bad = bytearray(valid)
        struct.pack_into('<I', bad, 20, len(valid) + 8)
        cases.append(bytes(bad))
        bad = bytearray(valid)
        struct.pack_into('<I', bad, 36, 4)  # cmdsize
        cases.append(bytes(bad))
        bad = bytearray(valid)
        struct.pack_into('<I', bad, 36, len(valid))
        cases.append(bytes(bad))
        for data in cases:
            with self.assertRaises(ValueError):
                inspect_image(data)

    def test_malformed_command_contents(self):
        bad_commands = [
            struct.pack('<IIII', LC_LOAD_DYLIB, 24, 8, 0) +
            b'/usr/lib/libA.dylib\0',
            struct.pack('<IIIIII', LC_LOAD_DYLIB, 24, 24, 0, 0, 0),
            struct.pack('<IIII', LC_LOAD_DYLIB, 28, 24, 0) + b'ABCD',
            build_version_cmd(size=16),
            build_version_cmd(tools=2, size=32),
            build_version_cmd(platform=1),
            struct.pack('<IIIIII', LC_ENCRYPTION_INFO_64, 16, 0, 0, 1, 0),
            segment_cmd(nsects=1, size=72),
        ]
        for command in bad_commands:
            with self.subTest(command=command):
                with self.assertRaises(ValueError):
                    inspect_image(make_image(lambda base, c=command: [c]))


class FixtureSmokeTests(unittest.TestCase):
    def load_ipa(self, name):
        path = ROOT / 'build/ios13/fixture' / name
        if not path.is_file():
            self.skipTest('missing fixture %s' % path)
        payload = {}
        with zipfile.ZipFile(path) as archive:
            for member in archive.namelist():
                if not member.startswith('Payload/') or member.endswith('/'):
                    continue
                base = member.rsplit('/', 1)[-1]
                if base.startswith('._') or base == 'Info.plist':
                    continue
                payload['dylib' if base.endswith('.dylib') else 'app'] = \
                    inspect_image(archive.read(member))
        self.assertEqual(set(payload), {'app', 'dylib'})
        return payload

    def test_classic_and_format2_fixtures(self):
        classic = self.load_ipa('EncoreIOS13Classic.ipa')
        format2 = self.load_ipa('EncoreIOS13Format2.ipa')
        for variant, kind, result in (
                ('classic', 'app', classic['app']),
                ('classic', 'dylib', classic['dylib']),
                ('format2', 'app', format2['app']),
                ('format2', 'dylib', format2['dylib'])):
            with self.subTest(variant=variant, kind=kind):
                self.assertEqual(result['min_os'], '13.1')
                self.assertIs(result['encrypted'], False)
                self.assertEqual(result['warnings'], [])
        self.assertEqual(classic['app']['fixups'], 'classic')
        self.assertEqual(classic['dylib']['fixups'], 'classic')
        self.assertEqual(classic['app']['pointer_formats'], [])
        self.assertEqual(classic['dylib']['pointer_formats'], [])
        self.assertEqual(format2['app']['fixups'], 'chained')
        self.assertEqual(format2['dylib']['fixups'], 'chained')
        self.assertEqual(format2['app']['pointer_formats'], [2])
        self.assertEqual(format2['dylib']['pointer_formats'], [2])
        self.assertEqual(len(classic['app']['loads']), 6)
        self.assertEqual(len(classic['dylib']['loads']), 4)
        self.assertEqual(len(classic['app']['imports']), 52)
        self.assertEqual(len(classic['dylib']['imports']), 13)
        for key in ('app', 'dylib'):
            classic_set = set(import_tuples(classic[key]))
            format2_set = set(import_tuples(format2[key]))
            self.assertEqual(classic_set, format2_set)
            by_symbol = {entry['symbol']: entry for entry in format2[key]['imports']}
            self.assertEqual(
                by_symbol['_objc_msgSend']['provider'],
                '/usr/lib/libobjc.A.dylib')
            self.assertFalse(by_symbol['_objc_msgSend']['weak'])
        app_imports = {entry['symbol']: entry for entry in format2['app']['imports']}
        self.assertEqual(app_imports['_UIApplicationMain']['provider'],
                         '/System/Library/Frameworks/UIKit.framework/UIKit')
        self.assertEqual(app_imports['_EncoreIOS13DylibRunChecks']['provider'],
                         '@rpath/EncoreIOS13Fixture.dylib')


if __name__ == '__main__':
    unittest.main()
