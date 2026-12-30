#!/usr/bin/env python3
"""Encore-Lite TrollStore Edition CLI.

  python3 -m scripts.trollstore.cli analyze --ipa Input.ipa
  python3 -m scripts.trollstore.cli patch   --ipa Input.ipa --output Output.ipa --libraries build/mobile
  python3 -m scripts.trollstore.cli report  --ipa Input.ipa --output report.json
  python3 -m scripts.trollstore.cli verify  --ipa Output.ipa

Exit codes: 0 success, 2 input/patch error, 3 verification failed.
"""
import argparse
import sys

from . import analyzer, detector, report as report_mod, rewriter, validator
from .ipa import IPAError


def _common(parser):
    parser.add_argument('--ipa', required=True)
    parser.add_argument('--catalog', help='SDK16.tsv (default build/sdk/SDK16.tsv)')
    parser.add_argument('--tbds', help='iOS 16 .tbd directory (default build/sdk131/ios16_tbds)')
    parser.add_argument('--compat-lib', help='EncoreApps16.dylib, for export detection')
    parser.add_argument('--forced', help='forced.txt (default shims/mobile/forced.txt)')
    parser.add_argument('--target-ios', default='16.6.1')


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    sub = parser.add_subparsers(dest='command', required=True)

    p = sub.add_parser('analyze', help='analyze a decrypted IPA')
    _common(p)
    p.add_argument('--json', help='also write the full JSON report here')

    p = sub.add_parser('report', help='write a detailed JSON report')
    _common(p)
    p.add_argument('--output', required=True)

    p = sub.add_parser('patch', help='produce a TrollStore IPA')
    _common(p)
    p.add_argument('--output', required=True)
    p.add_argument('--libraries', help='directory holding EncoreApps16.dylib and the '
                                        'other provided libraries (default: compat lib dir)')
    p.add_argument('--signer', choices=('auto', 'codesign', 'ldid', 'none'), default='auto')
    p.add_argument('--allow-unknown', action='store_true',
                   help='patch even without a catalog/.tbd symbol source')
    p.add_argument('--allow-skipped', action='store_true',
                   help='leave Mach-O images that cannot be rewritten as they are')
    p.add_argument('--drop-unknown-extensions', action='store_true',
                   help='remove extensions whose point iOS 16 does not know')
    p.add_argument('--report', help='write the patch report JSON here')

    p = sub.add_parser('verify', help='structurally verify a patched IPA')
    p.add_argument('--ipa', required=True)
    p.add_argument('--target-ios', default='16.6.1')
    p.add_argument('--json', help='also write the full JSON result here')

    args = parser.parse_args(argv)
    try:
        if args.command in ('analyze', 'report'):
            analysis = analyzer.analyze_ipa(args.ipa)
            detection = detector.detect(analysis, args.catalog, args.tbds,
                                        args.compat_lib, args.forced)
            full = {'analysis': analysis, 'detection': detection}
            if args.command == 'report':
                report_mod.dump_json(full, args.output)
                print('wrote %s' % args.output)
            else:
                print(report_mod.render_analysis(analysis, detection))
                if args.json:
                    report_mod.dump_json(full, args.json)
            return 2 if analysis['problems'] else 0
        if args.command == 'patch':
            result = rewriter.patch_ipa(
                args.ipa, args.output, libraries_dir=args.libraries,
                compat_lib=args.compat_lib, catalog=args.catalog, tbds=args.tbds,
                forced=args.forced, target_ios=args.target_ios,
                signer_name=args.signer,
                allow_unknown=args.allow_unknown,
                allow_skipped=args.allow_skipped,
                drop_unknown_extensions=args.drop_unknown_extensions,
                report_path=args.report)
            print('patched %s -> %s' % (args.ipa, args.output))
            print('  %d Mach-O images rewritten, %d libraries embedded, '
                  'signer=%s' % (len(result['files']), len(result['embedded']),
                                 result['signing'].get('signer')))
            for warning in result['warnings']:
                print('  warning: ' + warning)
            print('  TrollStore install/launch verified for PasteNow 2.47 on '
                  'iOS 16.6.1; this app still needs a device test')
            return 0
        if args.command == 'verify':
            result = validator.verify_ipa(args.ipa, args.target_ios)
            print(report_mod.render_verify(result))
            if args.json:
                report_mod.dump_json(result, args.json)
            return 0 if result['ok'] else 3
    except (IPAError, rewriter.PatchError) as e:
        print('error: %s' % e, file=sys.stderr)
        report = getattr(e, 'report', None)
        if report and getattr(args, 'report', None):
            report_mod.dump_json(report, args.report)
        return 2
    return 2


if __name__ == '__main__':
    sys.exit(main())
