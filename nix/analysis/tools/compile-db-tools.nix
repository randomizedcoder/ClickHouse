# Tools that re-drive every in-scope TU of the compile DB (../scope.nix)
# through ../drivers/tu-driver.py, in parallel:
#
#   clang-tidy      bug-finding check families (../configs/clang-tidy.yaml)
#   clang-analyzer  Clang Static Analyzer, core/cplusplus/unix/security/
#                   optin.cplusplus checkers; path-sensitive and slow
#   escape-clang    lifetime / escape analysis:
#                   - clang's dangling diagnostics (-Wdangling*,
#                     -Wreturn-stack-address) and the experimental
#                     lifetime-safety analysis (pointers/views to locals
#                     that escape through returns and assignments)
#                   - ../drivers/thread-escape.py: lambdas handed to a
#                     local ThreadPool / runner / thread that capture by
#                     reference a local declared after it
#
# Every TU is compiled with its own command (same wrapper, same libc++), so
# coverage.txt lists only TUs that genuinely failed (usually a generated
# header the compile DB did not produce).
#
{
  pkgs,
  lib,
  analysisLib,
  compileDb,
  scope,
  scopeFull,
  compileDbNolint,
  nolintAudit,
  repoClangTidy,
}:

let
  llvm = pkgs.llvmPackages_22;
  scopeJson = pkgs.writeText "analysis-scope.json" (builtins.toJSON scope);
  scopeFullJson = pkgs.writeText "analysis-scope-full.json" (builtins.toJSON scopeFull);

  # The thread-escape check runs on every src/ TU that mentions a scheduling
  # API (a text prefilter), not only the default scope.
  threadScopeJson = pkgs.writeText "thread-escape-scope.json" (
    builtins.toJSON {
      include = [ "src/" "programs/" ];
      inherit (scope) exclude;
    }
  );

  driver = ../drivers;

  mkToolWith =
    scope: name: mode: args: inputs:
    let
      runner = pkgs.writeShellApplication {
        name = "run-${name}";
        runtimeInputs = [ pkgs.python3 pkgs.coreutils ] ++ inputs;
        text = ''
          python3 ${driver}/tu-driver.py ${mode} "$1" "$2" ${scope} ${lib.escapeShellArgs args}
        '';
      };
    in
    analysisLib.mkCompileDbReport name runner compileDb;
  mkTool = mkToolWith scopeJson;

  mkNolintToolWith =
    scope: name: args:
    let
      runner = pkgs.writeShellApplication {
        name = "run-${name}";
        runtimeInputs = [ pkgs.python3 pkgs.coreutils llvm.clang-tools nolintAudit ];
        text = ''
          python3 ${driver}/tu-driver.py clang-tidy "$1" "$2" ${scope} ${lib.escapeShellArgs args}
          nolint-audit classify "$1/nolint-index.tsv" "$2/unique.txt" "$2/hidden"
        '';
      };
    in
    analysisLib.mkCompileDbReport name runner compileDbNolint;
  mkNolintTool = mkNolintToolWith scopeJson;

  pythonClang = pkgs.python3.withPackages (p: [ p.libclang ]);

  escapeFlags = [
    "-Wno-everything"
    "-Wdangling"
    "-Wdangling-gsl"
    "-Wdangling-field"
    "-Wdangling-initializer-list"
    "-Wdangling-assignment"
    "-Wdangling-assignment-gsl"
    "-Wdangling-capture"
    "-Wreturn-stack-address"
    "-Wreturn-local-addr"
    "-Xclang"
    "-fexperimental-lifetime-safety"
    "-Wexperimental-lifetime-safety"
  ];

  escapeRunner = pkgs.writeShellApplication {
    name = "run-escape-clang";
    runtimeInputs = [ pkgs.python3 pkgs.coreutils pythonClang ];
    text = ''
      db="$1"
      output_dir="$2"
      mkdir -p "$output_dir/lifetime" "$output_dir/thread"

      python3 ${driver}/tu-driver.py escape "$db" "$output_dir/lifetime" ${scopeJson} \
        ${lib.escapeShellArgs escapeFlags}
      ${pythonClang}/bin/python3 ${driver}/thread-escape.py "$db" "$output_dir/thread" \
        ${lib.getLib llvm.libclang}/lib/libclang.so ${threadScopeJson}

      cat "$output_dir/lifetime/unique.txt" "$output_dir/thread/unique.txt" \
        > "$output_dir/unique.txt"
      {
        echo "=== clang lifetime / dangling diagnostics ($(cat "$output_dir/lifetime/coverage.txt" | head -1)) ==="
        cat "$output_dir/lifetime/unique.txt"
        echo ""
        echo "=== thread-job escape ($(cat "$output_dir/thread/coverage.txt" | head -1)) ==="
        cat "$output_dir/thread/unique.txt"
      } > "$output_dir/report.txt"
      wc -l < "$output_dir/unique.txt" | tr -d ' ' > "$output_dir/count.txt"
      grep -oE '\[[A-Za-z0-9_.,=+-]+\]$' "$output_dir/unique.txt" | sort | uniq -c | sort -rn \
        > "$output_dir/by-check.txt" || true
      echo "escape-clang: $(cat "$output_dir/count.txt") findings"
    '';
  };

  # The clang-analyzer checker set, shared by the default-scope and the
  # full-tree runs.
  analyzerArgs = [
    "-Wno-everything"
    "-Xanalyzer"
    "-analyzer-output=text"
    "-Xanalyzer"
    # clang 22 names: `security` includes `security.ArrayBound` (formerly
    # alpha.security.ArrayBoundV2). Alpha checkers marked "development only"
    # are left out.
    "-analyzer-checker=core,cplusplus,deadcode,unix,security,nullability,optin.cplusplus,optin.portability,alpha.cplusplus.DeleteWithNonVirtualDtor,alpha.cplusplus.InvalidatedIterator,alpha.cplusplus.MismatchedIterator,alpha.unix.cstring.BufferOverlap,alpha.unix.cstring.UninitializedRead"
    # Required by the iterator checkers.
    "-Xanalyzer"
    "-analyzer-config"
    "-Xanalyzer"
    "aggressive-binary-operation-simplification=true"
    "-Xanalyzer"
    "-analyzer-disable-checker=security.insecureAPI.DeprecatedOrUnsafeBufferHandling,optin.cplusplus.UninitializedObject"
  ];
