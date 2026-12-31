#!/usr/bin/env python3
"""Report Foundation provider routing for the iOS 13 reference imports."""
import argparse
from collections import Counter
from pathlib import Path
import sys

import check_lite_ios13
import ios13_diff

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / 'build/ios13/17A860'
PROVIDERS = ('Foundation', 'libswiftFoundation')
OTHER = {'Foundation': 'libswiftFoundation', 'libswiftFoundation': 'Foundation'}
BACKPORT = 'EncoreApps16'
ROUTES = ('original', 'other', BACKPORT, 'missing')


def read_exports(path):
    return {line.strip() for line in Path(path).read_text(encoding='utf-8').splitlines() if line.strip()}


def host_symbols(libraries):
    result = {name: set() for name in PROVIDERS}
    for install_name, symbols in libraries.items():
        leaf = Path(install_name).name
        for provider in PROVIDERS:
            if leaf in (provider, provider + '.dylib'):
                result[provider].update(symbols)
    return result


def route_imports(listing, libraries, exports):
    host = host_symbols(libraries)
    imports = {(provider, symbol) for symbol, provider in check_lite_ios13.parse_imports(listing)
               if provider in PROVIDERS}
    rows = []
    for provider, symbol in sorted(imports):
        if symbol in host[provider]:
            route = 'original'
        elif symbol in host[OTHER[provider]]:
            route = 'other'
        elif symbol in exports:
            route = BACKPORT
        else:
            route = 'missing'
        rows.append((provider, symbol, route))
    return rows


def write_report(rows, out):
    out = Path(out)
    out.parent.mkdir(parents=True, exist_ok=True)
    lines = ['provider\tsymbol\troute']
    lines.extend('\t'.join(row) for row in rows)
    out.write_text('\n'.join(lines) + '\n', encoding='utf-8')


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--imports', type=Path, default=BUILD / 'encore.imports')
    parser.add_argument('--tbds', type=Path, default=BUILD / 'tbds')
    parser.add_argument('--exports', type=Path, default=BUILD / 'compat/exports.txt')
    parser.add_argument('--out', type=Path)
    args = parser.parse_args(argv)
    try:
        libraries = ios13_diff.load_folder(args.tbds)
        listing = args.imports.read_text(encoding='utf-8')
        exports = read_exports(args.exports)
    except (OSError, UnicodeError, ValueError) as exc:
        parser.error(str(exc))
    rows = route_imports(listing, libraries, exports)
    counts = Counter(row[2] for row in rows)
    if args.out:
        write_report(rows, args.out)
        summary = sys.stdout
    else:
        lines = ['provider\tsymbol\troute']
        lines.extend('\t'.join(row) for row in rows)
        sys.stdout.write('\n'.join(lines) + '\n')
        summary = sys.stderr
    for route in ROUTES:
        print(f'{route}: {counts[route]}', file=summary)
    print(f'total: {len(rows)}', file=summary)


if __name__ == '__main__':
    main()
