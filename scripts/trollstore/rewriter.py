"""Offline IPA patch pipeline (phase 4).

Reuses scripts/rewrite_app.py for the actual Mach-O rewriting (import
redirection, weak-linking, __DATA_CONST, header slack) with the canonical
compat path /usr/lib/EncoreApps16.dylib, then relocates the provided
libraries into Frameworks/e exactly as the on-device export does.
"""
import os
import plistlib
import shutil
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import macho  # noqa: E402
import rewrite_app  # noqa: E402

from . import analyzer, detector, embedder, ipa as ipa_mod, macho_info, signer  # noqa: E402

# Extension points iOS 16 knows.  The on-device export asks
# LSExtensionPointRecord; offline we can only warn, or drop with
# --drop-unknown-extensions.  An unknown kind makes installd refuse the
# whole app (AppexBundleUnknownExtensionPointIdentifier).
KNOWN_EXTENSION_POINTS = {
    'com.apple.widgetkit-extension',
    'com.apple.share-services',
    'com.apple.ui-services',
    'com.apple.usernotifications.content-extension',
    'com.apple.usernotifications.service',
    'com.apple.intents-service',
    'com.apple.intents-ui-service',
    'com.apple.fileprovider-nonui',
    'com.apple.fileprovider-actionsui',
    'com.apple.networkextension.packet-tunnel',
    'com.apple.networkextension.app-proxy',
    'com.apple.networkextension.dns-proxy',
    'com.apple.authentication-services-credential-provider-ui',
    'com.apple.callkit.call-directory',
    'com.apple.identitylookup.message-filter',
    'com.apple.spotlight.index',
    'com.apple.photo-editing',
    'com.apple.document-provider',
    'com.apple.document-provider.fileprovider',
    'com.apple.broadcast-services-upload',
    'com.apple.broadcast-services-setupui',
    'com.apple.messages-payload-provider',
    'com.apple.sticker-pack',
    'com.apple.classkit.context-provider',
    'com.apple.CoreTelephony.callservices',
    'com.apple.Safari.content-blocker',
    'com.apple.Safari.extension',
    'com.apple.quicklook.preview',
    'com.apple.quicklook.thumbnail',
    'com.apple.appintents-extension',
}


class PatchError(RuntimeError):
    def __init__(self, message, report=None):
        super().__init__(message)
        self.report = report or {}


def _lower_minimum(bundle, target_ios, report):
    path = os.path.join(bundle, 'Info.plist')
    if not os.path.isfile(path):
        return
    with open(path, 'rb') as f:
        raw = f.read()
    fmt = plistlib.FMT_BINARY if raw.startswith(b'bplist00') else plistlib.FMT_XML
    info = plistlib.loads(raw)
    if not isinstance(info, dict):
        raise PatchError('Info.plist is not a dictionary: %s' % path, report)
    minimum = info.get('MinimumOSVersion')
    if minimum and analyzer.version_tuple(minimum) > analyzer.version_tuple(target_ios):
        info.setdefault('EncoreMinimumOSVersion', minimum)
        info['MinimumOSVersion'] = target_ios
        report['minimum_os'].append({'bundle': os.path.basename(bundle),
                                     'from': minimum, 'to': target_ios})
    info.pop('UISupportedDevices', None)
    with open(path, 'wb') as f:
        plistlib.dump(info, f, fmt=fmt)


def _remove(path):
    if os.path.islink(path) or os.path.isfile(path):
        os.unlink(path)
    elif os.path.isdir(path):
        shutil.rmtree(path)


