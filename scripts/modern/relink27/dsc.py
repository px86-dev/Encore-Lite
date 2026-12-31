"""Read-only view of an iOS dyld shared cache (multi-file, slide info v5): mappings, images,
Mach-O segments/sections, export tries, and the location/target of every pointer slot.

Used by relink27 to turn iOS 27 cache images into standalone dylibs for iOS 16."""
import bisect
import glob
import mmap
import os
import struct

try:
    import numpy as np
except ImportError:
    np = None

LC_SEGMENT_64 = 0x19
LC_DYLD_EXPORTS_TRIE = 0x80000033
LC_DYLD_INFO_ONLY = 0x80000022
LC_ID_DYLIB = 0xD
DYLIB_LOAD_CMDS = {0xC: 'load', 0x18 | 0x80000000: 'weak', 0x1F | 0x80000000: 'reexport', 0x23 | 0x80000000: 'upward', 0x20: 'lazy'}


class Section:
    __slots__ = ('seg', 'name', 'addr', 'size', 'flags')

    def __init__(self, seg, name, addr, size, flags):
        self.seg, self.name, self.addr, self.size, self.flags = seg, name, addr, size, flags

    def __repr__(self):
        return '%s.%s@%#x+%#x' % (self.seg, self.name, self.addr, self.size)


class Image:
    def __init__(self, cache, addr, path):
        self.cache, self.addr, self.path = cache, addr, path
        self._parsed = False

    def parse(self):
        if self._parsed:
            return self
        c = self.cache
        hdr = c.read(self.addr, 32)
        magic, cpu, sub, ftype, ncmds, sizeofcmds, flags, _ = struct.unpack('<IiIIIIII', hdr)
        assert magic == 0xFEEDFACF, (self.path, hex(magic))
        self.flags = flags
        self.sizeofcmds = sizeofcmds
        lc = c.read(self.addr + 32, sizeofcmds)
        self.lc_raw = lc
        self.segments, self.sections, self.deps = [], [], []
        self.exports_trie = None
        self.install_name = self.path
        off = 0
        for _ in range(ncmds):
            cmd, csz = struct.unpack_from('<II', lc, off)
            if cmd == LC_SEGMENT_64:
                name = lc[off + 8:off + 24].split(b'\0')[0].decode()
                vm, vs, fo, fs, maxp, initp, ns, fl = struct.unpack_from('<QQQQiiII', lc, off + 24)
                self.segments.append(dict(name=name, vm=vm, vs=vs, fo=fo, fs=fs, maxprot=maxp, initprot=initp, flags=fl))
                for j in range(ns):
                    so = off + 72 + 80 * j
                    sn = lc[so:so + 16].split(b'\0')[0].decode()
                    sg = lc[so + 16:so + 32].split(b'\0')[0].decode()
                    a, s = struct.unpack_from('<QQ', lc, so + 32)
                    f = struct.unpack_from('<I', lc, so + 64)[0]
                    self.sections.append(Section(sg, sn, a, s, f))
            elif cmd in DYLIB_LOAD_CMDS:
                p = lc[off + 24:off + csz].split(b'\0')[0].decode()
                self.deps.append((DYLIB_LOAD_CMDS[cmd], p))
            elif cmd == LC_ID_DYLIB:
                self.install_name = lc[off + 24:off + csz].split(b'\0')[0].decode()
            elif cmd == LC_DYLD_EXPORTS_TRIE:
                self.exports_trie = struct.unpack_from('<II', lc, off + 8)
            elif cmd == LC_DYLD_INFO_ONLY:
                eo, es = struct.unpack_from('<II', lc, off + 40)
                if es:
                    self.exports_trie = (eo, es)
            off += csz
        self.ranges = [(s['vm'], s['vm'] + s['vs']) for s in self.segments if s['name'] != '__LINKEDIT']
        self._parsed = True
        return self

    def text(self):
        return next(s for s in self.parse().segments if s['name'] == '__TEXT')

    def section(self, seg, name):
        for s in self.parse().sections:
            if s.seg == seg and s.name == name:
                return s
        return None

    def contains(self, a):
        return any(lo <= a < hi for lo, hi in self.parse().ranges)

    def exports(self):
        """{name: (flags, address or None, reexport (ordinal, importname) or None)}"""
        if hasattr(self, '_exports'):
            return self._exports
        self.parse()
        out = {}
        if self.exports_trie and self.exports_trie[1]:
            le = next(s for s in self.segments if s['name'] == '__LINKEDIT')
            trie = self.cache.read(le['vm'] + self.exports_trie[0] - le['fo'], self.exports_trie[1])
            base = self.text()['vm']

            def uleb(p):
                r = sh = 0
                while True:
                    b = trie[p]; p += 1
                    r |= (b & 0x7F) << sh; sh += 7
                    if not b & 0x80:
                        return r, p
            stack = [(0, b'')]
            while stack:
                node, pre = stack.pop()
                p = node
                tsize, p = uleb(p)
                if tsize:
                    q = p
                    fl, q = uleb(q)
                    if fl & 0x08:      # re-export
                        ordn, q = uleb(q)
                        e = trie.index(b'\0', q)
                        imp = trie[q:e].decode() or pre.decode()
                        out[pre.decode()] = (fl, None, (ordn, imp))
                    else:
                        addr, q = uleb(q)
                        if fl & 0x10:  # stub-and-resolver
                            res, q = uleb(q)
                        out[pre.decode()] = (fl, base + addr if (fl & 3) != 2 else addr, None)
                p += tsize
                n = trie[p]; p += 1
                for _ in range(n):
                    e = trie.index(b'\0', p)
                    edge = trie[p:e]; p = e + 1
                    child, p = uleb(p)
                    stack.append((child, pre + edge))
        self._exports = out
        return out


