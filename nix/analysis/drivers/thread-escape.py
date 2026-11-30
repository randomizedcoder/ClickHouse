"""Thread-job escape analysis on the clang AST (libclang).

usage: thread-escape.py COMPILE_DB_DIR OUTPUT_DIR LIBCLANG_SO SCOPE_JSON

ClickHouse's rule for work on another thread: a job must not use by
reference anything that can be destroyed before the job is joined,
including when a later scheduling throws. Locals are destroyed in reverse
order of declaration, so the pattern

    ThreadPool pool(...);               // joined in its destructor
    std::vector<Result> results;        // declared after: destroyed first
    pool.scheduleOrThrowOnError([&] { results.push_back(...); });

lets the job write to a destroyed vector when the scope unwinds early (an
exception from a later schedule, a return). This checker finds, per
function, every local pool / runner / thread object, every lambda handed to
it, and every local the lambda captures by reference that is declared after
the pool. Locals of reference type are skipped: capturing a reference by
reference refers to the object it is bound to.

Only TUs whose text mentions a scheduling API are parsed. Writes
report.txt, unique.txt, count.txt, by-check.txt and coverage.txt.
"""

import json
import os
import re
import shlex
import sys
from concurrent.futures import ProcessPoolExecutor

import clangenv

POOL_TYPE = re.compile(
    r"\b(ThreadPool|ThreadPoolImpl|ThreadPoolCallbackRunnerLocal|"
    r"ThreadFromGlobalPool\w*|FreeThreadPool|std::thread|std::jthread)\b")
SCHEDULE = {"scheduleOrThrowOnError", "scheduleOrThrow", "trySchedule",
            "enqueueAndKeepTrack", "operator()"}
PREFILTER = re.compile(
    r"scheduleOrThrowOnError|scheduleOrThrow|trySchedule|enqueueAndKeepTrack|"
    r"ThreadPoolCallbackRunnerLocal|ThreadFromGlobalPool|std::thread|std::jthread")
TIMEOUT = 900

cindex = None


def init(libclang):
    global cindex
    import clang.cindex as ci
    if not ci.Config.loaded:
        ci.Config.set_library_file(libclang)
    cindex = ci


def compile_args(e, extra):
    args = e["arguments"] if "arguments" in e else shlex.split(e["command"])
    out, skip = [], False
    for a in args[1:]:
        if skip:
            skip = False
            continue
        if a in ("-o", "-MF", "-MT", "-MQ"):
            skip = True
            continue
        if a in ("-c", "-MD", "-MMD") or a == e["file"] or a.startswith("-W"):
            continue
        out.append(a)
    return out + extra + ["-Wno-everything"]


def capture_info(lam, tu):
    """(default_by_ref, explicit_by_ref_names, explicit_by_value_names)."""
    toks = [t.spelling for t in tu.get_tokens(extent=lam.extent)]
    if not toks or toks[0] != "[":
        return False, set(), set()
    depth, intro = 0, []
    for t in toks:
        if t == "[":
            depth += 1
            if depth == 1:
                continue
        elif t == "]":
            depth -= 1
            if depth == 0:
                break
        intro.append(t)
    items, cur = [], []
    for t in intro:
        if t == "," and cur:
            items.append(cur)
            cur = []
        else:
            cur.append(t)
    if cur:
        items.append(cur)
    default_ref, by_ref, by_val = False, set(), set()
    for it in items:
        if it == ["&"]:
            default_ref = True
        elif it[0] == "&" and len(it) >= 2:
            by_ref.add(it[1])
        elif it[0] not in ("=", "this", "*") and len(it) >= 1:
            by_val.add(it[0])
    return default_ref, by_ref, by_val


def walk(c):
    yield c
    for ch in c.get_children():
        yield from walk(ch)


def offset(c):
    return c.extent.start.offset


def within(c, outer):
    return (c.extent.start.file and outer.extent.start.file
            and c.extent.start.file.name == outer.extent.start.file.name
            and outer.extent.start.offset <= c.extent.start.offset <= outer.extent.end.offset)


def referenced_var(c):
    """The local VarDecl an expression names, looking through casts."""
    K = cindex.CursorKind
    for n in walk(c):
        if n.kind == K.DECL_REF_EXPR and n.referenced is not None \
                and n.referenced.kind == K.VAR_DECL:
            return n.referenced
        if n.kind == K.LAMBDA_EXPR:
            return None
    return None


