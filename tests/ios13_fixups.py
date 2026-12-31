"""Synthetic chained-fixup tests for diagnostics/ios13-converter."""
import os
import struct
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MAIN = ROOT / 'diagnostics/ios13-converter/main.cpp'
FIXUPS = ROOT / 'tweak/patcher/fixups.cpp'

MH_MAGIC_64 = 0xFEEDFACF
CPU_TYPE_ARM64 = 0x0100000C
LC_SEGMENT_64 = 0x19
LC_LOAD_DYLIB = 0xC
LC_SYMTAB = 0x2
LC_DYLD_INFO_ONLY = 0x80000022
LC_DYLD_CHAINED_FIXUPS = 0x80000034
PAGE = 0x4000
MASK36 = (1 << 36) - 1


def align(value, boundary):
    return (value + boundary - 1) & ~(boundary - 1)


def segment_command(name, vmaddr, vmsize, fileoff, filesize, maxprot, initprot):
    return struct.pack('<II16sQQQQiiII', LC_SEGMENT_64, 72,
                       name.encode().ljust(16, b'\0'), vmaddr, vmsize,
                       fileoff, filesize, maxprot, initprot, 0, 0)


def dylib_command():
    path = b'/usr/lib/libSystem.B.dylib\0'
    path += b'\0' * (align(len(path), 8) - len(path))
    return struct.pack('<IIIIII', LC_LOAD_DYLIB, 24 + len(path), 24, 2,
                       0x00010000, 0x00010000) + path


def build_fixture(base=0x100000000, *, pagezero=True, filetype=2,
                  pointer_format=6, rebase_target=0x100, high8=0xAB,
                  rebase_next=4, include_bind=True):
    data_off = 0x4000
    linkedit_off = 0x8000
    data_vm = base + data_off
    pagezero_present = pagezero
    seg_count = 4 if pagezero_present else 3
    data_index = 2 if pagezero_present else 1

    symbols = b'\0_puts\0'
    import_entry = struct.pack('<I', 1 | (1 << 9))       # dylib 1, strong, _puts
    starts_offset = 28
    seg_info_off = align(4 + 4 * seg_count, 8)
    sii = bytearray(seg_info_off)
    struct.pack_into('<I', sii, 0, seg_count)
    struct.pack_into('<I', sii, 4 + 4 * data_index, seg_info_off)
    sii += struct.pack('<IHHQIH', 22 + 2, PAGE, pointer_format,
                       data_vm - base, 0, 1)
    sii += struct.pack('<H', 0x10)                        # first pointer in page
    imports_offset = starts_offset + len(sii)
    symbols_offset = imports_offset + len(import_entry)
    blob = bytearray(struct.pack('<7I', 0, starts_offset, imports_offset,
                                 symbols_offset, 1, 1, 0))
    blob += sii + import_entry + symbols
    blob += b'\0' * (align(len(blob), 8) - len(blob))

    segments = []
    if pagezero_present:
        segments.append(segment_command('__PAGEZERO', 0, 0x100000000, 0, 0, 0, 0))
    segments.append(segment_command('__TEXT', base, PAGE, 0, PAGE, 5, 5))
    segments.append(segment_command('__DATA', data_vm, PAGE, data_off, PAGE, 3, 3))
    segments.append(segment_command('__LINKEDIT', base + linkedit_off, PAGE,
                                    linkedit_off, len(blob), 1, 1))
    build_version = struct.pack('<IIIIII', 0x32, 24, 2, 0x000F0000, 0x000F0000, 0)
    chained = struct.pack('<IIII', LC_DYLD_CHAINED_FIXUPS, 16, linkedit_off, len(blob))
    commands = segments + [dylib_command(), build_version, chained]
    command_bytes = b''.join(commands)
    header = struct.pack('<IIIIIIII', MH_MAGIC_64, CPU_TYPE_ARM64, 0, filetype,
                         len(commands), len(command_bytes), 0, 0)

    data = bytearray(linkedit_off + len(blob))
    data[:32] = header
    data[32:32 + len(command_bytes)] = command_bytes
    data[linkedit_off:linkedit_off + len(blob)] = blob
    rebase_word = (rebase_target & MASK36) | (high8 << 36) | (rebase_next << 51)
    struct.pack_into('<Q', data, data_off + 0x10, rebase_word)
    if include_bind:
        struct.pack_into('<Q', data, data_off + 0x20, 1 << 63)
    seg_info_file = linkedit_off + starts_offset + seg_info_off
    meta = {
        'base': base,
        'fixups_off': linkedit_off,
        'rebase_off': data_off + 0x10,
        'bind_off': data_off + 0x20,
        'ptr_format_off': seg_info_file + 6,
        'page_size_off': seg_info_file + 4,
        'page_count_off': seg_info_file + 20,
        'page_start_off': seg_info_file + 22,
        'version_off': linkedit_off + 0,
        'starts_offset_off': linkedit_off + 4,
        'imports_offset_off': linkedit_off + 8,
        'symbols_offset_off': linkedit_off + 12,
        'imports_count_off': linkedit_off + 16,
        'imports_format_off': linkedit_off + 20,
        'symbols_format_off': linkedit_off + 24,
        'import_entry_off': linkedit_off + imports_offset,
        'symbols_off': linkedit_off + symbols_offset,
        'blob_size': len(blob),
    }
    return bytes(data), meta


