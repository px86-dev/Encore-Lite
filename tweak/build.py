#!/usr/bin/env python3
"""Build the Sileo packages from the compatibility components in build/ and the sources in this folder.

  build.py [--host]      --host: only the Mac build of encore-patch, for tweak/tests

Output: build/tweak/dev.px86.encore-lite_<version>_<architecture>.deb. The architecture says what kind of jailbreak a package is
for, not which chip: iphoneos-arm is rootful, iphoneos-arm64 rootless and iphoneos-arm64e RootHide. No Apple files go in;
components() lists everything.

One package for iOS 15, iOS 16 and 17.0 to 17.3: ios15/, ios16/ and ios17/ have what is for one of them, and everything else here is shared.
"""
import hashlib
import io
import lzma
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tarfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
OUT = ROOT / 'build/tweak'
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(ROOT / 'scripts'))
sys.path.insert(0, str(ROOT / 'scripts/modern/relink27'))
import build_ios16_tbds  # noqa: E402
import dsc  # noqa: E402
import rewrite_app  # noqa: E402
from apple_platform import target_platform  # noqa: E402
from ios15 import parts as ios15  # noqa: E402
from ios16 import parts as ios16  # noqa: E402
from ios17 import parts as ios17  # noqa: E402

PATCHER = [HERE / 'patcher' / n for n in ('metallib.cpp', 'fixups.cpp', 'processor.cpp', 'rewrite.cpp', 'exports.cpp', 'ipa.cpp', 'main.mm')]
FLAGS = ['-O2', '-Wall', '-Werror', '-Wno-missing-field-initializers', '-framework', 'Foundation', '-framework', 'Security', '-lz']
SUPPORT = subprocess.check_output(['xcrun', '--show-sdk-path'], text=True).strip() + '/System/iOSSupport/'
UIKIT = ('-iframework', SUPPORT + 'System/Library/Frameworks', '-isystem', SUPPORT + 'usr/include', '-framework', 'UIKit')
TIME = 1797984000      # fixed, so the same inputs give the same package
# architecture -> its number in patcher/main.mm, where its files are, whether the libraries are copied into the apps, and how its launchd
# jobs name one of iOS's own files (RootHide's tools take every path inside the jailbreak's folder).
JAILBREAKS = {'iphoneos-arm': (0, '', False, ''), 'iphoneos-arm64': (1, '/var/jb', True, ''), 'iphoneos-arm64e': (2, '', True, '/rootfs')}
COMPAT = '/usr/lib/EncoreApps16.dylib'
TWEAKS = 'Library/MobileSubstrate/DynamicLibraries/'


def version():
    return next(line.split()[1] for line in (HERE / 'package/control').read_text().splitlines() if line.startswith('Version: '))


def run(*args):
    subprocess.run([str(a) for a in args], check=True)


def device(sources, name, *flags, entitlements=None, architectures=('arm64',), minimum=None):
    """Compile for the phone. With minimum (an iOS version number, 15.0 for the packages) the iPhoneOS SDK and deployment
    target are used directly, so ARC does not reference libobjc entry points iOS 15 lacks; otherwise the Mac SDK's Catalyst side is used.

    A program for apps is arm64 on every chip, as the apps are. What goes into iOS's own programs has to be arm64e too, which they are
    from the A12 on."""
    out = OUT / 'device' / name
    out.parent.mkdir(parents=True, exist_ok=True)
    sdk = subprocess.check_output(['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'] if minimum is not None else
                                  ['xcrun', '--show-sdk-path'], text=True).strip()
    parts = []
    for architecture in architectures:
        part = out.with_name(out.name + '.' + architecture)
        # Xcode signs the pointer from a class to its data in arm64e code. iOS 15.0 does not expect that and crashes as it loads the library:
        # SpringBoard and the App Store did, on every start (issues 187 and 190). Newer systems take both kinds, and a mark in the file tells them.
        plain = ['-fno-ptrauth-objc-class-ro'] if architecture == 'arm64e' else []
        target = ('%s-apple-ios%d.%d' % (architecture, minimum >> 16, minimum >> 8 & 255)) if minimum is not None else architecture + '-apple-ios16.0-macabi'
        run('clang++' if any(str(s).endswith(('.cpp', '.mm')) for s in sources) else 'clang', '-target', target,
            '-isysroot', sdk, '-mcpu=' + {'arm64': 'apple-a9', 'arm64e': 'apple-a12'}[architecture], '-fobjc-arc', *plain, *sources, *FLAGS, *flags, '-o', part)
        target_platform(part, device=True, minimum=minimum)
        run('strip', '-x', part)
        parts.append(part)
    run('lipo', '-create', *parts, '-output', out) if len(parts) > 1 else shutil.copy(parts[0], out)
    for part in parts:
        part.unlink()
    run('ldid', '-S%s' % (entitlements or ''), out)
    return out


