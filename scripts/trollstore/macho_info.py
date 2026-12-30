"""Mach-O inspection helpers for the TrollStore pipeline.

Parsing of chained-fixup imports is reused from scripts/macho.py.  The
load-command relocation below is a Python port of encore_move_libraries /
encore_header_size / encore_header_room in tweak/patcher/rewrite.cpp, and
redirect_runtime ports encore_redirect_runtime from the same file, so the
offline pipeline produces the same embedded layout as the on-device
"Export Patched IPA" path (libraries in Frameworks/e).
"""
import os
import plistlib
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import macho  # noqa: E402

MH_MAGIC_64 = 0xFEEDFACF
MH_CIGAM_64 = 0xCFFAEDFE
FAT_MAGIC = 0xCAFEBABE
FAT_CIGAM = 0xBEBAFECA
CPU_TYPE_ARM64 = 0x0100000C
LC_ID_DYLIB = 0xD
LC_RPATH = 0x8000001C
LC_CODE_SIGNATURE = 0x1D
LC_ENCRYPTION_INFO = 0x21
LC_ENCRYPTION_INFO_64 = 0x2C
LC_VERSION_MIN_IPHONEOS = 0x25
LC_BUILD_VERSION = 0x32
LC_DYLD_EXPORTS_TRIE = 0x80000033
LC_DYLD_INFO = 0x22
LC_DYLD_INFO_ONLY = 0x80000022
LC_FUNCTION_STARTS = 0x26
LC_DATA_IN_CODE = 0x29
LC_CODE_SIGN_DRS = 0x2B
LC_SEGMENT_SPLIT_INFO = 0x1E
LC_LINKER_OPTIMIZATION_HINT = 0x6E
LC_SYMTAB = 0x2
# linkedit_data_command: cmd, cmdsize, dataoff, datasize
_LINKEDIT_CMDS = frozenset((LC_FUNCTION_STARTS, LC_DATA_IN_CODE, LC_CODE_SIGN_DRS,
                            LC_SEGMENT_SPLIT_INFO, LC_LINKER_OPTIMIZATION_HINT,
                            LC_CODE_SIGNATURE))
HEADER_LIMIT = 16384  # iOS 16 refuses longer executable headers on some phones

FILETYPES = {1: 'object', 2: 'execute', 6: 'dylib', 7: 'dylinker',
             8: 'bundle', 9: 'dylib_stub', 10: 'dsym', 11: 'kext'}


def magic_of(data):
    if len(data) < 4:
        return None
    return struct.unpack_from('<I', data, 0)[0]


def is_macho(data):
    return magic_of(data) in (MH_MAGIC_64, MH_CIGAM_64, FAT_MAGIC, FAT_CIGAM,
                              0xFEEDFACE, 0xCEFAEDFE)


def load_commands(data):
    """[(cmd, cmdsize, offset)] for a thin 64-bit Mach-O; [] otherwise.

    Parsing stops at the first malformed command: cmdsize must be at least
    8 and the command must lie inside both the file and the declared
    sizeofcmds region, so a forged header cannot walk past the data."""
    if magic_of(data) != MH_MAGIC_64 or len(data) < 32:
        return []
    ncmds, sizeofcmds = struct.unpack_from('<II', data, 16)
    limit = min(len(data), 32 + sizeofcmds)
    out, off = [], 32
    for _ in range(ncmds):
        if off + 8 > limit:
            break
        cmd, cmdsize = struct.unpack_from('<II', data, off)
        if cmdsize < 8 or off + cmdsize > limit:
            break
        out.append((cmd, cmdsize, off))
        off += cmdsize
    return out


def _commands_well_formed(data):
    """True when every declared load command parsed and they exactly fill
    sizeofcmds inside the file (no truncated or forged command block)."""
    if magic_of(data) != MH_MAGIC_64 or len(data) < 32:
        return False
    ncmds, sizeofcmds = struct.unpack_from('<II', data, 16)
    if 32 + sizeofcmds > len(data):
        return False
    commands = load_commands(data)
    return len(commands) == ncmds and \
        sum(cmdsize for _cmd, cmdsize, _off in commands) == sizeofcmds


def _lc_string(data, off, cmdsize):
    if cmdsize < 12:
        return None
    name_off, = struct.unpack_from('<I', data, off + 8)
    if name_off >= cmdsize:
        return None
    start = off + name_off
    end = data.find(b'\0', start, off + cmdsize)
    if end < 0:
        end = off + cmdsize
    return data[start:end].decode('utf-8', 'replace')


