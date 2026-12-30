#!/usr/bin/env python3
"""What the control app says about an IPA the user chose (EncoreReadIPA in app/Install.m), before it installs anything. Runs on the Mac.

  ipa_files.py [FILE.ipa ...]      with files: only prints what is in them
"""
import plistlib
import struct
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DRIVER = '''
#import "Install.h"
NSString *EncoreAsk(NSString *identifier, NSString *action) { return nil; }        // in EncoreLite.m
NSString *EncoreStateFile(NSString *name) { return name; }
int main(int argc, char **argv) { @autoreleasepool {
    for (int i = 1; i < argc; i++) @autoreleasepool {
        NSString *error = nil; NSDictionary *app = EncoreReadIPA(@(argv[i]), &error);
        NSData *d = [NSJSONSerialization dataWithJSONObject:app ?: @{@"error": error ?: @"none"} options:NSJSONWritingSortedKeys error:nil];
        printf("%s\\n", [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding].UTF8String);
    }
} return 0; }
'''


def program(cryptid=None, magic=0xFEEDFACF, size=24, tail=2 << 20):
    commands = struct.pack('<IIIIII', 0x32, 24, 2, 26 << 16, 26 << 16, 0)
    if cryptid is not None: commands += struct.pack('<IIIIII', 0x2c, size, 16384, 16384, cryptid, 0)
    return struct.pack('<IIIIIIII', magic, 0x0100000C, 0, 2, 1 + (cryptid is not None), len(commands), 0, 0) + commands + bytes(range(256)) * (tail // 256)


def info(**more):
    d = {'CFBundleIdentifier': 'org.example.app', 'CFBundleExecutable': 'App', 'CFBundleDisplayName': 'Example', 'CFBundleShortVersionString': '1.2', 'MinimumOSVersion': '26.0'}
    d.update(more)
    return plistlib.dumps({k: v for k, v in d.items() if v is not None}, fmt=plistlib.FMT_BINARY)


def ipa(path, plist=None, binary=None, method=zipfile.ZIP_DEFLATED, extra=()):
    with zipfile.ZipFile(path, 'w', method) as z:
        for name, data in extra: z.writestr(name, data)
        if plist is not None: z.writestr('Payload/App.app/Info.plist', plist)
        if binary is not None: z.writestr('Payload/App.app/App', binary)


def read(tool, files):
    out = subprocess.run([tool, *files], capture_output=True, text=True, timeout=60)
    assert not out.returncode, 'crashed: %s' % out.stderr[-400:]
    return [__import__('json').loads(line) for line in out.stdout.splitlines()]


def main():
    with tempfile.TemporaryDirectory(prefix='encore-ipa') as d:
        d = Path(d); (d / 'main.m').write_text(DRIVER); tool = d / 'tool'
        subprocess.run(['clang', '-fobjc-arc', '-Wall', '-Werror', '-fsanitize=address,undefined', '-fno-sanitize-recover=all', '-I', ROOT / 'tweak/app', '-framework', 'Foundation', '-lz',
                        d / 'main.m', ROOT / 'tweak/app/Install.m', '-o', tool], check=True)
        if sys.argv[1:]:
            for line in read(tool, sys.argv[1:]): print(line)
            return 0
        good = {'id': 'org.example.app', 'minimum': '26.0', 'name': 'Example', 'version': '1.2'}
        nested = [('Payload/App.app/PlugIns/W.appex/Info.plist', info(CFBundleIdentifier='org.example.app.w'))]
        store = [('iTunesMetadata.plist', plistlib.dumps({'itemId': 123456789, 'appleId': 'someone'}))]
        cases = [
            ('decrypted', dict(plist=info(), binary=program(0), extra=nested), good),
            ('stored', dict(plist=info(), binary=program(0), method=zipfile.ZIP_STORED), good),
            ('never encrypted', dict(plist=info(), binary=program()), good),
            ('from the App Store', dict(plist=info(MinimumOSVersion='18.0'), binary=program(1), extra=store), {**good, 'minimum': '18.0', 'item': '123456789'}),
            ('no name', dict(plist=info(CFBundleDisplayName=None), binary=program(0)), {**good, 'name': 'org.example.app'}),
            ('encrypted', dict(plist=info(), binary=program(1)), 'import.encrypted'),
            ("Apple's", dict(plist=info(CFBundleIdentifier='com.apple.Preferences'), binary=program(0)), 'import.apple'),
            ('no program', dict(plist=info()), 'import.program'),
            ('a text as program', dict(plist=info(), binary=b'#!/bin/sh\n' * 9), 'import.program'),
            ('universal', dict(plist=info(), binary=program(0, magic=0xBEBAFECA)), 'import.program'),
            ('damaged commands', dict(plist=info(), binary=program(0, size=0xFFFFFFF0)), 'import.program'),
            ('a path as identifier', dict(plist=info(CFBundleIdentifier='../../x'), binary=program(0)), 'import.invalid'),
            ('a number as identifier', dict(plist=info(CFBundleIdentifier=5), binary=program(0)), 'import.invalid'),
            ('no Info.plist', dict(binary=program(0)), 'import.invalid'),
            ('no app', dict(extra=[('readme.txt', 'x')]), 'import.invalid'),
        ]
        files = []
        for i, (_, how, _) in enumerate(cases): files.append(d / ('%d.ipa' % i)); ipa(files[-1], **how)
        (d / 'text').write_text('no zip'); (d / 'empty').write_bytes(b''); (d / 'cut').write_bytes(files[0].read_bytes()[:-30])
        whole = files[0].read_bytes()
        cases += [(n, None, 'import.invalid') for n in ('text', 'empty', 'cut', 'missing')]; files += [d / 'text', d / 'empty', d / 'cut', d / 'missing']
        wrong = 0
        for (name, _, expected), got in zip(cases, read(tool, files), strict=True):
            ok = got == expected if isinstance(expected, dict) else got.get('error', '').startswith(expected)
            wrong += not ok
            if not ok: print('WRONG %s: %s' % (name, got))
        # Damage anywhere in what is read must not crash it: the sanitizers would end the program.
        import random
        chance = random.Random(1); broken = []; end = len(whole) - 400
        for i in range(300):
            b = bytearray(whole)
            for _ in range(chance.randint(1, 6)): b[chance.choice((chance.randrange(200), chance.randrange(end, len(b))))] = chance.randrange(256)
            broken.append(d / ('b%d' % i)); broken[-1].write_bytes(b)
        assert len(read(tool, broken)) == len(broken)
        print('%d kinds of file, %d wrong; %d damaged ones read without a crash' % (len(cases), wrong, len(broken)))
        return 1 if wrong else 0


if __name__ == '__main__':
    sys.exit(main())
