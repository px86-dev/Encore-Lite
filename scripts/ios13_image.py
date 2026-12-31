"""Offline arm64 iPhone Mach-O inspector for iOS 13 compatibility checks.

This module only reads the supplied bytes. It never mutates its input and does
not invoke external tools.
"""
import struct

MH_MAGIC_64 = 0xFEEDFACF
FAT_MAGIC = 0xCAFEBABE
FAT_MAGIC_64 = 0xCAFEBABF
CPU_TYPE_ARM64 = 0x0100000C
CPU_SUBTYPE_MASK = 0x00FFFFFF

LC_SYMTAB = 0x02
LC_LOAD_DYLIB = 0x0C
LC_LOAD_WEAK_DYLIB = 0x80000018
LC_REEXPORT_DYLIB = 0x8000001F
LC_LAZY_LOAD_DYLIB = 0x20
LC_LOAD_UPWARD_DYLIB = 0x80000023
LC_ID_DYLIB = 0x0D
LC_LOAD_DYLINKER = 0x0E
LC_SEGMENT_64 = 0x19
LC_ENCRYPTION_INFO_64 = 0x2C
LC_DYLD_INFO = 0x22
LC_DYLD_INFO_ONLY = 0x80000022
LC_VERSION_MIN_MACOSX = 0x24
LC_VERSION_MIN_IPHONEOS = 0x25
LC_VERSION_MIN_TVOS = 0x2F
LC_VERSION_MIN_WATCHOS = 0x30
LC_BUILD_VERSION = 0x32
LC_DYLD_CHAINED_FIXUPS = 0x80000034
LC_RPATH = 0x8000001C

DYLIB_COMMANDS = {
    LC_LOAD_DYLIB,
    LC_LOAD_WEAK_DYLIB,
    LC_REEXPORT_DYLIB,
    LC_LAZY_LOAD_DYLIB,
    LC_LOAD_UPWARD_DYLIB,
}

N_STAB = 0xE0
N_TYPE = 0x0E
N_UNDF = 0x00
N_EXT = 0x01
N_WEAK_REF = 0x0040

DYLD_CHAINED_PTR_START_NONE = 0xFFFF
DYLD_CHAINED_PTR_START_MULTI = 0x8000


def _check_range(offset, size, total, label):
    if offset < 0 or size < 0 or offset > total or size > total - offset:
        raise ValueError('invalid %s offset/size' % label)


def _unpack(fmt, data, offset, limit, label):
    size = struct.calcsize(fmt)
    if offset < 0 or limit > len(data) or offset > limit - size:
        raise ValueError('truncated %s' % label)
    return struct.unpack_from(fmt, data, offset)


def _read_cstring(data, start, end, label):
    if start < 0 or end > len(data) or start >= end:
        raise ValueError('invalid %s range' % label)
    nul = data.find(b'\0', start, end)
    if nul < 0:
        raise ValueError('unterminated %s' % label)
    try:
        return data[start:nul].decode('utf-8')
    except UnicodeDecodeError as exc:
        raise ValueError('invalid UTF-8 in %s' % label) from exc


def _format_version(value):
    major = value >> 16
    minor = (value >> 8) & 0xFF
    patch = value & 0xFF
    if patch:
        return '%d.%d.%d' % (major, minor, patch)
    return '%d.%d' % (major, minor)


