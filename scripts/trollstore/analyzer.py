"""Offline IPA / app-bundle analysis: no device, no jailbreak."""
import os
import plistlib
import tempfile

from . import ipa as ipa_mod
from . import macho_info


def version_tuple(text):
    try:
        return tuple(int(p) for p in str(text).split('.'))
    except (TypeError, ValueError):
        return ()


def read_info_plist(bundle):
    path = os.path.join(bundle, 'Info.plist')
    if not os.path.isfile(path):
        return {}, None
    with open(path, 'rb') as f:
        raw = f.read()
    try:
        info = plistlib.loads(raw)
    except Exception as e:
        return {}, 'cannot parse Info.plist: %s' % e
    return (info if isinstance(info, dict) else {}), None


def _role(rel, main_executable):
    parts = rel.split(os.sep)
    if rel == main_executable:
        return 'main-executable'
    if parts[0] in ('Watch', 'WatchKitSupport2') or 'Watch' in parts:
        return 'watch'
    if len(parts) >= 2 and parts[-2].endswith('.appex'):
        return 'extension-executable'
    if '.appex' in os.sep.join(parts):
        return 'extension'
    if rel.startswith(os.path.join('Frameworks', 'e') + os.sep) or \
            rel.startswith(os.path.join('Frameworks', 'encore-lite') + os.sep):
        return 'embedded-compat'
    if '.framework' in os.sep.join(parts):
        return 'framework'
    if rel.endswith('.dylib'):
        return 'dylib'
    return 'other'


def analyze_app(app_path):
    """Analyze an extracted .app bundle directory."""
    info, info_error = read_info_plist(app_path)
    main_executable = info.get('CFBundleExecutable')
    report = {
        'app': os.path.basename(app_path),
        'bundle_id': info.get('CFBundleIdentifier'),
        'bundle_name': info.get('CFBundleDisplayName') or info.get('CFBundleName'),
        'bundle_version': info.get('CFBundleVersion'),
        'short_version': info.get('CFBundleShortVersionString'),
        'minimum_os': info.get('MinimumOSVersion'),
        'encore_minimum_os': info.get('EncoreMinimumOSVersion'),
        'executable': main_executable,
        'platforms': info.get('CFBundleSupportedPlatforms'),
        'extensions': [],
        'machos': [],
        'problems': [],
        'warnings': [],
    }
    if info_error:
        report['problems'].append(info_error)
    if not report['bundle_id']:
        report['problems'].append('Info.plist has no CFBundleIdentifier')
    if not main_executable:
        report['problems'].append('Info.plist has no CFBundleExecutable')
    elif not os.path.isfile(os.path.join(app_path, main_executable)):
        report['problems'].append('main executable missing: %s' % main_executable)

    for folder in ('PlugIns', 'Extensions'):
        base = os.path.join(app_path, folder)
        if not os.path.isdir(base):
            continue
        for name in sorted(os.listdir(base)):
            if not name.endswith('.appex'):
                continue
            ext_info, _err = read_info_plist(os.path.join(base, name))
            point = None
            for key, sub in (('NSExtension', 'NSExtensionPointIdentifier'),
                             ('EXAppExtensionAttributes', 'EXExtensionPointIdentifier')):
                section = ext_info.get(key)
                if isinstance(section, dict) and section.get(sub):
                    point = section[sub]
            report['extensions'].append({
                'path': os.path.join(folder, name),
                'bundle_id': ext_info.get('CFBundleIdentifier'),
                'executable': ext_info.get('CFBundleExecutable'),
                'minimum_os': ext_info.get('MinimumOSVersion'),
                'extension_point': point,
            })

    for dirpath, dirnames, filenames in os.walk(app_path):
        dirnames.sort()
        for name in sorted(filenames):
            path = os.path.join(dirpath, name)
            if os.path.islink(path):
                continue
            with open(path, 'rb') as f:
                head = f.read(4)
            if not macho_info.is_macho(head):
                continue
            with open(path, 'rb') as f:
                data = f.read()
            rel = os.path.relpath(path, app_path)
            described = macho_info.describe(data, rel)
            described['role'] = _role(rel, main_executable)
            report['machos'].append(described)

    report['machos'].sort(key=lambda m: m['path'])
    # Watch payloads are dropped by the patcher, so their (fat, arm64_32)
    # binaries never block analysis or patching.
    kept = [m for m in report['machos'] if m['role'] != 'watch']
    encrypted = [m['path'] for m in kept if m.get('cryptid')]
    unsupported = [m['path'] for m in kept
                   if m['kind'] != 'thin' or m.get('cputype') != hex(macho_info.CPU_TYPE_ARM64)]
    classic = [m['path'] for m in kept
               if m['kind'] == 'thin' and not m.get('chained_fixups')]
    report['summary'] = {
        'macho_count': len(report['machos']),
        'encrypted': encrypted,
        'unsupported_arch': unsupported,
        'classic_fixups': classic,
        'extensions': len(report['extensions']),
        'frameworks': len({m['path'].split('.framework')[0]
                           for m in report['machos'] if m['role'] == 'framework'}),
    }
    if encrypted:
        report['problems'].append(
            'encrypted Mach-O (cryptid != 0), decrypted IPA required: %s'
            % ', '.join(encrypted))
    if unsupported:
        report['problems'].append('unsupported Mach-O architecture: %s'
                                  % ', '.join(unsupported))
    if classic:
        report['warnings'].append(
            'classic-fixup Mach-O will not be rewritten in phase 1: %s'
            % ', '.join(classic))
    if not report['machos']:
        report['problems'].append('no Mach-O images found in bundle')
    return report


def analyze_ipa(ipa_path):
    with tempfile.TemporaryDirectory(prefix='encore-trollstore-') as tmp:
        ipa_mod.extract_ipa(ipa_path, tmp)
        app = ipa_mod.find_app(tmp)
        report = analyze_app(app)
    report['ipa'] = os.path.abspath(ipa_path)
    return report
