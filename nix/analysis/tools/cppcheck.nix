# cppcheck — value-flow and bug checks over the in-scope TUs of the compile
# DB (../scope.nix). Exhaustive checking of heavy template C++ is too slow,
# so the check level is "normal".
#
{ pkgs, lib, analysisLib, compileDb, scope }:

let
  runner = pkgs.writeShellApplication {
    name = "run-cppcheck";
    runtimeInputs = with pkgs; [ cppcheck coreutils gnugrep jq ];
    text = ''
      compile_db="$1"
      output_dir="$2"
      mkdir -p "$TMPDIR/cppcheck-build"

      # Narrow the DB to the scope; cppcheck has no include regex of its own.
      jq --arg tree "$compile_db/tree/" '
        [ .[] | select((.file | ltrimstr($tree)) as $f
          | (${lib.concatMapStringsSep " or " (p: "($f | test(\"^${p}\"))") scope.include})
          and ((${lib.concatMapStringsSep " or " (p: "($f | test(\"^${p}\"))") scope.exclude}) | not)) ]
        | unique_by(.file)' "$compile_db/compile_commands.json" > "$TMPDIR/scoped.json"
      echo "cppcheck: $(jq length "$TMPDIR/scoped.json") TUs in scope"

      cppcheck --project="$TMPDIR/scoped.json" \
        --file-filter='*/tree/src/*' --file-filter='*/tree/base/*' \
        '--enable=warning,performance,portability' \
        --inconclusive \
        --library=posix \
        --std=c++23 \
        --cppcheck-build-dir="$TMPDIR/cppcheck-build" \
        --suppress=missingIncludeSystem \
        --suppress=missingInclude \
        --suppress=unmatchedSuppression \
        --suppress=unknownMacro \
        --suppress='*:*/contrib/*' \
        --suppress='*:*/build/*' \
        -j "''${NIX_BUILD_CORES:-4}" \
        --quiet \
        --template='{file}:{line}:{column}: {severity}: {message} [{id}]' \
        2> "$output_dir/report.txt" || true

      sed -i "s|$compile_db/tree/||" "$output_dir/report.txt"
      grep -E ': (error|warning|style|performance|portability): ' "$output_dir/report.txt" \
        | sort -u > "$output_dir/unique.txt" || true
      wc -l < "$output_dir/unique.txt" | tr -d ' ' > "$output_dir/count.txt"
      grep -oE '\[[A-Za-z0-9_]+\]$' "$output_dir/unique.txt" | sort | uniq -c \
        | sort -rn > "$output_dir/by-check.txt" || true
      echo "cppcheck: $(cat "$output_dir/count.txt") findings"
    '';
  };
in
analysisLib.mkCompileDbReport "cppcheck" runner compileDb
