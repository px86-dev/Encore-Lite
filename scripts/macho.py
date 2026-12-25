"""Mach-O helpers for Encore-Lite: chained-fixup import parsing and patching.

Everything here is app-agnostic. Callers pass a bundle or binary path; no
app names or per-app paths are assumed.
"""
import os
import plistlib
import struct
import subprocess

MH_MAGIC_64 = 0xFEEDFACF
LC_LOAD_DYLIB = 0xC
LC_SEGMENT_64 = 0x19
LC_LOAD_WEAK_DYLIB = 0x80000018
LC_REEXPORT_DYLIB = 0x8000001F
LC_LOAD_UPWARD_DYLIB = 0x80000023
LC_LAZY_LOAD_DYLIB = 0x20
LC_DYLD_CHAINED_FIXUPS = 0x80000034

DYLIB_CMDS = {LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB, LC_REEXPORT_DYLIB,
              LC_LOAD_UPWARD_DYLIB, LC_LAZY_LOAD_DYLIB}

# Entitlements every rewritten binary needs on the device.
# Not no-container: it replaces the app sandbox with a profile that denies
# mach-lookup of com.apple.WebKit.WebContent (and IOSurface), so every web view
# in the app fails to start its web process.
COMPAT_ENTITLEMENTS = ['platform-application', 'get-task-allow', 'run-unsigned-code',
                       'com.apple.private.skip-library-validation']
# Every key the rewriter has ever added; stripped before applying the current
# set, so re-running the rewriter on a rewritten app updates them.
ALL_COMPAT_ENTITLEMENTS = set(COMPAT_ENTITLEMENTS) | {'com.apple.private.security.no-container'}
if os.environ.get('ENCORE_COMPAT_ENTITLEMENTS') is not None:  # experiments
    COMPAT_ENTITLEMENTS = os.environ['ENCORE_COMPAT_ENTITLEMENTS'].split()


def lib_leaf(path):
    """'/System/Library/Frameworks/SwiftUI.framework/SwiftUI' -> 'SwiftUI'."""
    b = os.path.basename(path)
    if b.endswith('.dylib'):
        b = b[:-6]
        if '.' in b:
            b = b.split('.', 1)[0]
    return b


def is_thin_arm64_macho(path):
    try:
        with open(path, 'rb') as f:
            head = f.read(4)
    except OSError:
        return False
    return len(head) == 4 and struct.unpack('<I', head)[0] == MH_MAGIC_64


def has_chained_fixups(data):
    magic, = struct.unpack_from('<I', data, 0)
    if magic != MH_MAGIC_64:
        return False
    ncmds, _ = struct.unpack_from('<II', data, 16)
    off = 32
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from('<II', data, off)
        if cmd == LC_DYLD_CHAINED_FIXUPS:
            return True
        off += cmdsize
    return False


def parse_imports(data):
    """Return dict with dylib load list and one entry per chained-fixup import."""
    magic, = struct.unpack_from('<I', data, 0)
    if magic != MH_MAGIC_64:
        raise ValueError('not thin arm64 Mach-O')
    ncmds, _ = struct.unpack_from('<II', data, 16)
    off = 32
    ord_libs = []
    fix_off = 0
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from('<II', data, off)
        if cmd in DYLIB_CMDS:
            lc_str, = struct.unpack_from('<I', data, off + 8)
            e = data.index(b'\0', off + lc_str)
            ord_libs.append(data[off + lc_str:e].decode('utf-8', 'replace'))
        elif cmd == LC_DYLD_CHAINED_FIXUPS:
            fix_off, _ = struct.unpack_from('<II', data, off + 8)
        off += cmdsize
    if not fix_off:
        raise ValueError('no LC_DYLD_CHAINED_FIXUPS')
    _ver, _starts, imports_off, symbols_off, imports_count, imports_format, _symfmt = \
        struct.unpack_from('<7I', data, fix_off)
    imp_base = fix_off + imports_off
    sym_base = fix_off + symbols_off
    entries = []
    for i in range(imports_count):
        if imports_format == 1:
            e = imp_base + i * 4
            v, = struct.unpack_from('<I', data, e)
            libord, weak, nameoff = v & 0xFF, (v >> 8) & 1, v >> 9
            width, weak_bit = 4, 1 << 8
        elif imports_format == 2:
            e = imp_base + i * 8
            v, = struct.unpack_from('<I', data, e)
            libord, weak, nameoff = v & 0xFF, (v >> 8) & 1, v >> 9
            width, weak_bit = 8, 1 << 8
        elif imports_format == 3:
            e = imp_base + i * 16
            v, = struct.unpack_from('<Q', data, e)
            libord, weak, nameoff = v & 0xFFFF, (v >> 16) & 1, (v >> 32) & 0xFFFFFFFF
            width, weak_bit = 8, 1 << 16
        else:
            raise ValueError('unknown imports_format %d' % imports_format)
        ne = data.index(b'\0', sym_base + nameoff)
        name = data[sym_base + nameoff:ne].decode('utf-8', 'replace')
        lib = ord_libs[libord - 1] if 1 <= libord <= len(ord_libs) else None
        entries.append(dict(name=name, name_offset=sym_base + nameoff, libpath=lib,
                            leaf=lib_leaf(lib) if lib else None,
                            libord=libord, weak=weak, entry_off=e,
                            width=width, weak_bit=weak_bit,
                            fmt=imports_format))
    return dict(ord_libs=ord_libs, entries=entries)


