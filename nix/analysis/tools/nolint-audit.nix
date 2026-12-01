# nolint-audit: index, strip and classify clang-tidy NOLINT markers.
# A std-only Rust tool; its table-driven tests run in checkPhase, so a broken
# parser fails here, before any clang-tidy time is spent.
{ pkgs }:

pkgs.rustPlatform.buildRustPackage {
  pname = "nolint-audit";
  version = "0.1.0";
  src = pkgs.lib.fileset.toSource {
    root = ./nolint-audit;
    fileset = pkgs.lib.fileset.unions [
      ./nolint-audit/Cargo.toml
      ./nolint-audit/Cargo.lock
      ./nolint-audit/src
    ];
  };
  cargoLock.lockFile = ./nolint-audit/Cargo.lock;
  meta.mainProgram = "nolint-audit";
}