def analyse_function(fn, tu, main_file, findings):
    K = cindex.CursorKind
    locals_ = {}
    pools = {}
    for n in walk(fn):
        if n.kind == K.VAR_DECL and n.location.file \
                and n.location.file.name == main_file \
                and n.storage_class != cindex.StorageClass.STATIC:
            locals_[n.hash] = n
            if POOL_TYPE.search(n.type.get_canonical().spelling) \
                    or POOL_TYPE.search(n.type.spelling):
                pools[n.hash] = n

    if not pools:
        return

    def lambdas_scheduled():
        for n in walk(fn):
            # pool.schedule(lambda) / runner(lambda)
            if n.kind == K.CALL_EXPR and n.spelling in SCHEDULE:
                children = list(n.get_children())
                if not children:
                    continue
                target = referenced_var(children[0])
                if target is None or target.hash not in pools:
                    continue
                for arg in children[1:]:
                    for m in walk(arg):
                        if m.kind == K.LAMBDA_EXPR:
                            yield pools[target.hash], m, n
                            break
            # ThreadFromGlobalPool t(lambda) / std::thread t(lambda)
            if n.kind == K.VAR_DECL and n.hash in pools:
                for m in walk(n):
                    if m.kind == K.LAMBDA_EXPR:
                        yield n, m, n
                        break

    for pool, lam, site in lambdas_scheduled():
        default_ref, by_ref, by_val = capture_info(lam, tu)
        if not default_ref and not by_ref:
            continue
        reported = set()
        # Only the body runs on the other thread: init-captures
        # (`[x = v[i++]]`) are evaluated when the lambda is created.
        body = [c for c in lam.get_children() if c.kind == K.COMPOUND_STMT]
        if not body:
            continue
        for n in walk(body[-1]):
            if n.kind != K.DECL_REF_EXPR or n.referenced is None:
                continue
            v = n.referenced
            if v.kind != K.VAR_DECL or v.hash not in locals_ or within(v, lam):
                continue
            name = v.spelling
            captured_by_ref = name in by_ref or (default_ref and name not in by_val)
            if not captured_by_ref or v.hash == pool.hash or name in reported:
                continue
            # A reference captured by reference names its referent, whose
            # lifetime is what matters, not the reference variable's
            # (`auto & x = outer[i];`, `for (const auto & p : parts)`).
            # References bound to temporaries are missed by this rule.
            if v.type.kind in (cindex.TypeKind.LVALUEREFERENCE, cindex.TypeKind.RVALUEREFERENCE):
                continue
            if offset(v) > offset(pool):
                reported.add(name)
                loc = site.location
                findings.add(
                    f"{loc.file.name}:{loc.line}:{loc.column}: warning: job on "
                    f"'{pool.spelling}' (declared at line {pool.location.line}) "
                    f"captures '{name}' by reference, declared after it at line "
                    f"{v.location.line}: destroyed first if the scope unwinds "
                    f"[thread-escape-declared-after-pool]")


def analyse(args):
    entry, libclang, extra = args
    init(libclang)
    K = cindex.CursorKind
    index = cindex.Index.create()
    try:
        tu = index.parse(entry["file"], args=compile_args(entry, extra),
                         options=0)
    except cindex.TranslationUnitLoadError as ex:
        return entry["file"], f"parse failed: {ex}", []
    errors = [d for d in tu.diagnostics if d.severity >= cindex.Diagnostic.Error]
    findings = set()
    main_file = entry["file"]
    for c in walk(tu.cursor):
        if c.kind in (K.FUNCTION_DECL, K.CXX_METHOD, K.CONSTRUCTOR, K.DESTRUCTOR,
                      K.FUNCTION_TEMPLATE) and c.is_definition() \
                and c.location.file and c.location.file.name == main_file:
            analyse_function(c, tu, main_file, findings)
    status = "ok" if not errors else f"{len(errors)} compile errors"
    return entry["file"], status, sorted(findings)


def main():
    db_dir, output_dir, libclang, scope_file = sys.argv[1:5]
    with open(scope_file) as fh:
        scope = json.load(fh)
    include = [re.compile(p) for p in scope["include"]]
    exclude = [re.compile(p) for p in scope["exclude"]]

    with open(os.path.join(db_dir, "compile_commands.json")) as fh:
        db = json.load(fh)
    db_dir = os.path.realpath(db_dir)
    tree = os.path.join(db_dir, "tree") + "/"

    def rel(p):
        return p[len(tree):] if p.startswith(tree) else p

    units, seen = [], set()
    for e in db:
        r = rel(e["file"])
        if r in seen or not r.endswith(".cpp"):
            continue
        if not any(p.match(r) for p in include) or any(p.match(r) for p in exclude):
            continue
        seen.add(r)
        try:
            with open(e["file"], errors="replace") as fh:
                if not PREFILTER.search(fh.read()):
                    continue
        except OSError:
            continue
        units.append(e)
    units.sort(key=lambda e: e["file"])

    extra = []
    if units:
        first = units[0]
        args = first["arguments"] if "arguments" in first else shlex.split(first["command"])
        extra = clangenv.wrapper_args(args, first["directory"])

    jobs = int(os.environ.get("NIX_BUILD_CORES") or 0) or os.cpu_count() or 4
    unique, failed = set(), []
    with open(os.path.join(output_dir, "report.txt"), "w") as report, \
            ProcessPoolExecutor(max_workers=jobs) as pool:
        for path, status, found in pool.map(analyse, [(u, libclang, extra) for u in units]):
            if status != "ok":
                failed.append(f"{rel(path)}: {status}")
            found = [rel(f) for f in found]
            if found:
                report.write(f"== {rel(path)} ({status}) ==\n" + "\n".join(found) + "\n\n")
            unique.update(found)

    with open(os.path.join(output_dir, "unique.txt"), "w") as fh:
        fh.writelines(f + "\n" for f in sorted(unique))
    with open(os.path.join(output_dir, "count.txt"), "w") as fh:
        fh.write(f"{len(unique)}\n")
    with open(os.path.join(output_dir, "coverage.txt"), "w") as fh:
        fh.write(f"units={len(units)} failed={len(failed)} findings={len(unique)}\n")
        fh.writelines(f + "\n" for f in failed)
    print(f"thread-escape: {len(unique)} findings, {len(units)} TUs parsed, "
          f"{len(failed)} with compile errors")


if __name__ == "__main__":
    main()
