"""Run borrIR (github:fzakaria/borrir) over the C and C++ TUs of the compile DB.

usage: borrir-check.py COMPILE_DB_DIR OUTPUT_DIR SCOPE_JSON BORRIR_BIN

borrIR is an ownership and borrow checker for textual LLVM IR; it looks at one
function at a time. Per TU:

  1. The entry's own clang command, with -S -emit-llvm at -O0. No optimisation
     and no inlining (except `always_inline`), so a finding stays in its
     function. Line tables only (-gline-tables-only).
  2. opt: sroa and mem2reg remove most stack slots; inferattrs and
     function-attrs add `readonly` and `nocapture` to the calls that have it.
  3. borrir check --escape-on-call --assume-external-reads
     (a pointer passed to a call that may keep it is handed off, not leaked;
     a function that is only declared reads its pointer arguments).

Each finding is mapped to C++ through the `!dbg` of its IR line. A leak is
placed at the allocation, everything else at the statement borrIR points at.
Findings outside src/, base/ and programs/ (libc++, contrib) are dropped.

The codes are split in two:

  ownership  E0001 E0002 E0005 E0007 E0008: use after move or free, stack
             escape, leak, pointer freed on one branch only. These are bugs in
             C++ too, so they are the findings: unique.txt, count.txt.
  aliasing   E0003 E0004 E0006 W0001: Rust rules (one mutable borrow at a
             time) that C++ does not have. aliasing.txt, not counted.

Writes unique.txt, aliasing.txt, report.txt (the ownership findings with their
IR notes), count.txt, by-check.txt and coverage.txt (the TUs not checked).
"""

import importlib
import json
import os
import re
import shlex
import subprocess
import sys
import tempfile
import threading
from collections import Counter
from concurrent.futures import ThreadPoolExecutor

# ../drivers/tu-driver.py, on PYTHONPATH (tools/borrir.nix).
strip_output = importlib.import_module("tu-driver").strip_output

OWNERSHIP = ("E0001", "E0002", "E0005", "E0007", "E0008")
FIRST_PARTY = ("src/", "base/", "programs/")
PASSES = "-passes=inferattrs,function(sroa,mem2reg),cgscc(function-attrs)"
TIMEOUT = int(os.environ.get("TU_TIMEOUT", "900"))
# borrIR needs more than 20 GB for some TUs. Without a limit, a few of those at
# once take all the memory of the machine. A TU over the limit is not checked,
# and coverage.txt lists it.
BORRIR_MEMORY = int(os.environ.get("BORRIR_MEMORY", 4 << 30))
BORRIR_SLOTS = threading.BoundedSemaphore(int(os.environ.get("BORRIR_JOBS", "4")))

DBG = re.compile(r"!dbg !(\d+)")
NODE = re.compile(r"^!(\d+) = (?:distinct )?!(\w+)\((.*)\)$")
REF = re.compile(r"\b(scope|file|inlinedAt): !(\d+)")
NUMBER = re.compile(r"\b(line|column): (\d+)")
FILENAME = re.compile(r'\bfilename: "([^"]*)", directory: "([^"]*)"')


class DebugInfo:
    """Maps a line of an .ll file to the C++ source line it came from."""

    def __init__(self, ll, tree):
        self.lines = ll.splitlines()
        self.tree = tree
        self.nodes = {}
        for line in self.lines:
            m = NODE.match(line)
            if not m:
                continue
            kind, body = m.group(2), m.group(3)
            node = {k: int(v) for k, v in REF.findall(body) + NUMBER.findall(body)}
            node["kind"] = kind
            name = FILENAME.search(body)
            if name:
                # The path of a file is relative to `directory`, which is empty
                # when the build maps its prefix away.
                node["filename"] = os.path.join(name.group(2), name.group(1))
            self.nodes[int(m.group(1))] = node

    def path(self, node):
        while "filename" not in node:
            ref = node.get("file", node.get("scope"))
            if ref is None or ref not in self.nodes:
                return ""
            node = self.nodes[ref]
        path = os.path.normpath(node["filename"])
        return path[len(self.tree):] if path.startswith(self.tree) else path

    def dbg(self, line):
        """The !dbg node of the statement at `line` (1-based). An `invoke` or
        a `switch` goes on over the next lines, the !dbg is on the last one."""
        for i, text in enumerate(self.lines[line - 1:]):
            # Continuation lines are indented more than a statement.
            if i and not text.startswith(("     ", "  ]")):
                return None
            m = DBG.search(text)
            if m:
                return self.nodes.get(int(m.group(1)))
        return None

    def subprogram(self, line):
        for text in reversed(self.lines[:line]):
            if text.startswith("define "):
                m = DBG.search(text)
                return self.nodes.get(int(m.group(1))) if m else None
        return None

    def locate(self, line):
        """(path, line, column). The innermost inlined frame in first-party
        code, else the innermost frame."""
        node = self.dbg(line) or self.subprogram(line)
        first = None
        while node:
            where = self.path(node), node.get("line", 0), node.get("column", 0)
            first = first or where
            if where[0].startswith(FIRST_PARTY):
                return where
            node = self.nodes.get(node.get("inlinedAt"))
        return first or ("", 0, 0)


def load_units(db_dir, scope_file):
    with open(scope_file) as fh:
        scope = json.load(fh)
    include = [re.compile(p) for p in scope["include"]]
    exclude = [re.compile(p) for p in scope["exclude"]]
    with open(os.path.join(db_dir, "compile_commands.json")) as fh:
        db = json.load(fh)
    tree = os.path.join(os.path.realpath(db_dir), "tree") + "/"
    units = {}
    for e in db:
        r = e["file"].removeprefix(tree)
        if r.endswith((".cpp", ".cc", ".c")) and any(p.match(r) for p in include) \
                and not any(p.match(r) for p in exclude):
            units.setdefault(r, e)
    return tree, sorted(units.items())


