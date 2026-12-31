#!/usr/bin/env python3
"""Offline, read-only iOS 13.1.2 compatibility scan for an IPA archive.

The scanner reads the archive in place with bounded reads.  It never extracts
or executes anything.  Baseline declarations come from 17A860 tbds loaded with
ios13_diff.load_folder, plus the Encore and concurrency export name lists.

Exit codes:
  0  Every inspected image is unencrypted, targets iOS 13.1.2 or lower, uses
     classic fixups or chained pointer format 2, and has no unverified strong
     load, symbol, runtime, warning or embedded-load blocker.
  1  The scan produced a report, but one or more blockers were found.
  2  Usage, archive, plist or baseline input error; no report was produced.

Encore and companion symbol/load matches are reported only as unverified
coverage candidates.  The scan never claims that redirection is implemented.
"""
import argparse
import json
import plistlib
import posixpath
import re
import sys
import zipfile
from pathlib import Path

import ios13_diff

try:
    from ios13_image import inspect_image
except ImportError:
    inspect_image = None

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / 'build/ios13/17A860'
DEFAULT_TBDS = BUILD / 'tbds'
DEFAULT_EXPORTS = BUILD / 'compat/exports.txt'
DEFAULT_CONCURRENCY = BUILD / 'concurrency.exports'

MAX_OS_VERSION = (13, 1, 2)
MAX_OS_TEXT = '13.1.2'
ENCORE_LIBRARY = 'EncoreApps16'
COMPANION_LIBRARY = 'libswift_Concurrency'

# Finite limits keep untrusted archives from turning into unbounded reads.
MAX_ARCHIVE_MEMBERS = 50000
MAX_PLIST_BYTES = 1024 * 1024
MAX_IMAGE_BYTES = 256 * 1024 * 1024
MAX_TOTAL_READ_BYTES = 768 * 1024 * 1024
MAX_BASELINE_FILE_BYTES = 64 * 1024 * 1024

APP_INFO_RE = re.compile(r'^Payload/[^/]+\.app/Info\.plist$')
CANDIDATE_NOTE = ('Encore/companion matches are coverage candidates only; '
                  'redirection and runtime behavior are not verified.')


class ScanError(Exception):
    """Input or scanner setup error that prevents producing a report."""


class BoundedReadError(ScanError):
    """An archive member exceeded a configured read bound."""


def _leaf(path):
    base = str(path).rstrip('/').rsplit('/', 1)[-1]
    if base.endswith('.dylib'):
        base = base[:-6]
        if '.' in base:
            base = base.split('.', 1)[0]
    return base


def _is_companion_path(path):
    return isinstance(path, str) and _leaf(path) == COMPANION_LIBRARY


def _is_encore_path(path):
    return isinstance(path, str) and _leaf(path) == ENCORE_LIBRARY


def _is_swift_runtime(path):
    if not isinstance(path, str) or not path:
        return False
    base = path.rstrip('/').rsplit('/', 1)[-1]
    return base.startswith('libswift')


def _read_baseline_file(path, label):
    path = Path(path)
    try:
        with path.open('rb') as handle:
            data = handle.read(MAX_BASELINE_FILE_BYTES + 1)
    except OSError as exc:
        raise ScanError('cannot read %s %s: %s' % (label, path, exc))
    if len(data) > MAX_BASELINE_FILE_BYTES:
        raise ScanError('%s %s exceeds read limit (%d bytes)' %
                        (label, path, MAX_BASELINE_FILE_BYTES))
    try:
        return data.decode('utf-8')
    except UnicodeDecodeError as exc:
        raise ScanError('%s %s is not UTF-8: %s' % (label, path, exc))


def read_exports(path, label='exports'):
    text = _read_baseline_file(path, label)
    return {line.strip() for line in text.splitlines() if line.strip()}


def load_baseline(tbds=DEFAULT_TBDS, exports=DEFAULT_EXPORTS,
                  concurrency=DEFAULT_CONCURRENCY):
    try:
        libraries = ios13_diff.load_folder(Path(tbds))
    except (OSError, UnicodeError, ValueError) as exc:
        raise ScanError('invalid iOS 13 baseline declarations under %s: %s' %
                        (tbds, exc))
    encore = read_exports(exports, 'Encore exports')
    companion = read_exports(concurrency, 'concurrency exports')
    by_leaf = {}
    for name in sorted(libraries):
        by_leaf.setdefault(_leaf(name), []).append(name)
    return {
        'libraries': libraries,
        'by_leaf': by_leaf,
        'encore': encore,
        'companion': companion,
    }


