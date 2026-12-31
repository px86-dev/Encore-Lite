"""Static and fake-toolchain checks for the isolated iOS 13 control app build."""
from pathlib import Path
import json
import os
import plistlib
import shutil
import stat
import struct
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


def _write_tool(path, text):
    path.write_text(text)
    path.chmod(path.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)


FAKE_CLANG = r'''#!/usr/bin/env python3
import json, os, struct, sys
args = sys.argv[1:]
log = os.environ.get('FAKE_CLANG_ARGS')
if log:
    with open(log, 'a') as f:
        f.write(json.dumps(args) + '\n')
out = args[args.index('-o') + 1]
header = struct.pack('<IIIIIIII', 0xfeedfacf, 0x0100000c, 0, 2, 1, 24, 0, 0)
build = struct.pack('<IIIIII', 0x32, 24, 2, 0x000f0000, 0, 0)
with open(out, 'wb') as f:
    f.write(header + build)
'''

FAKE_PLUTIL = r'''#!/usr/bin/env python3
import plistlib, shutil, sys
args = sys.argv[1:]
if args[0] == '-convert':
    shutil.copyfile(args[-1], args[args.index('-o') + 1])
elif args[0] == '-extract':
    with open(args[-1], 'rb') as f:
        data = plistlib.load(f)
    print(data[args[1]])
elif args[0] == '-replace':
    key, value, path = args[1], args[3], args[-1]
    with open(path, 'rb') as f:
        data = plistlib.load(f)
    data[key] = value
    with open(path, 'wb') as f:
        plistlib.dump(data, f, fmt=plistlib.FMT_XML)
elif args[0] == '-insert':
    key, value, path = args[1], args[3], args[-1]
    with open(path, 'rb') as f:
        data = plistlib.load(f)
    data[key] = value
    with open(path, 'wb') as f:
        plistlib.dump(data, f, fmt=plistlib.FMT_XML)
elif args[0] == '-remove':
    key, path = args[1], args[-1]
    with open(path, 'rb') as f:
        data = plistlib.load(f)
    if key in data:
        del data[key]
        with open(path, 'wb') as f:
            plistlib.dump(data, f, fmt=plistlib.FMT_XML)
else:
    raise SystemExit('unknown plutil arguments: %r' % (args,))
'''


def make_tree(tmp):
    root = Path(tmp) / 'repo'
    (root / 'tweak').mkdir(parents=True)
    shutil.copytree(ROOT / 'tweak/app', root / 'tweak/app')
    for name in ('AppleApps.h', 'Capabilities.h', 'DecryptDayMode.h', 'Localization.h', 'PatchedApps.h', 'System.h'):
        shutil.copy2(ROOT / 'tweak' / name, root / 'tweak' / name)
    for name in ('ios15', 'ios16', 'ios17'):
        shutil.copytree(ROOT / 'tweak' / name, root / 'tweak' / name)
    (root / 'scripts').mkdir()
    shutil.copy2(ROOT / 'scripts/apple_platform.py', root / 'scripts/apple_platform.py')
    (root / 'shims/older13/uikit').mkdir(parents=True)
    tools = Path(tmp) / 'bin'
    tools.mkdir()
    sdk = Path(tmp) / 'sdk'
    sdk.mkdir()
    _write_tool(tools / 'xcrun', '#!/bin/sh\necho "$FAKE_SDK"\n')
    _write_tool(tools / 'clang', FAKE_CLANG)
    _write_tool(tools / 'plutil', FAKE_PLUTIL)
    _write_tool(tools / 'ldid', '#!/bin/sh\nexit 0\n')
    return root, tools, sdk


def run_build(root, tools, sdk, args=()):
    log = Path(root).parent / 'clang-args.jsonl'
    if log.exists():
        log.unlink()
    env = dict(os.environ, PATH=str(tools) + os.pathsep + os.environ['PATH'],
               FAKE_SDK=str(sdk), FAKE_CLANG_ARGS=str(log))
    proc = subprocess.run(['bash', str(root / 'tweak/app/build_app.sh'), *args],
                          cwd=root, env=env, text=True, capture_output=True)
    if proc.returncode:
        raise AssertionError(proc.stderr + proc.stdout)
    return [json.loads(line) for line in log.read_text().splitlines()]


def following(args, flag):
    return args[args.index(flag) + 1]


def load_plist(path):
    with open(path, 'rb') as f:
        return plistlib.load(f)


