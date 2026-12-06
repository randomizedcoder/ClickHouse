# nix/

Static analysis, escape analysis and fuzzing for ClickHouse. `flake.nix` at
the repository root is a thin wrapper; its header lists the targets to run.

```
nix/
  default.nix          per-system aggregator (packages, apps, checks, devShells)
  source.nix           filesets: what the build and the scanners see
  clickhouse.nix       mkClickHouse + the release / asan variants
  devshell.nix
  contrib/
    default.nix        the 158 git submodules, fetched by commit
    submodules.json    the lock: path, url, commit for each submodule
    update-lock.sh     regenerates the lock (nix run .#update-contrib-lock)
  analysis/
    default.nix        analysis-<tool> targets and tiers
    lib.nix            report helpers
    scope.nix          the TUs the compile-DB tools analyse
    compile-db.nix     compile_commands.json + generated sources
    composites.nix     quick / standard / deep
    tools/             one file per tool (compile-db-tools.nix holds three)
    drivers/           python: per-TU driver, thread-escape checker,
                       smoke client, cc-wrapper search path helper
    borrir/            borrIR driver, self-test and its C++ fixtures
    configs/           clang-tidy.yaml
    rules/             semgrep-clickhouse.yaml, semgrep-escape.yaml
  fuzz/
    default.nix        fuzz, fuzz-seeds, fuzz-run
    harness/           extra libFuzzer harnesses (copied to src/IO/fuzzers/)
    seeds.nix          seed corpora as printf strings
```

## Submodules

The flake builds from a plain clone: no `git submodule update`, and the
multi-GB `contrib/` never goes through the flake's `self`. Each submodule is
a shallow `builtins.fetchGit` of the commit in `contrib/submodules.json`
(no hash needed, cached in `~/.cache/nix`; the first evaluation fetches
all of them, about 10 minutes). After a submodule bump:

```
nix run .#update-contrib-lock
```

The build unpacks the narrow source set and symlinks each `contrib/<name>`
into the store.

## Toolchain

nixpkgs' clang 22 with `-DDISABLE_HERMETIC_BUILD=ON` (no bundled sysroot), as
in nixpkgs' own `clickhouse` package. Rust is off (`-DENABLE_RUST=OFF`): the
crates need a vendored cargo tree and add nothing to C++ analysis. Two
patches are applied to the unpacked copy only: the `liburing` `open_how`
probe looks at the kernel headers instead of `${CMAKE_SYSROOT}/usr/include`,
and the license list follows the `contrib/` symlinks.

## Reports

Every `analysis-<tool>` output has `report.txt` and `count.txt`; most also
have a ranked breakdown (`by-check.txt`, `by-rule.txt`) and the compile-DB
tools a deduplicated `unique.txt` and a `coverage.txt` listing TUs that did
not compile. Composites link each tool under `result/<tool>` and print
`summary.txt`. Findings never fail a build.

| tool             | tier     | what                                                        |
|------------------|----------|-------------------------------------------------------------|
| `flawfinder`     | quick    | CWE-tagged risky calls, level >= 2                          |
| `semgrep`        | quick    | `rules/semgrep-clickhouse.yaml`: sizes read from untrusted bytes driving allocations or `memcpy`, unaligned `reinterpret_cast` loads, `strlen` on views, swallowed `catch (...)`, overflowing allocation sizes, sleeps |
| `escape-semgrep` | quick    | `rules/semgrep-escape.yaml`: `[&]` lambdas in detached threads, `std::async`, `BackgroundSchedulePool` tasks, stored callbacks; views/pointers to locals returned |
| `shellcheck`     | quick    | tracked `.sh` outside `contrib/` and `tests/queries/`       |
| `clang-tidy`     | standard | bug-finding families that the repo's `.clang-tidy` disables (`configs/clang-tidy.yaml`) |
| `cppcheck`       | standard | value-flow checks                                           |
| `escape-clang`   | standard | clang `-Wdangling*`, `-Wreturn-stack-address`, experimental lifetime safety; plus `drivers/thread-escape.py` |
| `clang-analyzer` | deep     | Clang Static Analyzer incl. `cplusplus`, `optin.cplusplus`, `security.ArrayBound`, iterator checkers |
| `sanitizers`     | deep     | ASan + UBSan server, SQL/format/protocol smoke traffic      |
| `fuzz-run`       | deep     | libFuzzer, 60 s per harness                                 |