def parse_os_version(value):
    if not isinstance(value, str):
        return None
    text = value.strip()
    if not text:
        return None
    parts = text.split('.')
    if not 1 <= len(parts) <= 4:
        return None
    numbers = []
    for part in parts:
        if not part.isdigit():
            return None
        numbers.append(int(part))
    while len(numbers) < 3:
        numbers.append(0)
    return tuple(numbers)


def _min_os_blocker(value, label):
    if value is None or (isinstance(value, str) and not value.strip()):
        return '%s minimum OS unknown' % label
    if not isinstance(value, str):
        return '%s minimum OS is not a string' % label
    parsed = parse_os_version(value)
    if parsed is None:
        return '%s minimum OS %r is invalid' % (label, value)
    if parsed > MAX_OS_VERSION:
        return '%s minimum OS %s is above iOS %s' % (label, value, MAX_OS_TEXT)
    return None


def _empty_image(path, kind):
    return {
        'path': path,
        'kind': kind,
        'min_os': None,
        'encrypted': None,
        'fixups': None,
        'pointer_formats': [],
        'warnings': [],
        'blockers': [],
        'missing_strong_frameworks': [],
        'missing_strong_symbols': [],
        'weak_gaps': [],
        'swift_runtime_needs': [],
        'unverified_embedded_loads': [],
        'coverage_candidates': [],
    }


class ArchiveReader:
    def __init__(self, archive, total_limit=MAX_TOTAL_READ_BYTES):
        self.archive = archive
        self.remaining = total_limit

    def read(self, info, limit, label):
        if info.file_size > limit:
            raise BoundedReadError('%s exceeds read limit (%d > %d bytes)' %
                                   (label, info.file_size, limit))
        remaining = self.remaining
        if info.file_size > remaining:
            self.remaining = 0
            raise BoundedReadError(
                '%s exceeds remaining archive read budget (%d > %d bytes)' %
                (label, info.file_size, remaining))
        amount = min(limit, remaining)
        try:
            with self.archive.open(info, 'r') as handle:
                data = handle.read(amount + 1)
        except (RuntimeError, zipfile.BadZipFile, OSError, EOFError) as exc:
            raise ScanError('cannot read %s: %s' % (label, exc))
        if len(data) > limit:
            self.remaining = 0
            raise BoundedReadError('%s exceeds read limit (%d bytes)' %
                                   (label, limit))
        if len(data) > remaining:
            self.remaining = 0
            raise BoundedReadError(
                '%s exceeds remaining archive read budget (%d > %d bytes)' %
                (label, len(data), remaining))
        self.remaining -= len(data)
        return data


def _is_ignored(info):
    name = info.filename
    if info.is_dir() or name.startswith('__MACOSX/'):
        return True
    if any(part.startswith('._') for part in name.split('/')):
        return True
    mode = (info.external_attr >> 16) & 0o170000
    return mode == 0o120000


def _safe_member_name(name):
    if not name or name.startswith('/') or '\\' in name or '\0' in name:
        return False
    return all(part not in ('', '.', '..') for part in name.split('/'))


def _load_plist(reader, info, label):
    try:
        data = reader.read(info, MAX_PLIST_BYTES, label)
    except BoundedReadError as exc:
        raise ScanError(str(exc))
    try:
        value = plistlib.loads(data)
    except Exception as exc:
        raise ScanError('invalid %s: %s' % (label, exc))
    if not isinstance(value, dict):
        raise ScanError('invalid %s: expected a dictionary' % label)
    return value


def _valid_executable_name(value):
    return (isinstance(value, str) and bool(value) and value not in ('.', '..')
            and '/' not in value and '\\' not in value and '\0' not in value)


