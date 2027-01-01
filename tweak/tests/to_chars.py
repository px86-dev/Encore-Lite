#!/usr/bin/env python3
"""std::to_chars for floating point, which iOS has since 16.3, gives what the Mac's own gives (tests/runtime/ToChars.cpp)."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]

if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(['clang++', '-std=c++17', '-w', '-mmacosx-version-min=14.0', ROOT / 'tests/runtime/ToChars.cpp', '-o', Path(tmp) / 't'], check=True)
        print(subprocess.run([Path(tmp) / 't'], capture_output=True, text=True, check=True).stdout.strip())