class Cache:
    def __init__(self, main_path):
        d = os.path.dirname(main_path)
        stem = os.path.basename(main_path)
        files = [main_path] + sorted(f for f in glob.glob(os.path.join(d, stem + '.*'))
                                     if not f.endswith(('.symbols', '.map', '.atlas')))
        self.files = []
        self.mm = {}
        self.maps = []        # (addr, size, file, fileoff, slide_info_off, slide_info_size)
        self.legacy_mappings = False
        for f in files:
            with open(f, 'rb') as fh:
                if fh.read(7) != b'dyld_v1':
                    continue
                if np is not None:
                    mm = np.memmap(f, dtype=np.uint8, mode='r')
                else:
                    mm = mmap.mmap(fh.fileno(), 0, access=mmap.ACCESS_READ)
            self.mm[f] = mm
            self.files.append(f)
            size = len(mm)
            if size < 0x18:
                raise ValueError('Invalid shared cache mapping table')
            mapping_off, mapping_cnt = struct.unpack_from('<II', mm, 0x10)
            legacy = mapping_off < 0x140 or size < 0x140
            if not legacy:
                mso, msc = struct.unpack_from('<II', mm, 0x138)
                if not msc:
                    legacy = True
            if legacy:
                self.legacy_mappings = True
                mso, msc, rec_size, fmt = mapping_off, mapping_cnt, 32, '<QQQII'
                if mso < 0x18:
                    raise ValueError('Invalid shared cache mapping table')
            else:
                rec_size, fmt = 56, '<QQQQQQII'
                if mso < 0x140:
                    raise ValueError('Invalid shared cache mapping table')
            if mso + msc * rec_size > size:
                raise ValueError('Invalid shared cache mapping table')
            for i in range(msc):
                rec = struct.unpack_from(fmt, mm, mso + rec_size * i)
                a, s, fo = rec[:3]
                if s and (fo > size or fo + s > size):
                    raise ValueError('Invalid shared cache mapping range')
                if not legacy:
                    sio, sis = rec[3], rec[4]
                    if sis and (sio > size or sio + sis > size):
                        raise ValueError('Invalid shared cache slide info range')
                    if s:
                        self.maps.append((a, s, f, fo, sio, sis))
                elif s:
                    self.maps.append((a, s, f, fo, 0, 0))
        self.maps.sort()
        self.starts = [m[0] for m in self.maps]
        main = self.mm[main_path]
        if len(main) < 0x20:
            raise ValueError('Invalid shared cache image table')
        # Older caches store the image list immediately after mappingCount.
        header_size, = struct.unpack_from('<I', main, 16)
        io, ic = struct.unpack_from('<II', main, 24)
        if not ic and header_size >= 0x1C8:
            if len(main) < 0x1C8:
                raise ValueError('Invalid shared cache image table')
            io, ic = struct.unpack_from('<II', main, 0x1C0)
        if not ic or io < header_size or io + 32 * ic > len(main):
            raise ValueError('Invalid shared cache image table')
        self.images = []
        for i in range(ic):
            addr, _, _, poff, _ = struct.unpack_from('<QQQII', main, io + 32 * i)
            if poff >= len(main):
                raise ValueError('Invalid shared cache image path')
            chunk = bytes(main[poff:min(poff + 1024, len(main))])
            try:
                end = chunk.index(b'\0')
            except ValueError:
                raise ValueError('Invalid shared cache image path')
            self.images.append(Image(self, addr, chunk[:end].decode()))
        self.by_path = {im.path: im for im in self.images}
        self._index = None

    def locate(self, addr, size=1):
        i = bisect.bisect_right(self.starts, addr) - 1
        if i < 0:
            return None
        a, s, f, fo, _, _ = self.maps[i]
        if not (a <= addr and addr + size <= a + s):
            return None
        return self.mm[f], fo + addr - a

    def read(self, addr, size):
        r = self.locate(addr, size)
        if r is None:
            raise ValueError('unmapped %#x+%#x' % (addr, size))
        mm, o = r
        return bytes(mm[o:o + size])

    def read_padded(self, addr, size):
        """Bytes of [addr, addr+size), zeros where the cache maps nothing."""
        out = bytearray(size)
        for (a, s, f, fo, _, _) in self.maps:
            lo, hi = max(a, addr), min(a + s, addr + size)
            if lo < hi:
                out[lo - addr:hi - addr] = bytes(self.mm[f][fo + lo - a: fo + hi - a])
        return bytes(out)

    def view(self, addr, size):
        mm, o = self.locate(addr, size)
        return mm[o:o + size]

    def cstr(self, addr, limit=4096):
        mm, o = self.locate(addr, 1)
        chunk = bytes(mm[o:o + limit])
        return chunk[:chunk.index(b'\0')]

    def owner(self, addr):
        """(image, segment name) containing addr, or (None, None)."""
        if self._index is None:
            rows = []
            for im in self.images:
                try:
                    im.parse()
                except Exception:
                    continue
                for s in im.segments:
                    if s['name'] != '__LINKEDIT' and s['vs']:
                        rows.append((s['vm'], s['vm'] + s['vs'], im, s['name']))
            rows.sort(key=lambda r: r[0])
            self._index = rows
            self._index_starts = [r[0] for r in rows]
        i = bisect.bisect_right(self._index_starts, addr) - 1
        if i >= 0 and self._index[i][0] <= addr < self._index[i][1]:
            return self._index[i][2], self._index[i][3]
        return None, None

    def pointers(self, lo, hi):
        """All slid pointer slots in [lo, hi): arrays (location vmaddr, target vmaddr, high8, is_auth)."""
        if self.legacy_mappings:
            raise ValueError('pointer decoding requires slide info; legacy mappings are not supported')
        if np is None:
            raise ImportError('pointers() requires numpy')
        locs, tgts, h8s, auths = [], [], [], []
        for (a, s, f, fo, sio, sis) in self.maps:
            if not sis or a >= hi or a + s <= lo:
                continue
            mm = self.mm[f]
            ver, psz, cnt = struct.unpack_from('<III', mm, sio)
            assert ver == 5, ver
            value_add = struct.unpack_from('<Q', mm, sio + 16)[0]
            starts = np.frombuffer(bytes(mm[sio + 24: sio + 24 + 2 * cnt]), dtype='<u2').astype(np.int64)
            first = max(0, (lo - a) // psz)
            last = min(cnt, (hi - a + psz - 1) // psz)
            pages = np.arange(first, last)
            pages = pages[starts[first:last] != 0xFFFF]
            pos = pages * psz + starts[pages]          # offsets within mapping
            while pos.size:
                idx = (fo + pos)[:, None] + np.arange(8)
                v = mm[idx].copy().view('<u8').ravel()
                nxt = (v >> np.uint64(52)) & np.uint64(0x7FF)
                is_auth = ((v >> np.uint64(63)) & np.uint64(1)).astype(bool)
                target = (v & np.uint64(0x3FFFFFFFF)) + np.uint64(value_add)
                high8 = np.where(is_auth, np.uint64(0), (v >> np.uint64(34)) & np.uint64(0xFF))
                loc = a + pos
                keep = (loc >= lo) & (loc < hi)
                locs.append(loc[keep]); tgts.append(target[keep].astype(np.int64))
                h8s.append(high8[keep].astype(np.int64)); auths.append(is_auth[keep])
                more = nxt != 0
                pos = pos[more] + nxt[more].astype(np.int64) * 8
        if not locs:
            e = np.zeros(0, dtype=np.int64)
            return e, e, e, np.zeros(0, dtype=bool)
        loc = np.concatenate(locs); order = np.argsort(loc)
        return (loc[order], np.concatenate(tgts)[order], np.concatenate(h8s)[order], np.concatenate(auths)[order])


# The iOS 27 shared cache, extracted from an IPSW (not part of this repository).
IOS27 = os.environ.get('ENCORE_IOS27_CACHE') or os.path.join(
    os.path.dirname(os.path.abspath(__file__)), '../../../local/ios27/dyld_shared_cache_arm64e')
