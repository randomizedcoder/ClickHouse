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
}:

let
  analysisLib = import ./lib.nix {
    inherit pkgs lib;
    src = source.code;
  };

  compileDb = import ./compile-db.nix { inherit pkgs lib clickhouse; };
  scope = import ./scope.nix;

  semgrep = import ./tools/semgrep.nix { inherit pkgs analysisLib; };
  dbTools = import ./tools/compile-db-tools.nix {
    inherit pkgs lib analysisLib compileDb scope;
  };

  tools = {
    flawfinder = import ./tools/flawfinder.nix { inherit pkgs analysisLib; };
    inherit (semgrep) semgrep escape-semgrep;
    shellcheck = import ./tools/shellcheck.nix {
      inherit pkgs analysisLib;
      scripts = source.scripts;
    };

    inherit (dbTools) clang-tidy clang-analyzer escape-clang;
    cppcheck = import ./tools/cppcheck.nix {
      inherit pkgs lib analysisLib compileDb scope;
    };

    sanitizers = import ./tools/sanitizers.nix { inherit pkgs clickhouse; };
  };

  composites = import ./composites.nix {
    inherit pkgs lib;
    reports = tools // {
      inherit (fuzz) fuzz-run;
    };
  };
in
{
  targets =
    lib.mapAttrs' (name: value: lib.nameValuePair "analysis-${name}" value) (tools // composites)
    // {
      analysis-compile-db = compileDb;
    };
}