def parse_reexports(data):
    """Symbols a library passes on from another one, each by itself, through its table of exports: entries like parse_imports',
    with fmt 4. Whoever imports them names the library that passes them on, so what iOS 16 lacks has to be put right there."""
    ncmds, = struct.unpack_from('<I', data, 16)
    off, libs, start, size = 32, [], 0, 0
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from('<II', data, off)
        if cmd in DYLIB_CMDS:
            s = off + struct.unpack_from('<I', data, off + 8)[0]
            libs.append(bytes(data[s:data.index(b'\0', s)]).decode('utf-8', 'replace'))
        elif cmd == 0x80000033:                 # LC_DYLD_EXPORTS_TRIE
            start, size = struct.unpack_from('<II', data, off + 8)
        elif cmd in (0x22, 0x80000022):         # LC_DYLD_INFO
            start, size = struct.unpack_from('<II', data, off + 40)
        off += cmdsize

    def number(at):
        value = shift = 0
        while True:
            b = data[at]
            at += 1
            value |= (b & 0x7f) << shift
            shift += 7
            if not b & 0x80:
                return value, at

    def word(at):
        end = data.index(b'\0', at)
        return bytes(data[at:end]).decode('utf-8', 'replace'), end + 1

    entries, todo = [], [(0, '')] if size else []
    while todo:
        node, prefix = todo.pop()
        terminal, at = number(start + node)
        children = at + terminal
        if terminal:
            flags, at = number(at)
            if flags & 8:
                place = at
                libord, at = number(at)
                width = at - place
                name = word(at)[0] or prefix
                lib = libs[libord - 1] if 1 <= libord <= len(libs) else None
                entries.append(dict(name=name, name_offset=None, libpath=lib, leaf=lib_leaf(lib) if lib else None,
                                    libord=libord, weak=0, entry_off=place, width=width, weak_bit=0, fmt=4))
        count, at = data[children], children + 1
        for _ in range(count):
            edge, at = word(at)
            child, at = number(at)
            todo.append((child, prefix + edge))
    return entries


def set_import_ordinal(data, ent, ordinal):
    """Point one import at a different dylib ordinal (keeps all other bits)."""
    if ent['fmt'] == 4:                         # as many bytes as the old number took, 7 bits in each
        if ordinal >> (7 * ent['width']):
            return
        for i in range(ent['width']):
            data[ent['entry_off'] + i] = ordinal >> (7 * i) & 0x7f | (0x80 if i + 1 < ent['width'] else 0)
        return
    if ent['fmt'] in (1, 2):
        v, = struct.unpack_from('<I', data, ent['entry_off'])
        v = (v & ~0xFF) | (ordinal & 0xFF)
        struct.pack_into('<I', data, ent['entry_off'], v)
    else:
        v, = struct.unpack_from('<Q', data, ent['entry_off'])
        v = (v & ~0xFFFF) | (ordinal & 0xFFFF)
        struct.pack_into('<Q', data, ent['entry_off'], v)


def set_import_strong(data, ent):
    """Clear the weak bit again (an import the phone really provides)."""
    if ent['fmt'] in (1, 2):
        v, = struct.unpack_from('<I', data, ent['entry_off'])
        struct.pack_into('<I', data, ent['entry_off'], v & ~ent['weak_bit'])
    else:
        v, = struct.unpack_from('<Q', data, ent['entry_off'])
        struct.pack_into('<Q', data, ent['entry_off'], v & ~ent['weak_bit'])


def set_import_weak(data, ent):
    """Mark one import weak so dyld binds it to NULL instead of failing launch."""
    if ent['fmt'] == 4:
        return
    if ent['fmt'] in (1, 2):
        v, = struct.unpack_from('<I', data, ent['entry_off'])
        struct.pack_into('<I', data, ent['entry_off'], v | ent['weak_bit'])
    else:
        v, = struct.unpack_from('<Q', data, ent['entry_off'])
        struct.pack_into('<Q', data, ent['entry_off'], v | ent['weak_bit'])


def read_entitlements(binpath):
    """Original entitlements via ldid, with the compat entitlements merged in."""
    r = subprocess.run(['ldid', '-e', binpath], capture_output=True)
    ent = {}
    if r.returncode == 0 and r.stdout.strip():
        try:
            ent = plistlib.loads(r.stdout)
        except Exception:
            ent = {}
    for k in ALL_COMPAT_ENTITLEMENTS:
        ent.pop(k, None)
    for k in COMPAT_ENTITLEMENTS:
        ent[k] = True
    return ent


def set_dylib_path(data, old, new):
    """Replace the path of every LC_LOAD_*/LC_REEXPORT_DYLIB naming `old` with `new` in place
    (new must fit in the command). Returns the number of commands changed."""
    ncmds, = struct.unpack_from('<I', data, 16)
    off, n = 32, 0
    for _ in range(ncmds):
        cmd, size = struct.unpack_from('<II', data, off)
        if cmd in DYLIB_CMDS:
            name_off, = struct.unpack_from('<I', data, off + 8)
            start = off + name_off
            end = bytes(data[start:off + size]).index(b'\0') + start
            if bytes(data[start:end]).decode('utf-8', 'replace') == old:
                enc = new.encode() + b'\0'
                if len(enc) > size - name_off:
                    raise ValueError('no room for %s' % new)
                data[start:off + size] = enc + b'\0' * (size - name_off - len(enc))
                n += 1
        off += size
    return n