def device_go(src, name, entitlements=None):
    """Cross-compile a Go program for the device (arm64, which runs on arm64e devices too)."""
    out = OUT / 'device' / name
    out.parent.mkdir(parents=True, exist_ok=True)
    sdk = subprocess.check_output(['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'], text=True).strip()
    env = dict(os.environ, GOOS='ios', GOARCH='arm64', CGO_ENABLED='1',
               CC='clang -arch arm64 -isysroot %s -miphoneos-version-min=13.0' % sdk)
    subprocess.run(['go', 'build', '-trimpath', '-ldflags', '-s -w', '-o', str(out), str(src)], check=True, env=env, cwd=str(src.parent))
    run('ldid', '-S%s' % (entitlements or ''), out)
    return out


def later_names():
    """The names shims/older16 has for phones before iOS 16.4. Later ones have them, and use the system's."""
    text = '\n'.join(p.read_text() for p in sorted((ROOT / 'shims/older16').rglob('*')) if p.suffix in ('.s', '.c', '.swift'))
    return set(re.findall(r'^\s*\.globl\s+(\S+)', text, re.M)) | {'_' + n for n in re.findall(r'_silgen_name\("([^"]+)"\)', text)}


def own_versions():
    """Names EncoreApps16 implements itself although an iOS 16 library has them, as 'library<TAB>name' lines.

    The phone reads exports from its real libraries, where rewrite_app.py goes by stubs that lack these. All of an app's
    binaries have to agree: with PHPickerFilter from the overlay in one and from EncoreApps16 in another, they are two types.
    What iOS 16.1 to 16.4 added stays out: with it here, an app on 16.4 was given our MusicLibrary.Error while MusicKit threw its own.
    """
    cache = dsc.Cache(str(build_ios16_tbds.CACHE))
    own = rewrite_app.load_exports(ROOT / 'build/mobile/EncoreApps16.dylib') - later_names()
    lines = []
    for path in sorted(cache.by_path):
        stub = rewrite_app.ios16_exports(path) if build_ios16_tbds.wanted(path) else None
        if stub:
            lines += ['%s\t%s\n' % (path, name) for name in sorted((own - stub) & build_ios16_tbds.exports(cache, path))]
    return ''.join(lines).encode()


def data_files():
    """The rewriter's lists: names newer SDKs have and iOS 16 lacks, by library, and names with special handling."""
    data = OUT / 'data'
    data.mkdir(parents=True, exist_ok=True)
    (data / 'catalog.tsv').write_bytes((ROOT / 'build/sdk/SDK16.tsv').read_bytes() + own_versions())
    (data / 'forced.txt').write_bytes((ROOT / 'shims/mobile/forced.txt').read_bytes())
    split = ('shims/swift-darwin/errno.txt', 'shims/swift-darwin/stdio.txt', 'shims/swift-signal/reexports.txt')
    (data / 'split-overlays.txt').write_bytes(b''.join((ROOT / p).read_bytes() for p in split))
    return data


def host(jailbreak):
    """encore-patch for the tests on the Mac: as on a rootful jailbreak, and as on a rootless one (1)."""
    run('clang++', '-std=c++17', '-fobjc-arc', '-DENCORE_JAILBREAK=%d' % jailbreak, '-lsqlite3', *PATCHER, *FLAGS, '-o', OUT / 'host' / ('encore-patch' + '-rootless' * jailbreak))


