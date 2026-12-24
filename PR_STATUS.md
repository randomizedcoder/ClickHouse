# ClickHouse PR tracking

Last update: 2026-12-23

This file is the source of truth for the PR work. Update it in a new commit on branch `pr-status` when something changes. The branch is for the fork only; it is not for upstream.

## Overview

- **Merged upstream:** #135879 (size suffix overflow), approved and merged by a maintainer on 2026-12-01, merge commit `c8f872209f2`.
- **Merged upstream:** #137349 (`SerializationDetached` reads the BLOB as it arrives; same branch as fork #9), approved and merged by `nickitat` on 2026-12-23, head `5aaf0c4d155`.
- **Open upstream:** #136086 (use-after-move in `ParallelParsingInputFormat`). Assigned to a maintainer on 2026-12-18. On 2026-12-23 `alexey-milovidov` merged upstream `master` into the branch (`af9cff67ab4`); the bot approved, but `Build (arm_tidy, 3/4)` failed because the unit test no longer compiled. Fixed in `903cb653131` (pushed 2026-12-23), CI running. No human review yet.
- **Open upstream:** #137174 (`scheduleFromThreadPoolUnsafe` owns its task; same branch as fork #8). Opened 2026-12-03, ready for review. We pause here and wait for the reaction before the next upstream PR.
- **Open on the fork:** #2 (to be split, see the plan), #3, #4 and #6; drafts #9, #10, #11 and #12.
- **Closed on the fork:** #1, #5, #7 and #8 (all moved upstream). Fork #8 was closed on 2026-12-03 with a comment that names the upstream PR in backticks, so no link is made.
- **Rule since 2026-12-03:** no links between the fork and upstream. Fork commit messages, PR bodies and comments never contain `#<number>` or a URL of an upstream PR; upstream text never mentions the fork. The `Related:` lines between fork PRs were removed.

