#!/usr/bin/env python3
"""Keep global scripts in one VSML-Cross batch and reject cross-file enum references.

VSML-Cross imports codes/*.gml in filename order, 64 files at a time.
A call to a function in a later batch compiles as an instance-variable read.
Enums are file-order dependent even within a batch. Both errors surface at runtime:

    Variable vs_course_browser.VS_COURSE_LAYOUT is not set before reading it.

Same-file references are always safe. Cross-file references are not, whatever the
sort order, so they are rejected. Expose the value with a function accessor
declared next to the enum instead.
"""
import mmap
import pathlib
import struct
import re
import sys

IMPORT_BATCH_SIZE = 64  # VSML-Cross CodePatcher.Execute
ENUM = re.compile(r'(?m)^\s*enum\s+([A-Za-z_]\w*)')
MEMBER = r'\b%s\s*\.\s*([A-Za-z_]\w*)'


def strip_line_comments(text):
    return '\n'.join(line.split('//', 1)[0] for line in text.splitlines())


codes = pathlib.Path(__file__).resolve().parent.parent / 'codes'
if not codes.is_dir():
    print(f'check_codes: no codes directory at {codes}', file=sys.stderr)
    sys.exit(1)

declared = {}
problems = []
files = sorted(codes.glob('*.gml'))
scripts = [path for path in files if path.name.startswith('gml_GlobalScript_')]
if len(scripts) > IMPORT_BATCH_SIZE:
    problems.append(f'{len(scripts)} global scripts exceed the VSML-Cross batch limit of {IMPORT_BATCH_SIZE}. '
                    'Combine related global scripts before building. '
                    'Calls into a later batch can fail at startup.')

texts = {path.name: path.read_text(encoding='utf-8', errors='replace') for path in files}

for name, text in texts.items():
    for enum in ENUM.findall(text):
        if enum in declared:
            problems.append(f'{name}: enum {enum} is already declared in {declared[enum]}')
        declared[enum] = name

for name, text in texts.items():
    code = strip_line_comments(text)
    for enum, owner in declared.items():
        if owner == name:
            continue
        for match in re.finditer(MEMBER % re.escape(enum), code):
            line = code.count('\n', 0, match.start()) + 1
            problems.append(f'{name}:{line}: reads {enum}.{match.group(1)}, declared in {owner}'
                            f' — add a function accessor next to the enum')

def check_wad(path):
    # Inspect the final VSML output, not only the source staging directory.
    with path.open('rb') as file, mmap.mmap(file.fileno(), 0, access=mmap.ACCESS_READ) as wad:
        def word(offset):
            return struct.unpack_from('<I', wad, offset)[0]

        def name(offset):
            return wad[offset:wad.find(b'\0', offset)]

        chunks = {}
        offset = 8
        while offset + 8 <= len(wad):
            chunks[wad[offset:offset + 4]] = offset + 8
            offset += 8 + word(offset + 4)
        scripts = chunks[b'SCPT']
        code = chunks[b'CODE']
        tween = b'gml_Script_TGMX_TweenPreprocess'
        for index in range(word(scripts)):
            entry = word(scripts + 4 + 4 * index)
            target = word(entry + 4) & 0x7fffffff
            if target != index:
                problems.append(f'{path}: SCPT[{index}] points to CODE[{target}] before the tween initialization. Rebuild VSML-Cross from source.')
                break
            if name(word(entry)) == tween:
                if name(word(word(code + 4 + 4 * index))) != tween:
                    problems.append(f'{path}: incorrect tween CODE entry at {index}')
                break
        else:
            problems.append(f'{path}: missing TGMX_TweenPreprocess')

        functions = chunks[b'FUNC']
        for index in range(word(functions)):
            entry = functions + 4 + 12 * index
            if name(word(entry)) == b'gml_Script_vs_ws_is_open':
                if word(entry + 4) <= 1:
                    problems.append(f'{path}: no direct vs_ws_is_open calls. Check the staged script batch.')
                break
        else:
            problems.append(f'{path}: missing vs_ws_is_open')


for argument in sys.argv[1:]:
    check_wad(pathlib.Path(argument))

if problems:
    print('check_codes: unsafe VSML-Cross import layout:', file=sys.stderr)
    print('\n'.join(problems), file=sys.stderr)
    sys.exit(1)

print(f'check_codes: {len(scripts)}/{IMPORT_BATCH_SIZE} global scripts, no cross-file enum references')
