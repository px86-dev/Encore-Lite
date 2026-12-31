#!/usr/bin/env python3
"""Build the Foundation Swift seam of EncoreModern16 (docs/modern/foundation-seam.md).

The iOS 27 SwiftUI family imports Foundation Swift API that iOS 16's Foundation lacks (Date/Duration
DiscreteFormatStyle + attributed styles, #Predicate, ProgressManager, AttributedString views, ...).
This script compiles shims/modern/swift/Foundation/*.swift (+ Apple's swift-foundation 6.4.2 sources for
Predicate and ProgressManager, fetched and patched into build/modern/foundation/) into ONE object whose
mangled names are Apple's, plus an alias object for the names that the compiler cannot produce directly.

Why not `-module-name Foundation` (how shims/modern/swift/<Module>/ is normally compiled)?  A module named
Foundation cannot import the SDK's Foundation (it would redefine Date, Data, ...), so the seam is compiled as
module EncoreFoundationSeam with `-module-abi-name Foundation` (the technique of docs/modern/swift-runtime.md).
That gives `$s10Foundation...` names for everything declared in the seam itself.  Types that the seam nests in
*existing* Foundation types (Date.FormatStyle.Attributed, Duration.TimeFormatStyle.Attributed, ...) are mangled
with an extension marker (`...4DateV11FormatStyleVAAE10AttributedV...`) that Apple's names do not have; for those
the script emits `.set <Apple name>, <our name>` aliases, matching the two by their demangled text
(`(extension in Foundation):` removed).  The set of names to provide is the "Foundation" list of
build/modern/stage/missing.json (or --missing).

Usage (standalone check, never touches the phone or the lead's build dirs):
    scripts/modern/foundation/build_foundation_seam.py --out /tmp/fseam/out [--missing missing.json]
Library use (scripts/build_modern_compat.py):
    import foundation_seam; objects += foundation_seam.build(work_dir)
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(ROOT / 'scripts'))
from apple_platform import target_platform  # noqa: E402

SEAM_SOURCES = ROOT / 'shims/modern/swift/Foundation'
UPSTREAM_TAG = 'swift-6.4.2-RELEASE'          # swiftlang 6.4.2.1.9 == iOS 27.2's libswiftCore/Foundation era
UPSTREAM_DIR = Path(os.environ.get('FOUNDATION_CLONE', ROOT / 'build/modern/foundation/swift-foundation'))
GENERATED = Path(os.environ.get('FOUNDATION_GEN', ROOT / 'build/modern/foundation/src'))
MODULE = 'EncoreFoundationSeam'

# Names that another EncoreModern16 object may define too (local/takeover/base/foundation_shim/fs.o defines String.data(using:...)):
# the seam's implementation is exported as a *weak* definition so the link succeeds whichever is present (the strong one wins).
WEAK_ALIASES = {
    '_$sSS10FoundationE4data5using20allowLossyConversionAA4DataVSgSSAAE8EncodingV_SbtF': '_encore_foundation_string_data_using',
}

# Catalyst-targeted Swift objects ask for the variant OS version; shims/subviews/Version.s forwards it to the plain query but is not
# part of EncoreModern16, so the seam carries the same forwarder, weakly (Foundation inlinables use #available).
VARIANT_OS_FORWARDER = '''.text
.p2align 2
.globl _$ss33_stdlib_isVariantOSVersionAtLeastyBi1_Bw_BwBwtF
.weak_definition _$ss33_stdlib_isVariantOSVersionAtLeastyBi1_Bw_BwBwtF
_$ss33_stdlib_isVariantOSVersionAtLeastyBi1_Bw_BwBwtF:
    b _$ss26_stdlib_isOSVersionAtLeastyBi1_Bw_BwBwtF
'''


def run(args, **kw):
    print('+', ' '.join(str(a) for a in args)[:220], flush=True)
    return subprocess.run([str(a) for a in args], check=True, **kw)


def nm_defined(obj):
    return subprocess.check_output(['nm', '-gjU', str(obj)], text=True).split()


def demangle(names):
    names = list(names)
    out = subprocess.run(['xcrun', 'swift-demangle'], input='\n'.join(names) + '\n', text=True,
                         capture_output=True, check=True).stdout.splitlines()
    assert len(out) == len(names), (len(out), len(names))
    return dict(zip(names, out))


def fetch_upstream():
    """Sparse, shallow checkout of swift-foundation at the tag matching iOS 27.2 (Sources/ only)."""
    override = os.environ.get('FOUNDATION_SRC')
    if override:
        return Path(override)
    if not (UPSTREAM_DIR / '.git').exists():
        UPSTREAM_DIR.parent.mkdir(parents=True, exist_ok=True)
        run(['git', 'clone', '--depth', '1', '--branch', UPSTREAM_TAG, '--filter=blob:none', '--sparse',
             'https://github.com/swiftlang/swift-foundation', UPSTREAM_DIR])
        run(['git', '-C', UPSTREAM_DIR, 'sparse-checkout', 'set', '--no-cone',
             '/Sources/FoundationEssentials/Predicate', '/Sources/FoundationEssentials/CodableUtilities.swift',
             '/Sources/FoundationInternationalization/Predicate'])
    return UPSTREAM_DIR


def generate_upstream(ios15=False):
    """Patched copies of the upstream files the seam compiles (see upstream.py)."""
    sys.path.insert(0, str(HERE))
    import upstream
    return upstream.generate(fetch_upstream(), GENERATED, ios15=ios15)


def swift_flags(sdk):
    ios = sdk / 'System/iOSSupport'
    common = ['swiftc', '-sdk', sdk, '-O', '-whole-module-optimization', '-enable-library-evolution',
              '-parse-as-library', '-D', 'ENCORE_MOBILE', '-D', 'ENCORE_MODERN', '-target-cpu', 'apple-a9']
    catalyst = ['-target', 'arm64-apple-ios16.0-macabi', '-F', ios / 'System/Library/Frameworks',
                '-I', ios / 'usr/include']
    return common + catalyst + [
        '-module-name', MODULE, '-module-abi-name', 'Foundation',
        '-enable-experimental-feature', 'ModuleSelector', '-suppress-warnings',
        '-D', 'FOUNDATION_FRAMEWORK',
        ] + [
            f for v in ('6.0.2', '6.1', '6.2', '6.3', '6.4', '6.4.2')
            for f in ('-Xfrontend', '-define-availability', '-Xfrontend', f'FoundationPreview {v}:macOS 15.0, iOS 18.0')]


def norm(demangled, extension_module='Foundation'):
    return demangled.replace(f'(extension in {extension_module}):', '')


def make_aliases(obj, wanted, *, extension_module='Foundation'):
    """`.set` aliases Apple-name -> seam-name for wanted names the object does not define verbatim."""
    defined = set(nm_defined(obj))
    todo = sorted(w for w in wanted if w not in defined)
    if not todo:
        return '', [], []
    dem = demangle(list(defined) + todo)
    ours = {}
    for s in defined:
        ours.setdefault(norm(dem[s], extension_module), []).append(s)
    lines, done, left = [], [], []
    for t in todo:
        cands = ours.get(norm(dem[t], extension_module), [])
        # several of ours can demangle alike (e.g. outlined copies); prefer the one with the same length class
        if len(cands) == 1:
            lines.append(f'.globl {t}\n.set {t}, {cands[0]}\n')
            done.append(t)
        elif cands:
            plain = [c for c in cands if not re.search(r'(Tf\d|Tm|TA|WOy|WOe)', c)]
            if len(plain) == 1:
                lines.append(f'.globl {t}\n.set {t}, {plain[0]}\n')
                done.append(t)
            else:
                left.append(t)
        else:
            left.append(t)
    return ''.join(lines), done, left


def wanted_names(path=None):
    path = Path(path) if path else ROOT / 'build/modern/stage/missing.json'
    return sorted(json.loads(path.read_text())['Foundation'])


def app_surface():
    """Predicate, Expression and SortDescriptor API of iOS 27's Foundation that iOS 16's lacks. Apps compile their own
    predicates, so these are provided whether or not a ported framework imports them."""
    sys.path.insert(0, str(ROOT / 'scripts/modern/relink27'))
    import dsc
    import rewrite_app
    names = dsc.Cache(dsc.IOS27).by_path['/System/Library/Frameworks/Foundation.framework/Foundation'].exports()
    names = [n for n in names if n.startswith('_$s') and ('Predicate' in n or 'Expression' in n or 'SortDescriptor' in n)]
    ios16 = rewrite_app.ios16_exports('/System/Library/Frameworks/Foundation.framework/Foundation')
    return [n for n in names if n not in ios16]


def build(work, missing=None, sdk=None, device=True):
    """Compile the seam into `work`; returns (objects, report).  Objects: seam + aliases."""
    work = Path(work)
    work.mkdir(parents=True, exist_ok=True)
    sdk = Path(sdk or subprocess.check_output(['xcrun', '--show-sdk-path'], text=True).strip())
    wanted = wanted_names(missing)
    generated = generate_upstream()
    sources = sorted(SEAM_SOURCES.glob('*.swift')) + sorted(generated.glob('*.swift'))
    obj = work / 'foundation_seam.o'
    run(swift_flags(sdk) + ['-emit-object', *sources, '-o', obj])
    target_platform(obj)
    required = set(wanted)
    wanted = sorted(required.union(app_surface()))
    text, done, left = make_aliases(obj, wanted)
    weak = ''
    for apple, private in WEAK_ALIASES.items():
        if apple in wanted:
            # a weak trampoline (an N_INDR alias would not stay weak)
            weak += f'.text\n.p2align 2\n.globl {apple}\n.weak_definition {apple}\n{apple}:\n    b {private}\n'
            done.append(apple)
    asm = work / 'foundation_aliases.s'
    asm.write_text(text + weak + VARIANT_OS_FORWARDER)
    alias_obj = work / 'foundation_aliases.o'
    run(['clang', '-target', 'arm64-apple-macosx13.0', '-c', asm, '-o', alias_obj])
    defined = set(nm_defined(obj)) | set(done)
    provided = sorted(set(wanted) & defined)
    report = {'wanted': len(wanted), 'provided': len(provided), 'aliased': len(done),
              'missing': sorted(required - defined)}
    # Everything else the seam exports must be hidden in the dylib (-Wl,-unexported_symbols_list).
    private = sorted(s for s in nm_defined(obj) if s not in set(wanted))   # aliases are defined in the other object
    (work / 'foundation_private_symbols.txt').write_text('\n'.join(private) + '\n')
    (work / 'foundation_provided.txt').write_text('\n'.join(provided) + '\n')
    (work / 'foundation_report.json').write_text(json.dumps(report, indent=1))
    return [obj, alias_obj], report


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', default=str(ROOT / 'build/modern/foundation/out'))
    ap.add_argument('--missing')
    args = ap.parse_args()
    objs, report = build(args.out, args.missing)
    print('provided %(provided)d of %(wanted)d (aliased %(aliased)d)' % report)
    for m in report['missing']:
        print('  missing', m)
    print('objects:', *objs)


if __name__ == '__main__':
    main()