def check_unit(path, entry, tree, borrir):
    """(status, findings) of one TU; a finding is a dict."""
    args = entry["arguments"] if "arguments" in entry else shlex.split(entry["command"])
    # The last -O and -g win, so these override the build's own.
    clang = strip_output(args) + [
        "-w", "-fno-color-diagnostics", "-O0", "-Xclang", "-disable-O0-optnone",
        "-g0", "-gline-tables-only", "-S", "-emit-llvm"]
    with tempfile.TemporaryDirectory() as tmp:
        raw, ll = os.path.join(tmp, "raw.ll"), os.path.join(tmp, "unit.ll")
        for step, cmd in [
                ("compile error", clang + ["-o", raw]),
                ("opt error", ["opt", PASSES, "-S", raw, "-o", ll])]:
            p = subprocess.run(cmd, cwd=entry["directory"], capture_output=True,
                               text=True, timeout=TIMEOUT)
            if p.returncode:
                first = next((x for x in p.stderr.splitlines() if "error:" in x), "")
                return f"{step}: {first}", []
        with BORRIR_SLOTS:
            p = subprocess.run(["prlimit", f"--as={BORRIR_MEMORY}", "--core=0", borrir,
                                "check", "--format", "json", "--escape-on-call",
                                "--assume-external-reads", ll],
                               capture_output=True, text=True, timeout=TIMEOUT)
        # 0: no findings. 1: findings, or an error without output. Anything
        # else died, for example at the memory limit.
        if p.returncode not in (0, 1) or not p.stdout:
            return f"borrir error: exit {p.returncode}: {(p.stderr.strip().splitlines() or [""])[0][:300]}", []
        result = json.loads(p.stdout)
        with open(ll) as fh:
            info = DebugInfo(fh.read(), tree)

    diagnostics = result["diagnostics"]
    for d in diagnostics:
        if d["code"] == "E0000":
            text = info.lines[d["span"]["line"] - 1].strip()
            return f"parse error: {d['message']}: {text[:200]}", []

    findings = []
    for d in diagnostics:
        labels = [(x["span"]["line"], x["message"]) for x in d["secondary"]]
        at = d["span"]["line"]
        # A leak is reported at the `ret`; the allocation is the useful place.
        place = min([n for n, _ in labels], default=at) if d["code"] == "E0007" else at
        where = info.locate(place)
        if not where[0].startswith(FIRST_PARTY):
            continue
        notes = []
        for n, message in sorted(labels + [(at, d["primary_label"])]):
            src = "{}:{}:{}".format(*info.locate(n))
            notes.append(f"    {src}: {message}\n        {info.lines[n - 1].strip()[:300]}")
        findings.append({"unit": path, "code": d["code"], "where": where,
                         "message": d["message"], "function": d["function"].lstrip("@"),
                         "notes": notes})
    return "ok", findings


def demangle(names):
    names = sorted(names)
    p = subprocess.run(["llvm-cxxfilt"], input="\n".join(names), capture_output=True,
                       text=True, check=True)
    return dict(zip(names, p.stdout.splitlines()))


def main():
    db_dir, output_dir, scope_file, borrir = sys.argv[1:5]
    tree, units = load_units(db_dir, scope_file)
    if not units:
        sys.exit("borrir: no TU in scope")

    def run(unit):
        try:
            return unit[0], *check_unit(*unit, tree, borrir)
        except subprocess.TimeoutExpired as e:
            return unit[0], f"timeout: {os.path.basename(e.cmd[0])}", []

    jobs = int(os.environ.get("NIX_BUILD_CORES") or 0) or os.cpu_count() or 4
    failed, found = [], {}
    with ThreadPoolExecutor(max_workers=jobs) as pool:
        for path, status, findings in pool.map(run, units):
            if status != "ok":
                failed.append(f"{path}: {status}")
            # One line per place and code: headers repeat per TU, templates
            # per instantiation.
            for f in findings:
                found.setdefault((f["where"], f["code"]), f)

    names = demangle({f["function"] for f in found.values()})
    lines = {"unique.txt": [], "aliasing.txt": []}
    with open(os.path.join(output_dir, "report.txt"), "w") as report:
        for (where, code), f in sorted(found.items()):
            line = "{}:{}:{}: warning: {} (in {}) [borrir-{}]\n".format(
                *where, f["message"], names[f["function"]], code)
            if code in OWNERSHIP:
                lines["unique.txt"].append(line)
                report.write(line + f"    TU: {f['unit']}\n" + "\n".join(f["notes"]) + "\n\n")
            else:
                lines["aliasing.txt"].append(line)
    for name, content in lines.items():
        with open(os.path.join(output_dir, name), "w") as fh:
            fh.writelines(content)

    count = len(lines["unique.txt"])
    with open(os.path.join(output_dir, "count.txt"), "w") as fh:
        fh.write(f"{count}\n")
    with open(os.path.join(output_dir, "by-check.txt"), "w") as fh:
        for code, n in Counter(code for _, code in found).most_common():
            kind = "ownership" if code in OWNERSHIP else "aliasing"
            fh.write(f"{n:7d} borrir-{code} ({kind})\n")
    summary = f"units={len(units)} failed={len(failed)} findings={count}"
    with open(os.path.join(output_dir, "coverage.txt"), "w") as fh:
        fh.writelines(x + "\n" for x in [summary] + failed)
    print(f"borrir: {summary}")
    # "0 findings" from a run that checked nothing would be a lie.
    if len(failed) == len(units):
        sys.exit("borrir: every TU failed, see coverage.txt:\n" + "\n".join(failed[:5]))


if __name__ == "__main__":
    main()
