"""Compare a borrir-check.py report on fixtures/ with fixtures/expected.json.

usage: selftest.py EXPECTED_JSON TREE REPORT_DIR

Each row names a function and the findings expected in it, as "CODE source
line", so a row also checks that the finding is mapped to the right line.
Exits with 1 if a row does not match, or if a finding has no row.
"""

import json
import os
import re
import sys

FINDING = re.compile(r"^([^:]+):(\d+):\d+: warning: .* \(in (.*)\) \[borrir-(\w+)\]$")
# "int leak_in_header<int>(int)" -> "leak_in_header"
NAME = re.compile(r"(\w+)(?:<[^()]*>)?(?:\(.*)?$")


def main():
    expected_file, tree, report = sys.argv[1:4]
    with open(expected_file) as fh:
        rows = json.load(fh)

    got = {row["function"]: [] for row in rows}
    with open(os.path.join(report, "unique.txt")) as fh:
        for line in fh:
            path, number, function, code = FINDING.match(line.rstrip("\n")).groups()
            with open(os.path.join(tree, path)) as src:
                text = src.read().splitlines()[int(number) - 1].strip()
            got.setdefault(NAME.search(function).group(1), []).append(f"{code} {text}")

    known = {row["function"] for row in rows}
    rows += [{"description": f"finding without a row in {f}", "function": f, "expected": []}
             for f in sorted(got) if f not in known]
    bad = 0
    for row in rows:
        ok = sorted(got[row["function"]]) == sorted(row["expected"])
        bad += not ok
        detail = "" if ok else f": expected {row['expected']}, got {got[row['function']]}"
        print(f"{'PASS' if ok else 'FAIL'}  {row['description']}{detail}")

    with open(os.path.join(report, "coverage.txt")) as fh:
        coverage = fh.read()
    ok = coverage.startswith("units=3 failed=1 ") and "src/broken.cpp: compile error" in coverage
    bad += not ok
    print(f"{'PASS' if ok else 'FAIL'}  coverage.txt lists the file that does not compile")
    print(f"{len(rows) + 1 - bad}/{len(rows) + 1} rows pass")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
