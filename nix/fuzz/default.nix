# libFuzzer harnesses for ClickHouse's untrusted-input parsers.
#
#   fuzz        one clang build with -DENABLE_FUZZING=1 -DSANITIZE=address
#               (libFuzzer + ASan; UBSan is fatal for the harnesses through
#               their own -fsanitize flags in cmake/sanitize.cmake) of the
#               `harnesses` below, seed corpora, dictionaries,
#               .options and bin/run-fuzzers. Does not run anything.
#   fuzz-seeds  replay every seed once (cheap gate that the harnesses link
#               and the seeds do not crash)
#   fuzz-run    bounded run (runSeconds per harness); collects crash inputs
#               and a symbolised repro for each. Never fails on a crash: the
#               crashes are the report.
#
# Harnesses are ClickHouse's own (src/*/fuzzers/, the same binaries the
# libFuzzer CI job runs) plus nix/fuzz/harness/, which the build copies to
# src/IO/fuzzers/. All of them link `dbms`, i.e. production code.
#
{
  pkgs,
  lib,
  clickhouse,
  sqlSeeds,
}:

let
  # name -> dictionary (tests/fuzz/*.dict, all.dict is generated at configure)
  harnesses = {
    lexer_fuzzer = "all.dict";
    select_parser_fuzzer = "all.dict";
    create_parser_fuzzer = "all.dict";
    compressed_buffer_fuzzer = "compression.dict";
    lz4_decompress_fuzzer = "compression.dict";
    gorilla_decompress_fuzzer = "compression.dict";
    t64_decompress_fuzzer = "compression.dict";
    data_type_deserialization_fuzzer = "binary_types.dict";
    aggregate_function_state_deserialization_fuzzer = "binary_types.dict";
    native_reader_fuzzer = "binary_types.dict";
    format_fuzzer = "all.dict";
    read_helpers_fuzzer = "all.dict";
  };
  names = lib.attrNames harnesses;
  sqlHarnesses = [
    "lexer_fuzzer"
    "select_parser_fuzzer"
    "create_parser_fuzzer"
  ];

  seeds = import ./seeds.nix { inherit lib; };

  runSeconds = 60;

  symbolizer = "${lib.getBin pkgs.llvmPackages_22.llvm}/bin/llvm-symbolizer";

  writeSeeds =
    name:
    lib.concatImapStringsSep "\n" (
      i: s: "printf ${lib.escapeShellArg s} > $out/corpus/${name}_fuzzer/seed-${toString i}"
    ) seeds.${name};

  runFuzzers = pkgs.writeShellApplication {
    name = "run-fuzzers";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.findutils
    ];
    text = ''
      # usage: run-fuzzers [SECONDS]
      #   FUZZ_WORKDIR  corpus + crashes (default ./fuzz-work; kept between runs)
      #   FUZZ_ONLY     space-separated harness names, without _fuzzer (default: all)
      #   FUZZ_JOBS     harnesses run in parallel (default: nproc / 2; each
      #                 ASan harness of `dbms` maps several GB)
      root="$(cd "$(dirname "$0")/.." && pwd)"
      seconds="''${1:-''${FUZZ_TIME:-60}}"
      workdir="''${FUZZ_WORKDIR:-$PWD/fuzz-work}"
      only="''${FUZZ_ONLY:-${lib.concatMapStringsSep " " (lib.removeSuffix "_fuzzer") names}}"
      jobs="''${FUZZ_JOBS:-$(( $(nproc) / 2 ))}"
      [ "$jobs" -ge 1 ] || jobs=1

      export ASAN_SYMBOLIZER_PATH="${symbolizer}"
      export ASAN_OPTIONS="''${ASAN_OPTIONS:-abort_on_error=0:symbolize=1:detect_leaks=0:allocator_may_return_null=1}"
      export UBSAN_OPTIONS="''${UBSAN_OPTIONS:-print_stacktrace=1:symbolize=1:halt_on_error=1}"

      echo "fuzzing $only for ''${seconds}s each, $jobs at a time; workdir=$workdir"

      run_one() {
        name="$1_fuzzer"
        mkdir -p "$workdir/$name/corpus" "$workdir/$name/crashes"
        dict=$(cat "$root/share/$name.dict-name")
        "$root/bin/$name" \
          -max_total_time="$seconds" \
          -timeout=20 \
          -rss_limit_mb=8192 \
          -dict="$root/share/$dict" \
          -artifact_prefix="$workdir/$name/crashes/" \
          -print_final_stats=1 \
          "$workdir/$name/corpus" "$root/corpus/$name" \
          > "$workdir/$name.log" 2>&1 || true
        n=$(find "$workdir/$name/crashes" -type f | wc -l)
        echo "  $name: $n crash input(s), log $workdir/$name.log"
      }

      running=0
      for name in $only; do
        run_one "$name" &
        running=$((running + 1))
        if [ "$running" -ge "$jobs" ]; then
          wait -n
          running=$((running - 1))
        fi
      done
      wait
    '';
  };

  fuzz = clickhouse.mkClickHouse {
    pname = "clickhouse-fuzzers";

    extraCmakeFlags = [
      "-DENABLE_FUZZING=1"
      "-DSANITIZE=address"
      "-DENABLE_PROTOBUF=1"
      "-DENABLE_BUZZHOUSE=0"
      "-DPARALLEL_LINK_JOBS=4"
    ];

    extraPostPatch = ''
      mkdir -p src/IO/fuzzers
      cp ${./harness}/* src/IO/fuzzers/
      cat >> src/IO/CMakeLists.txt <<'CMAKE'

      if (ENABLE_FUZZING)
          add_subdirectory(fuzzers)
      endif ()
      CMAKE
    '';

    targets = names;

    installPhase = ''
      runHook preInstall
      mkdir -p $out/bin $out/share $out/corpus
      for name in ${lib.concatStringsSep " " names}; do
        cp "$(find . -name "$name" -type f -executable | head -1)" $out/bin/
      done
      cp ../tests/fuzz/*.dict ../tests/fuzz/dictionaries/*.dict $out/share/
      cp ../tests/fuzz/*.options $out/share/ 2>/dev/null || true
      ${lib.concatStringsSep "\n" (
        lib.mapAttrsToList (n: d: "echo ${d} > $out/share/${n}.dict-name") harnesses
      )}
      install -m755 ${lib.getExe runFuzzers} $out/bin/run-fuzzers

      for name in ${lib.concatStringsSep " " names}; do
        mkdir -p $out/corpus/$name
        if [ -d ../tests/fuzz/$name.in ]; then cp -r ../tests/fuzz/$name.in/. $out/corpus/$name/; fi
      done
      for name in ${lib.concatStringsSep " " sqlHarnesses}; do
        cp ${sqlSeeds}/* $out/corpus/$name/
      done
      ${lib.concatMapStringsSep "\n" (n: writeSeeds n) (
        builtins.filter (n: seeds ? ${n}) (map (lib.removeSuffix "_fuzzer") names)
      )}
      runHook postInstall
    '';
  };

  fuzzEnv = ''
    export ASAN_SYMBOLIZER_PATH="${symbolizer}"
    export ASAN_OPTIONS="abort_on_error=0:symbolize=1:detect_leaks=0:allocator_may_return_null=1"
    export UBSAN_OPTIONS="print_stacktrace=1:symbolize=1:halt_on_error=1"
  '';

  fuzz-seeds = pkgs.runCommand "clickhouse-fuzz-seeds" { } ''
    ${fuzzEnv}
    mkdir -p $out
    for name in ${lib.concatStringsSep " " names}; do
      echo "replaying seeds: $name"
      if [ -n "$(ls ${fuzz}/corpus/$name)" ]; then
        ${fuzz}/bin/$name -timeout=20 -rss_limit_mb=8192 ${fuzz}/corpus/$name/* > $out/$name.log 2>&1 \
          || { tail -50 $out/$name.log; exit 1; }
      fi
    done
  '';

  fuzz-run = pkgs.runCommand "clickhouse-fuzz-run" { requiredSystemFeatures = [ "big-parallel" ]; } ''
    ${fuzzEnv}
    export FUZZ_WORKDIR=$PWD/work
    ${fuzz}/bin/run-fuzzers ${toString runSeconds}

    mkdir -p $out
    total=0
    {
      echo "=== libFuzzer run (${toString runSeconds}s per harness) ==="
      for name in ${lib.concatStringsSep " " names}; do
        cp work/$name.log $out/$name.log
        n=$(find work/$name/crashes -type f | wc -l)
        total=$((total + n))
        printf '  %-48s %s crash input(s), %s corpus entries\n' \
          "$name" "$n" "$(find work/$name/corpus -type f | wc -l)"
        grep -E '^stat::(number_of_executed_units|peak_rss_mb)' work/$name.log \
          | sed 's/^/      /' || true
        if [ "$n" -gt 0 ]; then
          mkdir -p $out/crashes/$name
          cp work/$name/crashes/* $out/crashes/$name/
          first=$(find work/$name/crashes -type f | sort | head -1)
          ${fuzz}/bin/$name "$first" > $out/crashes/$name/repro.txt 2>&1 || true
        fi
      done
      echo ""
      echo "total crash inputs: $total (inputs + repro under crashes/<harness>/)"
    } > $out/report.txt
    echo "$total" > $out/count.txt
    cat $out/report.txt
  '';
in
{
  inherit fuzz fuzz-seeds fuzz-run;
}