class IOS13AppBuildTests(unittest.TestCase):
    def test_ios13_mode_builds_isolated_classic_binary_and_plist(self):
        with tempfile.TemporaryDirectory() as tmp:
            root, tools, sdk = make_tree(tmp)
            probe = root / 'shims/older13/uikit/Probe.m'
            probe.write_text('// optional shim\n')
            calls = run_build(root, tools, sdk, ['--ios13'])
            app = root / 'build/ios13/17A860/app/EncoreLite.app'
            self.assertTrue((app / 'EncoreLite').is_file())
            self.assertFalse((root / 'build/app/EncoreLite.app').exists())
            self.assertEqual(len(calls), 1)
            args = calls[0]
            self.assertEqual(following(args, '-target'), 'arm64-apple-ios13.1')
            self.assertIn('-mcpu=apple-a9', args)
            self.assertIn('-DENCORE_EXPERIMENTAL_IOS13=1', args)
            self.assertIn('-Wl,-no_fixup_chains', args)
            self.assertIn('-Werror=unguarded-availability', args)
            self.assertEqual([args[i + 1] for i, a in enumerate(args) if a == '-weak_framework'],
                             ['UniformTypeIdentifiers'])
            self.assertNotIn('-framework\0UniformTypeIdentifiers', '\0'.join(args))
            self.assertTrue(any(a.endswith('shims/older13/uikit/Probe.m') for a in args))
            # The shim directory is optional: without matching files the build still works.
            probe.unlink()
            calls = run_build(root, tools, sdk, ['--ios13'])
            self.assertFalse(any('shims/older13/uikit/' in a for a in calls[0]))
            info = load_plist(app / 'Info.plist')
            self.assertEqual(info['MinimumOSVersion'], '13.1')
            self.assertEqual(info['CFBundleIdentifier'], 'dev.px86.encorelite')
            self.assertNotIn('UIApplicationSceneManifest', info)
            self.assertNotIn('UILaunchScreen', info)
            self.assertEqual(info['UILaunchStoryboardName'], 'LaunchScreen')
            binary = (app / 'EncoreLite').read_bytes()
            self.assertEqual(struct.unpack_from('<I', binary, 0)[0], 0xfeedfacf)
            # LC_BUILD_VERSION starts at offset 32; minos is the third field.
            self.assertEqual(struct.unpack_from('<I', binary, 44)[0], 0x0d0100)

    def test_normal_mode_is_preserved(self):
        with tempfile.TemporaryDirectory() as tmp:
            root, tools, sdk = make_tree(tmp)
            calls = run_build(root, tools, sdk)
            app = root / 'build/app/EncoreLite.app'
            self.assertTrue((app / 'EncoreLite').is_file())
            self.assertFalse((root / 'build/ios13/17A860/app/EncoreLite.app').exists())
            args = calls[0]
            self.assertEqual(following(args, '-target'), 'arm64-apple-ios15.0')
            self.assertNotIn('-DENCORE_EXPERIMENTAL_IOS13=1', args)
            self.assertNotIn('-Wl,-no_fixup_chains', args)
            idx = args.index('-framework')
            while idx is not None and idx < len(args):
                if args[idx] == '-framework' and idx + 1 < len(args) and args[idx + 1] == 'UniformTypeIdentifiers':
                    break
                try:
                    idx = args.index('-framework', idx + 1)
                except ValueError:
                    idx = None
            self.assertIsNotNone(idx, args)
            self.assertNotIn('-weak_framework', args)
            self.assertFalse(any(a.endswith('Probe.m') for a in args))
            info = load_plist(app / 'Info.plist')
            self.assertEqual(info['MinimumOSVersion'], '15.0')
            self.assertIn('UIApplicationSceneManifest', info)
            binary = (app / 'EncoreLite').read_bytes()
            self.assertEqual(struct.unpack_from('<I', binary, 44)[0], 0x0f0000)

    def test_source_has_real_ios13_fallbacks_and_action_gates(self):
        app = (ROOT / 'tweak/app/EncoreLite.m').read_text()
        decrypt = (ROOT / 'tweak/app/DecryptDay.m').read_text()
        install = (ROOT / 'tweak/app/Install.m').read_text()
        script = (ROOT / 'tweak/app/build_app.sh').read_text()

        self.assertIn('@implementation Encore13CellContent', app)
        self.assertIn('UITableViewCellStyleValue1', app)
        self.assertIn('UITableViewCellStyleSubtitle', app)
        self.assertIn('initWithDocumentTypes:', app)
        self.assertIn('UIDocumentPickerModeOpen', app)
        self.assertIn('*fallbacks = @[@"square.grid.2x2", @"wrench", @"gear"]', app)
        self.assertIn("removeScriptMessageHandlerForName:@\"encore\"", decrypt)
        self.assertNotIn('@interface UIListContentConfiguration', app)
        self.assertNotIn('@interface UTType', app)
        self.assertNotIn('[UIListContentConfiguration', app)
        self.assertIn('shims/older13/uikit/*.m', script)
        self.assertIn('ELCapabilityEnabled(ELCapPatch)', app)
        self.assertIn('ELCapabilityEnabled(ELCapInstaller)', app)
        self.assertIn('ELCapabilityEnabled(ELCapInstaller)', install)
        self.assertIn('install.unsupported', install)
        info = load_plist(ROOT / 'tweak/app/Info.plist')
        self.assertEqual(info['MinimumOSVersion'], '15.0')
        self.assertIn('UIApplicationSceneManifest', info)


if __name__ == '__main__':
    unittest.main()