def _nested_executable(plist, bundle_dir, label):
    executable = plist.get('CFBundleExecutable')
    if executable is None:
        base = posixpath.basename(bundle_dir)
        if base.endswith('.framework'):
            executable = base[:-len('.framework')]
        elif base.endswith('.appex'):
            executable = base[:-len('.appex')]
    if not _valid_executable_name(executable):
        raise ScanError('invalid CFBundleExecutable in %s' % label)
    return executable


def _unknown_entry(path, kind, blocker):
    entry = _empty_image(path, kind)
    entry['blockers'] = [blocker]
    return entry


def _resolve_symbols(provider, baseline):
    if not isinstance(provider, str) or not provider:
        return None
    libraries = baseline['libraries']
    if provider in libraries:
        return libraries[provider]
    if provider.startswith(('@rpath/', '@loader_path/', '@executable_path/')):
        names = baseline['by_leaf'].get(_leaf(provider), [])
        if len(names) == 1:
            return libraries[names[0]]
    return None


def _declared_load(path, baseline, embedded_hits):
    libraries = baseline['libraries']
    if path in libraries:
        return 'baseline'
    if not path.startswith('/'):
        if embedded_hits:
            return 'embedded'
        if path.startswith(('@rpath/', '@loader_path/', '@executable_path/')):
            names = baseline['by_leaf'].get(_leaf(path), [])
            if len(names) == 1:
                return 'baseline'
    return 'unresolved'


def _embedded_candidates(path, current, by_leaf):
    if not isinstance(path, str) or not path or path.startswith('/'):
        return []
    return sorted(p for p in by_leaf.get(_leaf(path), []) if p != current)


def _path_candidates(path):
    candidates = []
    if _is_companion_path(path):
        candidates.append('companion')
    if _is_encore_path(path):
        candidates.append('encore')
    return candidates


def _candidate_key(candidate):
    if candidate['kind'] == 'load':
        return ('load', candidate['candidate'], candidate['path'], '')
    return ('symbol', candidate['candidate'], candidate['provider'] or '',
            candidate['symbol'])