def _select_thin_image(data):
    if len(data) < 4:
        raise ValueError('truncated Mach-O header')
    magic = struct.unpack_from('>I', data, 0)[0]
    if magic not in (FAT_MAGIC, FAT_MAGIC_64):
        return data
    fat64 = magic == FAT_MAGIC_64
    if len(data) < 8:
        raise ValueError('truncated FAT header')
    count = struct.unpack_from('>I', data, 4)[0]
    entry_size = 32 if fat64 else 20
    if count == 0 or count > (len(data) - 8) // entry_size:
        raise ValueError('invalid FAT architecture count')
    selected = None
    for index in range(count):
        offset = 8 + index * entry_size
        if fat64:
            cputype, subtype, slice_off, slice_size, align, _reserved = struct.unpack_from(
                '>IIQQII', data, offset)
        else:
            cputype, subtype, slice_off, slice_size, align = struct.unpack_from(
                '>IIIII', data, offset)
        if slice_size == 0:
            raise ValueError('empty FAT slice')
        _check_range(slice_off, slice_size, len(data), 'FAT slice')
        if align > (63 if fat64 else 31):
            raise ValueError('invalid FAT slice alignment')
        if cputype == CPU_TYPE_ARM64 and subtype & CPU_SUBTYPE_MASK == 0:
            if selected is None:
                selected = (slice_off, slice_size)
    if selected is None:
        raise ValueError('FAT image has no arm64 subtype 0 slice')
    return data[selected[0]:selected[0] + selected[1]]


def _parse_symtab(data, symtab, loads):
    symoff, nsyms, stroff, strsize = symtab
    undefined = []
    seen = set()
    str_end = stroff + strsize
    for index in range(nsyms):
        entry_off = symoff + index * 16
        n_strx, n_type, _n_sect, n_desc, _n_value = _unpack(
            '<IBBHQ', data, entry_off, len(data), 'symbol table entry')
        if n_strx >= strsize:
            raise ValueError('symbol name offset out of range')
        name_start = stroff + n_strx
        nul = data.find(b'\0', name_start, str_end)
        if nul < 0:
            raise ValueError('unterminated symbol name')
        if (n_type & N_STAB) == 0 and (n_type & N_TYPE) == N_UNDF and n_type & N_EXT:
            try:
                name = data[name_start:nul].decode('utf-8')
            except UnicodeDecodeError as exc:
                raise ValueError('invalid UTF-8 in symbol name') from exc
            if name and name not in seen:
                seen.add(name)
                ordinal = (n_desc >> 8) & 0xFF
                provider = loads[ordinal - 1]['path'] if (
                    1 <= ordinal <= len(loads)) else None
                undefined.append((name, bool(n_desc & N_WEAK_REF), provider))
    return undefined


def _read_uleb(stream, pos):
    value = 0
    shift = 0
    for index in range(10):
        if pos >= len(stream):
            raise ValueError('truncated ULEB128')
        byte = stream[pos]
        pos += 1
        if index == 9 and (byte & 0xFE):
            raise ValueError('ULEB128 exceeds 64 bits')
        value |= (byte & 0x7F) << shift
        if not byte & 0x80:
            return value, pos
        shift += 7
    raise ValueError('unterminated ULEB128')


def _read_sleb(stream, pos):
    value = 0
    shift = 0
    for index in range(10):
        if pos >= len(stream):
            raise ValueError('truncated SLEB128')
        byte = stream[pos]
        pos += 1
        if index == 9 and byte & 0x80:
            raise ValueError('SLEB128 exceeds 64 bits')
        value |= (byte & 0x7F) << shift
        shift += 7
        if not byte & 0x80:
            if shift < 64 and byte & 0x40:
                value |= -(1 << shift)
            return value, pos
    raise ValueError('unterminated SLEB128')


def _append_import(imports, seen, symbol, provider, weak):
    weak = bool(weak)
    key = (symbol, provider, weak)
    if key not in seen:
        seen.add(key)
        imports.append({'symbol': symbol, 'provider': provider, 'weak': weak})


def _dedupe_imports(entries):
    imports = []
    seen = set()
    for entry in entries:
        _append_import(imports, seen, entry['symbol'], entry['provider'], entry['weak'])
    return imports