The compile-DB tools (`clang-tidy`, `cppcheck`, `escape-clang`,
`clang-analyzer`) run over the TUs in `analysis/scope.nix`: the code that
parses untrusted bytes (`IO`, `Compression`, `Parsers`, `Formats`,
`Processors/Formats`, `Server`, `Client`, `Core`, `Common`, serializations,
`Columns`, `base`). Widen it there; the whole tree is roughly a day of
clang-tidy.

## Escape analysis

C++ has no escape analysis pass in the Go sense, so "escape" here means a
pointer, reference or view that outlives the object it refers to by
escaping its scope. Three layers, from cheap to precise:

1. `escape-semgrep`: syntactic patterns (detached `[&]` threads,
   `std::async`, scheduled tasks, stored callbacks, `return s.data()`).
2. `escape-clang`, lifetime part: clang's dangling diagnostics and the
   experimental intra-procedural lifetime-safety analysis
   (`-Xclang -fexperimental-lifetime-safety`), which follows a view through
   local assignments to a `return` (`std::string s; std::string_view v = s;
   return v;`), something `-Wdangling` alone misses.
3. `escape-clang`, thread part: `drivers/thread-escape.py` walks the clang
   AST (libclang) of every TU that mentions a scheduling API. For each local
   `ThreadPool`, `ThreadPoolCallbackRunnerLocal`, `ThreadFromGlobalPool` or
   `std::thread`, it finds the lambdas handed to it and reports every local
   they capture by reference that is declared after the pool. Locals are
   destroyed in reverse order of declaration, so such a local dies before
   the pool joins the job whenever the scope unwinds early (an exception from
   a later schedule, a `return`). Init-captures (`[x = v[i++]]`) and locals of
   reference type are not reported: the former run before scheduling, the
   latter name an object whose lifetime is elsewhere. This is the rule in `.claude/CLAUDE.md`.
   Semgrep cannot express it: its C++ parser does not match
   `ThreadPool pool(...);` declarations.

## NOLINT audit

`nix build .#analysis-nolint` finds what `NOLINT` markers hide. A bare
`// NOLINT` turns off every clang-tidy check on its line, including checks
added later. The size-suffix overflow in `readTextWithSizeSuffix` hid behind
one for years.

- clang-tidy has no option to ignore `NOLINT`, so `analysis-compile-db-nolint`
  copies the compile DB tree and removes every marker. Only the marker text
  goes, so line numbers stay the same.
- `tools/nolint-audit` is a small std-only Rust tool. `ripgrep` finds the files.
  It indexes the lines each marker covers (`NOLINT`, `NOLINTNEXTLINE`,
  `NOLINTBEGIN`/`NOLINTEND`), strips the markers, and classifies findings. Its
  table-driven tests run when it builds.
- The targets:

| target | what it runs |
|---|---|
| `analysis-clang-tidy-nolint` | `configs/clang-tidy.yaml` (bug-finding checks) on the stripped tree |
| `analysis-clang-tidy-repo-nolint` | the repo's `.clang-tidy` on the stripped tree |
| `analysis-analyzer-on-nolint` | classifies the `clang-analyzer` report; the analyser ignores `NOLINT` anyway |

Each target writes `hidden/`:

- `hidden.txt`: findings on lines a marker covered. `bare` means a bare
  marker hid it; `named-match` means the marker names that check (hidden on
  purpose). Start with `bare`.
- `by-check.txt`: hidden findings per check.
- `bare-nolint-suggest.txt`: for each bare marker, the checks it really
  hides, as `NOLINT(check,...)`. `none-found` means its file had findings,
  but none under this marker, so it is probably stale. `not-analysed` means
  its file had no findings, so we cannot tell.

`analysis-nolint` is not part of `analysis-deep`: it adds two clang-tidy runs.

## borrIR

