# Per-system aggregator: wires the ClickHouse builds, analysis and fuzzing
# modules into the flake's packages, apps, checks and devShells.
#
{
  pkgs,
  lib,
  root,
  borrir,
}:

let
  source = import ./source.nix { inherit lib root; };

  contrib = import ./contrib { inherit pkgs lib; };

  clickhouse = import ./clickhouse.nix {
    inherit pkgs lib contrib;
    src = source.build;
  };

  fuzz = import ./fuzz {
    inherit pkgs lib clickhouse;
    sqlSeeds = "${source.sqlSeeds}/tests/queries/0_stateless";
  };

  analysis = import ./analysis {
    inherit
      pkgs
      lib
      source
      clickhouse
      fuzz
      borrir
      ;
  };

  updateLock = pkgs.writeShellApplication {
    name = "update-contrib-lock";
    runtimeInputs = [
      pkgs.git
      pkgs.gawk
      pkgs.coreutils
      pkgs.gnugrep
    ];
    text = builtins.readFile ./contrib/update-lock.sh;
  };
in
{
  packages = analysis.targets // {
    default = clickhouse.release;
    clickhouse = clickhouse.release;
    clickhouse-asan = clickhouse.asan;
    clickhouse-contrib = contrib.tree;
    inherit (fuzz) fuzz fuzz-seeds fuzz-run;
  };

  apps = {
    fuzz = {
      type = "app";
      program = "${fuzz.fuzz}/bin/run-fuzzers";
    };
    update-contrib-lock = {
      type = "app";
      program = lib.getExe updateLock;
    };
  };

  # Cheap enough for `nix flake check`; everything that builds ClickHouse
  # stays opt-in.
  checks = {
    analysis-quick = analysis.targets.analysis-quick;
  };

  devShells.default = import ./devshell.nix { inherit pkgs clickhouse; };
}