def expected_format2(data, meta):
    out = bytearray(data)
    struct.pack_into('<H', out, meta['ptr_format_off'], 2)
    word = struct.unpack_from('<Q', out, meta['rebase_off'])[0]
    if word >> 63:
        raise AssertionError('fixture rebase is a bind pointer')
    target = meta['base'] + (word & MASK36)
    if target > MASK36:
        raise AssertionError('fixture target does not fit format 2')
    word = (word & ~MASK36) | target
    struct.pack_into('<Q', out, meta['rebase_off'], word)
    return bytes(out), target


def set_chain_next(data, offset, next_value):
    word = struct.unpack_from('<Q', data, offset)[0]
    word = (word & ~(0xFFF << 51)) | ((next_value & 0xFFF) << 51)
    struct.pack_into('<Q', data, offset, word)


def parse_chained(data):
    ncmds, _ = struct.unpack_from('<II', data, 16)
    commands, segments, chained = [], [], None
    off = 32
    for _ in range(ncmds):
        cmd, size = struct.unpack_from('<II', data, off)
        commands.append(cmd)
        if cmd == LC_SEGMENT_64:
            name = data[off + 8:off + 24].rstrip(b'\0').decode()
            vmaddr, vmsize, fileoff, filesize = struct.unpack_from('<4Q', data, off + 24)
            segments.append((name, vmaddr, vmsize, fileoff, filesize))
        elif cmd == LC_DYLD_CHAINED_FIXUPS:
            chained = struct.unpack_from('<II', data, off + 8)
        off += size
    if chained is None:
        raise AssertionError('no LC_DYLD_CHAINED_FIXUPS')
    fixoff, fixsize = chained
    version, starts_off, imports_off, symbols_off, imports_count, imports_format, symbols_format = \
        struct.unpack_from('<7I', data, fixoff)
    starts = fixoff + starts_off
    seg_count = struct.unpack_from('<I', data, starts)[0]
    seg_offsets = struct.unpack_from('<%dI' % seg_count, data, starts + 4)
    data_index = next(i for i, segment in enumerate(segments) if segment[0] == '__DATA')
    so = starts + seg_offsets[data_index]
    size, page_size, pointer_format, segment_offset, _, page_count = \
        struct.unpack_from('<IHHQIH', data, so)
    import_entry = struct.unpack_from('<I', data, fixoff + imports_off)[0]
    name_offset = import_entry >> 9
    name_start = fixoff + symbols_off + name_offset
    name = data[name_start:data.index(b'\0', name_start)].decode()
    return {
        'commands': commands,
        'segments': segments,
        'fixoff': fixoff,
        'fixsize': fixsize,
        'version': version,
        'imports_count': imports_count,
        'imports_format': imports_format,
        'symbols_format': symbols_format,
        'pointer_format': pointer_format,
        'page_size': page_size,
        'page_count': page_count,
        'segment_offset': segment_offset,
        'ptr_format_off': so + 6,
        'import_entry': import_entry,
        'import_name': name,
    }