def _analyze_image(path, kind, info, baseline, embedded_by_leaf):
    entry = _empty_image(path, kind)
    blockers = []

    min_os = info.get('min_os')
    reported_min_os = min_os if isinstance(min_os, str) else None
    min_blocker = _min_os_blocker(min_os, 'image')
    if min_blocker:
        blockers.append(min_blocker)

    encrypted_value = info.get('encrypted')
    if isinstance(encrypted_value, bool):
        encrypted = encrypted_value
        if encrypted:
            blockers.append('encrypted image')
    else:
        encrypted = None
        blockers.append('encryption status unknown')

    fixups_value = info.get('fixups')
    fixups = fixups_value if isinstance(fixups_value, str) else None
    raw_formats = info.get('pointer_formats', [])
    formats = []
    if not isinstance(raw_formats, list):
        blockers.append('invalid pointer format list')
    else:
        invalid_format = False
        for value in raw_formats:
            if isinstance(value, int) and not isinstance(value, bool):
                formats.append(value)
            else:
                invalid_format = True
        formats = sorted(set(formats))
        if invalid_format:
            blockers.append('invalid chained pointer format value')

    if fixups is None:
        blockers.append('fixup format unknown; iOS %s supports classic or '
                        'chained pointer format 2' % MAX_OS_TEXT)
    elif fixups == 'classic':
        pass
    elif fixups == 'chained':
        if not formats:
            blockers.append('chained fixups pointer format unknown; iOS %s '
                            'supports classic or chained pointer format 2' %
                            MAX_OS_TEXT)
        if 6 in formats:
            blockers.append('chained fixups pointer format 6 requires '
                            'conversion for iOS %s' % MAX_OS_TEXT)
        unsupported = [value for value in formats if value not in (2, 6)]
        if unsupported:
            blockers.append('unsupported chained fixups pointer format(s): %s; '
                            'iOS %s supports classic or chained pointer format 2' %
                            (', '.join(str(value) for value in unsupported),
                             MAX_OS_TEXT))
    elif fixups == 'none':
        blockers.append('no fixups; iOS %s supports classic or chained pointer '
                        'format 2' % MAX_OS_TEXT)
    else:
        blockers.append('unknown fixup format %r; iOS %s supports classic or '
                        'chained pointer format 2' % (fixups, MAX_OS_TEXT))

    raw_warnings = info.get('warnings', [])
    warnings = []
    if not isinstance(raw_warnings, list):
        blockers.append('image warnings list is invalid')
    else:
        warnings = sorted(str(value) for value in raw_warnings)
        for warning in warnings:
            blockers.append('image inspection warning: %s' % warning)

    raw_loads = info.get('loads')
    loads = []
    if not isinstance(raw_loads, list):
        blockers.append('image load list is missing or invalid')
        raw_loads = []
    for item in raw_loads:
        if not isinstance(item, dict) or not isinstance(item.get('path'), str) \
                or not item['path']:
            blockers.append('invalid load entry in image inspection')
            continue
        weak = item.get('weak', False)
        if not isinstance(weak, bool):
            blockers.append('invalid weak flag for load %s' % item['path'])
            weak = False
        loads.append({'path': item['path'], 'weak': weak})
    loads.sort(key=lambda item: (item['path'], item['weak']))

    raw_imports = info.get('imports')
    imports = []
    if not isinstance(raw_imports, list):
        blockers.append('image import list is missing or invalid')
        raw_imports = []
    for item in raw_imports:
        if not isinstance(item, dict) or not isinstance(item.get('symbol'), str) \
                or not item['symbol']:
            blockers.append('invalid import entry in image inspection')
            continue
        symbol = item['symbol']
        provider = item.get('provider')
        if provider is not None and not isinstance(provider, str):
            blockers.append('invalid provider for import %s' % symbol)
            provider = None
        weak = item.get('weak', False)
        if not isinstance(weak, bool):
            blockers.append('invalid weak flag for import %s' % symbol)
            weak = False
        imports.append({'symbol': symbol, 'provider': provider, 'weak': weak})
    imports.sort(key=lambda item: (item['provider'] or '', item['symbol'],
                                   item['weak']))

    missing_frameworks = set()
    embedded_loads = {}
    weak_load_gaps = {}
    weak_symbol_gaps = {}
    missing_symbols = set()
    coverage = {}
    runtime_facts = {}

    def add_candidate(candidate):
        coverage[_candidate_key(candidate)] = candidate

    def record_runtime(runtime_kind, runtime_path, weak, embedded=(),
                       candidates=()):
        if not _is_swift_runtime(runtime_path):
            return
        fact = runtime_facts.setdefault((runtime_kind, runtime_path), {
            'weak': [],
            'embedded': set(),
            'candidates': set(),
        })
        fact['weak'].append(weak)
        fact['embedded'].update(embedded)
        fact['candidates'].update(candidates)

    for load in loads:
        load_path = load['path']
        weak = load['weak']
        embedded_hits = _embedded_candidates(load_path, path, embedded_by_leaf)
        declaration = _declared_load(load_path, baseline, embedded_hits)
        if declaration == 'baseline':
            continue
        candidates = _path_candidates(load_path)
        if declaration == 'embedded':
            if weak:
                weak_load_gaps[load_path] = {
                    'kind': 'load',
                    'path': load_path,
                    'reason': 'not declared in baseline; embedded candidate is unverified',
                    'embedded_candidates': embedded_hits,
                }
                record_runtime('load', load_path, True,
                               embedded=embedded_hits, candidates=candidates)
            else:
                embedded_loads.setdefault(load_path, set()).update(embedded_hits)
                record_runtime('load', load_path, False,
                               embedded=embedded_hits, candidates=candidates)
            continue

        if weak:
            gap = {
                'kind': 'load',
                'path': load_path,
                'reason': 'not declared in baseline',
            }
            if candidates:
                gap['candidates'] = candidates
            weak_load_gaps[load_path] = gap
            record_runtime('load', load_path, True, candidates=candidates)
            continue

        missing_frameworks.add(load_path)
        for candidate in candidates:
            add_candidate({
                'kind': 'load',
                'candidate': candidate,
                'path': load_path,
                'verified': False,
            })
        record_runtime('load', load_path, False, candidates=candidates)

    for item in imports:
        symbol = item['symbol']
        provider = item['provider']
        weak = item['weak']
        symbols = _resolve_symbols(provider, baseline)
        if symbols is not None and symbol in symbols:
            continue

        if symbols is None:
            reason = ('provider unknown' if provider is None
                      else 'provider not in baseline')
        else:
            reason = 'symbol not declared by baseline provider'
        embedded_hits = _embedded_candidates(provider, path, embedded_by_leaf)
        candidates = []
        if _is_companion_path(provider) and symbol in baseline['companion']:
            candidates.append('companion')
        if symbol in baseline['encore']:
            candidates.append('encore')
        candidates = sorted(candidates)

        if weak:
            gap = {
                'kind': 'symbol',
                'provider': provider,
                'symbol': symbol,
                'reason': reason,
            }
            if candidates:
                gap['candidates'] = candidates
            weak_symbol_gaps[(provider or '', symbol)] = gap
        elif (provider, symbol) not in missing_symbols:
            missing_symbols.add((provider, symbol))
            for candidate in candidates:
                add_candidate({
                    'kind': 'symbol',
                    'candidate': candidate,
                    'provider': provider,
                    'symbol': symbol,
                    'verified': False,
                })

        if symbols is None and provider is not None:
            provider_candidates = set(_path_candidates(provider))
            provider_candidates.update(candidates)
            record_runtime('provider', provider, weak,
                           embedded=embedded_hits,
                           candidates=provider_candidates)

    for load_path in sorted(embedded_loads):
        hits = sorted(embedded_loads[load_path])
        blockers.append('unverified embedded load: %s (embedded candidate%s: %s)' %
                        (load_path, 's' if len(hits) != 1 else '', ', '.join(hits)))
    for load_path in sorted(missing_frameworks):
        blockers.append('missing strong framework: %s' % load_path)
    missing_symbol_rows = [
        {'provider': provider, 'symbol': symbol}
        for provider, symbol in sorted(missing_symbols,
                                       key=lambda pair: (pair[0] or '', pair[1]))
    ]
    for row in missing_symbol_rows:
        provider_text = (row['provider'] if row['provider'] is not None
                         else 'unknown provider')
        blockers.append('missing strong symbol %s from %s' %
                        (row['symbol'], provider_text))

    runtime_needs = []
    for (runtime_kind, runtime_path), fact in sorted(runtime_facts.items()):
        if fact['embedded']:
            status = 'unverified_embedded'
        elif fact['candidates']:
            status = 'candidate'
        else:
            status = 'missing'
        runtime_needs.append({
            'kind': runtime_kind,
            'path': runtime_path,
            'weak': all(fact['weak']),
            'status': status,
            'candidates': sorted(fact['candidates']),
            'embedded': sorted(fact['embedded']),
        })

    weak_gaps = sorted(
        list(weak_load_gaps.values()) + list(weak_symbol_gaps.values()),
        key=lambda gap: (gap['kind'],
                         gap.get('path') or gap.get('provider') or '',
                         gap.get('symbol') or ''))

    entry.update({
        'min_os': reported_min_os,
        'encrypted': encrypted,
        'fixups': fixups,
        'pointer_formats': formats,
        'warnings': warnings,
        'blockers': list(dict.fromkeys(blockers)),
        'missing_strong_frameworks': sorted(missing_frameworks),
        'missing_strong_symbols': missing_symbol_rows,
        'weak_gaps': weak_gaps,
        'swift_runtime_needs': runtime_needs,
        'unverified_embedded_loads': [
            {'path': load_path, 'embedded': sorted(embedded_loads[load_path])}
            for load_path in sorted(embedded_loads)
        ],
        'coverage_candidates': sorted(coverage.values(),
                                      key=_candidate_key),
    })
    return entry