[borrIR](https://github.com/fzakaria/borrir) checks pointer ownership on LLVM
IR, one function at a time. It is the flake input `borrir`, pinned by commit.

| target | what it runs |
|---|---|
| `analysis-borrir` | the TUs in `analysis/scope.nix` |
| `analysis-borrir-full` | every ClickHouse TU (`analysis/scope-full.nix`) |
| `analysis-borrir-selftest` | `borrir/fixtures/expected.json`, a table of C and C++ cases; fails on a mismatch |

`borrir/borrir-check.py` compiles each C or C++ TU to IR with its own command
from the compile DB, and maps each finding back to the C++ line. Findings in
libc++ and `contrib/` are dropped. Output:

- `unique.txt`, `count.txt`: the ownership findings. `E0001` use after move,
  `E0002` use after free, `E0005` pointer to a local escapes, `E0007` leak,
  `E0008` pointer freed on one branch only.
- `report.txt`: the same, with the IR lines that explain each one.
- `aliasing.txt`: `E0003`, `E0004`, `E0006`, `W0001`. These are Rust rules (one
  mutable borrow at a time). C++ allows this, so they are not counted.

Limits:

- It knows `new`/`delete` and `malloc`/`free`, not ClickHouse's `Allocator` or
  `Arena`, and it does not look into called functions.
- A pointer handed to a call that may keep it is no longer tracked. So most
  RAII code gives no finding, right or wrong.
- borrIR gets 4 GiB per TU (`BORRIR_MEMORY` in the driver), because some TUs
  need more than 20 GB. `coverage.txt` lists the TUs over the limit.
- A leak on the exception path (`resume`) is not reported.

The first run over the default scope (2026-12-06, borrIR `83aa4a7`) checked 1798
of 1801 TUs in 13 minutes. `Settings.cpp`, `QueryFuzzer.cpp` and
`FormatFactory.cpp` need more than 4 GiB. It gave 34 findings, all false
positives, of these kinds:

- `new T(...)` in an expression with temporaries: the compiler's own `delete`,
  for when the constructor throws, makes the pointer "maybe freed".
- `closedir` in a `SCOPE_EXIT`: borrIR does not look into the lambda.
- An allocation function that returns its result after a null check, also after
  `new (std::nothrow)`.
- A pointer to a local that is stored and reset before the return (PCRE,
  `ParserExpression`).
- `delete p; p = nullptr;` followed by `delete p` (Poco), and `closedir` in a
  loop that returns (musl `glob`).

That is why it is not part of a tier.

To update: change the commit in `flake.nix`, run `nix flake lock`, then
`nix build .#analysis-borrir-selftest`.

## Fuzz harnesses

ClickHouse's own libFuzzer harnesses (the binaries the CI fuzzer job runs),
built with `-DENABLE_FUZZING=1 -DSANITIZE=address`, plus one new harness:

| harness                                          | code under test                                         |
|--------------------------------------------------|---------------------------------------------------------|
| `lexer`, `select_parser`, `create_parser`        | SQL lexer and parsers; seeded from `tests/queries/0_stateless/00*.sql` |
| `compressed_buffer`, `lz4/gorilla/t64_decompress`| compression codecs                                      |
| `data_type_deserialization`, `aggregate_function_state_deserialization`, `native_reader` | binary deserialisation |
| `format_fuzzer`                                  | input formats                                           |
| `read_helpers` (new, `harness/`)                 | `ReadHelpers`/`WriteHelpers`: escaped, quoted, CSV round-trips; Int64/UInt64/Float64/UUID/IPv4/IPv6 text fixed points; date/time and JSON string parsing |

`read_helpers_fuzzer` checks invariants besides ASan/UBSan: escaping
round-trips (`readXString(writeXString(s)) == s`, all input consumed) and
value parsing is a fixed point (`parse(writeText(parse(x))) == parse(x)`,
floats bit-exact).

```
nix run .#fuzz -- 3600
FUZZ_ONLY="lexer read_helpers" FUZZ_JOBS=2 nix run .#fuzz -- 600
```

Reproduce a crash: `nix build .#fuzz && ./result/bin/<harness> <crash-file>`.

## Adding a harness

1. `fuzz/harness/<name>_fuzzer.cpp` with `LLVMFuzzerTestOneInput`, and a
   line in `fuzz/harness/CMakeLists.txt`.
2. Add `<name>_fuzzer` and its dictionary to `harnesses` in
   `fuzz/default.nix`, and seeds to `seeds.nix`.
3. `nix build .#fuzz-seeds`.

## Cost

| target                                   | wall time (24 cores)       |
|------------------------------------------|----------------------------|
| `analysis-quick`                         | minutes                    |
| `analysis-compile-db`                    | ~10 min (configure + generators) |
| `analysis-borrir`                        | ~15 min, plus the compile DB |
| `analysis-standard`                      | hours, dominated by clang-tidy |
| `clickhouse`, `clickhouse-asan`, `fuzz`  | a full ClickHouse build each |