def patch_ipa(ipa_path, output, libraries_dir=None, compat_lib=None,
              catalog=None, tbds=None, forced=None, target_ios='16.6.1',
              signer_name='auto', allow_unknown=False, allow_skipped=False,
              drop_unknown_extensions=False, report_path=None):
    report = {'ipa': os.path.abspath(ipa_path), 'output': os.path.abspath(output),
              'target_ios': target_ios, 'files': [], 'embedded': [],
              'minimum_os': [], 'removed': [], 'warnings': [],
              'trollstore_install': 'verified for PasteNow 2.47 on iOS 16.6.1; '
                                    'not verified for this app',
              'device_launch': 'verified for PasteNow 2.47 on iOS 16.6.1; '
                               'not verified for this app'}
    if os.path.abspath(ipa_path) == os.path.abspath(output):
        raise PatchError('output must differ from input; the original IPA is never modified', report)
    detector.configure_tbds(tbds)
    if not compat_lib and libraries_dir:
        compat_lib = os.path.join(libraries_dir, 'EncoreApps16.dylib')
    if not compat_lib:
        compat_lib = os.path.join(detector.ROOT, 'build', 'mobile', 'EncoreApps16.dylib')
    if not os.path.isfile(compat_lib):
        raise PatchError(
            'compat library not found: %s\nBuild it on an Apple Silicon Mac with '
            '`python3 scripts/build_lite.py --cache /path/to/dyld_shared_cache_arm64` '
            '(needs the iOS 16 dyld shared cache and its numbered subcaches), '
            'then pass --libraries DIR or --compat-lib PATH.' % compat_lib, report)
    if not libraries_dir:
        libraries_dir = os.path.dirname(os.path.abspath(compat_lib))
    catalog_path = catalog or detector.DEFAULT_CATALOG
    # Existence is not enough: an empty catalog file or an empty .tbd
    # directory would satisfy the gate while classifying nothing, silently
    # producing a broken package -- exactly what the gate exists to stop.
    catalog_set = rewrite_app.load_catalog(catalog_path)
    has_catalog = bool(catalog_set)
    has_tbds = os.path.isdir(rewrite_app.IOS16_TBDS) and any(
        name.endswith('.tbd') and
        os.path.getsize(os.path.join(rewrite_app.IOS16_TBDS, name)) > 0
        for name in os.listdir(rewrite_app.IOS16_TBDS))
    if not has_catalog and not has_tbds and not allow_unknown:
        raise PatchError(
            'no static symbol source: neither %s nor %s has usable entries. Without the '
            'SDK16 catalog or the iOS 16 .tbd files, missing imports cannot be '
            'distinguished from present ones. Generate them on the Mac '
            '(scripts/build_sdk_catalog.py / scripts/build_ios16_tbds.py) or '
            'pass --allow-unknown to patch anyway.' % (catalog_path, rewrite_app.IOS16_TBDS),
            report)

    exports, reexports, reexported = detector.compat_exports(compat_lib)
    if not exports:
        raise PatchError('compat library exports nothing (bad export trie?): %s' % compat_lib, report)
    reexport_overlays = {leaf for leaf in
                         (rewrite_app.overlay_leaf_for_library(p) for p in reexports) if leaf}
    forced_set = rewrite_app.load_set(forced or detector.DEFAULT_FORCED)
    overlays = detector.overlay_symbols()
    report['compat'] = {'library': os.path.abspath(compat_lib),
                        'exports': len(exports), 'reexports': reexports,
                        'catalog_entries': len(catalog_set), 'tbds': rewrite_app.IOS16_TBDS}

    with tempfile.TemporaryDirectory(prefix='encore-trollstore-') as tmp:
        ipa_mod.extract_ipa(ipa_path, tmp)
        app = ipa_mod.find_app(tmp)
        analysis = analyzer.analyze_app(app)
        report['analysis'] = {k: analysis[k] for k in
                              ('bundle_id', 'minimum_os', 'executable', 'summary')}
        detection = detector.detect(analysis, catalog_path, tbds, compat_lib, forced)
        # Force-redirect everything the compat library implements, including
        # symbols whose provider has no iOS 16 .tbd (e.g. libc++.1.dylib):
        # rewrite_app only redirects those via the forced list.
        forced_set |= {r['name'] for r in
                       detection['symbols']['implemented_by_encore']}
        report['detection_summary'] = detection['summary']
        report['absent_frameworks'] = detection['absent_frameworks']
        if detection['summary']['unknown'] and not allow_unknown and not has_tbds:
            report['warnings'].append(
                '%d system imports could not be classified without iOS 16 .tbd files'
                % detection['summary']['unknown'])
        if analysis['summary']['encrypted']:
            raise PatchError('encrypted Mach-O present (cryptid != 0): %s. '
                             'Phase 1 only accepts a decrypted IPA.'
                             % ', '.join(analysis['summary']['encrypted']), report)
        if analysis['summary']['unsupported_arch']:
            raise PatchError('unsupported Mach-O architecture: %s'
                             % ', '.join(analysis['summary']['unsupported_arch']), report)

        # App Store seals and payloads that cannot be adapted offline.
        for name in ('SC_Info', 'Watch', 'WatchKitSupport2',
                     'com.apple.WatchPlaceholder',
                     os.path.join('Frameworks', 'e'),
                     os.path.join('Frameworks', 'encore-lite')):
            path = os.path.join(app, name)
            if os.path.lexists(path):
                _remove(path)
                report['removed'].append(name)
        for dirpath, dirnames, _filenames in os.walk(app):
            for name in list(dirnames):
                if name in ('_CodeSignature', 'SC_Info'):
                    _remove(os.path.join(dirpath, name))
                    report['removed'].append(os.path.relpath(os.path.join(dirpath, name), app))
                    dirnames.remove(name)

        for ext in analysis['extensions']:
            point = ext['extension_point']
            if point and point not in KNOWN_EXTENSION_POINTS:
                if drop_unknown_extensions:
                    _remove(os.path.join(app, ext['path']))
                    report['removed'].append(ext['path'] + ' (unknown extension point %s)' % point)
                else:
                    report['warnings'].append(
                        '%s has extension point %s, which iOS 16 may not know; '
                        'installd can refuse the whole app. Re-run with '
                        '--drop-unknown-extensions to remove it.' % (ext['path'], point))

        referenced = set()
        skipped = []
        for image in analysis['machos']:
            rel = image['path']
            if image['role'] in ('watch', 'embedded-compat'):
                continue
            path = os.path.join(app, rel)
            if not os.path.isfile(path):
                continue  # removed above (unknown extension)
            with open(path, 'rb') as f:
                original = f.read()
            normalized, _moved = embedder.normalize_paths(rel, original)
            # ActivityKit was private on iOS 16.0-16.0.x; mirror
            # encore_present_libraries for the 16.6.1 target only when the
            # .tbd set says the public path is absent.
            present = {}
            for lib in macho_info.describe(normalized).get('libraries', []):
                lib_path = lib.get('path')
                if lib_path == '/System/Library/Frameworks/ActivityKit.framework/ActivityKit' \
                        and rewrite_app.absent_framework(lib_path):
                    present[lib_path] = ('/System/Library/PrivateFrameworks/'
                                         'ActivityKit.framework/ActivityKit')
            if present:
                normalized, _ = macho_info.move_libraries(normalized, present)
            widget = '.appex' in rel and any(
                e['extension_point'] == 'com.apple.widgetkit-extension'
                and rel.startswith(e['path'] + os.sep) for e in analysis['extensions'])
            with tempfile.NamedTemporaryFile(delete=False) as src_f:
                src_f.write(normalized)
                src_path = src_f.name
            dst_path = src_path + '.out'
            try:
                try:
                    result = rewrite_app.rewrite_macho(
                        src_path, dst_path, catalog_set, {}, exports, forced_set,
                        embedder.COMPAT, (), False, overlays, reexport_overlays,
                        reexported, frozenset(), None, False, widget=widget)
                except ValueError as e:
                    skipped.append({'file': rel, 'reason': str(e)})
                    continue
                with open(dst_path, 'rb') as f:
                    rewritten = f.read()
            finally:
                for p in (src_path, dst_path):
                    if os.path.exists(p):
                        os.unlink(p)
            rewritten = macho_info.redirect_runtime(rewritten, own=False)
            try:
                rewritten, moved = embedder.embed_binary(rel, rewritten)
            except ValueError as e:
                skipped.append({'file': rel, 'reason': str(e)})
                continue
            referenced |= moved
            with open(path, 'wb') as f:
                f.write(rewritten)
            result = dict(result)
            result['file'] = rel
            result.pop('rehomed', None)
            report['files'].append(result)
        # A classic-fixup image that loads nothing we provide and no absent
        # framework needs no rewrite (the on-device patcher leaves those
        # alone too); anything else skipped is fatal unless allowed.
        absent_paths = {f['path'] for f in detection['absent_frameworks']}
        fatal, benign = [], []
        for entry in skipped:
            image = next((m for m in analysis['machos'] if m['path'] == entry['file']), {})
            loads = {lib.get('path') for lib in image.get('libraries', [])}
            if 'LC_DYLD_CHAINED_FIXUPS' in entry['reason'] and \
                    not loads & (set(embedder.PROVIDED) | absent_paths):
                benign.append(entry)
            else:
                fatal.append(entry)
        for entry in benign:
            report['warnings'].append(
                '%s left as it is (%s); it loads no provided or absent library'
                % (entry['file'], entry['reason']))
        skipped = fatal
        report['skipped'] = skipped
        if skipped and not allow_skipped:
            raise PatchError('Mach-O images could not be rewritten: %s. '
                             'Re-run with --allow-skipped to leave them as they are.'
                             % '; '.join('%s (%s)' % (s['file'], s['reason']) for s in skipped),
                             report)

        # Embed the provided libraries the app now references, plus their
        # own provided dependencies, side by side in Frameworks/e.
        referenced.add(embedder.COMPAT)
        embedded_dir = os.path.join(app, 'Frameworks', 'e')
        os.makedirs(embedded_dir, exist_ok=True)
        done = set()
        while referenced - done:
            for install_name in sorted(referenced - done):
                done.add(install_name)
                filename = os.path.basename(install_name)
                source = compat_lib if install_name == embedder.COMPAT else \
                    os.path.join(libraries_dir, filename)
                if not os.path.isfile(source):
                    raise PatchError(
                        'embedded library missing: %s (looked in %s). The full '
                        'provided set is: %s' % (filename, libraries_dir,
                                                 ', '.join(os.path.basename(p)
                                                           for p in embedder.PROVIDED)),
                        report)
                with open(source, 'rb') as f:
                    data = f.read()
                if macho_info.describe(data).get('cryptid'):
                    raise PatchError('embedded library is encrypted: %s' % source, report)
                data, moved = macho_info.move_libraries(data, embedder.beside_paths())
                referenced |= moved
                if install_name == embedder.COMPAT:
                    data = macho_info.redirect_runtime(data, own=True)
                    hook_name = next(
                        (h for h in embedder.HOOK_LIBS
                         if os.path.isfile(os.path.join(libraries_dir, h))),
                        None)
                    if hook_name:
                        hooked = macho_info.add_load_dylib(
                            data, '@loader_path/' + hook_name)
                        if hooked is None:
                            report['warnings'].append(
                                'no header room in EncoreApps16 for the '
                                'GOT hook load command; hooks unavailable')
                        else:
                            data = hooked
                dest = os.path.join(embedded_dir, filename)
                with open(dest, 'wb') as f:
                    f.write(data)
                os.chmod(dest, 0o755)
                report['embedded'].append('Frameworks/e/' + filename)
        for extra in embedder.EXTRA_EMBEDDED + embedder.HOOK_LIBS:
            source = os.path.join(libraries_dir, extra)
            if os.path.isfile(source):
                shutil.copy2(source, os.path.join(embedded_dir, extra))
                report['embedded'].append('Frameworks/e/' + extra)
            elif extra in embedder.EXTRA_EMBEDDED:
                report['warnings'].append(
                    '%s not supplied; embedded without it' % extra)

        _lower_minimum(app, target_ios, report)
        for ext in analysis['extensions']:
            bundle = os.path.join(app, ext['path'])
            if os.path.isdir(bundle):
                _lower_minimum(bundle, target_ios, report)

        if signer_name == 'none':
            report['signing'] = {'signer': None,
                                 'warning': 'unsigned output; sign on macOS '
                                            '(codesign) or with ldid before installing'}
        else:
            chosen = signer.find_signer(signer_name)
            if not chosen:
                raise PatchError(
                    'no signer found (need codesign on macOS or ldid). '
                    'Pass --signer none to produce an unsigned IPA for '
                    'structural inspection only.', report)
            report['signing'] = signer.sign_app(
                app, chosen)

        ipa_mod.pack_ipa(tmp, output)
    report['embedded'].sort()
    if report_path:
        import json
        with open(report_path, 'w') as f:
            json.dump(report, f, indent=1, default=str)
    return report
