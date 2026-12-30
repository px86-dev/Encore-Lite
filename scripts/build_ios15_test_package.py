#!/usr/bin/env python3
"""Build an iOS 15.6 RootHide test package from this tree, without the iOS 16/17 reference inputs.

Requires a Mac with Xcode command line tools, ldid, and the iOS 15.6 libraries built under build/ios15/19G71/.
This is a device test aid rather than the unified release package.
"""
import argparse
import hashlib
import shutil
import struct
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'build/ios15-test'
LIBRARY = ROOT / 'build/ios15/19G71/compat/EncoreApps16.dylib'
HELPER = ROOT / 'build/ios15/19G71/decrypt/ipadecrypt-helper-arm64'
TWEAKS = 'Library/MobileSubstrate/DynamicLibraries/'


def base_version():
    for line in (ROOT / 'tweak/package/control').read_text().splitlines():
        if line.startswith('Version: '):
            return line.removeprefix('Version: ').strip()
    raise SystemExit('no Version in tweak/package/control')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--revision', type=int, default=1, help='test suffix number (default: 1)')
    args = parser.parse_args()
    for tool in ('xcrun', 'ldid'):
        if not shutil.which(tool):
            raise SystemExit('%s not found in PATH' % tool)
    if not LIBRARY.is_file():
        raise SystemExit('missing %s: run scripts/build_mobile.py --ios15 first' % LIBRARY)
    subprocess.run(['bash', str(ROOT / 'scripts/build_decrypt_helper.sh'), '--ios15'], check=True)
    if not HELPER.is_file():
        raise SystemExit('missing %s: run scripts/build_decrypt_helper.sh --ios15' % HELPER)
    helper = HELPER.read_bytes()
    at = 32
    for _ in range(struct.unpack_from('<I', helper, 16)[0]):
        cmd, size = struct.unpack_from('<II', helper, at)
        if cmd == 0x32:
            if struct.unpack_from('<I', helper, at + 12)[0] > 0x0f0000:
                raise SystemExit('%s is built for a newer iOS than 15.0' % HELPER)
            break
        at += size
    else:
        raise SystemExit('%s has no LC_BUILD_VERSION' % HELPER)
    sys.path.insert(0, str(ROOT / 'tweak'))
    import build

    build.OUT = OUT
    patcher = build.device(build.PATCHER, 'ios15-test/encore-patch', '-std=c++17', '-DENCORE_JAILBREAK=2',
                           entitlements=ROOT / 'tweak/patcher/entitlements.plist', minimum=0x0f0000)
    launch = build.device([ROOT / 'tweak/launch/EncoreLaunch.m'], 'ios15-test/EncoreLaunch.dylib', '-dynamiclib',
                          '-install_name', '/' + TWEAKS + 'EncoreLaunch.dylib',
                          architectures=('arm64', 'arm64e'), minimum=0x0f0000)
    installer = build.device([ROOT / 'tweak/installer/EncoreInstaller.m'], 'ios15-test/EncoreInstaller.dylib', '-dynamiclib',
                             '-install_name', '/' + TWEAKS + 'EncoreInstaller.dylib', '-lsqlite3',
                             architectures=('arm64', 'arm64e'), minimum=0x0f0000)
    for binary in (patcher, launch, installer, HELPER):
        imports = subprocess.check_output(['nm', '-u', str(binary)], text=True)
        bad = sorted({line.split()[-1] for line in imports.splitlines() if any(
            name in line for name in ('_objc_retain_x', '_objc_release_x', '_objc_claimAutoreleasedReturnValue'))})
        if bad:
            raise SystemExit('%s imports libobjc symbols missing from iOS 15.6: %s' % (binary.name, ', '.join(bad)))
    files = {
        'usr/bin/encore-patch': (patcher.read_bytes(), 0o755),
        'usr/libexec/encore-lite/decrypt': (helper, 0o755),
        TWEAKS + 'EncoreInstaller.dylib': (installer.read_bytes(), 0o755),
        TWEAKS + 'EncoreInstaller.plist': ((ROOT / 'tweak/installer/EncoreInstaller.plist').read_bytes(), 0o644),
        TWEAKS + 'EncoreLaunch.dylib': (launch.read_bytes(), 0o755),
        TWEAKS + 'EncoreLaunch.plist': ((ROOT / 'tweak/launch/EncoreLaunch.plist').read_bytes(), 0o644),
        'Library/LaunchDaemons/dev.encore.patch.plist': (build.job(
            'dev.encore.patch', ['/usr/bin/encore-patch', 'auto'],
            WatchPaths=['/rootfs/var/containers/Bundle/Application', '/rootfs/private/var/tmp/encore-choices'],
            StartInterval=1800, ProcessType='Interactive', EnablePressuredExit=False,
            StandardOutPath='/var/log/encore-patch.log', StandardErrorPath='/var/log/encore-patch.log',
            EnvironmentVariables={'PATH': '/usr/bin:/bin:/usr/sbin:/sbin'}), 0o644),
        'usr/share/doc/encore-lite/LICENSE': ((ROOT / 'LICENSE').read_bytes(), 0o644),
        'usr/share/doc/encore-lite/ipadecrypt-LICENSE': ((ROOT / 'third_party/ipadecrypt-helper/LICENSE').read_bytes(), 0o644),
    }
    files.update({name: (source.read_bytes(), 0o755) for name, source in build.ios15.programs(True, build.side_by_side).items()})
    files.update({name: (source.read_bytes(), 0o644) for name, source in build.ios15.texts(True).items()})
    version = '%s-ios15test%d' % (base_version(), args.revision)
    fill = lambda name: (ROOT / 'tweak/package' / name).read_text().replace('@ARCHITECTURE@', 'iphoneos-arm64e').replace(
        '@ROOT@', '').replace('@FIRMWARE@', '15.0').replace('@SYSTEMS@', 'iOS 15').replace('@DARWIN@', '21.*').replace(
        '@STATE@', '/var/lib/encore-lite').encode()
    size = sum(len(data) for data, _ in files.values()) // 1024
    control = (
        'Package: dev.px86.encore-lite\nName: Encore Lite\nVersion: %s\nArchitecture: iphoneos-arm64e\n'
        'Section: Tweaks\nMaintainer: px86 <68357832+px86-dev@users.noreply.github.com>\nAuthor: px86\n'
        'Depends: firmware (>= 15.0), firmware (<< 16.0), ellekit (>= 1.2), ldid, launchctl\n'
        'Recommends: ai.akemi.appsyncunified | xyz.cypwn.appsyncunified | net.angelxwind.appsyncunified | com.dao.appsyncunified\n'
        'Conflicts: dev.px86.encore-lite17\n'
        'Description: Run App Store apps that need a newer iOS, up to iOS 18 (iOS 15 RootHide test build).\n'
        ' Not a release build.\n'
        'Installed-Size: %d\n' % (version, size))
    meta = {
        'control': (control.encode(), 0o644),
        'md5sums': (''.join('%s  %s\n' % (hashlib.md5(data).hexdigest(), name)
                            for name, (data, _) in sorted(files.items())).encode(), 0o644),
        'preinst': (fill('preinst'), 0o755),
        'postinst': (fill('postinst'), 0o755),
        'prerm': (fill('prerm'), 0o755),
        'postrm': (fill('postrm'), 0o755),
    }
    deb = b'!<arch>\n'
    for name, data in (('debian-binary', b'2.0\n'), ('control.tar.xz', build.archive(meta)), ('data.tar.xz', build.archive(files))):
        deb += ('%-16s%-12d%-6d%-6d%-8s%-10d`\n' % (name, build.TIME, 0, 0, '100644', len(data))).encode() + data + b'\n' * (len(data) % 2)
    out = OUT / ('dev.px86.encore-lite_%s_iphoneos-arm64e.deb' % version)
    out.write_bytes(deb)
    print(out)
    print('sha256', hashlib.sha256(deb).hexdigest())


if __name__ == '__main__':
    main()
