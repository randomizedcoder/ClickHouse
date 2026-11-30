"""Run one analyser per TU of compile_commands.json, in parallel.

usage: tu-driver.py MODE COMPILE_DB_DIR OUTPUT_DIR SCOPE_JSON [TOOL_ARG ...]

MODE:
  clang-tidy      clang-tidy -p DB FILE TOOL_ARG...  (TOOL_ARG: --config-file=...)
  analyzer        the entry's own clang command, -c/-o replaced by
                  --analyze + TOOL_ARG (checker selection)
  escape          the entry's own clang command, -c/-o replaced by
                  -fsyntax-only + TOOL_ARG (lifetime diagnostics)

SCOPE_JSON: {"include": [regex, ...], "exclude": [regex, ...]} matched
against the TU path relative to the source tree (../scope.nix).

The entry's own command is reused verbatim, so the nix cc-wrapper, ClickHouse's
libc++ from contrib and every -D/-I stay exactly as in the real build.
clang-tidy is not wrapped: it gets the wrapper's search path as
--extra-arg (clangenv.py).

Writes report.txt (grouped by TU), unique.txt (deduplicated diagnostics:
header findings repeat per TU), count.txt, by-check.txt and coverage.txt.
"""

import json
import os
import re
import shlex
import subprocess
import sys
from collections import Counter
from concurrent.futures import ThreadPoolExecutor

import clangenv

FINDING = re.compile(r"^(/[^:]+|[^:\s]+):\d+:\d+: (warning|error): .*$")
CHECK = re.compile(r"\[([A-Za-z0-9_.,=+-]+)\]$")
TIMEOUT = int(os.environ.get("TU_TIMEOUT", "900"))
# ClickHouse compiles with -fdiagnostics-color=always; strip any colour that
# survives -fno-color-diagnostics so FINDING matches.
ANSI = re.compile(r"\x1b\[[0-9;]*m")


def strip_output(args):
    """Drop -c, -o X, dependency-file flags from a compile command."""
    out = []
    skip = False
    for a in args:
        if skip:
            skip = False
            continue
        if a in ("-o", "-MF", "-MT", "-MQ"):
            skip = True
            continue
        if a in ("-c", "-MD", "-MMD", "-Winvalid-pch") or a.startswith("-Werror"):
            continue
        out.append(a)
    return out


def main():
    mode, db_dir, output_dir, scope_file = sys.argv[1:5]
    tool_args = sys.argv[5:]

    with open(scope_file) as fh:
        scope = json.load(fh)
    include = [re.compile(p) for p in scope["include"]]
    exclude = [re.compile(p) for p in scope["exclude"]]

    with open(os.path.join(db_dir, "compile_commands.json")) as fh:
        db = json.load(fh)
    db_dir = os.path.realpath(db_dir)
    tree = os.path.join(db_dir, "tree") + "/"

    def rel(path):
        return path[len(tree):] if path.startswith(tree) else path

    units = []
    seen = set()
    for e in db:
        r = rel(e["file"])
        if r in seen or not r.endswith((".cpp", ".cc", ".c")):
            continue
        if any(p.match(r) for p in include) and not any(p.match(r) for p in exclude):
            seen.add(r)
            units.append(e)
    units.sort(key=lambda e: e["file"])

    extra_tidy = []
    if mode == "clang-tidy" and units:
        first = units[0]
        args = first["arguments"] if "arguments" in first else shlex.split(first["command"])
        extra_tidy = [f"--extra-arg={a}" for a in clangenv.wrapper_args(args, first["directory"])]

    def command(e):
        args = e["arguments"] if "arguments" in e else shlex.split(e["command"])
        if mode == "clang-tidy":
            return ["clang-tidy", "-p", db_dir, "--quiet"] + tool_args \
                + extra_tidy + [e["file"]]
        base = strip_output(args)
        if mode == "analyzer":
            return base + ["-fno-color-diagnostics", "--analyze", "-o", "/dev/null"] + tool_args
        if mode == "escape":
            return base + ["-fno-color-diagnostics", "-fsyntax-only"] + tool_args
        sys.exit(f"unknown mode {mode}")

    def run(e):
        try:
            p = subprocess.run(command(e), cwd=e["directory"], capture_output=True,
                               text=True, timeout=TIMEOUT)
        except subprocess.TimeoutExpired:
            return rel(e["file"]), "timeout", ""
        text = ANSI.sub("", p.stdout + p.stderr)
        hits = [ln for ln in text.splitlines() if FINDING.match(ln)]
        errors = [ln for ln in hits if ": error: " in ln]
        if p.returncode == 0:
            status = "ok"
        elif errors and mode != "clang-tidy":
            status = "compile error"
        elif mode == "clang-tidy" and any("clang-diagnostic-error" in h for h in errors):
            status = "compile error"
        else:
            status = "ok" if hits else f"exit {p.returncode}"
        return rel(e["file"]), status, text

    jobs = int(os.environ.get("NIX_BUILD_CORES") or 0) or os.cpu_count() or 4
    unique = set()
    failed = []
    with open(os.path.join(output_dir, "report.txt"), "w") as report, \
            ThreadPoolExecutor(max_workers=jobs) as pool:
        for path, status, text in pool.map(run, units):
            if status != "ok":
                failed.append(f"{path}: {status}")
            hits = [rel(ln) for ln in text.splitlines()
                    if FINDING.match(ln) and ": error: " not in ln]
            # Diagnostics inside contrib/ are not ClickHouse findings.
            hits = [h for h in hits if not h.startswith(("contrib/", "/nix/store/"))
                    and "/contrib/" not in h.split(":")[0]]
            if hits or status != "ok":
                report.write(f"== {path} ({status}) ==\n{text}\n")
            unique.update(hits)

    with open(os.path.join(output_dir, "unique.txt"), "w") as fh:
        fh.writelines(h + "\n" for h in sorted(unique))
    with open(os.path.join(output_dir, "count.txt"), "w") as fh:
        fh.write(f"{len(unique)}\n")
    checks = Counter()
    for h in unique:
        m = CHECK.search(h)
        checks[m.group(1) if m else "(none)"] += 1
    with open(os.path.join(output_dir, "by-check.txt"), "w") as fh:
        fh.writelines(f"{n:7d} {c}\n" for c, n in checks.most_common())
    with open(os.path.join(output_dir, "coverage.txt"), "w") as fh:
        fh.write(f"units={len(units)} failed={len(failed)} findings={len(unique)}\n")
        fh.writelines(f + "\n" for f in failed)

    print(f"{mode}: {len(unique)} unique findings, {len(units)} TUs, "
          f"{len(failed)} failed")
    # Findings never fail the build, but a tool that analysed nothing is
    # misconfigured: "0 findings" would be a lie.
    if units and len(failed) == len(units):
        sys.exit(f"{mode}: every TU failed, see report.txt")


if __name__ == "__main__":
    main()