def _get_inspector():
    global inspect_image
    if inspect_image is not None:
        return inspect_image
    try:
        from ios13_image import inspect_image as function
    except ImportError as exc:
        raise ScanError('ios13_image.inspect_image is unavailable: %s' % exc)
    inspect_image = function
    return function


def _scan_archive(archive, baseline, inspector):
    try:
        zf = zipfile.ZipFile(str(archive), 'r')
    except (OSError, zipfile.BadZipFile) as exc:
        raise ScanError('cannot open IPA archive %s: %s' % (archive, exc))
    with zf:
        try:
            infos = zf.infolist()
        except (OSError, zipfile.BadZipFile) as exc:
            raise ScanError('cannot read IPA archive %s: %s' % (archive, exc))
        if len(infos) > MAX_ARCHIVE_MEMBERS:
            raise ScanError('archive has too many members (%d > %d)' %
                            (len(infos), MAX_ARCHIVE_MEMBERS))
        reader = ArchiveReader(zf)
        members = {}
        for info in infos:
            if _is_ignored(info) or not _safe_member_name(info.filename):
                continue
            members.setdefault(info.filename, info)
        all_infos = sorted(members.values(), key=lambda item: item.filename)

        app_plists = [info for info in all_infos
                      if APP_INFO_RE.match(info.filename)]
        if not app_plists:
            raise ScanError('IPA has no Payload/*.app/Info.plist entry')
        if len(app_plists) != 1:
            raise ScanError('IPA has multiple Payload/*.app/Info.plist entries: %s' %
                            ', '.join(info.filename for info in app_plists))
        app_info = app_plists[0]
        root_plist = _load_plist(reader, app_info, app_info.filename)
        app_rel = posixpath.dirname(app_info.filename)
        app_prefix = app_rel + '/'
        executable = root_plist.get('CFBundleExecutable')
        if not _valid_executable_name(executable):
            raise ScanError('invalid CFBundleExecutable in %s' % app_info.filename)
        main_path = app_prefix + executable
        if main_path not in members:
            raise ScanError('CFBundleExecutable not found in archive: %s' % main_path)

        bundle_id = root_plist.get('CFBundleIdentifier')
        if not isinstance(bundle_id, str):
            bundle_id = None
        bundle_min = root_plist.get('MinimumOSVersion')
        reported_bundle_min = bundle_min if isinstance(bundle_min, str) else None
        bundle_blocker = _min_os_blocker(bundle_min, 'bundle')
        bundle_blockers = [bundle_blocker] if bundle_blocker else []

        images = {main_path: 'main'}
        bundles_with_plist = set()
        for info in all_infos:
            name = info.filename
            if not name.startswith(app_prefix) or not name.endswith('/Info.plist'):
                continue
            bundle_dir = posixpath.dirname(name)
            if bundle_dir == app_rel:
                continue
            base = posixpath.basename(bundle_dir)
            if base.endswith('.framework'):
                kind = 'framework'
            elif base.endswith('.appex'):
                kind = 'extension'
            else:
                continue
            if bundle_dir in bundles_with_plist:
                continue
            bundles_with_plist.add(bundle_dir)
            plist = _load_plist(reader, info, name)
            nested_exe = _nested_executable(plist, bundle_dir, name)
            binary_path = bundle_dir + '/' + nested_exe
            if binary_path not in members:
                raise ScanError('nested %s executable not found in archive: %s' %
                                (kind, binary_path))
            images.setdefault(binary_path, kind)

        for info in all_infos:
            name = info.filename
            if not name.startswith(app_prefix):
                continue
            parent, base = posixpath.split(name)
            bundle_base = posixpath.basename(parent)
            if bundle_base.endswith('.framework'):
                kind, suffix = 'framework', '.framework'
            elif bundle_base.endswith('.appex'):
                kind, suffix = 'extension', '.appex'
            else:
                continue
            if parent in bundles_with_plist:
                continue
            if base == bundle_base[:-len(suffix)]:
                images.setdefault(name, kind)

        for info in all_infos:
            name = info.filename
            if name.startswith(app_prefix) and name.endswith('.dylib'):
                images.setdefault(name, 'dylib')

        image_paths = sorted(images)
        embedded_by_leaf = {}
        for image_path in image_paths:
            if image_path == main_path:
                continue
            embedded_by_leaf.setdefault(_leaf(image_path), []).append(image_path)

        image_reports = []
        for image_path in image_paths:
            kind = images[image_path]
            try:
                data = reader.read(members[image_path], MAX_IMAGE_BYTES,
                                   image_path)
            except ScanError as exc:
                image_reports.append(_unknown_entry(
                    image_path, kind, 'image not inspected: %s' % exc))
                continue
            try:
                result = inspector(data)
            except ValueError as exc:
                image_reports.append(_unknown_entry(
                    image_path, kind, 'image inspection failed: %s' % exc))
                continue
            if not isinstance(result, dict):
                image_reports.append(_unknown_entry(
                    image_path, kind,
                    'image inspection failed: expected a dictionary result'))
                continue
            image_reports.append(_analyze_image(
                image_path, kind, result, baseline, embedded_by_leaf))

    def total(field):
        return sum(len(image[field]) for image in image_reports)

    totals = {
        'images': len(image_reports),
        'blocked_images': sum(1 for image in image_reports
                              if image['blockers']),
        'bundle_blockers': len(bundle_blockers),
        'blockers': (len(bundle_blockers) +
                     sum(len(image['blockers']) for image in image_reports)),
        'missing_strong_frameworks': total('missing_strong_frameworks'),
        'missing_strong_symbols': total('missing_strong_symbols'),
        'weak_gaps': total('weak_gaps'),
        'swift_runtime_needs': total('swift_runtime_needs'),
        'unverified_embedded_loads': total('unverified_embedded_loads'),
        'coverage_candidates': total('coverage_candidates'),
        'encrypted_images': sum(1 for image in image_reports
                                if image['encrypted'] is True),
        'warnings': sum(len(image['warnings']) for image in image_reports),
    }
    blocked = totals['blockers'] > 0
    return {
        'archive': str(archive),
        'status': 'blocked' if blocked else 'pass',
        'exit_code': 1 if blocked else 0,
        'candidate_note': CANDIDATE_NOTE,
        'bundle': {
            'path': app_rel,
            'identifier': bundle_id,
            'executable': main_path,
            'min_os': reported_bundle_min,
            'blockers': bundle_blockers,
        },
        'images': image_reports,
        'totals': totals,
    }


