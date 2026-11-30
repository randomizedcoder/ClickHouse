# nix develop: the ClickHouse toolchain plus every analysis and fuzzing tool.
#
# Builds in the shell use the usual workflow (`cmake -B build -G Ninja
# -DDISABLE_HERMETIC_BUILD=ON ...`) against an initialised checkout
# (`git submodule update --init`); the flake builds do not need one.
#
{ pkgs, clickhouse }:

(pkgs.mkShell.override { stdenv = clickhouse.stdenv; }) {
  name = "clickhouse-analysis";

  packages = with pkgs; [
    cmake
    ninja
    python3
    perl
    nasm
    yasm
    clickhouse.llvm.lld
    clickhouse.llvm.clang-tools
    clickhouse.llvm.llvm

    cppcheck
    flawfinder
    semgrep
    shellcheck
    (python3.withPackages (p: [ p.libclang ]))
    jq
  ];

  SEMGREP_ENABLE_VERSION_CHECK = "0";
  SEMGREP_SEND_METRICS = "off";

  shellHook = ''
    echo "ClickHouse analysis shell. Targets: see the header of flake.nix."
  '';
}