def build_classic_fixture(base=0x100000000, target=0x100, high8=0xAB):
    data_off = 0x4000
    linkedit_off = 0x8000
    text_vm = base
    data_vm = base + data_off
    linkedit_vm = base + linkedit_off
    rebase_off, bind_off = linkedit_off, linkedit_off + 0x10
    symoff, stroff, strsize = linkedit_off + 0x100, linkedit_off + 0x200, 8
    rebase_ops = bytes([0x20 | 2, 0x10, 0x50 | 1, 0x00])
    bind_ops = bytes([0x70 | 2, 0x20, 0x10 | 1, 0x40]) + b'_puts\0' + bytes([0x90, 0x00])
    end = stroff + strsize

    segments = [
        segment_command('__PAGEZERO', 0, 0x100000000, 0, 0, 0, 0),
        segment_command('__TEXT', text_vm, PAGE, 0, PAGE, 5, 5),
        segment_command('__DATA', data_vm, PAGE, data_off, PAGE, 3, 3),
        segment_command('__LINKEDIT', linkedit_vm, PAGE, linkedit_off,
                        end - linkedit_off, 1, 1),
    ]
    info = struct.pack('<12I', LC_DYLD_INFO_ONLY, 48,
                       rebase_off, len(rebase_ops), bind_off, len(bind_ops),
                       0, 0, 0, 0, 0, 0)
    symtab = struct.pack('<6I', LC_SYMTAB, 24, symoff, 0, stroff, strsize)
    commands = segments + [dylib_command(), info, symtab]
    command_bytes = b''.join(commands)
    header = struct.pack('<IIIIIIII', MH_MAGIC_64, CPU_TYPE_ARM64, 0, 2,
                         len(commands), len(command_bytes), 0, 0)
    data = bytearray(end)
    data[:32] = header
    data[32:32 + len(command_bytes)] = command_bytes
    struct.pack_into('<Q', data, data_off + 0x10,
                     (high8 << 56) | (base + target))
    data[rebase_off:rebase_off + len(rebase_ops)] = rebase_ops
    data[bind_off:bind_off + len(bind_ops)] = bind_ops
    return bytes(data)


class ConverterTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory(prefix='ios13-converter-')
        cls.addClassCleanup(cls.temp.cleanup)
        cls.binary = Path(cls.temp.name) / 'ios13-converter'
        compiler = os.environ.get('CXX', 'c++')
        proc = subprocess.run([compiler, '-std=c++17', str(MAIN), str(FIXUPS),
                               '-o', str(cls.binary)],
                              capture_output=True, text=True)
        if proc.returncode:
            raise AssertionError('converter compilation failed:\n' + proc.stderr)

    def run_converter(self, mode, source, target):
        return subprocess.run([str(self.binary), mode, str(source), str(target)],
                              capture_output=True, text=True)

    def convert_bytes(self, mode, payload):
        with tempfile.TemporaryDirectory(prefix='ios13-case-') as tmp:
            folder = Path(tmp)
            source, target = folder / 'input', folder / 'output'
            source.write_bytes(payload)
            proc = self.run_converter(mode, source, target)
            result = target.read_bytes() if target.exists() else None
            return proc, source.read_bytes(), result

    def test_format2_exact_6_to_2_with_high8_and_bind(self):
        data, meta = build_fixture()
        self.assertEqual(struct.unpack_from('<H', data, meta['ptr_format_off'])[0], 6)
        expected, absolute = expected_format2(data, meta)
        self.assertEqual(absolute, 0x100000100)
        proc, original, result = self.convert_bytes('format2', data)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(original, data)
        self.assertEqual(result, expected)
        self.assertEqual(struct.unpack_from('<H', result, meta['ptr_format_off'])[0], 2)
        rebase = struct.unpack_from('<Q', result, meta['rebase_off'])[0]
        bind = struct.unpack_from('<Q', result, meta['bind_off'])[0]
        self.assertEqual(rebase & MASK36, absolute)
        self.assertEqual((rebase >> 36) & 0xFF, 0xAB)
        self.assertEqual((rebase >> 51) & 0xFFF, 4)
        self.assertEqual(rebase >> 63, 0)
        self.assertEqual(bind, 1 << 63)
        changed = [i for i, (a, b) in enumerate(zip(data, result)) if a != b]
        self.assertEqual(set(changed), {meta['ptr_format_off'], meta['rebase_off'] + 4})

    def test_format2_is_idempotent(self):
        data, meta = build_fixture()
        proc, _, once = self.convert_bytes('format2', data)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        proc, original, twice = self.convert_bytes('format2', once)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(original, once)
        self.assertEqual(twice, once)
        self.assertEqual(struct.unpack_from('<H', twice, meta['ptr_format_off'])[0], 2)

    def test_format2_zero_base(self):
        data, meta = build_fixture(base=0, pagezero=False, filetype=6, high8=0x5A)
        expected, absolute = expected_format2(data, meta)
        self.assertEqual(absolute, 0x100)
        proc, _, result = self.convert_bytes('format2', data)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(result, expected)
        rebase = struct.unpack_from('<Q', result, meta['rebase_off'])[0]
        self.assertEqual(rebase & MASK36, 0x100)
        self.assertEqual((rebase >> 36) & 0xFF, 0x5A)
        self.assertEqual(result[:4], b'\xcf\xfa\xed\xfe')
        changed = [i for i, (a, b) in enumerate(zip(data, result)) if a != b]
        self.assertEqual(changed, [meta['ptr_format_off']])
        proc, _, again = self.convert_bytes('format2', result)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(again, result)

    def test_format2_rejects_target_overflow(self):
        data, meta = build_fixture(rebase_target=MASK36)
        proc, original, result = self.convert_bytes('format2', data)
        self.assertNotEqual(proc.returncode, 0)
        self.assertTrue(proc.stderr.strip())
        self.assertEqual(original, data)
        self.assertIsNone(result)

    def test_format2_rejects_malformed_chain_page_and_table(self):
        data, meta = build_fixture()

        def mutate(patch):
            changed = bytearray(data)
            patch(changed)
            return bytes(changed)

        cases = {
            'overlap': lambda d: set_chain_next(d, meta['rebase_off'], 1),
            'bad_bind': lambda d: struct.pack_into('<Q', d, meta['bind_off'], (1 << 63) | 1),
            'multi_start': lambda d: struct.pack_into('<H', d, meta['page_start_off'], 0x8001),
            'chain_next_outside_page': lambda d: set_chain_next(d, meta['rebase_off'], 0xFFF),
            'page_size_unsupported': lambda d: struct.pack_into('<H', d, meta['page_size_off'], 0x2000),
            'page_start_outside_page': lambda d: struct.pack_into('<H', d, meta['page_start_off'], PAGE),
            'page_count_too_large': lambda d: struct.pack_into('<H', d, meta['page_count_off'], 2),
            'starts_offset_outside_blob':
                lambda d: struct.pack_into('<I', d, meta['starts_offset_off'], meta['blob_size'] + 8),
            'imports_offset_outside_blob':
                lambda d: struct.pack_into('<I', d, meta['imports_offset_off'], meta['blob_size'] + 8),
            'symbols_offset_outside_blob':
                lambda d: struct.pack_into('<I', d, meta['symbols_offset_off'], meta['blob_size'] + 8),
            'imports_format_unknown':
                lambda d: struct.pack_into('<I', d, meta['imports_format_off'], 99),
            'imports_count_outside_blob':
                lambda d: struct.pack_into('<I', d, meta['imports_count_off'], 0xFFFFFFFF),
        }
        for name, patch in cases.items():
            with self.subTest(case=name):
                proc, _, result = self.convert_bytes('format2', mutate(patch))
                self.assertNotEqual(proc.returncode, 0)
                self.assertTrue(proc.stderr.strip())
                self.assertIsNone(result)

    def test_rejects_unsupported_pointer_format_and_non_macho(self):
        data, meta = build_fixture()
        unsupported = bytearray(data)
        struct.pack_into('<H', unsupported, meta['ptr_format_off'], 12)
        proc, _, result = self.convert_bytes('format2', bytes(unsupported))
        self.assertNotEqual(proc.returncode, 0)
        self.assertTrue(proc.stderr.strip())
        self.assertIsNone(result)
        for payload in (b'', b'\xcf\xfa\xed\xfe' + b'\0' * 28, b'not a mach-o'):
            with self.subTest(size=len(payload)):
                proc, _, result = self.convert_bytes('format2', payload)
                self.assertNotEqual(proc.returncode, 0)
                self.assertIsNone(result)

    def test_file_errors_do_not_overwrite_input(self):
        data, _ = build_fixture()
        with tempfile.TemporaryDirectory(prefix='ios13-files-') as tmp:
            folder = Path(tmp)
            source = folder / 'input'
            source.write_bytes(data)
            proc = self.run_converter('format2', source, source)
            self.assertNotEqual(proc.returncode, 0)
            self.assertEqual(source.read_bytes(), data)

            alias = folder / 'alias'
            alias.symlink_to(source)
            proc = self.run_converter('format2', source, alias)
            self.assertNotEqual(proc.returncode, 0)
            self.assertEqual(source.read_bytes(), data)
            self.assertTrue(alias.is_symlink())

            hardlink = folder / 'hardlink'
            os.link(source, hardlink)
            proc = self.run_converter('format2', source, hardlink)
            self.assertNotEqual(proc.returncode, 0)
            self.assertEqual(source.read_bytes(), data)

            proc = self.run_converter('format2', folder / 'missing', folder / 'out')
            self.assertNotEqual(proc.returncode, 0)
            self.assertFalse((folder / 'out').exists())

            proc = self.run_converter('format2', source, folder / 'no-such-dir' / 'out')
            self.assertNotEqual(proc.returncode, 0)

            proc = self.run_converter('format2', source, folder)
            self.assertNotEqual(proc.returncode, 0)

            existing = folder / 'existing'
            existing.write_bytes(b'keep')
            malformed = folder / 'malformed'
            malformed.write_bytes(data[:40])
            proc = self.run_converter('format2', malformed, existing)
            self.assertNotEqual(proc.returncode, 0)
            self.assertEqual(existing.read_bytes(), b'keep')

            proc = subprocess.run([str(self.binary), 'format2', str(source)],
                                  capture_output=True, text=True)
            self.assertNotEqual(proc.returncode, 0)
            proc = subprocess.run([str(self.binary), 'unknown', str(source), str(existing)],
                                  capture_output=True, text=True)
            self.assertNotEqual(proc.returncode, 0)

    def test_chain2_runs_chain_then_format2(self):
        classic = build_classic_fixture()
        proc, original, result = self.convert_bytes('chain2', classic)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(original, classic)
        parsed = parse_chained(result)
        self.assertNotIn(LC_DYLD_INFO_ONLY, parsed['commands'])
        self.assertIn(LC_DYLD_CHAINED_FIXUPS, parsed['commands'])
        self.assertEqual(parsed['version'], 0)
        self.assertEqual(parsed['pointer_format'], 2)
        self.assertEqual(parsed['page_size'], PAGE)
        self.assertEqual(parsed['page_count'], 1)
        self.assertEqual(parsed['imports_count'], 1)
        self.assertEqual(parsed['imports_format'], 1)
        self.assertEqual(parsed['import_name'], '_puts')
        self.assertEqual(parsed['import_entry'] & 0xFF, 1)
        rebase = struct.unpack_from('<Q', result, 0x4010)[0]
        bind = struct.unpack_from('<Q', result, 0x4020)[0]
        self.assertEqual(rebase & MASK36, 0x100000100)
        self.assertEqual((rebase >> 36) & 0xFF, 0xAB)
        self.assertEqual((rebase >> 51) & 0xFFF, 4)
        self.assertEqual(rebase >> 63, 0)
        self.assertEqual(bind, 1 << 63)
        proc, _, again = self.convert_bytes('format2', result)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(again, result)


if __name__ == '__main__':
    unittest.main()
