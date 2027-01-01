#!/usr/bin/env python3
"""Exercise the Sileo dependencies and install-time OS checks without a phone."""
import io
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import build  # noqa: E402
import repo  # noqa: E402


def check(architecture):
    deb = build.package(architecture, {})
    depends = next(line for line in repo.control(deb).splitlines() if line.startswith('Depends: '))
    deps = depends.removeprefix('Depends: ').split(', ')
    firmware = '15.0'
    assert [dep for dep in deps if dep.startswith('firmware')] == [f'firmware (>= {firmware})'], (architecture, deps)

    data = subprocess.check_output(['ar', '-p', deb, 'control.tar.xz'])
    with tarfile.open(fileobj=io.BytesIO(data)) as archive:
        script = archive.extractfile('./preinst').read().decode()
        postinst = archive.extractfile('./postinst').read().decode()
        postrm = archive.extractfile('./postrm').read().decode()
        assert archive.getmember('./preinst').mode == 0o755
    # Shell functions take precedence over commands in the jailbreak's PATH.
    script = 'uname() { printf "%s\\n" "$RELEASE"; return "$STATUS"; }\n' + script
    supported = ['22.0.0', '22.3.0', '22.6.0'] + (['23.0.0', '23.1.0', '23.2.0', '23.3.0'] if build.JAILBREAKS[architecture][2] else [])
    supported = ['21.0.0', '21.1.0', '21.6.0'] + supported
    for release in ['', '20.6.0', '21.0.0', '21.1.0', '21.6.0', '22.0.0', '22.3.0', '22.6.0', '23.0.0', '23.1.0', '23.2.0', '23.3.0', '23.4.0', '23.6.0', '23.30.0', '24.1.0', '25.0.0', '26.0.0', '23.x']:
        for status in (0, 1):
            result = subprocess.run(['/bin/sh', '-c', script, 'preinst', 'install'],
                                    env={'RELEASE': release, 'STATUS': str(status)}, capture_output=True, text=True)
            accepted = status == 0 and release in supported
            assert result.returncode == (0 if accepted else 1), (architecture, release, status, result.stderr)
            if not accepted:
                assert 'iOS 15' in result.stderr, result.stderr
                assert (release if release and not status else 'Could not determine') in result.stderr, result.stderr
    stubs = ('uname() { printf "%s\\n" "$RELEASE"; }\nmkdir() { :; }\nrm() { echo "rm $*"; }\n'
             'launchctl() { echo "launchctl $*"; }\nkillall() { echo "killall $*"; }\nuicache() { echo "uicache $*"; }\n')
    root = build.JAILBREAKS[architecture][1]
    job = root + '/Library/LaunchDaemons/dev.encore.patch.plist'
    for name, body, arg in (('postinst', postinst, 'configure'), ('postrm', postrm, 'remove')):
        old = subprocess.run(['/bin/sh', '-c', stubs + body, name, arg], env={'RELEASE': '21.6.0'},
                             capture_output=True, text=True, check=True).stdout
        assert 'killall -9 installd' in old and 'killall -9 CommCenter' not in old and 'uicache ' in old, (name, old)
        if name == 'postinst':
            loads = [line for line in old.splitlines() if line.startswith('launchctl load ')]
            assert loads == ['launchctl load ' + job], loads
        new = subprocess.run(['/bin/sh', '-c', stubs + body, name, arg], env={'RELEASE': '22.0.0'},
                             capture_output=True, text=True, check=True).stdout
        assert 'killall -9 installd' in new and 'uicache ' in new, (name, new)
        if name == 'postinst':
            assert 'launchctl load ' + root + '/Library/LaunchDaemons/dev.encore.widget-memory.plist' in new, new
            assert 'killall -9 CommCenter' in new, new
            # EncoreCellular and EncoreUIKit16 are for iOS 16 and stay nowhere else.
            newest = subprocess.run(['/bin/sh', '-c', stubs + body, name, arg], env={'RELEASE': '23.0.0'},
                                    capture_output=True, text=True, check=True).stdout
            assert 'killall -9 CommCenter' not in newest and 'EncoreCellular' not in new and 'EncoreUIKit16' not in new, (new, newest)
            for said in (old, newest):
                removed = {word for line in said.splitlines() if line.startswith('rm ') for word in line.split()}
                assert {root + '/' + build.TWEAKS + name + end for name in ('EncoreCellular', 'EncoreUIKit16') for end in ('.dylib', '.plist')} <= removed, said
    print(deb.name, 'firmware dependency and Darwin release checks passed')


def main():
    with tempfile.TemporaryDirectory() as folder:
        build.OUT = Path(folder)
        for architecture in build.JAILBREAKS:
            check(architecture)


if __name__ == '__main__':
    main()