def _parse_chained(data, chained, loads):
    dataoff, datasize = chained
    if datasize < 28:
        raise ValueError('truncated chained fixups header')
    blob = data[dataoff:dataoff + datasize]
    (version, starts_off, imports_off, symbols_off, imports_count,
     imports_format, symbols_format) = _unpack(
        '<7I', blob, 0, datasize, 'chained fixups header')
    if version != 0:
        raise ValueError('unsupported chained fixups version')
    if symbols_format != 0:
        raise ValueError('unsupported chained symbols format')

    if starts_off < 28 or starts_off > datasize - 4:
        raise ValueError('invalid chained starts offset')
    seg_count = _unpack('<I', blob, starts_off, datasize, 'chained starts')[0]
    if seg_count > (datasize - starts_off - 4) // 4:
        raise ValueError('invalid chained segment count')
    table_end = 4 + seg_count * 4
    formats = set()
    for index in range(seg_count):
        seg_rel = _unpack(
            '<I', blob, starts_off + 4 + index * 4, datasize,
            'chained segment offset')[0]
        if seg_rel == 0:
            continue
        if seg_rel < table_end:
            raise ValueError('chained segment starts overlap')
        seg_abs = starts_off + seg_rel
        if seg_abs > datasize - 22:
            raise ValueError('truncated chained segment starts')
        seg_size, page_size, pointer_format, _vmoff, _max_valid, page_count = _unpack(
            '<IHHQIH', blob, seg_abs, datasize, 'chained segment starts')
        if seg_size < 22 or seg_size > datasize - seg_abs:
            raise ValueError('invalid chained segment starts size')
        if page_count > (seg_size - 22) // 2:
            raise ValueError('invalid chained page count')
        if page_count:
            if page_size == 0 or page_size & (page_size - 1):
                raise ValueError('invalid chained page size')
            for page_index in range(page_count):
                page_start = _unpack(
                    '<H', blob, seg_abs + 22 + page_index * 2, datasize,
                    'chained page start')[0]
                if page_start in (DYLD_CHAINED_PTR_START_NONE,
                                  DYLD_CHAINED_PTR_START_MULTI):
                    continue
                if page_start >= page_size:
                    raise ValueError('chained page start out of range')
        formats.add(pointer_format)

    if imports_format == 1:
        width = 4
    elif imports_format == 2:
        width = 8
    elif imports_format == 3:
        width = 16
    else:
        raise ValueError('unsupported chained imports format')
    _check_range(imports_off, imports_count * width, datasize, 'chained imports')
    if imports_count and imports_off < 28:
        raise ValueError('chained imports overlap header')
    _check_range(symbols_off, 0, datasize, 'chained symbols')
    if imports_count and symbols_off < 28:
        raise ValueError('chained symbols overlap header')

    imports = []
    seen = set()
    for index in range(imports_count):
        entry_off = imports_off + index * width
        if imports_format in (1, 2):
            value = _unpack('<I', blob, entry_off, datasize, 'chained import')[0]
            libord = value & 0xFF
            weak = bool((value >> 8) & 1)
            nameoff = value >> 9
        else:
            value = _unpack('<Q', blob, entry_off, datasize, 'chained import')[0]
            libord = value & 0xFFFF
            weak = bool((value >> 16) & 1)
            nameoff = (value >> 32) & 0xFFFFFFFF
        name_abs = symbols_off + nameoff
        if name_abs >= datasize:
            raise ValueError('chained symbol name offset out of range')
        symbol = _read_cstring(blob, name_abs, datasize, 'chained import symbol')
        if not symbol:
            raise ValueError('empty chained import symbol')
        provider = loads[libord - 1]['path'] if 1 <= libord <= len(loads) else None
        _append_import(imports, seen, symbol, provider, weak)
    return imports, sorted(formats)