def side_by_side(library):
    """A copy that finds EncoreApps16 in its own folder, for the libraries that are copied into apps (rootless).

    iOS 15's and iOS 16's have the same names, so each system has a folder: in 0.6.0 the later copy was packed for both."""
    out = OUT / 'device/embedded' / ('15' if library.is_relative_to(ios15.BUILD) else '16') / library.name
    out.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy(library, out)
    if COMPAT in subprocess.check_output(['otool', '-L', library], text=True):
        run('install_name_tool', '-change', COMPAT, '@loader_path/EncoreApps16.dylib', out)
        run('codesign', '-f', '-s', '-', out)
    return out


def outside_the_sandbox(program):
    """A copy for RootHide, whose folder is one of apps: iOS gives a program there an app's sandbox unless it is signed like this."""
    out = OUT / 'device/roothide' / program.name
    out.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy(program, out)
    run('ldid', '-S' + str(HERE / 'package/widget-memory.plist'), out)
    return out


def job(label, program, **more):
    return plistlib.dumps(dict(Label=label, ProgramArguments=program, RunAtLoad=True, UserName='root', **more))


def components(jailbreak, patcher, installer, launch, store, cellular, glass, decrypt_v5, data):
    """Every file of the package: path below the jailbreak's root -> (contents, mode)."""
    number, root, embeds, system = jailbreak
    build = ROOT / 'build'
    widgets = build / 'widget-memory/encore-widget-memory'
    beside = 'usr/lib/encore-lite/' if embeds else 'usr/lib/'      # the folder of EncoreApps16
    binaries = {
        # Each system's own half. Which one is used is decided on the phone (System.h).
        **ios16.programs(embeds, side_by_side), **ios17.programs(embeds),
        **ios15.programs(side_by_side),
        'usr/bin/encore-patch': patcher,
        'usr/libexec/encore-lite/decrypt': build / 'ios15/19G71/decrypt/ipadecrypt-helper-arm64',
        'usr/libexec/encore-lite/encore-decrypt': decrypt_v5,   # v5 (iOS 26/27) decrypt via hermes
        'usr/libexec/encore-lite/widget-memory': outside_the_sandbox(widgets) if number == 2 else widgets,
        TWEAKS + 'EncoreInstaller.dylib': installer,
        TWEAKS + 'EncoreLaunch.dylib': launch,
        TWEAKS + 'EncoreStore.dylib': store,
        TWEAKS + 'EncoreCellular.dylib': cellular,
        TWEAKS + 'EncoreGlass16.dylib': glass,          # Liquid Glass for apps for iOS 26 (glass/GlassEngine.m)
    }
    texts = {
        **ios16.texts(data), **ios17.texts(embeds),
        **ios15.texts(),
        TWEAKS + 'EncoreInstaller.plist': HERE / 'installer/EncoreInstaller.plist',
        TWEAKS + 'EncoreLaunch.plist': HERE / 'launch/EncoreLaunch.plist',
        TWEAKS + 'EncoreStore.plist': HERE / 'store/EncoreStore.plist',
        TWEAKS + 'EncoreCellular.plist': HERE / 'cellular/EncoreCellular.plist',
        TWEAKS + 'EncoreGlass16.plist': ROOT / 'glass/EncoreGlass16.plist',
        'usr/share/doc/encore-lite/LICENSE': ROOT / 'LICENSE',
        'usr/share/doc/encore-lite/THIRD_PARTY_NOTICES.md': ROOT / 'THIRD_PARTY_NOTICES.md',
        'usr/share/doc/encore-lite/ipadecrypt-LICENSE': ROOT / 'third_party/ipadecrypt-helper/LICENSE',
        **{'usr/share/doc/encore-lite/' + p.name: p for p in sorted((ROOT / 'docs/licenses').iterdir())},
    }
    if os.environ.get('ENCORE_ORCA_PLUGIN'):
        orca = Path(os.environ['ENCORE_ORCA_PLUGIN'])
        binaries[TWEAKS + 'EncoreOrca.dylib'] = orca / 'EncoreOrca.dylib'
        texts[TWEAKS + 'EncoreOrca.plist'] = orca / 'EncoreOrca.plist'
        texts['usr/share/doc/encore-lite/Orca-LICENSE'] = orca / 'Orca-LICENSE'
    files = {k: (v.read_bytes(), 0o755) for k, v in binaries.items()}
    files.update({k: (v.read_bytes(), 0o644) for k, v in texts.items()})
    # Apps that see the phone as it is (shims/mobile/JailbreakHiding.m).
    for name in (ROOT / 'shims/modern/show-jailbreak.txt').read_text().split():
        files[beside + 'encore27/show-jailbreak/' + name] = (b'', 0o644)
    # The Encore Lite control app on the Home Screen. One arm64 app on every chip; apps live under the jailbreak root's /Applications.
    appdir = ROOT / 'build/app/EncoreLite.app'
    for p in sorted(appdir.rglob('*')):
        if p.is_file() and not p.name.startswith('._'):
            files['Applications/EncoreLite.app/' + str(p.relative_to(appdir))] = (p.read_bytes(), 0o755 if p.name == 'EncoreLite' else 0o644)
    jobs = 'Library/LaunchDaemons/%s.plist'
    files[jobs % 'dev.encore.widget-memory'] = (job('dev.encore.widget-memory', [root + '/usr/libexec/encore-lite/widget-memory'],
                                                    KeepAlive={'SuccessfulExit': False}), 0o644)
    files[jobs % 'dev.encore.patch'] = (job(
        'dev.encore.patch', [root + '/usr/bin/encore-patch', 'auto'], WatchPaths=[system + '/var/containers/Bundle/Application', system + '/private/var/tmp/encore-choices'], StartInterval=1800,
        ProcessType='Interactive', EnablePressuredExit=False, StandardOutPath=root + '/var/log/encore-patch.log',
        StandardErrorPath=root + '/var/log/encore-patch.log',
        EnvironmentVariables={'PATH': '/usr/bin:/bin:/usr/sbin:/sbin'}), 0o644)
    return files


