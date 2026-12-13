"""Holds scripts/eval_daily.sh output to the floors in tests/daily/floors.tsv.

usage: check_eval.py <floors.tsv> <eval output> with|without
"""
import sys

floors_path, eval_path, mode = sys.argv[1], sys.argv[2], sys.argv[3]
column = {"with": 1, "without": 2}[mode]
floors = {}
for line in open(floors_path, encoding="utf-8"):
    if line.startswith("#") or not line.strip():
        continue
    fields = line.split()
    floors[fields[0]] = float(fields[column])

measured = {}
for line in open(eval_path, encoding="utf-8"):
    fields = line.split()
    if len(fields) >= 3 and fields[2].endswith("%"):
        measured[fields[0]] = float(fields[2].rstrip("%"))

failed = False
for group, floor in floors.items():
    if group not in measured:
        print(f"MISSING: {group} not in the eval output")
        failed = True
    elif measured[group] < floor:
        print(f"BELOW FLOOR: {group} top-1 {measured[group]:.1f}% < {floor:.0f}%")
        failed = True
print(f"eval floors ({mode} grammar model): {'FAILED' if failed else 'ok'}")
sys.exit(1 if failed else 0)
