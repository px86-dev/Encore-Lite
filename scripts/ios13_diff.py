#!/usr/bin/env python3
"""List iOS 15 reference symbols absent from the iOS 13 host baseline."""
import argparse
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SYMBOLS = re.compile(r"    symbols: \[ ('[^'\t\r\n]+'(?:, '[^'\t\r\n]+')*) \]")
INSTALL_NAME = re.compile(r"install-name: '([^'\t\r\n]+)'")


def parse_stub(text, source='<stub>'):
    if not text.strip():
        raise ValueError(f'malformed stub: {source} (empty)')
    if '\r' in text:
        raise ValueError(f'malformed stub: {source}')
    lines = text.splitlines()
    expected = (
        '--- !tapi-tbd',
        'tbd-version: 4',
        'targets: [ arm64-ios ]',
    )
    if len(lines) != 8 or tuple(lines[:3]) != expected:
        raise ValueError(f'malformed stub: {source}')
    match = INSTALL_NAME.fullmatch(lines[3])
    if not match:
        raise ValueError(f'malformed install-name: {source}')
    if lines[4:6] != ['exports:', '  - targets: [ arm64-ios ]']:
        raise ValueError(f'malformed exports: {source}')
    if not SYMBOLS.fullmatch(lines[6]) or lines[7] != '...':
        raise ValueError(f'malformed symbols: {source}')
    symbols = re.findall(r"'([^']+)'", lines[6])
    if len(symbols) != len(set(symbols)):
        raise ValueError(f'duplicate symbols: {source}')
    return match.group(1), set(symbols)


def load_folder(folder):
    folder = Path(folder)
    if not folder.is_dir():
        raise ValueError(f'not a directory: {folder}')
    # macOS archives can include AppleDouble metadata beside each declaration.
    paths = sorted(p for p in folder.glob('*.tbd') if not p.name.startswith('._'))
    if not paths:
        raise ValueError(f'no .tbd stubs in {folder}')
    libraries = {}
    for path in paths:
        if not path.is_file():
            raise ValueError(f'not a file: {path}')
        install_name, symbols = parse_stub(path.read_text(encoding='utf-8'), path)
        if install_name in libraries:
            raise ValueError(f'duplicate install name {install_name!r} in {folder}')
        libraries[install_name] = symbols
    return libraries


def compare(host, reference):
    providers = {}
    for library, symbols in host.items():
        for symbol in symbols:
            providers.setdefault(symbol, []).append(library)
    for names in providers.values():
        names.sort()
    rows = []
    for library in sorted(reference):
        missing = sorted(reference[library] - host.get(library, set()))
        if not missing:
            continue
        for symbol in missing:
            others = ','.join(name for name in providers.get(symbol, ()) if name != library)
            rows.append((library, symbol, others))
    return rows, len(reference.keys() - host.keys())


def write_report(rows, out):
    out = Path(out)
    out.parent.mkdir(parents=True, exist_ok=True)
    lines = ['library\tsymbol\tother_host_providers']
    lines.extend('\t'.join(row) for row in rows)
    out.write_text('\n'.join(lines) + '\n', encoding='utf-8')


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--host', type=Path, default=ROOT / 'build/ios13/17A860/tbds')
    parser.add_argument('--reference', type=Path, default=ROOT / 'build/ios15/19G71/tbds')
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args(argv)
    try:
        host = load_folder(args.host)
        reference = load_folder(args.reference)
    except (OSError, UnicodeError, ValueError) as exc:
        parser.error(str(exc))
    rows, missing_libraries = compare(host, reference)
    write_report(rows, args.out)
    print(f'missing libraries: {missing_libraries}')
    print(f'libraries with missing symbols (including absent libraries): {len({row[0] for row in rows})}')
    print(f'missing symbols: {len(rows)}')


if __name__ == '__main__':
    main()
