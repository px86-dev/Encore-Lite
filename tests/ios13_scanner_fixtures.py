#!/usr/bin/env python3
"""Compare the offline parser with Xcode's arm64 nm on Encore's own fixtures."""
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts'))
from ios13_image import inspect_image
from macho import lib_leaf


def compare(binary, data, name, expected_formats):
    info = inspect_image(data)
    if expected_formats is not None and info['pointer_formats'] != expected_formats:
        raise AssertionError(f"{name}: expected {expected_formats}, got {info['pointer_formats']}")
    binary.write_bytes(data)
    listing = subprocess.check_output(['xcrun', 'nm', '-arch', 'arm64', '-m', str(binary)], text=True)
    expected = set()
    for line in listing.splitlines():
        if '(undefined)' not in line:
            continue
        match = re.search(r'\bexternal (\S+)', line)
        if not match:
            raise AssertionError(f'Unhandled nm entry: {line}')
        rest = line[match.end():]
        provider = re.search(r'\(from ([^)]+)\)', rest)
        if provider:
            provider_name = provider.group(1)
        elif '(dynamically looked up)' in rest or not rest.strip():
            provider_name = ''
        else:
            raise AssertionError(f'Unhandled nm entry: {line}')
        expected.add((match.group(1), provider_name,
                      'weak' in line.split('external')[0]))
    actual = {(imp['symbol'], lib_leaf(imp['provider'] or ''), imp['weak']) for imp in info['imports']}
    if expected != actual:
        raise AssertionError(f'{name}: missing {len(expected - actual)} {sorted(expected - actual)[:3]}, '
                             f'extra {len(actual - expected)} {sorted(actual - expected)[:3]}')
    print(f'{name}: {len(expected)} import names, providers and weak flags matched')


def main():
    fixtures = ROOT / 'build/ios13/fixture'
    inputs = [(fixtures / 'EncoreIOS13Classic.ipa', []), (fixtures / 'EncoreIOS13Format2.ipa', [2])]
    larger = ROOT / 'build/compat-fixture/ci/EncoreCompatFixture.ipa'
    if larger.exists():
        inputs.append((larger, None))
    with tempfile.TemporaryDirectory() as tmp:
        for ipa, formats in inputs:
            count = 0
            with zipfile.ZipFile(ipa) as archive:
                for member in archive.namelist():
                    if not member.startswith('Payload/') or member.endswith('/'):
                        continue
                    data = archive.read(member)
                    if data[:4] != b'\xcf\xfa\xed\xfe':
                        continue
                    compare(Path(tmp) / 'fixture', data, member, formats)
                    count += 1
            if count < 2:
                raise AssertionError(f'Expected an app and an embedded library in {ipa}')


if __name__ == '__main__':
    main()
