"""Exercise the iOS 15 update path in a temporary app on an Apple silicon Mac."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import build


def main():
    with tempfile.TemporaryDirectory() as folder:
        executable = Path(folder) / 'SignedUpdate'
        sources = [source for source in build.PATCHER if source.name != 'main.mm']
        build.run('clang++', '-std=c++17', '-fobjc-arc', '-DENCORE_JAILBREAK=0',
                  *sources, HERE / 'SignedUpdate.mm', *build.FLAGS, '-lsqlite3', '-o', executable)
        env = {**os.environ, 'ENCORE_TEST_ROOT': folder, 'ENCORE_SYSTEM': '15.7', 'ENCORE_TEST_IOS': '15.7.1'}
        subprocess.run([executable], check=True, env=env, timeout=30)


if __name__ == '__main__':
    main()
