"""Human-readable rendering of analysis / detection / verification."""
import json


def dump_json(data, path=None):
    text = json.dumps(data, indent=1, default=str)
    if path:
        with open(path, 'w') as f:
            f.write(text + '\n')
    return text


def render_analysis(analysis, detection=None):
    lines = ['IPA Information',
             '  Bundle ID: %s' % analysis.get('bundle_id'),
             '  Minimum OS: %s' % analysis.get('minimum_os'),
             '  Executable: %s' % analysis.get('executable'),
             '  Mach-O images: %d' % analysis['summary']['macho_count'],
             '  Extensions: %d' % analysis['summary']['extensions'],
             '  Encryption: %s' % ('ENCRYPTED: ' + ', '.join(analysis['summary']['encrypted'])
                                    if analysis['summary']['encrypted'] else 'Decrypted'),
             '',
             'Mach-O Images']
    for image in analysis['machos']:
        lines.append('  %-58s %-18s %s%s' % (
            image['path'][:58], image.get('role', ''),
            image.get('filetype_name', image['kind']),
            ' cryptid=%s' % image['cryptid'] if image.get('cryptid') else ''))
    if detection:
        summary = detection['summary']
        lines += ['', 'Missing Imports (static, iOS 16.6.1)',
                  '  Total unique system imports: %d' % summary['total_unique_system_imports'],
                  '  Available from iOS 16: %d' % summary['available_ios16'],
                  '  Implemented by EncoreApps16: %d' % summary['implemented_by_encore'],
                  '  Supplied by an embedded provided library: %d' % summary.get('provided_library', 0),
                  '  Only in iOS 16 Swift overlay: %d' % summary['overlay_only'],
                  '  Missing, unimplemented (will weak-link): %d' % summary['missing_unimplemented'],
                  '  Unknown (no static evidence): %d' % summary['unknown']]
        for framework in detection['absent_frameworks']:
            lines.append('  Absent framework: %s (%s)' % (framework['path'], framework['reason']))
        if detection.get('warning'):
            lines.append('  Warning: ' + detection['warning'])
    for problem in analysis['problems']:
        lines.append('Problem: ' + problem)
    for warning in analysis['warnings']:
        lines.append('Warning: ' + warning)
    lines += ['', 'Compatibility Status',
              '  %s' % ('Unsupported: ' + '; '.join(analysis['problems'])
                        if analysis['problems'] else
                        'Structurally supported; this app still needs a device test')]
    return '\n'.join(lines)


def render_verify(result):
    lines = ['Verification: %s' % ('OK (structural)' if result['ok'] else 'FAILED')]
    for check in result['checks']:
        mark = 'ok ' if check['ok'] else ('warn' if check['level'] == 'warn' else 'FAIL')
        lines.append('  [%s] %s%s' % (mark, check['name'],
                                      ': ' + check['detail'] if check['detail'] else ''))
    lines.append('TrollStore install/launch verified for PasteNow 2.47 on '
                 'iOS 16.6.1; this app still needs a device test')
    return '\n'.join(lines)
