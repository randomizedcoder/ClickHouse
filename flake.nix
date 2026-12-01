#
# flake.nix — ClickHouse static analysis, escape analysis and fuzzing
#
# Thin orchestrator: every concern lives under ./nix/ (see ./nix/README.md).
# Reports land in ./result/<tool>/{report.txt,count.txt}; composites print a
# per-tool summary. Analysis never fails the build on findings.
#
# Static analysis tiers (each includes the one above it):
#   nix build .#analysis-quick      flawfinder, semgrep, shellcheck,
#                                   escape-semgrep                      (~2 min)
#   nix build .#analysis-standard   + clang-tidy, cppcheck, escape-clang
#                                   (scoped TUs, needs the compile DB)
#   nix build .#analysis-deep       + clang-analyzer, ASan/UBSan smoke run,
#                                   fuzz-run              (full builds, hours)
#
# Single tools:
#   nix build .#analysis-<tool>     flawfinder semgrep shellcheck
#                                   escape-semgrep escape-clang clang-tidy
#                                   cppcheck clang-analyzer sanitizers
#   nix build .#analysis-compile-db compile_commands.json + configured tree
#   nix build .#analysis-nolint     clang-tidy with NOLINT markers removed:
#                                  what each marker hides, over the default
#                                  scope
#   nix build .#analysis-nolint-full
#                                  the same audit over every ClickHouse TU
#                                  (src/, base/, programs/ minus tests);
#                                  hours to a day
#
# Fuzzing (libFuzzer + ASan + UBSan; ClickHouse's in-tree harnesses plus
# nix/fuzz/harness/):
#   nix build .#fuzz                build harnesses, seed corpora, dictionaries
#   nix build .#fuzz-run            bounded run (60s each), crashes + repros
#   nix run   .#fuzz -- 600         run every harness 600s; corpus kept in
#                                   ./fuzz-work (FUZZ_ONLY=lexer, FUZZ_JOBS)
#
# Other:
#   nix build .#clickhouse          RelWithDebInfo clickhouse
#   nix build .#clickhouse-asan     same, ASan + UBSan
#   nix run   .#update-contrib-lock regenerate nix/contrib/submodules.json
#   nix flake check                 quick tier
#   nix develop                     shell with every tool on PATH
#
{
  description = "ClickHouse — static analysis, escape analysis and fuzzing";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
    }:
    flake-utils.lib.eachSystem [ "x86_64-linux" "aarch64-linux" ] (
      system:
      let
        pkgs = import nixpkgs { inherit system; };
        inherit (nixpkgs) lib;

        aggregator = import ./nix {
          inherit pkgs lib;
          root = ./.;
        };
      in
      {
        inherit (aggregator)
          packages
          devShells
          checks
          apps
          ;
      }
    );
}
