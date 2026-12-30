"""Structural verification of a patched IPA (phase 5, offline half).

Passing here means the package is internally consistent.  TrollStore
install and launch are verified for PasteNow 2.47 on iOS 16.6.1, but any
other app still needs its own device test.
"""
import os
import tempfile

from . import analyzer, embedder, ipa as ipa_mod


def _resolve(rel, path, rpaths, files):
    """Candidate app-relative paths a load command could resolve to."""
    folder = os.path.dirname(rel)
    candidates = []
    if path.startswith('@loader_path/'):
        candidates.append(os.path.normpath(os.path.join(folder, path[len('@loader_path/'):])))
    elif path.startswith('@executable_path/'):
        rest = path[len('@executable_path/'):]
        candidates.append(os.path.normpath(rest))
        # For an extension the executable path is the .appex directory.
        parts = rel.split(os.sep)
        for i, part in enumerate(parts):
            if part.endswith('.appex'):
                candidates.append(os.path.normpath(os.path.join(os.sep.join(parts[:i + 1]), rest)))
    elif path.startswith('@rpath/'):
        rest = path[len('@rpath/'):]
        for rpath in rpaths or []:
            expanded = rpath.replace('@loader_path', folder or '.') \
                            .replace('@executable_path', '.')
            candidates.append(os.path.normpath(os.path.join(expanded, rest)))
        candidates.append(os.path.normpath(os.path.join('Frameworks', rest)))
    return [c for c in candidates if c in files], candidates


def verify_app(app, target_ios='16.6.1'):
    analysis = analyzer.analyze_app(app)
    files = set()
    for dirpath, _dirnames, filenames in os.walk(app):
        for name in filenames:
            files.add(os.path.relpath(os.path.join(dirpath, name), app))
    checks = []

    def check(name, ok, detail='', level='error'):
        checks.append({'name': name, 'ok': bool(ok), 'level': level, 'detail': detail})

    target = analyzer.version_tuple(target_ios)
    minimum = analyzer.version_tuple(analysis.get('minimum_os') or '0')
    check('bundle-id', bool(analysis['bundle_id']), analysis['bundle_id'] or 'missing')
    check('analysis-problems', not analysis['problems'],
          '; '.join(analysis['problems']))
    executable = analysis.get('executable')
    check('main-executable', bool(executable) and executable in files,
          executable or 'missing CFBundleExecutable')
    # An unparseable MinimumOSVersion yields (), which would compare as
    # older than any target; it must fail instead of passing.
    check('minimum-os', bool(minimum) and bool(target) and minimum <= target,
          'MinimumOSVersion=%s target=%s' % (analysis['minimum_os'], target_ios))
    check('no-encrypted-macho', not analysis['summary']['encrypted'],
          ', '.join(analysis['summary']['encrypted']))
    check('thin-arm64-only', not analysis['summary']['unsupported_arch'],
          ', '.join(analysis['summary']['unsupported_arch']))
    check('no-sc-info', not any('SC_Info' in f.split(os.sep) for f in files))
    check('no-watch-app', not any(f.split(os.sep)[0] == 'Watch' for f in files),
          'Watch app left in bundle', level='warn')

    canonical, unresolved, compat_refs = [], [], 0
    for image in analysis['machos']:
        for lib in image.get('libraries', []):
            path = lib.get('path')
            if not path or lib.get('id'):
                continue
            if path in embedder.PROVIDED:
                canonical.append('%s loads %s' % (image['path'], path))
            if path.endswith('/EncoreApps16.dylib'):
                compat_refs += 1
            if path.startswith('@') and not lib.get('weak'):
                found, candidates = _resolve(image['path'], path,
                                             image.get('rpaths'), files)
                base = os.path.basename(path)
                if not found and not base.startswith('libswift') and \
                        not any(f.endswith(os.sep + base) or f == base for f in files):
                    unresolved.append('%s loads %s (tried %s)'
                                      % (image['path'], path, ', '.join(candidates)))
    check('no-canonical-compat-paths', not canonical, '; '.join(canonical[:8]))
    check('embedded-libraries-resolve', not unresolved, '; '.join(unresolved[:8]))
    embedded_compat = os.path.join('Frameworks', 'e', 'EncoreApps16.dylib') in files
    check('compat-library-embedded', embedded_compat or compat_refs == 0,
          'Frameworks/e/EncoreApps16.dylib %s, %d references'
          % ('present' if embedded_compat else 'missing', compat_refs))
    signed = any(image.get('code_signature') for image in analysis['machos'])
    check('code-signature-present', signed,
          'no LC_CODE_SIGNATURE found; sign before installing', level='warn')
    for ext in analysis['extensions']:
        ext_minimum = analyzer.version_tuple(ext.get('minimum_os') or '0')
        check('extension-minimum-os:%s' % ext['path'],
              bool(ext_minimum) and ext_minimum <= target,
              'MinimumOSVersion=%s' % ext.get('minimum_os'))
    ok = all(c['ok'] for c in checks if c['level'] == 'error')
    return {'ok': ok, 'target_ios': target_ios, 'checks': checks,
            'analysis': analysis,
            'trollstore_install': 'verified for PasteNow 2.47 on iOS 16.6.1; '
                                  'not verified for this app',
            'device_launch': 'verified for PasteNow 2.47 on iOS 16.6.1; '
                             'not verified for this app'}


def verify_ipa(ipa_path, target_ios='16.6.1'):
    with tempfile.TemporaryDirectory(prefix='encore-trollstore-') as tmp:
        ipa_mod.extract_ipa(ipa_path, tmp)
        result = verify_app(ipa_mod.find_app(tmp), target_ios)
    result['ipa'] = os.path.abspath(ipa_path)
    return result