def _parse_bind_stream(stream, lazy, loads, max_count):
    imports = []
    seen = set()
    pos = 0
    ordinal = None
    symbol = None
    weak = False

    def record():
        if symbol is None:
            raise ValueError('bind without symbol')
        provider = loads[ordinal - 1]['path'] if (
            isinstance(ordinal, int) and 1 <= ordinal <= len(loads)) else None
        _append_import(imports, seen, symbol, provider, weak)

    while pos < len(stream):
        opcode = stream[pos]
        pos += 1
        op = opcode & 0xF0
        imm = opcode & 0x0F
        if op == 0x00:  # BIND_OPCODE_DONE
            if not lazy:
                break
            ordinal = None
            symbol = None
            weak = False
        elif op == 0x10:  # SET_DYLIB_ORDINAL_IMM
            ordinal = imm
        elif op == 0x20:  # SET_DYLIB_ORDINAL_ULEB
            ordinal, pos = _read_uleb(stream, pos)
        elif op == 0x30:  # SET_DYLIB_SPECIAL_IMM
            ordinal = 0 if imm == 0 else imm - 16
        elif op == 0x40:  # SET_SYMBOL_TRAILING_FLAGS_IMM
            nul = stream.find(b'\0', pos)
            if nul < 0:
                raise ValueError('unterminated bind symbol')
            raw = stream[pos:nul]
            pos = nul + 1
            if not raw:
                raise ValueError('empty bind symbol')
            try:
                symbol = raw.decode('utf-8')
            except UnicodeDecodeError as exc:
                raise ValueError('invalid UTF-8 in bind symbol') from exc
            weak = bool(imm & 1)
        elif op == 0x50:  # SET_TYPE_IMM
            pass
        elif op == 0x60:  # SET_ADDEND_SLEB
            _, pos = _read_sleb(stream, pos)
        elif op == 0x70:  # SET_SEGMENT_AND_OFFSET_ULEB
            _, pos = _read_uleb(stream, pos)
        elif op == 0x80:  # ADD_ADDR_ULEB
            _, pos = _read_uleb(stream, pos)
        elif op == 0x90:  # DO_BIND
            record()
        elif op == 0xA0:  # DO_BIND_ADD_ADDR_ULEB
            record()
            _, pos = _read_uleb(stream, pos)
        elif op == 0xB0:  # DO_BIND_ADD_ADDR_IMM_SCALED
            record()
        elif op == 0xC0:  # DO_BIND_ULEB_TIMES_SKIPPING_ULEB
            count, pos = _read_uleb(stream, pos)
            _, pos = _read_uleb(stream, pos)
            if count > max_count:
                raise ValueError('bind repeat count out of range')
            if count:
                record()
        elif op == 0xD0:  # THREADED
            raise ValueError('unsupported threaded bind opcode')
        else:
            raise ValueError('unknown bind opcode')
    return imports


