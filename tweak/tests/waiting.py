#!/usr/bin/env python3
"""Check which apps EncoreLaunch holds back (tweak/launch/Waiting.h), with made-up apps on the Mac."""
import plistlib
import struct
import subprocess
import tempfile
from pathlib import Path

LAUNCH = Path(__file__).resolve().parents[1] / 'launch'
MAIN = '''#import "Waiting.h"
int main(int c, char **v) {
    @autoreleasepool {
        if (!strcmp(v[2], "signed")) { for (int i = 3; i < c; i++) puts(encoreSigned(@(v[i]), @(v[1])) ? "1" : "0"); return 0; }
        uint32_t host = ELVersionNumber(@"16.3.1");
        for (int i = 3; i < c; i++) {
            BOOL waits = encoreWaitsOn(@(v[i]), @(v[1]), @(v[2]), host);
            puts(waits ? "1" : encoreFailure(@(v[i]), @(v[1]), host).length ? "2" : "0");
        }
    }
}'''


def program(cryptid, magic=0xFEEDFACF, size=24, built=99, minor=0, patch=0):
    commands = struct.pack('<6I', 0x32, 24, 2, built << 16 | minor << 8 | patch, 0, 0) + struct.pack('<6I', 0x2c, size, 0x4000, 0x4000, cryptid, 0)
    return struct.pack('<8I', magic, 0x100000C, 0, 2, 2, len(commands), 0, 0) + commands


with tempfile.TemporaryDirectory() as folder:
    work = Path(folder).resolve()
    (work / 'main.m').write_text(MAIN)
    subprocess.run(['clang', '-fobjc-arc', '-Wall', '-Werror', '-fsanitize=address,undefined', '-framework', 'Foundation', '-I', LAUNCH,
                    work / 'main.m', '-o', work / 'waits'], check=True)
    root = work / 'containers/Bundle/Application'

    def app(name, minimum='18.0', code=program(1), identifier='com.example.app', **info):
        path = root / name / 'App.app'
        path.mkdir(parents=True)
        (path / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleExecutable': 'App', 'CFBundleIdentifier': identifier, 'MinimumOSVersion': minimum, **info}))
        if code is not None:
            (path / 'App').write_bytes(code)
        return path

    cases = {
        'encrypted, needs 18': (app('a'), 1), 'encrypted, needs 17': (app('b', '17.0'), 1),
        'thinned for 18, runs here': (app('t', code=program(1, built=10)), 0),
        'patched': (app('c', code=program(0)), 0), 'supports 16': (app('d', '16.3.1'), 0), 'needs 26': (app('e', '26.0'), 1),
        'from Apple': (app('f', identifier='com.apple.x'), 0), 'given up': (app('g'), 0), 'failed': (app('r'), 2), 'failed, patched since': (app('s', code=program(0)), 0),
        'no program': (app('h', code=None), 0), 'cut off': (app('i', code=program(1)[:40]), 0), 'not a program': (app('j', code=b'x' * 99), 0),
        'decrypted': (app('n', code=program(0), identifier='marked'), 1), 'decrypted, for 14': (app('o', '14.0', program(0), 'marked'), 1),
        'decrypted, for 27': (app('u', '27.0', program(0), 'marked'), 1),
        'being replaced': (app('q', code=program(0), identifier='replaced'), 0), 'marked, but encrypted and for 14': (app('p', '14.0', program(1), 'marked'), 0),
        'bad command': (app('k', code=program(1, size=4000)), 0), 'odd version': (app('l', minimum=18), 0), 'missing': (root / 'm/App.app', 0),
    }
    cases.update({
        'Orca 16.4 on 16.3.1': (app('orca', '16.4', program(1, built=16, minor=4), 'com.stably.orca.mobile'), 1),
        'older 16.2': (app('old', '16.2'), 0),
        'later patch': (app('patch', '16.3.2', program(1, built=16, minor=3, patch=2)), 1),
        'same binary minimum': (app('thin', '16.4', program(1, built=16, minor=3, patch=1)), 0),
        'bad minor': (app('bad', '16.bad'), 0),
        'its libraries need more': (app('libraries', '16.0', program(1, built=16)), 1), 'the same, thinned for 18': (app('thinned', code=program(1, built=16)), 1),
        'the same, patched': (app('done', '16.0', program(0, built=16)), 0), 'the same, given up': (app('up', '16.0', program(1, built=16)), 0),
        'Apple redownload': (app('connect', '17', identifier='com.apple.AppStoreConnect'), 0),
    })
    state, marks = work / 'state.plist', work / 'marks'
    marks.mkdir()
    (marks / 'marked').touch()
    (marks / 'replaced').write_text(str(root / 'q/App.app'))
    state.write_bytes(plistlib.dumps({'left': [str(root / n / 'App.app') for n in ('g', 'r', 's', 'up')] + [5], 'waits': [5] + [str(root / n / 'App.app') for n in ('libraries', 'thinned', 'done', 'up')], 'failed': {str(root / 'r/App.app'): 'why', str(root / 's/App.app'): 'why'}}))

    def answers(state):
        return subprocess.run([work / 'waits', state, marks, *(p for p, _ in cases.values())], capture_output=True, text=True, check=True).stdout.split()

    bad = [n for (n, (_, want)), got in zip(cases.items(), answers(state), strict=True) if int(got) != want]
    (work / 'bad.plist').write_text('x')
    for name in ('none.plist', 'bad.plist'):        # without a list nobody is held back
        bad += [name] if '1' in answers(work / name) else []
    ours = str(root / 'c/App.app')
    state.write_bytes(plistlib.dumps({'signed': [5, ours, str(work / 'App.app')]}))
    asked = {ours: 1, ours.removeprefix('/private'): 1, str(root / 'n/App.app'): 0, str(work / 'App.app'): 0}       # listed or not, and one that is no app of the user's
    for file, wanted in (state, list(asked.values())), (work / 'none.plist', [0] * 4), (work / 'bad.plist', [0] * 4):
        said = subprocess.run([work / 'waits', file, 'signed', *asked], capture_output=True, text=True, check=True).stdout.split()
        bad += [] if [int(x) for x in said] == wanted else ['signed: %s %s' % (file.name, said)]
    print('%d cases, wrong: %s' % (len(cases) + 5, bad or 'none'))
    raise SystemExit(bool(bad))
