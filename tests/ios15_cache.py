"""Exercise both image table layouts without firmware."""
from pathlib import Path
import struct
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'scripts/modern/relink27'))
from dsc import Cache


class CacheTests(unittest.TestCase):
    def read_cache(self, table, count=1):
        data = bytearray(1024)
        data[:7] = b'dyld_v1'
        struct.pack_into('<I', data, 16, 512)
        struct.pack_into('<II', data, table, 640, count)
        struct.pack_into('<QQQII', data, 640, 1234, 0, 0, 800, 0)
        data[800:806] = b'UIKit\0'
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'dyld_shared_cache_arm64'
            path.write_bytes(data)
            return Cache(str(path)).by_path['UIKit'].addr

    def make_cache(self, legacy=True, legacy_table_off=0x20):
        data = bytearray(0x3000)
        data[:7] = b'dyld_v1'
        if legacy:
            struct.pack_into('<II', data, 0x10, legacy_table_off, 2)
            struct.pack_into('<QQQII', data, legacy_table_off, 0x1000, 0x1000, 0x400, 7, 5)
            struct.pack_into('<QQQII', data, legacy_table_off + 32, 0x3000, 0x1000, 0x1400, 7, 5)
        else:
            struct.pack_into('<II', data, 0x10, 0x1C8, 2)
            struct.pack_into('<II', data, 0x138, 0x200, 2)
            struct.pack_into('<QQQQQQII', data, 0x200, 0x1000, 0x1000, 0x400, 0, 0, 0, 7, 5)
            struct.pack_into('<QQQQQQII', data, 0x238, 0x3000, 0x1000, 0x1400, 0, 0, 0, 7, 5)
        struct.pack_into('<II', data, 0x18, 0x300, 1)
        struct.pack_into('<QQQII', data, 0x300, 0x1000, 0, 0, 0x380, 0)
        path = b'/usr/lib/libfoo.dylib\0'
        data[0x380:0x380 + len(path)] = path
        struct.pack_into('<IiIIIIII', data, 0x400, 0xFEEDFACF, 0, 0, 0, 3, 72 + 72 + 16, 0, 0)
        struct.pack_into('<II16sQQQQiiII', data, 0x420, 0x19, 72, b'__TEXT'.ljust(16, b'\0'),
                         0x1000, 0x1000, 0x400, 0x1000, 7, 5, 0, 0)
        struct.pack_into('<II16sQQQQiiII', data, 0x468, 0x19, 72, b'__LINKEDIT'.ljust(16, b'\0'),
                         0x3000, 0x1000, 0x1400, 0x1000, 7, 5, 0, 0)
        trie = b'\x00\x01_foo\x00\x08\x02\x00\x10\x00'
        struct.pack_into('<IIII', data, 0x4B0, 0x80000033, 16, 0x1420, len(trie))
        data[0x1420:0x1420 + len(trie)] = trie
        return data

    def load_cache(self, tmp, data):
        path = Path(tmp) / 'dyld_shared_cache_arm64'
        path.write_bytes(data)
        return Cache(str(path))

    def assert_invalid(self, data):
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(ValueError):
                self.load_cache(tmp, data)

    def test_legacy(self):
        self.assertEqual(self.read_cache(24), 1234)

    def test_current(self):
        self.assertEqual(self.read_cache(0x1C0), 1234)

    def test_invalid(self):
        for count in (0, 999):
            with self.assertRaises(ValueError):
                self.read_cache(24, count)

    def check_exports(self, cache):
        self.assertEqual(cache.read(0x1000, 4), b'\xcf\xfa\xed\xfe')
        self.assertEqual(len(cache.maps), 2)
        image = cache.by_path['/usr/lib/libfoo.dylib']
        self.assertEqual(image.exports(), {'_foo': (0, 0x1010, None)})

    def test_legacy_mapping_export_trie(self):
        for offset in (0x20, 0x200):
            with self.subTest(table_offset=offset), tempfile.TemporaryDirectory() as tmp:
                cache = self.load_cache(tmp, self.make_cache(True, offset))
                self.assertTrue(cache.legacy_mappings)
                self.check_exports(cache)
                with self.assertRaises(ValueError):
                    cache.pointers(0x1000, 0x2000)

    def test_modern_mapping_export_trie(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache = self.load_cache(tmp, self.make_cache(False))
            self.assertFalse(cache.legacy_mappings)
            self.check_exports(cache)

    def test_mapping_bounds(self):
        legacy_table = self.make_cache(True)
        struct.pack_into('<I', legacy_table, 0x10, 0x2FF0)
        self.assert_invalid(legacy_table)

        legacy_count = self.make_cache(True)
        struct.pack_into('<I', legacy_count, 0x14, 0x1000)
        self.assert_invalid(legacy_count)

        legacy_file = self.make_cache(True)
        struct.pack_into('<QQQII', legacy_file, 0x20, 0x1000, 0x1000, 0x2F00, 7, 5)
        self.assert_invalid(legacy_file)

        modern_table = self.make_cache(False)
        struct.pack_into('<I', modern_table, 0x138, 0x2FC0)
        self.assert_invalid(modern_table)

        modern_file = self.make_cache(False)
        struct.pack_into('<QQQQQQII', modern_file, 0x200, 0x1000, 0x1000, 0x2F00, 0, 0, 0, 7, 5)
        self.assert_invalid(modern_file)

        modern_slide = self.make_cache(False)
        struct.pack_into('<QQQQQQII', modern_slide, 0x200, 0x1000, 0x1000, 0x400, 0x2FF0, 0x100, 0, 7, 5)
        self.assert_invalid(modern_slide)


if __name__ == '__main__':
    unittest.main()
