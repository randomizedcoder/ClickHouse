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
#   nix build .#analysis-borrir     borrIR, an ownership checker for LLVM IR:
#                                  leaks, use after free, stack escapes
#                                  (default scope, not in a tier)
#   nix build .#analysis-borrir-full
#                                  the same over every ClickHouse TU
#   nix build .#analysis-borrir-selftest
#                                  its fixture table, fails on a mismatch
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
    # LLVM IR borrow checker (analysis-borrir), pinned by commit. It keeps its
    # own nixpkgs: that is what its CI tests.
    borrir.url = "github:fzakaria/borrir/83aa4a7ea86f4e1be4c52a43e42edc0415217c9f";
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
      borrir,
    }:
    flake-utils.lib.eachSystem [ "x86_64-linux" "aarch64-linux" ] (
      system:
      let
        pkgs = import nixpkgs { inherit system; };
        inherit (nixpkgs) lib;

        aggregator = import ./nix {
          inherit pkgs lib;
          root = ./.;
          borrir = borrir.packages.${system}.borrir;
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