def archive(files):
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode='w', format=tarfile.GNU_FORMAT) as tar:
        def add(name, data=None, mode=0o755):
            entry = tarfile.TarInfo('./' + name if name else './')
            entry.mtime, entry.uname, entry.gname, entry.mode = TIME, 'root', 'wheel', mode
            entry.type = tarfile.DIRTYPE if data is None else tarfile.REGTYPE
            entry.size = len(data or b'')
            tar.addfile(entry, io.BytesIO(data) if data is not None else None)
        for folder in sorted({'/'.join(n.split('/')[:i]) for n in files for i in range(n.count('/') + 1)}):
            add(folder)
        for name, (data, mode) in sorted(files.items()):
            add(name, data, mode)
    return lzma.compress(raw.getvalue(), preset=9)


def package(architecture, files):
    root, embeds = JAILBREAKS[architecture][1:3]
    if embeds:
        firmware, systems, darwin = '15.0', 'iOS 15, iOS 16 or iOS 17.0 to 17.3', '21.*|22.*|23.[0-3].*'
    else:
        firmware, systems, darwin = '15.0', 'iOS 15 or iOS 16', '21.*|22.*'
    fill = lambda name: (HERE / 'package' / name).read_text().replace('@ARCHITECTURE@', architecture).replace('@ROOT@', root).replace('@FIRMWARE@', firmware).replace('@SYSTEMS@', systems).replace('@DARWIN@', darwin).replace(
        '@STATE@', '/var/root/Library/encore-lite' if architecture == 'iphoneos-arm64' else '/var/lib/encore-lite')     # kState in main.mm
    files = {root.lstrip('/') + '/' * bool(root) + name: file for name, file in files.items()}
    for name, (data, _mode) in files.items():
        assert not name.startswith('System/'), 'read-only on some phones: ' + name
        assert b'/Users/' not in data, 'local path in ' + name
    control = fill('control')
    size = sum(len(d) for d, _ in files.values()) // 1024
    meta = {'control': ((control.rstrip('\n') + '\nInstalled-Size: %d\n' % size).encode(), 0o644),
            'md5sums': (''.join('%s  %s\n' % (hashlib.md5(d).hexdigest(), n) for n, (d, _) in sorted(files.items())).encode(), 0o644)}
    for script in ('preinst', 'postinst', 'prerm', 'postrm'):
        meta[script] = (fill(script).encode(), 0o755)
    fields = dict(line.split(': ', 1) for line in control.splitlines() if ': ' in line and line[0] != ' ')
    out = OUT / ('%s_%s_%s.deb' % (fields['Package'], fields['Version'], fields['Architecture']))
    deb = b'!<arch>\n'
    for name, data in (('debian-binary', b'2.0\n'), ('control.tar.xz', archive(meta)), ('data.tar.xz', archive(files))):
        deb += ('%-16s%-12d%-6d%-6d%-8s%-10d`\n' % (name, TIME, 0, 0, '100644', len(data))).encode() + data + b'\n' * (len(data) % 2)
    out.write_bytes(deb)
    return out


