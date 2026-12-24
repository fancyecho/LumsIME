#!/bin/zsh
# The candidate bar and 描红 are kept apart (see Sources/Engine/Face.swift): nothing in one folder names
# anything the other declares, so either can be worked on without a thought for the other.
set -euo pipefail
cd "${0:A:h}/.."
python3 - <<'PY'
import re, sys
from pathlib import Path

DECLARED = re.compile(r'^(?:@\w+(?:\([^)]*\))? )*(?:public |final |indirect )*(?:class|struct|enum|protocol|typealias|func|actor) (\w+)', re.M)
SETTING = re.compile(r'static var (\w+): ')


def code(path):
    """The file without its comments and the text in its strings."""
    text = re.sub(r'//.*', '', path.read_text())
    return re.sub(r'"(?:\\.|[^"\\\n])*"', '""', text)


def declared(folder):
    names = set()
    for path in Path(folder).glob('*.swift'):
        text = code(path)
        names |= set(DECLARED.findall(text))
        # What an extension of the settings adds.
        for part in re.findall(r'^extension LumaSettings \{.*?^\}', text, re.M | re.S):
            names |= {f'LumaSettings.{name}' for name in SETTING.findall(part)}
    return names


wrong = []
for one, other in (('Sources/Bar', 'Sources/Inline'), ('Sources/Inline', 'Sources/Bar')):
    theirs = declared(other)
    for path in sorted(Path(one).glob('*.swift')):
        for n, line in enumerate(code(path).split('\n'), 1):
            for name in theirs:
                if re.search(rf'(?<![\w.]){re.escape(name)}(?!\w)', line):
                    wrong.append(f'{path}:{n}: {name} is {other}\'s')
print('\n'.join(sorted(set(wrong))) or 'the bar and 描红 know nothing of each other')
sys.exit(bool(wrong))
PY
