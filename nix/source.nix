# Source sets. Narrow filesets keep edits under nix/, docs/ or tests/queries/
# from rebuilding ClickHouse and re-running every analyser.
#
#   build   — what CMake and ninja need (contrib/ holds only the tracked
#             *-cmake wrappers; the submodules come from ./contrib)
#   code    — the C++ the source scanners read (no contrib)
#   scripts — shell scripts for shellcheck
#   sqlSeeds — SQL files seeding the parser fuzzers
#
{ lib, root }:

let
  fs = lib.fileset;

  exists = p: builtins.pathExists p;
  optional = p: lib.optional (exists p) p;
in
{
  build = fs.toSource {
    inherit root;
    fileset = fs.unions (
      [
        (root + "/CMakeLists.txt")
        (root + "/PreLoad.cmake")
        (root + "/CHANGELOG.md")
        (root + "/AUTHORS")
        (root + "/LICENSE")
        (root + "/cmake")
        (root + "/base")
        (root + "/src")
        (root + "/programs")
        (root + "/utils")
        (root + "/contrib")
        (root + "/tests/fuzz")
        (root + "/tests/lexer")
        (root + "/tests/config")
        (root + "/tests/ubsan_ignorelist.txt")
        (root + "/tests/tsan_ignorelist.txt")
      ]
      ++ optional (root + "/rust")
      ++ optional (root + "/packages")
    );
  };

  code = fs.toSource {
    inherit root;
    fileset = fs.unions [
      (root + "/src")
      (root + "/base")
      (root + "/programs")
    ];
  };

  # SQL seeds for the parser fuzzers: the oldest stateless tests.
  sqlSeeds = fs.toSource {
    inherit root;
    fileset = fs.fileFilter (f: f.hasExt "sql" && lib.hasPrefix "00" f.name) (
      root + "/tests/queries/0_stateless"
    );
  };

  scripts = fs.toSource {
    inherit root;
    fileset = fs.difference (fs.fileFilter (f: f.hasExt "sh") root) (
      fs.unions [
        (root + "/contrib")
        (root + "/tests/queries")
      ]
    );
  };
}