def main():
    if sys.argv[1:] not in ([], ['--host']):        # a build replaces the packages of the version in package/control
        sys.exit('usage: build.py [--host]')
    (OUT / 'host').mkdir(parents=True, exist_ok=True)
    if '--host' in sys.argv:
        with ThreadPoolExecutor(2) as pool:
            list(pool.map(host, (0, 1)))
        return
    data = data_files()
    run('bash', str(ROOT / 'scripts/build_decrypt_helper.sh'))      # always: 0.4.0 and 0.4.1 had one whose source was never committed
    run('bash', str(ROOT / 'scripts/build_decrypt_helper.sh'), '--ios15')
    run('bash', str(HERE / 'app' / 'build_app.sh'))     # the Home Screen control app (one arm64 bundle for every package)
    decrypt_v5 = device_go(HERE / 'decrypt' / 'encore-decrypt.go', 'encore-decrypt', entitlements=HERE / 'decrypt/entitlements.plist')
    with ThreadPoolExecutor() as pool:
        hosts = [pool.submit(host, number) for number in (0, 1)]
        built = {}
        for architecture, (number, root, _embeds, _system) in JAILBREAKS.items():
            minimum, kit = 0x0f0000, ('-framework', 'UIKit')
            built[architecture] = (
                pool.submit(device, PATCHER, architecture + '/encore-patch', '-std=c++17', '-DENCORE_JAILBREAK=%d' % number, '-lsqlite3',
                            entitlements=HERE / 'patcher/entitlements.plist', minimum=minimum),
                pool.submit(device, [ROOT / 'glass/GlassEngine.m'], '%s/EncoreGlass16.dylib' % architecture, '-dynamiclib', '-install_name',
                            '%s/%sEncoreGlass16.dylib' % (root, TWEAKS), '-framework', 'UIKit', '-framework', 'QuartzCore',
                            '-Wno-error',                            # it is one file of plain Objective-C, and the SDK's warnings are not the same
                            architectures=('arm64', 'arm64e'), minimum=minimum),
                *(pool.submit(device, [HERE / folder / (name + '.m')], '%s/%s.dylib' % (architecture, name), '-dynamiclib', '-install_name',
                              '%s/%s%s.dylib' % (root, TWEAKS, name), *more, architectures=('arm64', 'arm64e'), minimum=minimum)
                  for folder, name, more in (('installer', 'EncoreInstaller', ('-lsqlite3',)), ('launch', 'EncoreLaunch', ()), ('cellular', 'EncoreCellular', ()), ('store', 'EncoreStore', (*kit, '-framework', 'QuartzCore', '-DENCORE_VERSION="%s"' % version())))))
        for one in hosts: one.result()
        for architecture, (patcher, glass, installer, launch, cellular, store) in built.items():
            files = components(JAILBREAKS[architecture], patcher.result(), installer.result(), launch.result(), store.result(), cellular.result(),
                               glass.result(), decrypt_v5, data)
            out = package(architecture, files)
            print('%s: %d files, %.1f MB' % (out, len(files), out.stat().st_size / 1e6))


if __name__ == '__main__':
    main()
