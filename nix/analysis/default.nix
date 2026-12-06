# Analysis entry point. Exports a flat attrset of analysis-* targets:
#
#   analysis-<tool>        one report (see tools/)
#   analysis-compile-db    the compile_commands.json the DB tools share
#   analysis-{quick,standard,deep}  composites (composites.nix)
#
{
  pkgs,
  lib,
  source,
  clickhouse,
  fuzz,
  borrir,
}:

let
  analysisLib = import ./lib.nix {
    inherit pkgs lib;
    src = source.code;
  };

  compileDb = import ./compile-db.nix { inherit pkgs lib clickhouse; };
  scope = import ./scope.nix;
  scopeFull = import ./scope-full.nix;

  semgrep = import ./tools/semgrep.nix { inherit pkgs analysisLib; };
  nolintAudit = import ./tools/nolint-audit.nix { inherit pkgs; };
  compileDbNolint = import ./compile-db-nolint.nix { inherit pkgs compileDb nolintAudit; };

  dbTools = import ./tools/compile-db-tools.nix {
    inherit pkgs lib analysisLib compileDb scope compileDbNolint nolintAudit scopeFull;
    repoClangTidy = ../../.clang-tidy;
  };

  # Not in a tier: see tools/borrir.nix.
  borrirReports = import ./tools/borrir.nix {
    inherit pkgs lib analysisLib compileDb scope scopeFull borrir;
  };

  # The analyser runs as `clang --analyze`, which ignores NOLINT, so its
  # existing report only needs classifying: no new analysis run.
  analyzer-on-nolint = pkgs.runCommand "analysis-analyzer-on-nolint" {
    nativeBuildInputs = [ nolintAudit ];
  } ''
    nolint-audit classify ${compileDbNolint}/nolint-index.tsv ${dbTools.clang-analyzer}/unique.txt $out/hidden
    cp $out/hidden/count.txt $out/count.txt
  '';

  # The same classification for the full-tree analyser report
  # (tools/compile-db-tools.nix: clang-analyzer-full).
  analyzer-on-nolint-full = pkgs.runCommand "analysis-analyzer-on-nolint-full" {
    nativeBuildInputs = [ nolintAudit ];
  } ''
    nolint-audit classify ${compileDbNolint}/nolint-index.tsv ${dbTools.clang-analyzer-full}/unique.txt $out/hidden
    cp $out/hidden/count.txt $out/count.txt
  '';

  nolintReports = {
    inherit (dbTools) clang-tidy-nolint clang-tidy-repo-nolint;
    inherit (dbTools) clang-tidy-nolint-full clang-tidy-repo-nolint-full;
    inherit analyzer-on-nolint analyzer-on-nolint-full;
  };

  tools = {
    flawfinder = import ./tools/flawfinder.nix { inherit pkgs analysisLib; };
    inherit (semgrep) semgrep escape-semgrep;
    shellcheck = import ./tools/shellcheck.nix {
      inherit pkgs analysisLib;
      scripts = source.scripts;
    };

    inherit (dbTools) clang-tidy clang-analyzer clang-analyzer-full escape-clang;
    cppcheck = import ./tools/cppcheck.nix {
      inherit pkgs lib analysisLib compileDb scope;
    };

    sanitizers = import ./tools/sanitizers.nix { inherit pkgs clickhouse; };
  };

  composites = import ./composites.nix {
    inherit pkgs lib;
    reports = tools // nolintReports // {
      inherit (fuzz) fuzz-run;
    };
  };
in
{
  targets =
    lib.mapAttrs' (name: value: lib.nameValuePair "analysis-${name}" value) (tools // composites)
    // lib.mapAttrs' (name: value: lib.nameValuePair "analysis-${name}" value) (nolintReports // borrirReports)
    // {
      analysis-compile-db = compileDb;
      analysis-compile-db-nolint = compileDbNolint;
      analysis-nolint = composites.nolint;
      nolint-audit = nolintAudit;
    };
}