| Item | Repo | Branch | Status | Next action |
| --- | --- | --- | --- | --- |
| [#135879](https://github.com/ClickHouse/ClickHouse/pull/135879) Fix integer overflow in setting values with a size suffix | ClickHouse/ClickHouse | `fix-size-suffix-overflow` | Merged 2026-12-01 | None. The branch `fix-size-suffix-overflow` can be deleted |
| [#1](https://github.com/randomizedcoder/ClickHouse/pull/1) Fix integer overflow in `readTextWithSizeSuffix` | randomizedcoder/ClickHouse | `fix-size-suffix-overflow` | Closed | None |
| `nix` branch: nix flake for static analysis, escape analysis and fuzzing | randomizedcoder/ClickHouse | `nix` | No PR | Decide if it should become a PR |
| `nix-borrir` branch: borrIR ownership checks in the nix flake | randomizedcoder/ClickHouse | `nix-borrir` | Pushed 2026-12-06, no PR | None. Run again when the borrIR version changes |
| [#2](https://github.com/randomizedcoder/ClickHouse/pull/2) NOLINT cleanup: std::forward fix, string_view copies, named markers | randomizedcoder/ClickHouse | nolint-cleanup | Open (fork) | #135879 is merged, so the split can start; see "Plan for fork PR #2" |
| #3 Throw on a bad PostgreSQL LSN instead of returning a wrong value (https://github.com/randomizedcoder/ClickHouse/pull/3) | randomizedcoder/ClickHouse | fix-postgresql-lsn-parse | Open (fork) | Review on the fork, then decide on upstream |
| #4 Stop the ForkProcessor loop after the chunk is moved (https://github.com/randomizedcoder/ClickHouse/pull/4) | randomizedcoder/ClickHouse | fork-processor-move-last | Open (fork) | Review on the fork, then decide on upstream |
| [#136086](https://github.com/ClickHouse/ClickHouse/pull/136086) Fix use-after-move in `ParallelParsingInputFormat` (was fork [#5](https://github.com/randomizedcoder/ClickHouse/pull/5), closed 2026-12-01) | ClickHouse/ClickHouse | parallel-parsing-use-after-move | Open (upstream), CI running on `903cb653131`, waiting for a maintainer review | Head `903cb653131` since 2026-12-23: upstream `master` merged by `alexey-milovidov` (`af9cff67ab4`), then our fix of the unit test (`DB::make_intrusive` for the data type, needed since `DataTypePtr` uses intrusive reference counting). Earlier: SQL test `05979_parallel_parsing_defaults_several_chunks` added after reviewer feedback (4 cases; went through fork #7, now closed). Check CI, then wait for a maintainer review |
| [#137174](https://github.com/ClickHouse/ClickHouse/pull/137174) Let `scheduleFromThreadPoolUnsafe` own its task (also fork [#8](https://github.com/randomizedcoder/ClickHouse/pull/8)) | ClickHouse/ClickHouse | schedule-from-thread-pool-lvalue | Open (upstream) since 2026-12-03, ready for review | Head `f71c92c2373` (2026-12-21): the unit test was removed after review (`rschu1ze`: the end-to-end SQL tests cover it). CI was green on `78c1a20bd1f` |
| #6 Keep the block reference when a non-const FieldRef is copied (https://github.com/randomizedcoder/ClickHouse/pull/6) | randomizedcoder/ClickHouse | fieldref-copy-keeps-block | Open (fork) | Functional tests done 2026-11-30, no regression seen. Review on the fork, then decide on upstream |
| [#8](https://github.com/randomizedcoder/ClickHouse/pull/8) `scheduleFromThreadPoolUnsafe` owns its task | randomizedcoder/ClickHouse | `schedule-from-thread-pool-lvalue` | Closed 2026-12-03 (moved upstream) | None |
| [#137349](https://github.com/ClickHouse/ClickHouse/pull/137349) Do not allocate the BLOB size from the other server in advance in `SerializationDetached` (also fork [#9](https://github.com/randomizedcoder/ClickHouse/pull/9), still a draft) | ClickHouse/ClickHouse | `detached-blob-read-growing` | Merged 2026-12-23 by `nickitat` | None. Head `5aaf0c4d155`. Close fork #9 (with a comment that makes no link) and delete the branch `detached-blob-read-growing` when convenient |
| [#10](https://github.com/randomizedcoder/ClickHouse/pull/10) check the counts in a serialized `AggregateDescription` | randomizedcoder/ClickHouse | `aggregate-description-size-limits` | Draft PR (fork), 2026-12-03 | Review on the fork, then decide on upstream |
| [#11](https://github.com/randomizedcoder/ClickHouse/pull/11) remove 37 stale bare markers, name 9 | randomizedcoder/ClickHouse | `remove-stale-nolint` | Draft PR (fork), 2026-12-03 | Review on the fork, then decide on upstream |

## Upstream PR #135879

Opened 2026-11-30 from `randomizedcoder:fix-size-suffix-overflow` into `master`. Approved and merged on 2026-12-01 (merge commit `c8f872209f2`).

- **Link:** [ClickHouse/ClickHouse#135879](https://github.com/ClickHouse/ClickHouse/pull/135879)
- **CLA:** signed (`license/cla` passes)
- **CI:** all four `arm_tidy` shards failed on `UInt64 multiplier;` at `ReadHelpers.h:2090` (`cppcoreguidelines-init-variables`). Fixed in `a0bb0455215`, pushed 2026-12-01. The rerun passed all four shards; the one red test, `05462_timeseries_selector_histograms`, was not in our code (https://github.com/ClickHouse/ClickHouse/issues/131138). [Praktika report](https://s3.amazonaws.com/clickhouse-test-reports/praktika.html?PR=135879&sha=6b0593d9d16f9951678bd29131f6a303a890bdac&name_0=PR)
- **Reviews:** approved by a maintainer on 2026-12-01; labels `pr-bugfix`, `can be tested`, `comp-io`
- **Changelog category:** Bug Fix (user-visible misbehavior in an official stable release)

| Commit | What it does | Test result |
| --- | --- | --- |
| `890655b6894` | Adds the table-driven test `gtest_parse_with_size_suffix.cpp` | 16 overflow rows fail |
| `f535a96a74b` | Checks overflow of the suffix multiplier in `readTextWithSizeSuffix` | All rows pass |
| `c0386e46f84` | Adds rows where the number before the suffix overflows (from the review) | 6 rows fail |
| `6b0593d9d16` | Reads that number with `CHECK_OVERFLOW` | All rows pass; 116 related tests pass |
| a0bb0455215 | Initializes multiplier, for the clang-tidy failure in CI | All rows pass |

## Fork PR #1

The review is approved and the same 4 commits are now upstream. Closed on 2026-11-30. The upstream PR is merged, so the branch is no longer needed.

- **Link:** [randomizedcoder/ClickHouse#1](https://github.com/randomizedcoder/ClickHouse/pull/1), opened 2026-11-30
- **Review round 1:** request changes. P2: the number before the suffix can wrap, for example `'18446744073709551616Ki'` gave `0`
- **Fix:** commits `c0386e46f84` (test rows) and `6b0593d9d16` (`CHECK_OVERFLOW`)
- **Review round 2:** approved, no required changes

## nix branch

The `nix` branch is pushed to the fork and has no PR. It found the `readTextWithSizeSuffix` bug.

- `1f2e8e163fe`: adds the nix flake for static analysis, escape analysis and fuzzing
- `3af525f692a`: turns off fortify hardening in the dev shell, as the package build does
- Known gap: the dev shell still needs a local patch for the liburing `openat2.h` probe

Branch `nix-nolint-audit` (from `nix`, pushed) adds the NOLINT audit. It stays on the fork: no PR, and not for upstream (decided 2026-11-30). It removes every NOLINT marker from a copy of the tree, runs clang-tidy again, and lists the findings the markers hid.

- `2805c99dbf0`: `nolint-audit` Rust tool (std only, table-driven tests) and the `analysis-nolint` targets
- Known-answer check: `ReadHelpers.h:2095` is indexed as a bare marker, and the analyser's shift finding there is labelled `bare`
- First full run done 2026-11-30, 1801 TUs: 157 findings under markers with our checks (24 under bare markers), 544 with the repo config (261 bare), 25 from the analyser (7 bare). No new memory-safety bug; most bare findings are style.
- Of the 1010 bare markers: 429 can name their check, 273 hide nothing, 308 are still not analysed (after a second run on 165 more TUs, 2026-11-30)
- 11 markers are written `// NOLINT (x)`; the space makes them bare
- Fixes go to branch `nolint-cleanup` (from `master`), PR to the fork

## borrIR (2026-12-06)

Branch `nix-borrir` (from `nix-nolint-audit`, pushed to the fork, no PR), commit `6c27c54bb82`. borrIR checks pointer ownership (leaks, use after free, pointers to locals) on LLVM IR. It is not in any tier.

**Result: no real bug found.** All 53 findings were read in the source; all are false positives.

| Target | Time | Files checked | Findings |
| --- | --- | --- | --- |
| `analysis-borrir` (default scope) | 15 min | 1798 of 1801 | 34 |
| `analysis-borrir-full` (full tree) | 1 h 59 min | 5156 of 5168 | 53 |

- **The 19 findings only in the full run:** 17 come from the `delete` that the compiler adds for a constructor that throws (9 of them are `Poco::JSON::Parser`, 3 are TCP handler factories); 1 is `BlockData::create`, where `BlockPtr` owns the memory; 1 is `RefreshTask.cpp:1754`, where the pointer is reset under the mutex before the local is destroyed.
- **12 files not checked:** 8 need more than 4 GiB (`Server.cpp`, `QueryFuzzer.cpp`, `Settings.cpp`, `FormatFactory.cpp`, `FunctionsConversion_reg.cpp`, `vectorFunctions.cpp`, `AdaptiveAggregation/Merge.cpp`, `Aggregator.cpp`); 4 need more than 15 minutes (`AggregateFunctionUniq.cpp`, `AggregateFunctionsArgMinArgMax.cpp`, `FunctionsConversion.cpp`, `modulo.cpp`).
- **Limits:** borrIR does not look into called functions and misses leaks on the exception path, so this does not prove that there are no ownership bugs. About 112,000 aliasing results (Rust rules) were not reviewed.
- **Memory:** the first run had no memory limit and crashed the machine. The driver now allows 4 GiB per process and 4 processes at once. Keep these limits.

## NOLINT audit findings

No new memory-safety bug was found under a bare marker. One real defect (`getLSNValue`) and a few code smells were found; most hidden findings are style (`google-default-arguments` 127, `google-explicit-constructor` 110, `modernize-use-nodiscard` 45).

| Where | Check | Verdict | Action |
| --- | --- | --- | --- |
| `ReadHelpers.h:2095` | `core.BitwiseShift` | Real bug, the size-suffix overflow | Fixed upstream in #135879 |
| `MaterializedPostgreSQLConsumer.h:167` `getLSNValue` | unchecked `sscanf` | Real defect: a bad LSN silently becomes 0, and it decides which rows are skipped | Fixed in fork #3: `parsePostgreSQLLSN` follows `pg_lsn_in` and throws `CANNOT_PARSE_TEXT`. Test first: the old code returned a value for every bad row. |
| `threadPoolCallbackRunner.h:170` | `std::move` of a forwarding reference | Latent bug; all 5 callers pass rvalues today | Fixed in fork #2 (`std::forward`). The review of 2026-11-30 showed that an lvalue task still did not compile (also on master). Commit `65bfe1338b4` uses the decayed callback type; a 3-row test covers rvalue, lvalue and const lvalue. |
| `BaseSettingsProgramOptions.h`, `Settings.cpp` | `string_view::data` passed as a C string | Latent; callers pass literals today | Fixed in fork #2 (copy to `std::string`) |
| `HashTable.h:1204` | use-after-move | False positive; each line moves a different base | Rewritten for clarity in fork #2 |
| `WriteBufferFromVector.h:72` | `sizeof` in pointer arithmetic | Correct but unclear | Rewritten in fork #2 |
| `ForkProcessor.cpp:71` | use-after-move | Safe: the move happens on the last unfinished output | Fixed in fork #4: `break` after the move, markers removed, clang-tidy clean |
| `ReservoirSampler.h`, `ReservoirSamplerDeterministic.h`, `HyperLogLogCounter.h` | `(x + 0.5)` cast | Harmless, `x >= 0` | Could use `std::lround` |
| `ReservoirSampler.h:310` | `double` loop counter | Works | Smell |
| `SingleValueData.cpp` (6 lines) | `memcmp` of floats | On purpose | Named in fork #2 |
| `PODArray.h:781` | swap not `noexcept` | Correct: swap may allocate | Named in fork #2 |
| `MergeTreeTransactionHolder.cpp:77` | self-assignment | False positive: `operator=` copies nothing | None |
| `ErrnoException.h`, `Exception.h:228` | exception copy may throw | Project's own exception classes | None |
| `MergeTreeBackgroundExecutor.cpp:315` | empty `catch` | On purpose, commented | Could be named |
| ParallelParsingInputFormat.cpp:125 | use-after-move | Real defect, no visible effect today: the empty missing values mask had 0 columns | Fixed in fork #5. Test first: 3 of 5 rows failed. Moving the chunk last still gave a clang-tidy warning for the next loop pass, so the chunk is now declared inside the loop. Marker removed, clang-tidy clean. After the review, `85ac26aabf1` replaces the rows with 1 and 50 columns by rows with two chunks in one segment, so the loop runs twice. |
| Range.h:27 FieldRef | forwarding constructor under a bare marker | Real defect, no wrong result known: a copy of a non-const FieldRef lost the block reference | Fixed in fork #6 with a requires clause. Test first: 3 of 8 rows failed. Marker now names google-explicit-constructor, clang-tidy clean. KeyCondition unit tests pass. Functional tests (2026-11-30, 1574 stateless tests on a local server with a minimal config): 674 pass; 786 more match the reference after undoing a runner artefact (the hostname `l` is replaced by `localhost` in the output); 106 fail for environment reasons (no ZooKeeper, no S3, missing test settings), and 91 of these give no signal. No wrong rows, no changed Parts or Granules counts, no logical error exception. Table: `tmp/fr-srv/failures.tsv`. |

Bare markers after both runs (1010 total): 429 can name their check, 273 hide nothing, 308 not analysed (mostly tests and examples). The list is in `tmp/nolint-wide/bare-nolint-suggest-merged.txt`.

## Discoveries along the way

The size-suffix bug was not found by luck: NOLINT markers sit exactly where a tool once complained, and `clang-analyzer` ignores NOLINT, so it sees those lines.

- **NOLINT:**
  - A bare `// NOLINT` turns off every clang-tidy check on its line, including checks added later.
  - `// NOLINT (check)` with a space is read as bare; 11 markers in `src/` are written this way.
  - `NOLINT(check): reason` is valid and keeps the reason.
  - clang-tidy has no flag to ignore NOLINT, so the audit strips the markers from a copy of the tree.
- **Who reads NOLINT:** only clang-tidy. `clang-analyzer` (run as `clang --analyze`), `cppcheck`, `semgrep` and `flawfinder` ignore it.
- **Fuzzing:** the 60 s smoke run found 0 crashes; the size-suffix bug came from `clang-analyzer`, not fuzzing.
- **Selection effect:** bare markers hide mostly style checks; bug-like checks under them are few, and so far only one was a real bug.
- **Nix compile DB artifacts (not code bugs):**
  - `clang-diagnostic-undef` for `USE_JEMALLOC`, `USE_SSL`, `USE_EMBEDDED_COMPILER` and similar.
  - `MergeTreeData.cpp` does not compile there (boost `fiber_fcontext.hpp`).
  - `Benchmark.cpp`, `Keeper.cpp`, `Identifier.cpp` and `MaterializedPostgreSQLConsumer.cpp` failed in the second run.
  - The stripped store tree has no `.clang-tidy`; the repo config must be passed by path.
- **Tools:** use clang-tidy 22 (`nixpkgs#llvmPackages_22.clang-tools`); the system one is 21. Large TUs such as `Aggregator.cpp` need `TU_TIMEOUT=3600`.
- **Cost:** the second run (165 TUs) took 3 min with our checks and 51 min with the repo config.
- **Not covered yet:** 308 bare markers, mostly in `tests/` and `examples/`; they need a compile DB with tests and examples.

Lessons from the self-review of fork #3 and #4 (2026-11-30):

- **Expect "why is this needed?":** when the input cannot be bad today, say so, and sell the change as removing an unchecked call and a bare marker.
- **Say what a new throw does:** in the PostgreSQL read loop the exception is caught and logged, and the same data is read again.
- **Do not parse only for a log line:** a log line should not be able to throw.
- **Keep tests small:** keep rows that test our code, not the standard library. The LSN table went from 28 rows to 14, the `ForkProcessor` table from 12 to 5.
- **A cleanup has no failing test:** say so in the PR, and keep the PR tiny.
- **clang-tidy gap:** the analysis compile DB has no `libpqxx`, so `MaterializedPostgreSQLConsumer.cpp` cannot be checked there.

## Second analysis: nolint-audit-analysis.md

The file `tmp/nolint-audit-analysis.md` (2026-11-30) reviews all 880 hidden findings: 492 under bare markers and 388 under named ones. Its main claims were checked against `origin/master`.

Agreed, no action:

- **`wide_integer_impl.h`** (`ArrayBound`, `DivideZero`): the guards are in the public operators, in functions the analysers cannot see into.
- **`readDecimalText.h:240`:** the division is behind a `chassert`.
- **Parent virtual calls** (`Server.cpp`, `Keeper.cpp`, `StorageTableProxy.h`, `HTTPServerResponse.cpp`): these call the grandparent on purpose.
- **Empty catches, `getenv`, and the exception classes:** intentional.
- **Stale markers:** 127 bare markers in the default scope hide nothing (132 and 219 in the wide set, for the bug and repo configs). They can be deleted with `bare-nolint-suggest.txt`.

One claim in the file is wrong:

- **`readTextWithSizeSuffix` is not dead code.** `parseWithSizeSuffix` calls it, and settings, quotas, workloads and the client use that. This is the bug fixed in upstream #135879. Do not delete the function.

New leads from the file:

- [x] **`ParallelParsingInputFormat.cpp:125`:** `chunk.getNumColumns` is called after `std::move(chunk)` in the same loop pass, so it returns 0. Confirmed in the source. It is only reached when the format returns no missing-values mask; row formats return one, so the effect today is small. The fix is to read the column count before the move, and then the marker can go.
- [x] **`Range.h:27` `FieldRef`:** the forwarding constructor is chosen over the copy constructor for a non-const `FieldRef`, and the copy loses `columns`, `row_idx` and `column_idx`. Latent: no caller does this today. The fix is a `requires` clause.
- [ ] **Stale bare markers:** delete them in one mechanical commit.

## Plan for fork PR #2

Written 2026-12-01. Fork PR #2 (`nolint-cleanup`) stays in the fork for now. As one PR its chance upstream is low; split into small PRs, parts of it have a fair chance. This is a judgement, not a measurement.

Why one PR is hard to accept:

- It mixes four things in 17 files: a template fix, a settings string fix, code rewrites under bare `NOLINT`, and marker renames.
- It touches hot core code (`HashTable.h`, `PODArray.h`, `Aggregator.h`, `SingleValueData.cpp`, `WriteHelpers.h`) and fixes no user-visible problem.
- The test is large for the change: 126 lines of gtest for a 7-line fix. The project prefers functional tests.
- When this was written we had no merged upstream PR. Now #135879 is merged.

What to do, in this order:

1. Done 2026-12-01: upstream #135879 is merged. It gives the motivation and a track record.
2. Send the marker renames alone (`bd69401365a`). Mechanical, no runtime effect, the easiest piece to approve.
3. Send the `scheduleFromThreadPoolUnsafe` fix alone (`0632b085b45`, `65bfe1338b4`), with the test (`a57d2ef1365`) cut down or dropped.
4. Send the setting-name string fix alone (`71c5f6384c5`), if we can show what goes wrong without it.
5. Keep the code rewrites in hot paths (`5a04ec6995d`) for last, or drop them. Most risk, least gain.

The review file `tmp/clickhouse-pr-review.md` recommends the same split. No split branches exist yet.

## Review of `nolint-audit-analysis.md` (2026-12-03)

Every item of `tmp/nolint-audit-analysis.md` was checked against the PRs and the source.

| Item in the analysis | State | Action |
| --- | --- | --- |
| 1. `ParallelParsingInputFormat.cpp:125` use-after-move | Upstream #136086, open (test fixed after the merge of `master`, 2026-12-23) | Wait for review |
| 2. `threadPoolCallbackRunner.h:170` `std::move` of a forwarding reference | In fork #2 | Send alone (step 3 of the plan) |
| 3. `Range.h:27` `FieldRef` forwarding constructor | Fork #6 | Candidate to send upstream |
| 4. `ReadHelpers.h` `readTextWithSizeSuffix` | Merged upstream in #135879. The analysis calls it dead code; that is wrong | None |
| 5. `stl.hpp:46` integer division | False positive, matches R and netlib | None |
| `MaterializedPostgreSQLConsumer.h:167` unchecked `sscanf` | Fork #3 | Candidate to send upstream |
| `parseAddress.cpp:22` dead store | In fork #2 (rewrite commit `5a04ec6995d`) | Goes with the split of #2 |
| `MergeTreeTransactionHolder.cpp:77` self-assignment | Checked before: false positive, `operator=` copies nothing | None |
| `Server.cpp:950`, `Keeper.cpp:183` `Application::run` under a bare marker | Not covered by any PR. The code is correct | Small: name the marker. Goes with the marker renames |
| `ForkProcessor.cpp:71` use-after-move | Fork #4. The analysis says keep the marker; our PR removes it with a `break` | Candidate to send upstream, lowest value |
| 47 bare markers that hide nothing in both full runs | **Not covered.** List: `tmp/stale-bare-both.txt`. 14 are in `PODArray.h`, 4 in `HashTable.h`, 4 in `TCPHandler.cpp`. 3 of the 19 files are also touched by fork #2 | **New PR candidate:** delete them in one mechanical commit. CI tidy (`arm_tidy`) will prove it |
| `*DeflatingWriteBuffer` constructors: `Out && out_` then `std::move` | Not covered. The move is intended | No PR: no defect, only style |
| `arrayFlatten.cpp:117` dead `std::move` into a `const &` | Not covered, named marker | No PR: harmless |
| `chassert`-only stores, `ReadHelpers.cpp:1599` four `append_digit` calls | Not covered | No PR: readability only |
| All "intentional patterns" (empty catch, `getenv`, exception classes, `memcmp` of floats, vendored `wide_integer_impl.h`) | Agreed | None |

Result: the analysis has **no new defect** that lacks a PR. One new piece of work comes out of it: the PR that deletes the 47 stale bare markers. It should come after or together with the marker renames from #2 (commit `bd69401365a`), because 3 files overlap.

## Four test-first branches (2026-12-03)

All four are in the fork only, as draft PRs #8, #9, #10 and #11.
Method for the first three: the first commit has only a table-driven test, and it fails on `master`; the fix commits make it pass. Both runs were done locally (`unit_tests_dbms`, logs in `build/test_*_before.log` and `build/test_*_after.log`).

### `schedule-from-thread-pool-lvalue`

- Draft PR: [#8](https://github.com/randomizedcoder/ClickHouse/pull/8), created 2026-12-03.

- Problem: `scheduleFromThreadPoolUnsafe` did not own its task. A const lvalue task was kept by reference, so the pool thread ran the object of the caller. A non-const lvalue task did not compile. `std::move` on a forwarding reference was hidden by a bare `NOLINT`.
- Test: `src/Common/tests/gtest_schedule_from_thread_pool_unsafe.cpp`. One pool thread is kept busy, so the test can count copies before the task runs. It also records which object ran.
- Before: 2 failures in the const lvalue row (0 copies before the run; the task ran on the object of the caller). After: passes, 4 rows (rvalue, const lvalue, lvalue, const rvalue).
- Commits: `b65fc91a383` (test), `8c28ed82652` and `7e5d9a83e94` (fix, cherry-picked from fork #2), `e5b18fd89b3` (two more rows).
- This is step 3 of the split of fork #2. The same two fix commits are still in fork #2.
- Note: my first version of the test did not end, because a pool made with only `max_threads = 1` has a queue of 1. The test now uses a queue without a limit.

### `detached-blob-read-growing`

- Draft PR: [#9](https://github.com/randomizedcoder/ClickHouse/pull/9), created 2026-12-03.

- Problem: `SerializationDetached::deserializeBinaryBulk` allocated the size sent by the other server before it read the data.
- Test: `src/DataTypes/Serializations/tests/gtest_serialization_detached_blob_size.cpp`, 6 rows.
- Before: 3 failures. Sizes 2^62 + 1 and 2^64 - 1 gave `LOGICAL_ERROR` (code 49); size 1 TiB with 3 bytes of data allocated 1 TiB. After: passes; all three give `CANNOT_READ_ALL_DATA` and the allocation stays under 4096 bytes.
- Commits: `2268058c4fb` (test), `dd2ece2b6aa` (fix).
- Open point: the changelog category. The body says "Bug Fix"; it could also be "Improvement".

### `aggregate-description-size-limits`

- Draft PR: [#10](https://github.com/randomizedcoder/ClickHouse/pull/10), created 2026-12-03.

- Problem: six counts in a serialized `AggregateDescription` were used for `resize` and `reserve` without a check. Hardening only (needs `process_query_plan_packet`, off by default).
- Test: `src/Interpreters/tests/gtest_aggregate_description_deserialize.cpp`, 20 rows plus a round trip.
- Before: 12 failures. 6 rows with 2^62 gave `std::length_error`; 6 rows with limit + 1 were accepted and failed later at the end of the stream. After: passes; all 12 give `TOO_LARGE_ARRAY_SIZE`.
- Commits: `e8285554adb` (test), `f152b646886` (fix).
- Follow-up, not done: the same pattern in `AggregatingStep.cpp:1605-1619` and `WindowStep.cpp:303-335`.

### `remove-stale-nolint`

- Draft PR: [#11](https://github.com/randomizedcoder/ClickHouse/pull/11), created 2026-12-03.

- Scope: 46 of the 47 bare markers from `tmp/stale-bare-both.txt` (`HashTable.h:1203` is left for fork #2).
- Result: 37 removed, 9 kept with the name of the check. The first list was wrong for 7 lines: they hide a real finding (`Server.cpp:1436` `concurrency-mt-unsafe`, `DateLUTImpl.h:1638` `modernize-use-nodiscard`, `IObjectStorage.h:593` `google-default-arguments`, `TCPHandler.cpp` 4 lines `misc-throw-by-value-catch-by-reference`). The other 2 are the planned `bugprone-parent-virtual-call` lines in `Server.cpp` and `Keeper.cpp`.
- Check: clang-tidy with the repo `.clang-tidy` on 21 source files; no finding on a changed line.
- Commits: `c9d07c1801b` (names), `2bd17450bbe` (removals).
### Review of #8–#11 (2026-12-03)

Source: `tmp/clickhouse-pr-review.md`, two rounds. All four fixes were accepted; the work was in the tests and the proof.

- **#8:** the waiting job used the promise of the test by reference. Now it owns a shared future by value, and a scope guard releases it and waits for the pool on every way out. Commit `7b8f92a29d6`, pushed. Not done: a move-only rvalue row (the PR does not claim it).
- **#9:** all rows used one buffer. Now the test reads through a reader that gives small pieces: 10000 bytes in pieces of 7 and of 1, a payload that ends at the end of a piece, a stream that ends after many pieces, and a check that the next value stays unread. 10 rows. Commit `d0a06ed3b27`, pushed.
- **#9, open:** a SQL performance test for large valid columns. Reviewer's draft: `tmp/pr9-detached-blob-performance.xml`, not run. First confirm that the query reaches `SerializationDetached::deserializeBinaryBulk`; then compare base and fix with `perf.py`.
- **#10:** the round trip is now a table with `count` and `quantile(0.5)(x)` in both layouts. Commit `e103d45b2af`, pushed.
- **#10, open:** the unchecked counts in `AggregatingStep.cpp` and `WindowStep.cpp` need a fix or an issue with a `Related:` link. Waiting for a decision.
- **#11:** clean clang-tidy run on all 21 files (`tmp/stale-tidy/final2/`): no compile error, no finding on the 48 changed lines. 7 `clang-analyzer-deadcode.DeadStores` warnings on lines the PR does not touch.
- **Cause of the old `__cxa_get_globals` error:** the nix `clang-tidy` wrapper script adds the gcc `libstdc++` headers through `CPLUS_INCLUDE_PATH`. The fix is to call `clang-tidy-unwrapped` without `CPATH`, `C_INCLUDE_PATH` and `CPLUS_INCLUDE_PATH`. `-nostdinc++` does not help.
- Local test run after the changes: `unit_tests_dbms`, all three filters pass (`build/test_*_review.log`).
- PR descriptions: updated drafts in `tmp/pr-body-*.md`, not applied yet (need approval).

### Second round after the review (2026-12-03)

- Descriptions of #9, #10 and #11 updated on 2026-12-03 (approved).
- **#9 performance test:** commit `744ca5ae385`, `tests/performance/detached_blob_marshalling.xml`, pushed.
  - The reviewer's draft did not run: `remote(concat(...))` is not allowed, the host must be a string literal. The test uses `remote('127.0.0.{{1,2}}', ...)` like the other tests.
  - Coverage check with the query profiler: with `enable_parallel_blocks_marshalling = 1` the initiator has samples in `SerializationDetached::deserializeBinaryBulk`; with 0 it has none.
  - `perf.py`, `master` against the fix, 40 runs, payload 2 KiB: 0.544 s and 0.561 s (+3.1 %), inside the noise. Payload 128 bytes, 25 runs: -5.6 % and -2.7 %; the two control queries without marshalling moved -6.8 % and +9.8 %, so this is noise.
  - CPU time inside the function (profiler, 30 queries on each server): about 54 ms for each query before and after.
  - Result: no measurable cost. Logs: `build/test_perf_detached_blob*.log`. Binaries: `tmp/perf/{base,fix}/clickhouse` (5.5 GB each, can be deleted).
- **#10 follow-up:** branch `query-plan-step-size-limits` (worktree `tmp/step-wt`), draft PR #12 in the fork (2026-12-03). The `Related:` line in #10 was removed on 2026-12-03.
  - Checks for 7 counts: keys, grouping sets and used keys in `AggregatingStep::deserialize`; window functions, argument names and parameters in `WindowStep.cpp`; columns in `deserializeSortDescription` (found during this work).
  - Test: `src/Processors/QueryPlan/tests/gtest_query_plan_step_deserialize_counts.cpp`, 26 rows. Before: 16 failures (all limit + 1 and 2^62 rows). After: passes.
  - Commits: `8aaab9498d9` (test), `4ef41dcb6d8` (fix).

### Bug in the audit driver (branch `nix-nolint-audit`)

- `nix/analysis/drivers/tu-driver.py` takes the include paths of the **first** file and adds them to every file as `-isystem`. This changes the include order: for some files the `config.h` of `snappy` wins, the file does not compile, and findings in headers are lost.
- Effect: "stale" results from that driver are not safe. This is why 7 markers were wrongly listed as stale.
- Workaround used here: `tmp/stale-tidy/retry/run_tidy.py` (adds only the system paths of the compiler wrapper).
- Second problem for the same driver: the `clang-tidy` wrapper and `CPLUS_INCLUDE_PATH` (see the review section above).
- Not fixed yet in `nix-nolint-audit`. The other audit numbers from that driver should be checked again after a fix.

## Open items

- [x] Upstream #135879: merged 2026-12-01
- [ ] Upstream #136086: head `83a78e1b890` with the SQL test (2026-12-01); CI passed (checked 2026-12-06). On 2026-12-23 `alexey-milovidov` merged upstream `master` (`af9cff67ab4`); `Build (arm_tidy, 3/4)` failed: `gtest_parallel_parsing_missing_values.cpp:31` used `std::make_shared<DataTypeUInt8>`, which no longer converts to `DataTypePtr` after upstream `865619a61c7` (2026-12-04, intrusive reference counting for `DataTypePtr`). Fixed in `903cb653131` with `DB::make_intrusive`; a syntax-only compile against the merged tree passes and the old line gives the CI error (full build not run). Pushed 2026-12-23. Check CI, then wait for a maintainer review
- [x] Byte count bug near #136086 (from the CI AI review): reproduced locally (870 bytes reported for a 476-byte file). Already fixed upstream by someone else: issue #143283, PR #143376, merged 2026-12-20. Nothing left for us
- [ ] Upstream #137174: opened 2026-12-03. On 2026-12-18 a maintainer added `can be tested` and assigned it, but CI stopped in `Config Workflow` (`Failed to auth with GH: AccessDeniedException`, a CI login problem, not our code). On 2026-12-20 upstream `master` was merged into the branch (new head `78c1a20bd1f`) to start a new CI run; CI green on 2026-12-21. Review on 2026-12-21 (`rschu1ze`): "A unit test seems overkill". The test was removed in `f71c92c2373`, the PR body was updated and the comment answered. On 2026-12-22 `alexey-milovidov` confirmed it and resolved the thread; CI on `f71c92c2373`: 96 passed, 0 failed. No approval yet. Wait for the approval and the merge
- [x] Upstream #137349 (fork #9): opened 2026-12-04. On 2026-12-18 a maintainer added `can be tested` and assigned it, but CI stopped in `Config Workflow` (`Failed to auth with GH: AccessDeniedException`, a CI login problem, not our code). On 2026-12-20 upstream `master` was merged into the branch (new head `7b4688ea2d3`) to start a new CI run; CI green on 2026-12-21. On 2026-12-21 `rschu1ze` asked `nickitat` to review. Review on 2026-12-22 (`nickitat`): reserve at most `DEFAULT_MAX_STRING_SIZE` in advance, and the body cannot say both "no SQL query can send a wrong size" and "Bug Fix". Done in `879973725db`, `d8086454661`, `5aaf0c4d155` (head `5aaf0c4d155`): the `reserve` line, a simpler allocation check in the test, and the performance test removed. The category is now "Not for changelog"; both comments are answered. The reply offered a shorter loop (`resize` + `readStrict` in steps of 1 GiB); `nickitat` answered "I think it is fine as it is" and **approved** on 2026-12-22. CI on `5aaf0c4d155`: 103 passed, 6 running, 0 failed at the time of the check. **Merged** by `nickitat` on 2026-12-23. Left: close fork #9 without a link
- [ ] Fork #9: still an open draft; close it with a non-linking comment, as was done for #8, if the user asks
- [ ] Before fork #10 to #12 go upstream: the description needs a changelog category line (upstream CI fails without it)
- [ ] Choose the next PR for upstream. Candidates: fork #6, fork #3, the marker renames from #2, the 47 stale markers, fork #4
- [ ] Split fork #2 into small branches (plan above)
- [x] Branch `remove-stale-nolint`: 37 stale markers removed, 9 named (2026-12-03)
- [x] Four draft PRs in the fork: #8, #9, #10, #11 (2026-12-03)
- [x] borrIR added to the flake, full run done and reviewed (2026-12-06, branch `nix-borrir`)
- [ ] Optional: add the full run numbers to `nix/README.md` on `nix-borrir`
- [ ] Fix the include order bug in `tu-driver.py` on `nix-nolint-audit`, then run the audit numbers again
- [x] Same unchecked counts in `AggregatingStep.cpp` and `WindowStep.cpp`: fixed in branch `query-plan-step-size-limits`
- [x] #9: performance test added and measured (2026-12-03)
- [x] #8–#11: updated PR descriptions applied (2026-12-03)
- [x] #9: the performance table is in the description (2026-12-03)
- [x] Draft PR #12 for `query-plan-step-size-limits`; the `Related:` lines in #10 and #12 were removed on 2026-12-03 (no links between PRs)
- [x] #8, #10, #11, #12: the changelog entry part says "Changelog entry is not required." (2026-12-03)
- [ ] Delete the branch `fix-size-suffix-overflow` (merged upstream); the main checkout is on it now
- [ ] Optional: fix the liburing probe in the nix dev shell
- [ ] Local: undo the `contrib/liburing-cmake/CMakeLists.txt` change when `build/` is no longer needed

Leads from the analysis (not confirmed bugs):

- [ ] Longer fuzz runs (1 hour or more) for `select_parser`, `native_reader` and `format`; the 60 s smoke run found 0 crashes
- [x] `SerializationDetached::deserializeBinaryBulk`: confirmed, fixed in branch `detached-blob-read-growing`
- [x] `AggregateDescription.cpp`: hardening done in branch `aggregate-description-size-limits`
- [ ] Triage the 99 `bugprone-exception-escape` hits, destructors first
- [x] `MaterializedPostgreSQLConsumer::getLSNValue`: `sscanf` result not checked, so a bad LSN silently becomes 0 (found under a bare NOLINT)