def inspect_image(data: bytes) -> dict:
    """Return load, import and fixup metadata for an arm64 iPhone image."""
    if not isinstance(data, (bytes, bytearray, memoryview)):
        raise ValueError('image data must be bytes')
    if isinstance(data, bytearray):
        data = bytes(data)
    elif isinstance(data, memoryview):
        data = data.tobytes()
    if len(data) < 32:
        raise ValueError('truncated Mach-O header')
    data = _select_thin_image(data)
    if len(data) < 32:
        raise ValueError('truncated Mach-O header')
    (magic, cputype, cpusubtype, _filetype, ncmds, sizeofcmds,
     _flags, _reserved) = struct.unpack_from('<8I', data, 0)
    if magic != MH_MAGIC_64:
        raise ValueError('unsupported Mach-O magic')
    if cputype != CPU_TYPE_ARM64:
        raise ValueError('unsupported CPU type')
    if cpusubtype & CPU_SUBTYPE_MASK != 0:
        raise ValueError('unsupported arm64 subtype (arm64e is not supported)')
    if sizeofcmds % 4 or sizeofcmds > len(data) - 32:
        raise ValueError('invalid load command table size')
    if ncmds > sizeofcmds // 8:
        raise ValueError('invalid load command count')
    end = 32 + sizeofcmds

    min_os = None
    encrypted = False
    loads = []
    dyld_info = None
    chained = None
    symtab = None
    offset = 32
    for _ in range(ncmds):
        if offset > end - 8:
            raise ValueError('truncated load command')
        cmd, size = struct.unpack_from('<II', data, offset)
        if size < 8 or size % 4 or size > end - offset:
            raise ValueError('invalid load command size')
        if cmd in DYLIB_COMMANDS:
            if size < 24:
                raise ValueError('short dylib load command')
            str_off = struct.unpack_from('<I', data, offset + 8)[0]
            if str_off < 24 or str_off >= size:
                raise ValueError('invalid dylib path offset')
            path = _read_cstring(data, offset + str_off, offset + size, 'dylib path')
            if not path:
                raise ValueError('empty dylib path')
            loads.append({'path': path, 'weak': cmd == LC_LOAD_WEAK_DYLIB})
        elif cmd == LC_ID_DYLIB:
            if size < 24:
                raise ValueError('short dylib ID command')
            str_off = struct.unpack_from('<I', data, offset + 8)[0]
            if str_off < 24 or str_off >= size:
                raise ValueError('invalid dylib ID offset')
            _read_cstring(data, offset + str_off, offset + size, 'dylib ID')
        elif cmd == LC_RPATH:
            if size < 12:
                raise ValueError('short rpath command')
            str_off = struct.unpack_from('<I', data, offset + 8)[0]
            if str_off < 12 or str_off >= size:
                raise ValueError('invalid rpath offset')
            _read_cstring(data, offset + str_off, offset + size, 'rpath')
        elif cmd == LC_LOAD_DYLINKER:
            if size < 12:
                raise ValueError('short dylinker command')
            str_off = struct.unpack_from('<I', data, offset + 8)[0]
            if str_off < 12 or str_off >= size:
                raise ValueError('invalid dylinker offset')
            _read_cstring(data, offset + str_off, offset + size, 'dylinker path')
        elif cmd == LC_SEGMENT_64:
            if size < 72:
                raise ValueError('short segment command')
            nsects = struct.unpack_from('<I', data, offset + 64)[0]
            if nsects > (size - 72) // 80:
                raise ValueError('invalid section count')
        elif cmd == LC_BUILD_VERSION:
            if size < 24:
                raise ValueError('short LC_BUILD_VERSION')
            platform, minos, _sdk, ntools = struct.unpack_from(
                '<4I', data, offset + 8)
            if platform != 2:
                raise ValueError('unsupported platform')
            if ntools > (size - 24) // 8:
                raise ValueError('invalid build tool count')
            min_os = _format_version(minos)
        elif cmd == LC_VERSION_MIN_IPHONEOS:
            if size < 16:
                raise ValueError('short LC_VERSION_MIN_IPHONEOS')
            version = struct.unpack_from('<I', data, offset + 8)[0]
            if min_os is None:
                min_os = _format_version(version)
        elif cmd in (LC_VERSION_MIN_MACOSX, LC_VERSION_MIN_TVOS,
                     LC_VERSION_MIN_WATCHOS):
            raise ValueError('unsupported platform')
        elif cmd in (LC_DYLD_INFO, LC_DYLD_INFO_ONLY):
            if dyld_info is not None or chained is not None:
                raise ValueError('ambiguous fixup load commands')
            if size < 48:
                raise ValueError('short LC_DYLD_INFO')
            fields = struct.unpack_from('<12I', data, offset)
            pairs = fields[2:]
            for index in range(0, 10, 2):
                _check_range(pairs[index], pairs[index + 1], len(data),
                             'LC_DYLD_INFO data')
            dyld_info = {
                'bind_off': pairs[2],
                'bind_size': pairs[3],
                'lazy_off': pairs[6],
                'lazy_size': pairs[7],
            }
        elif cmd == LC_DYLD_CHAINED_FIXUPS:
            if chained is not None or dyld_info is not None:
                raise ValueError('ambiguous fixup load commands')
            if size < 16:
                raise ValueError('short LC_DYLD_CHAINED_FIXUPS')
            dataoff, datasize = struct.unpack_from('<II', data, offset + 8)
            _check_range(dataoff, datasize, len(data), 'chained fixups')
            chained = (dataoff, datasize)
        elif cmd == LC_SYMTAB:
            if symtab is not None:
                raise ValueError('duplicate LC_SYMTAB')
            if size < 24:
                raise ValueError('short LC_SYMTAB')
            symoff, nsyms, stroff, strsize = struct.unpack_from(
                '<4I', data, offset + 8)
            _check_range(symoff, nsyms * 16, len(data), 'symbol table')
            _check_range(stroff, strsize, len(data), 'string table')
            symtab = (symoff, nsyms, stroff, strsize)
        elif cmd == LC_ENCRYPTION_INFO_64:
            if size < 24:
                raise ValueError('short LC_ENCRYPTION_INFO_64')
            cryptid = struct.unpack_from('<I', data, offset + 16)[0]
            if cryptid:
                encrypted = True
        offset += size
    if offset != end:
        raise ValueError('inconsistent load command count or size')

    imports = []
    warnings = []
    pointer_formats = []
    undefined = _parse_symtab(data, symtab, loads) if symtab is not None else None

    if chained is not None:
        fixups = 'chained'
        imports, pointer_formats = _parse_chained(data, chained, loads)
        if undefined:
            known = {entry['symbol'] for entry in imports}
            missing = [entry for entry in undefined if entry[0] not in known]
            if missing:
                seen = {(e['symbol'], e['provider'], e['weak']) for e in imports}
                for name, weak, provider in missing:
                    _append_import(imports, seen, name, provider, weak)
                warnings.append(
                    'incomplete import coverage: %d undefined LC_SYMTAB '
                    'symbol(s) were absent from chained fixups and were added '
                    'from LC_SYMTAB' % len(missing))
    elif dyld_info is not None:
        fixups = 'classic'
        parsed = []
        bind_off = dyld_info['bind_off']
        bind_size = dyld_info['bind_size']
        lazy_off = dyld_info['lazy_off']
        lazy_size = dyld_info['lazy_size']
        if bind_size:
            parsed.extend(_parse_bind_stream(
                data[bind_off:bind_off + bind_size], False, loads, len(data)))
        if lazy_size:
            parsed.extend(_parse_bind_stream(
                data[lazy_off:lazy_off + lazy_size], True, loads, len(data)))
        imports = _dedupe_imports(parsed)
        if not imports:
            if undefined is None:
                warnings.append(
                    'incomplete import coverage: classic fixups have no bind '
                    'stream imports and LC_SYMTAB is absent')
            elif undefined:
                seen = set()
                for name, weak, provider in undefined:
                    _append_import(imports, seen, name, provider, weak)
                warnings.append(
                    'incomplete import coverage: used undefined LC_SYMTAB '
                    'symbols as a fallback')
        elif undefined is not None:
            known = {entry['symbol'] for entry in imports}
            missing = [entry for entry in undefined if entry[0] not in known]
            if missing:
                seen = {(e['symbol'], e['provider'], e['weak']) for e in imports}
                for name, weak, provider in missing:
                    _append_import(imports, seen, name, provider, weak)
                warnings.append(
                    'incomplete import coverage: %d undefined LC_SYMTAB '
                    'symbol(s) were absent from classic bind imports and were '
                    'added from LC_SYMTAB' % len(missing))
    else:
        fixups = 'none'
        if undefined:
            seen = set()
            for name, weak, provider in undefined:
                _append_import(imports, seen, name, provider, weak)
            warnings.append(
                'incomplete import coverage: image has no dyld fixups; used '
                'undefined LC_SYMTAB symbols as a fallback')

    return {
        'min_os': min_os,
        'encrypted': encrypted,
        'fixups': fixups,
        'pointer_formats': pointer_formats,
        'loads': loads,
        'imports': imports,
        'warnings': warnings,
    }