in
{
  clang-tidy = mkTool "clang-tidy" "clang-tidy" [
    "--config-file=${../configs/clang-tidy.yaml}"
  ] [ llvm.clang-tools ];

  clang-analyzer = mkTool "clang-analyzer" "analyzer" analyzerArgs [ ];

  # The same path-sensitive analyser over every ClickHouse TU
  # (../scope-full.nix), for the analyser half of the full NOLINT audit.
  clang-analyzer-full = mkToolWith scopeFullJson "clang-analyzer-full" "analyzer" analyzerArgs [ ];

  escape-clang = analysisLib.mkCompileDbReport "escape-clang" escapeRunner compileDb;

  # NOLINT audit: clang-tidy on the tree with every marker removed
  # (../compile-db-nolint.nix), then keep only findings on lines a marker
  # covered. Output adds hidden.txt, bare-nolint-suggest.txt and summary.txt
  # under $out/hidden/.
  clang-tidy-nolint = mkNolintTool "clang-tidy-nolint" [
    "--config-file=${../configs/clang-tidy.yaml}"
  ];
  # The repo's own .clang-tidy: shows which check each bare NOLINT really
  # hides, or that it hides nothing.
  clang-tidy-repo-nolint = mkNolintTool "clang-tidy-repo-nolint" [
    "--config-file=${repoClangTidy}"
    "--warnings-as-errors=-*"
  ];

  # The full-tree NOLINT audit: the same two runs over every ClickHouse TU
  # (../scope-full.nix) instead of the default scope. Markers live in every
  # module, and a marker in a header is only reported by a TU that includes
  # it, so marker coverage needs the whole tree. Hours for the bug config,
  # most of a day for the repo one; that is why these are separate targets
  # and `analysis-nolint` keeps the default scope.
  clang-tidy-nolint-full = mkNolintToolWith scopeFullJson "clang-tidy-nolint-full" [
    "--config-file=${../configs/clang-tidy.yaml}"
  ];
  clang-tidy-repo-nolint-full = mkNolintToolWith scopeFullJson "clang-tidy-repo-nolint-full" [
    "--config-file=${repoClangTidy}"
    "--warnings-as-errors=-*"
  ];
}
