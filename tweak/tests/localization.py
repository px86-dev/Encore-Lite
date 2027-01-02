#!/usr/bin/env python3
"""Check the control app's strings and format arguments without a device or private build inputs."""
import plistlib
import re
import subprocess
from pathlib import Path

APP = Path(__file__).resolve().parents[1] / 'app'


def table(language):
    path = APP / (language + '.lproj') / 'Localizable.strings'
    strings = plistlib.loads(subprocess.check_output(['plutil', '-convert', 'xml1', '-o', '-', path]))
    keys = re.findall(r'^\s*"([^"]+)"\s*=', path.read_text(), re.MULTILINE)
    assert len(keys) == len(strings), f'Duplicate or malformed keys in {path}'
    return strings


def main():
    english, others = table('en'), {'zh-Hans': (table('zh-Hans'), r'[\u4e00-\u9fff]'), 'vi': (table('vi'), None), 'th': (table('th'), r'[\u0e00-\u0e7f]')}
    keys = {key for source in APP.glob('*.m') for key in re.findall(r'EL\(@"([^"]+)"\)', source.read_text())}
    for strings in (english, *(t for t, _ in others.values())):
        assert keys == strings.keys(), f'Missing or unused keys: {keys ^ strings.keys()}'
    for language, (strings, letters) in others.items():
        for key, original in english.items():
            translation = strings[key]
            assert original and translation and (not letters or re.search(letters, translation)), f'Missing translation: {language} {key}'
            tokens = r'%(?:l[du]|[@d%])|\n'
            assert re.findall(tokens, original) == re.findall(tokens, translation), f'Format mismatch: {language} {key}'
    print(f'{len(keys)} localized strings, matching arguments and line breaks')


if __name__ == '__main__':
    main()
