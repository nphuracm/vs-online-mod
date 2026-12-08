#!/usr/bin/env python3
"""Reject cross-file enum references in codes/.

VSML compiles codes/*.gml in filename order into one import group, so an enum is
only visible to its own file and to files that sort after it. A reference from an
earlier file compiles to an instance-variable read that only fails at runtime:

    Variable vs_course_browser.VS_COURSE_LAYOUT is not set before reading it.

Same-file references are always safe. Cross-file references are not, whatever the
sort order, so they are rejected. Expose the value with a function accessor
declared next to the enum instead.
"""
import pathlib
import re
import sys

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

if problems:
    print('check_codes: cross-file enum references break under VSML\'s filename-order compile:', file=sys.stderr)
    print('\n'.join(problems), file=sys.stderr)
    sys.exit(1)

print(f'check_codes: {len(declared)} enums, no cross-file references')