def scan_archive(archive, baseline=None, tbds=DEFAULT_TBDS,
                 exports=DEFAULT_EXPORTS, concurrency=DEFAULT_CONCURRENCY,
                 inspector=None):
    archive = Path(archive)
    if not archive.is_file():
        raise ScanError('IPA archive not found: %s' % archive)
    if baseline is None:
        baseline = load_baseline(tbds, exports, concurrency)
    if inspector is None:
        inspector = _get_inspector()
    return _scan_archive(archive, baseline, inspector)


def _candidate_text(candidate):
    if candidate['kind'] == 'load':
        return '%s load %s' % (candidate['candidate'], candidate['path'])
    provider = (candidate['provider'] if candidate['provider'] is not None
                else '<unknown>')
    return '%s symbol %s from %s' % (candidate['candidate'],
                                     candidate['symbol'], provider)


def format_human(report):
    lines = []
    bundle = report['bundle']
    lines.append('Archive: %s' % report['archive'])
    lines.append('Bundle: %s' % bundle['path'])
    if bundle.get('identifier') is not None:
        lines.append('Bundle identifier: %s' % bundle['identifier'])
    lines.append('Bundle executable: %s' % bundle['executable'])
    lines.append('Bundle minimum OS: %s' %
                 (bundle['min_os'] if bundle['min_os'] is not None else 'unknown'))
    lines.append('Bundle blockers: %s' %
                 ('; '.join(bundle['blockers']) if bundle['blockers'] else 'none'))

    for image in report['images']:
        lines.append('')
        lines.append('Image %s [%s]' % (image['path'], image['kind']))
        lines.append('  Minimum OS: %s' %
                     (image['min_os'] if image['min_os'] is not None else 'unknown'))
        encrypted = ('unknown' if image['encrypted'] is None
                     else ('yes' if image['encrypted'] else 'no'))
        lines.append('  Encrypted: %s' % encrypted)
        formats = ', '.join(str(value) for value in image['pointer_formats']) or 'none'
        lines.append('  Fixups: %s (pointer formats: %s)' %
                     (image['fixups'] or 'unknown', formats))
        lines.append('  Blockers:')
        if image['blockers']:
            for blocker in image['blockers']:
                lines.append('    - %s' % blocker)
        else:
            lines.append('    none')

        lines.append('  Missing strong frameworks:')
        if image['missing_strong_frameworks']:
            for path in image['missing_strong_frameworks']:
                lines.append('    - %s' % path)
        else:
            lines.append('    none')

        lines.append('  Missing strong symbols (by named provider):')
        if image['missing_strong_symbols']:
            for row in image['missing_strong_symbols']:
                provider = (row['provider'] if row['provider'] is not None
                            else '<unknown provider>')
                lines.append('    - %s: %s' % (provider, row['symbol']))
        else:
            lines.append('    none')

        lines.append('  Weak gaps (optional):')
        if image['weak_gaps']:
            for gap in image['weak_gaps']:
                if gap['kind'] == 'load':
                    detail = 'load %s' % gap['path']
                else:
                    provider = (gap['provider'] if gap['provider'] is not None
                                else '<unknown provider>')
                    detail = 'symbol %s from %s' % (gap['symbol'], provider)
                extra = []
                if gap.get('candidates'):
                    extra.append('candidates: ' + ', '.join(gap['candidates']))
                if gap.get('embedded_candidates'):
                    extra.append('embedded: ' +
                                 ', '.join(gap['embedded_candidates']))
                suffix = ' [%s]' % '; '.join(extra) if extra else ''
                lines.append('    - %s: %s%s' % (detail, gap['reason'], suffix))
        else:
            lines.append('    none')

        lines.append('  Swift runtime needs:')
        if image['swift_runtime_needs']:
            for need in image['swift_runtime_needs']:
                extra = ['strong' if not need['weak'] else 'weak', need['status']]
                if need['candidates']:
                    extra.append('candidates: ' + ', '.join(need['candidates']))
                if need['embedded']:
                    extra.append('embedded: ' + ', '.join(need['embedded']))
                lines.append('    - %s %s (%s)' %
                             (need['kind'], need['path'], '; '.join(extra)))
        else:
            lines.append('    none')

        lines.append('  Unverified embedded loads:')
        if image['unverified_embedded_loads']:
            for row in image['unverified_embedded_loads']:
                lines.append('    - %s -> %s' %
                             (row['path'], ', '.join(row['embedded'])))
        else:
            lines.append('    none')

        lines.append('  Coverage candidates (not verified redirection):')
        if image['coverage_candidates']:
            for candidate in image['coverage_candidates']:
                lines.append('    - %s' % _candidate_text(candidate))
        else:
            lines.append('    none')

        lines.append('  Warnings:')
        if image['warnings']:
            for warning in image['warnings']:
                lines.append('    - %s' % warning)
        else:
            lines.append('    none')
        lines.append('  Status: %s' %
                     ('BLOCKED' if image['blockers'] else 'PASS'))

    lines.append('')
    lines.append('Totals:')
    for key in ('images', 'blocked_images', 'blockers', 'bundle_blockers',
                'missing_strong_frameworks', 'missing_strong_symbols',
                'weak_gaps', 'swift_runtime_needs',
                'unverified_embedded_loads', 'coverage_candidates',
                'encrypted_images', 'warnings'):
        lines.append('  %s: %s' % (key, report['totals'][key]))
    lines.append('Coverage note: %s' % report['candidate_note'])
    lines.append('Result: %s' % ('BLOCKED' if report['exit_code'] else 'PASS'))
    return '\n'.join(lines) + '\n'


def main(argv=None):
    parser = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog='Exit codes: 0 clean, 1 blocked (report printed), '
               '2 usage/input error.')
    parser.add_argument('archive', type=Path, help='IPA file to inspect')
    parser.add_argument('--json', action='store_true',
                        help='emit the deterministic JSON report')
    parser.add_argument('--tbds', type=Path, default=DEFAULT_TBDS,
                        help='directory of baseline .tbd declarations')
    parser.add_argument('--exports', type=Path, default=DEFAULT_EXPORTS,
                        help='Encore export symbol list')
    parser.add_argument('--concurrency', type=Path, default=DEFAULT_CONCURRENCY,
                        help='libswift_Concurrency companion export list')
    args = parser.parse_args(argv)
    try:
        baseline = load_baseline(args.tbds, args.exports, args.concurrency)
        report = scan_archive(args.archive, baseline=baseline)
    except (ScanError, OSError, UnicodeError, ValueError) as exc:
        parser.error(str(exc))
    if args.json:
        sys.stdout.write(json.dumps(report, indent=2, sort_keys=True) + '\n')
    else:
        sys.stdout.write(format_human(report))
    return report['exit_code']


if __name__ == '__main__':
    raise SystemExit(main())
