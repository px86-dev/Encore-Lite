"""Static missing-API detection for iOS 16.6.1 (phase 3, scheme A).

Sources, in order of authority:
  * iOS 16 .tbd export lists (build/sdk131/ios16_tbds, from the iOS 16 dyld
    shared cache) -- what the provider library actually exports on iOS 16;
  * the provider-exact catalog (build/sdk/SDK16.tsv) -- imports known absent
    on iOS 16 and implemented by the compat library;
  * the compat library's own export trie plus the Swift overlays it
    re-exports -- what EncoreApps16 can supply.

A symbol with no evidence either way is reported as `unknown`, never as
missing: redirecting or weak-linking on a guess can break a working import.
The on-device probe (diagnostics/ios-imports.c) remains the ground truth
where it is available; this detector is what runs without a jailbreak.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import macho  # noqa: E402
import rewrite_app  # noqa: E402

from . import embedder, macho_info  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DEFAULT_CATALOG = os.path.join(ROOT, 'build', 'sdk', 'SDK16.tsv')
DEFAULT_TBDS = os.path.join(ROOT, 'build', 'sdk131', 'ios16_tbds')
DEFAULT_FORCED = os.path.join(ROOT, 'shims', 'mobile', 'forced.txt')


def configure_tbds(tbds):
    """Point rewrite_app's iOS 16 export lookup at a .tbd directory."""
    if tbds:
        rewrite_app.IOS16_TBDS = os.path.abspath(tbds)
        rewrite_app._tbd_cache.clear()
        rewrite_app._overlay_index = None
        if hasattr(rewrite_app.ios16_cache_images, 'cached'):
            del rewrite_app.ios16_cache_images.cached
    return rewrite_app.IOS16_TBDS


def compat_exports(compat_lib, extra_export_list=None):
    """(exports, reexported_libraries, reexported_symbols) for EncoreApps16,
    read from its export trie instead of `nm` so this works off macOS."""
    exports, reexports = set(), []
    if compat_lib and os.path.isfile(compat_lib):
        with open(compat_lib, 'rb') as f:
            data = f.read()
        exports = macho_info.export_trie_symbols(data)
        reexports = macho_info.reexported_libraries(data)
    if extra_export_list:
        exports |= rewrite_app.load_set(extra_export_list)
    reexported_symbols = set()
    for path in reexports:
        reexported_symbols |= rewrite_app.ios16_exports(path)
    return exports, reexports, reexported_symbols


def overlay_symbols():
    """{provider_leaf: symbols only in its iOS 16 Swift overlay}, derived the
    same way rewrite_app.main() derives it from the .tbd files."""
    result = {}
    tbds = rewrite_app.IOS16_TBDS
    if os.path.isdir(tbds):
        for tbd in sorted(os.listdir(tbds)):
            if tbd.startswith('libswift') and tbd.endswith('.dylib.tbd'):
                leaf = tbd[len('libswift'):-len('.dylib.tbd')]
                overlay = rewrite_app.ios16_exports('/usr/lib/swift/libswift%s.dylib' % leaf)
                framework = rewrite_app.ios16_exports(
                    '/System/Library/Frameworks/%s.framework/%s' % (leaf, leaf))
                extra = overlay - framework
                if extra:
                    result.setdefault(leaf, set()).update(extra)
    return result


