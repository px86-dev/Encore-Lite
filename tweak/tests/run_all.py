#!/usr/bin/env python3
"""Every test that runs on a Mac, several at a time: the whole suite before a release.

  run_all.py --old PACKAGE [--jobs N]     PACKAGE: the .deb (iphoneos-arm) of the version users update from
"""
import argparse
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from parity_macho import APPS  # noqa: E402
from standalone import APPS as STANDALONE  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--old', required=True)
    ap.add_argument('--jobs', type=int, default=4)      # at a time: each app needs several hundred MB of disk
    args = ap.parse_args()
    old = str(Path(args.old).resolve())
    each = [('parity', ['parity_macho.py']), ('relocate', ['relocate.py']), ('embed', ['embed_macho.py']),
            ('update', ['update.py', '--old', old]), ('update-embed', ['update.py', '--old', old, '--embed'])]
    jobs = [('localization', ['localization.py']), ('waiting', ['waiting.py']), ('instructions', ['instructions.py']), ('metallib', ['parity_metallib.py'])]
    jobs.append(('firmware', ['firmware.py']))
    jobs.append(('packages', ['packages.py']))
    jobs.append(('state', ['state.py']))
    jobs.append(('signed code pages', ['signed_pages.py']))
    jobs.append(('iOS 15 signed updates', ['signed_update.py']))
    jobs.append(('older processors', ['processor.py']))
    jobs.append(('iOS 15', ['system15.py']))
    jobs.append(('iOS 15 fixture waiting', ['fixture_waiting.py']))
    jobs.append(('update list', ['update_list.py']))
    jobs.append(('apps to update', ['newer_list.py']))
    jobs.append(('switches', ['settings.py']))
    jobs.append(('the account', ['account.py']))
    jobs.append(('glass', ['glass.py']))
    jobs.append(('IPA files', ['ipa_files.py']))
    jobs.append(('iOS 17', ['system17.py']))
    jobs.append(('decryption and text', ['decrypt_and_text.py']))
    jobs += [('classic ' + app, ['classic_fixups.py', str(HERE.parents[1] / 'local/rewrite' / app / 'decrypted')])
             for app in ('com.airbnb.app', 'com.ubercab.UberClient', 'com.duolingo.DuolingoMobile', 'com.getdropbox.Dropbox')]
    jobs.append(('extension stand-ins', ['extension_standins.py']))
    jobs += [('renames', ['renames.py'])] + [('standalone ' + app, ['standalone.py', app]) for app in STANDALONE]
    jobs += [('%s %s' % (name, app), [*command, app]) for app in APPS for name, command in each]
    jobs.append(('unavailable', ['unavailable.py']))
    jobs.append(('left out by the store', ['left_out.py']))
    jobs.append(('a library without symbols', ['no_symbols.py']))
    jobs.append(('to_chars', ['to_chars.py']))
    jobs.append(('names that moved', ['moved_names.py']))
    jobs.append(('names that both have', ['own_versions.py']))
    jobs.append(('caches of generic types', ['generic_caches.py']))
    jobs.append(('fields without a name', ['nameless_fields.py']))
    jobs.append(('a question asked elsewhere', ['asked_elsewhere.py']))
    jobs.append(('a version check of its own', ['own_check.py']))

    def run(job):
        name, command = job
        began = time.time()
        p = subprocess.run([sys.executable, HERE / command[0], *command[1:]], capture_output=True, text=True, cwd=HERE.parents[1])
        said = (p.stdout.strip().split('\n') or [''])[-1][:120] if not p.returncode else (p.stdout + p.stderr)[-400:]
        print('rc=%d %s %ds %s' % (p.returncode, name, time.time() - began, said), flush=True)
        return p.returncode

    with ThreadPoolExecutor(args.jobs) as pool:
        results = list(pool.map(run, jobs))
    print('DONE failures: %d of %d' % (sum(map(bool, results)), len(results)))
    return 1 if any(results) else 0


if __name__ == '__main__':
    sys.exit(main())