def describe(data, rel=''):
    """Structural summary of one Mach-O image.  Never raises on bad input."""
    info = {'path': rel, 'size': len(data), 'kind': 'not-macho',
            'supported': False, 'problems': []}
    magic = magic_of(data)
    if magic in (FAT_MAGIC, FAT_CIGAM):
        info['kind'] = 'fat'
        info['problems'].append('FAT/universal Mach-O is not supported in phase 1')
        if len(data) >= 8:
            nfat = struct.unpack_from('>I', data, 4)[0]
            slices = []
            for i in range(min(nfat, 16)):
                at = 8 + i * 20
                if at + 20 <= len(data):
                    cputype, subtype, off, size, _align = struct.unpack_from('>IIIII', data, at)
                    slices.append({'cputype': hex(cputype), 'cpusubtype': subtype,
                                   'offset': off, 'size': size})
            info['slices'] = slices
        return info
    if magic != MH_MAGIC_64:
        if magic in (0xFEEDFACE, 0xCEFAEDFE, MH_CIGAM_64):
            info['kind'] = 'thin-non-arm64'
            info['problems'].append('not a thin little-endian arm64 Mach-O')
        return info
    if len(data) < 32:
        info['problems'].append('truncated Mach-O header')
        return info
    _magic, cputype, subtype, filetype, ncmds, sizeofcmds, flags, _res = \
        struct.unpack_from('<IIIIIIII', data, 0)
    info.update(kind='thin', cputype=hex(cputype), cpusubtype=subtype & 0xFFFFFF,
                cpu_subtype_capabilities=subtype >> 24,
                filetype=filetype, filetype_name=FILETYPES.get(filetype, str(filetype)),
                ncmds=ncmds, sizeofcmds=sizeofcmds, flags=hex(flags),
                header_size=32 + sizeofcmds, header_room=header_room(data),
                libraries=[], rpaths=[], cryptid=None, chained_fixups=False,
                build_version=None, code_signature=None, data_const_read_only=False)
    info['header_slack'] = max(0, info['header_room'] - info['header_size'])
    if cputype != CPU_TYPE_ARM64:
        info['problems'].append('CPU type %s is not arm64' % hex(cputype))
    for cmd, cmdsize, off in load_commands(data):
        if cmd in macho.DYLIB_CMDS or cmd == LC_ID_DYLIB:
            name = _lc_string(data, off, cmdsize)
            entry = {'cmd': hex(cmd), 'path': name,
                     'weak': cmd == macho.LC_LOAD_WEAK_DYLIB,
                     'reexport': cmd == macho.LC_REEXPORT_DYLIB,
                     'id': cmd == LC_ID_DYLIB}
            info['libraries'].append(entry)
            if entry['id']:
                info['install_name'] = name
        elif cmd == LC_RPATH:
            info['rpaths'].append(_lc_string(data, off, cmdsize))
        elif cmd in (LC_ENCRYPTION_INFO, LC_ENCRYPTION_INFO_64) and cmdsize >= 20:
            info['cryptid'] = struct.unpack_from('<I', data, off + 16)[0]
        elif cmd == macho.LC_DYLD_CHAINED_FIXUPS:
            info['chained_fixups'] = True
        elif cmd == LC_BUILD_VERSION and cmdsize >= 24:
            platform, minos, sdk = struct.unpack_from('<III', data, off + 8)
            info['build_version'] = {'platform': platform,
                                     'minos': _version(minos), 'sdk': _version(sdk)}
        elif cmd == LC_VERSION_MIN_IPHONEOS and cmdsize >= 16:
            version, sdk = struct.unpack_from('<II', data, off + 8)
            info['build_version'] = {'platform': None,
                                     'minos': _version(version), 'sdk': _version(sdk)}
        elif cmd == LC_CODE_SIGNATURE and cmdsize >= 16:
            off_, size = struct.unpack_from('<II', data, off + 8)
            info['code_signature'] = {'offset': off_, 'size': size}
        elif cmd == macho.LC_SEGMENT_64 and cmdsize >= 72:
            segname = data[off + 8:off + 24].split(b'\0')[0].decode('latin1')
            segflags, = struct.unpack_from('<I', data, off + 68)
            if segname == '__DATA_CONST' and segflags & 0x10:
                info['data_const_read_only'] = True
    if info['cryptid']:
        info['problems'].append('encrypted Mach-O (cryptid=%d)' % info['cryptid'])
    if not info['chained_fixups']:
        info['problems'].append('no LC_DYLD_CHAINED_FIXUPS (classic fixups are not rewritten in phase 1)')
    info['supported'] = (cputype == CPU_TYPE_ARM64 and not info['cryptid']
                         and info['chained_fixups'])
    if info['chained_fixups']:
        try:
            parsed = macho.parse_imports(data)
            info['imports'] = [{'name': e['name'], 'library': e['libpath'],
                                'leaf': e['leaf'], 'ordinal': e['libord'],
                                'weak': bool(e['weak'])} for e in parsed['entries']]
            info['ord_libs'] = parsed['ord_libs']
        except Exception as e:  # malformed fixups: report, do not crash analysis
            info['imports'] = []
            info['problems'].append('cannot parse chained-fixup imports: %s' % e)
            info['supported'] = False
    else:
        info['imports'] = []
    return info