def detect(analysis, catalog_path=None, tbds=None, compat_lib=None,
           forced_path=None, extra_export_list=None):
    configure_tbds(tbds)
    catalog = rewrite_app.load_catalog(catalog_path or DEFAULT_CATALOG)
    forced = rewrite_app.load_set(forced_path or DEFAULT_FORCED)
    exports, reexports, reexported = compat_exports(compat_lib, extra_export_list)
    overlays = overlay_symbols()
    cache_images = rewrite_app.ios16_cache_images()
    sources = {
        'catalog': catalog_path or DEFAULT_CATALOG,
        'catalog_entries': len(catalog),
        'tbds': rewrite_app.IOS16_TBDS,
        'tbds_present': os.path.isdir(rewrite_app.IOS16_TBDS),
        'tbds_files': sum(1 for name in os.listdir(rewrite_app.IOS16_TBDS)
                          if name.endswith('.tbd')
                          and os.path.getsize(os.path.join(
                              rewrite_app.IOS16_TBDS, name)) > 0)
                      if os.path.isdir(rewrite_app.IOS16_TBDS) else 0,
        'cache_images': len(cache_images),
        'compat_lib': compat_lib,
        'compat_exports': len(exports),
        'compat_reexports': reexports,
        'forced': len(forced),
    }

    categories = ('available_ios16', 'implemented_by_encore', 'provided_library',
                  'overlay_only', 'missing_unimplemented', 'unknown')
    provided_basenames = {os.path.basename(p) for p in embedder.PROVIDED}
    found = {c: {} for c in categories}   # (leaf, name) -> record
    absent_frameworks = {}

    for image in analysis['machos']:
        if image.get('role') == 'watch':
            continue  # dropped by the patcher; keep it out of the statistics
        for lib in image.get('libraries', []):
            path = lib.get('path')
            if not path or lib.get('id'):
                continue
            if path in embedder.PROVIDED or macho.lib_leaf(path) in rewrite_app.UNMAPPED_LIBS:
                absent_frameworks[path] = 'supplied by EncoreApps16 / embedded library'
            elif cache_images and path.startswith('/System/Library/Frameworks/') \
                    and path not in cache_images:
                absent_frameworks[path] = 'not in the iOS 16 shared cache image list'
        for entry in image.get('imports', []):
            path, name, leaf = entry['library'], entry['name'], entry['leaf']
            if not path:
                continue
            # Imports from a provided library (canonical install name, or the
            # embedded Frameworks/e spelling when re-analyzing our own output)
            # are supplied by that library, not missing on iOS 16.
            if path in embedder.PROVIDED or \
                    (os.path.basename(path) in provided_basenames and
                     ('/Frameworks/e/' in path or path.startswith('@rpath/e/'))):
                category = ('implemented_by_encore' if path == embedder.COMPAT
                            or os.path.basename(path) == 'EncoreApps16.dylib'
                            else 'provided_library')
            elif not path.startswith(('/System/', '/usr/lib/')):
                continue
            elif name in forced and name in exports:
                category = 'implemented_by_encore'
            else:
                provider_exports = rewrite_app.ios16_exports(path)
                in_overlay = name in overlays.get(leaf, ())
                known_missing = ((leaf, name) in catalog
                                 or leaf in rewrite_app.UNMAPPED_LIBS
                                 or path in absent_frameworks)
                if provider_exports and name in provider_exports:
                    category = 'available_ios16'
                elif known_missing or (provider_exports and name not in provider_exports):
                    if name in exports or name in reexported:
                        category = 'implemented_by_encore'
                    elif in_overlay:
                        category = 'overlay_only'
                    else:
                        category = 'missing_unimplemented'
                elif in_overlay:
                    category = 'overlay_only'
                elif name in exports:
                    # No .tbd for the provider (e.g. libc++.1.dylib), but the
                    # compat library implements it: treat as implemented so
                    # the rewriter redirects it instead of leaving dyld to
                    # fail at launch (seen on device 2026-12-29).
                    category = 'implemented_by_encore'
                else:
                    category = 'unknown'
            key = (leaf, name)
            record = found[category].setdefault(
                key, {'library': path, 'leaf': leaf, 'name': name,
                      'weak': entry['weak'], 'images': []})
            record['weak'] = record['weak'] and entry['weak']
            if image['path'] not in record['images']:
                record['images'].append(image['path'])

    result = {'sources': sources,
              'absent_frameworks': [{'path': p, 'reason': r}
                                    for p, r in sorted(absent_frameworks.items())],
              'summary': {}, 'symbols': {}}
    for category in categories:
        records = sorted(found[category].values(), key=lambda r: (r['leaf'] or '', r['name']))
        result['symbols'][category] = records
        result['summary'][category] = len(records)
        result['summary'][category + '_weak_only'] = sum(1 for r in records if r['weak'])
    result['summary']['total_unique_system_imports'] = sum(
        result['summary'][c] for c in categories)
    if not sources['tbds_files'] and not catalog:
        result['warning'] = ('no iOS 16 .tbd directory and no SDK16 catalog: '
                             'most symbols can only be classified as unknown')
    return result
