#!/usr/bin/env python3
"""A program for iOS 26 with a version check of its own (Antigravity, issue 230): the choice between SwiftUI's types of tag(_:) is settled in the file,
by the patcher and by scripts/rewrite_app.py alike. A question for a version the program can do without stays, and so does one about anything else."""
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
TOOL = ROOT / 'build/tweak/host/encore-patch'
sys.path.insert(0, str(ROOT / 'scripts'))
import rewrite_app

TAG, TASK = '_$s7SwiftUI24_TagTraitWritingModifierVMa', '_$s7SwiftUI14_TaskModifier2VMa'
ASK = '''.globl _{name}
.p2align 2
_{name}: stp x29, x30, [sp, #-16]!
 mov w0, #2
 mov w1, #{major}
 mov w2, #{minor}
 mov w3, #0
_{name}_call: bl _own
 cbz w0, 1f
 mov w0, #255
 bl {type}
1: ldp x29, x30, [sp], #16
 ret
.globl _{name}_call
'''
CASES = {'tag': (26, 0, TAG, True), 'later': (26, 4, TASK, False), 'before': (18, 0, TAG, False), 'other': (26, 0, '_other', False)}
SOURCE = '.text\n.p2align 2\n_own: mrs x0, TPIDRRO_EL0\n ret\n' + ''.join(ASK.format(name=n, major=a, minor=i, type='"%s"' % t) for n, (a, i, t, _) in CASES.items())


def build(path, system):
    path.parent.mkdir(parents=True)
    subprocess.run(['clang', '-target', 'arm64-apple-macos%d' % system, '-dynamiclib', '-nostdlib', '-lSystem', '-Wl,-headerpad,0x400', '-Wl,-fixup_chains', '-Wl,-undefined,dynamic_lookup',
                    '-install_name', '@rpath/Main', '-x', 'assembler', '-', '-o', path], input=SOURCE, text=True, check=True, capture_output=True)


def calls(program):
    """What is at each place where the program asked: the offsets of its symbols are those in the file."""
    names = {n.split()[2]: int(n.split()[0], 16) for n in subprocess.check_output(['nm', program], text=True).splitlines() if n.endswith('_call')}
    data = program.read_bytes()
    return {n: struct.unpack_from('<I', data, names['_%s_call' % n])[0] for n in CASES}


def test(work):
    subprocess.run(['clang', '-target', 'arm64-apple-macos13', '-dynamiclib', '-install_name', '/usr/lib/EncoreApps16.dylib', '-x', 'c', '-', '-o', work / 'compat.dylib'],
                   input='void a(void) __asm__("%s"); void a(void) {} void b(void) __asm__("%s"); void b(void) {}' % (TAG, TASK), text=True, check=True, capture_output=True)
    for name in ('forced.txt', 'catalog.tsv', 'split-overlays.txt', 'findings.tsv'):
        (work / name).write_text('')
    yes = 0x52800020                                # mov w0, #1
    for system in (26, 15):
        app = work / str(system)
        build(app / 'Main', system)
        before = calls(app / 'Main')
        wanted = {n: yes if system == 26 and c[3] else before[n] for n, c in CASES.items()}
        out = work / ('out%d' % system)
        subprocess.run([TOOL, 'rewrite', app, out, work, work / 'compat.dylib', '--findings', work / 'findings.tsv'], check=True, capture_output=True)
        assert calls(out / 'Main') == wanted, (system, calls(out / 'Main'), wanted)
        data = bytearray((app / 'Main').read_bytes())
        assert rewrite_app.settle_newer_types(data, rewrite_app.macho.parse_imports(data)['entries']) == (system == 26)
        assert calls_of(data, work) == wanted


def calls_of(data, work):
    (work / 'python').write_bytes(data)
    return calls(work / 'python')


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        test(Path(tmp))
    print('A version check of the program itself passed')