def _version(v):
    return '%d.%d.%d' % (v >> 16, (v >> 8) & 0xFF, v & 0xFF)


def header_room(data):
    """First file offset used by segment/section/linkedit data.

    Port of encore_header_room, extended to the linkedit blobs (chained
    fixups, export trie, code signature, dyld info ranges, function
    starts, symbol table) so growing the load commands never overwrites
    them.  When nothing references file data at all (a sectionless dylib),
    there is no slack: the room ends with the existing load commands."""
    first = len(data)
    found = False

    def note(offset):
        nonlocal first, found
        if offset and offset < len(data):
            first = min(first, offset)
            found = True

    for cmd, cmdsize, off in load_commands(data):
        if cmd == macho.LC_SEGMENT_64 and cmdsize >= 72:
            fileoff, = struct.unpack_from('<Q', data, off + 40)
            note(fileoff)
            nsects, = struct.unpack_from('<I', data, off + 64)
            # Only sections that actually fit in the command; a forged
            # nsects must not turn this into an unbounded loop.
            nsects = min(nsects, (cmdsize - 72) // 80)
            for i in range(nsects):
                at = off + 72 + i * 80
                sec_off, = struct.unpack_from('<I', data, at + 48)
                note(sec_off)
        elif cmd in _LINKEDIT_CMDS and cmdsize >= 16:
            note(struct.unpack_from('<I', data, off + 8)[0])
        elif cmd == macho.LC_DYLD_CHAINED_FIXUPS and cmdsize >= 16:
            note(struct.unpack_from('<I', data, off + 8)[0])
        elif cmd == LC_DYLD_EXPORTS_TRIE and cmdsize >= 16:
            note(struct.unpack_from('<I', data, off + 8)[0])
        elif cmd in (LC_DYLD_INFO, LC_DYLD_INFO_ONLY) and cmdsize >= 48:
            # rebase/bind/weak_bind/lazy_bind/export offset+size pairs
            for at in range(off + 8, off + 48, 8):
                note(struct.unpack_from('<I', data, at)[0])
        elif cmd == LC_SYMTAB and cmdsize >= 24:
            note(struct.unpack_from('<I', data, off + 8)[0])   # symoff
            note(struct.unpack_from('<I', data, off + 16)[0])  # stroff
    if not found:
        sizeofcmds = struct.unpack_from('<I', data, 20)[0] \
            if len(data) >= 32 else 0
        return min(len(data), 32 + sizeofcmds)
    return first


def header_size(data, paths):
    """Header size after renaming load commands per paths (encore_header_size)."""
    size = 32 + struct.unpack_from('<I', data, 20)[0]
    for cmd, cmdsize, off in load_commands(data):
        if cmd not in macho.DYLIB_CMDS or cmdsize < 24:
            continue
        name_off, = struct.unpack_from('<I', data, off + 8)
        if name_off < 24 or name_off >= cmdsize:
            continue
        name = _lc_string(data, off, cmdsize)
        if name in paths:
            size += ((name_off + len(paths[name].encode()) + 1 + 7) & ~7) - cmdsize
    return size


def move_libraries(data, paths):
    """Rename dylib load commands, rebuilding the command block in header slack.

    Port of encore_move_libraries.  Returns (new_bytes, moved_install_names).
    Raises ValueError when the longer paths do not fit before the first data.
    """
    if magic_of(data) != MH_MAGIC_64:
        raise ValueError('not a thin arm64 Mach-O')
    # Renaming rebuilds the whole command block; a truncated/forged block
    # would silently drop commands or inflate the file, so refuse it.
    # (Checked only when a rename actually applies, below.)
    old_end = 32 + struct.unpack_from('<I', data, 20)[0]
    first_data = header_room(data)
    commands = bytearray()
    moved = set()
    for cmd, cmdsize, off in load_commands(data):
        if cmd in macho.DYLIB_CMDS:
            if cmdsize < 24:
                raise ValueError('bad dylib load command')
            name_off, = struct.unpack_from('<I', data, off + 8)
            if name_off < 24 or name_off >= cmdsize:
                raise ValueError('bad dylib load command')
            name = _lc_string(data, off, cmdsize)
            if name in paths:
                enc = paths[name].encode() + b'\0'
                grown = (name_off + len(enc) + 7) & ~7
                block = bytearray(grown)
                block[:name_off] = data[off:off + name_off]
                struct.pack_into('<I', block, 4, grown)
                block[name_off:name_off + len(enc)] = enc
                commands += block
                moved.add(name)
                continue
        commands += data[off:off + cmdsize]
    if not moved:
        return bytes(data), moved
    if not _commands_well_formed(data):
        raise ValueError('malformed load command block (ncmds/sizeofcmds '
                         'do not match the file); refusing to rename libraries')
    if 32 + len(commands) > first_data:
        raise ValueError('no header room for the libraries\' new paths: '
                         'need %d, have %d' % (32 + len(commands), first_data))
    out = bytearray(data)
    span = max(old_end - 32, len(commands))
    out[32:32 + span] = b'\0' * span
    out[32:32 + len(commands)] = commands
    struct.pack_into('<I', out, 20, len(commands))
    return bytes(out), moved


def has_rpath(data, rpath):
    for cmd, cmdsize, off in load_commands(data):
        if cmd == LC_RPATH and _lc_string(data, off, cmdsize) == rpath:
            return True
    return False


def is_executable(data):
    return magic_of(data) == MH_MAGIC_64 and len(data) >= 16 and \
        struct.unpack_from('<I', data, 12)[0] == 2


_RUNTIME_REDIRECTS = {'_swift_getGenericMetadata': '_$encoreGenericMetadata',
                      '_swift_getWitnessTable': '_$encoreWitnessTable'}


def redirect_runtime(data, own=False):
    """Port of encore_redirect_runtime: parameter-pack runtime entry points
    must reach EncoreApps16, because without a jailbreak nothing can hook
    libswiftCore.  own=True is for EncoreApps16 itself (ordinal 0)."""
    try:
        table = macho.parse_imports(data)
    except Exception:
        return bytes(data)
    ordinal = 0
    for i, lib in enumerate(table['ord_libs'], 1):
        if lib and lib.endswith('/EncoreApps16.dylib'):
            ordinal = i
    if not own and not ordinal:
        return bytes(data)
    out = bytearray(data)
    for e in table['entries']:
        replacement = _RUNTIME_REDIRECTS.get(e['name'])
        if not replacement or e['libpath'] != '/usr/lib/swift/libswiftCore.dylib':
            continue
        start = e['name_offset']
        out[start:start + len(e['name'])] = replacement.encode().ljust(len(e['name']), b'\0')
        macho.set_import_ordinal(out, e, 0 if own else ordinal)
    return bytes(out)


def _read_uleb(data, at, end):
    value = shift = 0
    while at < end:
        b = data[at]
        at += 1
        value |= (b & 0x7F) << shift
        shift += 7
        if not b & 0x80:
            return value, at
    raise ValueError('truncated export trie')


def export_trie_symbols(data):
    """Symbols exported by a Mach-O, from its dyld export trie.

    This replaces `nm -gjU` (rewrite_app.load_exports) so export detection
    works off macOS too.  Re-exported symbols are not included; see
    reexported_libraries()."""
    start = size = 0
    for cmd, cmdsize, off in load_commands(data):
        if cmd == LC_DYLD_EXPORTS_TRIE and cmdsize >= 16:
            start, size = struct.unpack_from('<II', data, off + 8)
        elif cmd in (LC_DYLD_INFO, LC_DYLD_INFO_ONLY) and cmdsize >= 48:
            start, size = struct.unpack_from('<II', data, off + 40)
    if not start or not size or start + size > len(data):
        return set()
    end = start + size
    symbols, todo, visits = set(), [(0, '')], 0
    while todo:
        node, prefix = todo.pop()
        visits += 1
        if visits > size + 1 or start + node >= end:
            raise ValueError('bad export trie')
        terminal, at = _read_uleb(data, start + node, end)
        children = at + terminal
        if terminal:
            symbols.add(prefix)
        if children >= end:
            continue
        count = data[children]
        at = children + 1
        for _ in range(count):
            nul = data.find(b'\0', at, end)
            if nul < 0:
                raise ValueError('bad export trie')
            edge = data[at:nul].decode('utf-8', 'replace')
            child, at = _read_uleb(data, nul + 1, end)
            todo.append((child, prefix + edge))
    return symbols


def reexported_libraries(data):
    return [lib['path'] for lib in describe(data).get('libraries', [])
            if lib.get('reexport') and lib.get('path')]


JAILBREAK_ENTITLEMENTS = {'platform-application', 'get-task-allow',
                          'run-unsigned-code',
                          'com.apple.private.skip-library-validation',
                          'com.apple.private.security.no-container'}


def extract_entitlements(data):
    """(entitlements dict, code-signing identifier) from LC_CODE_SIGNATURE.

    Port of signingFor() in tweak/patcher/main.mm, minus the jailbreak
    entitlement set: plainSigning() there strips exactly those keys for an
    exported IPA because TrollStore refuses some of them."""
    entitlements, identifier = {}, None
    for cmd, cmdsize, off in load_commands(data):
        if cmd != LC_CODE_SIGNATURE or cmdsize < 16:
            continue
        sig_off, sig_size = struct.unpack_from('<II', data, off + 8)
        if sig_off + 12 > len(data) or \
                struct.unpack_from('>I', data, sig_off)[0] != 0xFADE0CC0:
            continue
        count = struct.unpack_from('>I', data, sig_off + 8)[0]
        for i in range(min(count, 64)):
            index_at = sig_off + 12 + i * 8
            if index_at + 8 > len(data):
                break
            _type, blob_rel = struct.unpack_from('>II', data, index_at)
            blob = sig_off + blob_rel
            if blob + 8 > len(data):
                continue
            blob_magic, blob_size = struct.unpack_from('>II', data, blob)
            if blob_size < 8 or blob + blob_size > len(data):
                continue
            if blob_magic == 0xFADE0C02 and identifier is None and blob_size >= 24:
                ident_off = struct.unpack_from('>I', data, blob + 20)[0]
                if ident_off < blob_size:
                    raw = data[blob + ident_off:blob + blob_size].split(b'\0')[0]
                    identifier = raw.decode('utf-8', 'replace')
            elif blob_magic == 0xFADE7171:  # entitlements
                try:
                    parsed = plistlib.loads(data[blob + 8:blob + blob_size])
                except Exception:
                    parsed = None
                if isinstance(parsed, dict):
                    entitlements.update(parsed)
    return entitlements, identifier


def plain_entitlements(data):
    """Entitlements to sign an exported binary with: an executable keeps its
    own (minus jailbreak-only keys); libraries get none.  Mirrors
    plainSigning() in tweak/patcher/main.mm."""
    if not is_executable(data):
        return {}
    entitlements, _identifier = extract_entitlements(data)
    for key in JAILBREAK_ENTITLEMENTS:
        entitlements.pop(key, None)
    return entitlements


def add_load_dylib(data, path):
    """Append an LC_LOAD_DYLIB for path in header slack.

    Returns new bytes, or None when already present / no room.
    """
    if magic_of(data) != MH_MAGIC_64 or not _commands_well_formed(data):
        return None
    for cmd, cmdsize, off in load_commands(data):
        if cmd in macho.DYLIB_CMDS and _lc_string(data, off, cmdsize) == path:
            return None
    enc = path.encode() + b'\0'
    cmdsize = (24 + len(enc) + 7) & ~7
    old_end = 32 + struct.unpack_from('<I', data, 20)[0]
    if old_end + cmdsize > header_room(data):
        return None
    out = bytearray(data)
    block = bytearray(cmdsize)
    # LC_LOAD_DYLIB, cmdsize, name offset, timestamp, current/compat version
    struct.pack_into('<IIIIII', block, 0, 0xc, cmdsize, 24, 2, 0, 0)
    block[24:24 + len(enc)] = enc
    out[old_end:old_end + cmdsize] = block
    struct.pack_into('<I', out, 16, struct.unpack_from('<I', data, 16)[0] + 1)
    struct.pack_into('<I', out, 20, struct.unpack_from('<I', data, 20)[0] + cmdsize)
    return bytes(out)
