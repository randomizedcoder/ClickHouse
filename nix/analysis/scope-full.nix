# Every ClickHouse translation unit of the compile DB: src/, base/ and
# programs/, minus the directories the default scope excludes.
#
# Used by the *-nolint-full targets: the NOLINT audit is about markers, and
# markers live everywhere, so its coverage should be the whole tree — the
# default scope (./scope.nix) keeps the other tools fast. A full run is
# hours for the bug-finding clang-tidy config and most of a day for the
# repo's own .clang-tidy.
{
  # Regex over the path relative to the source root (python `re.match`).
  include = [
    "src/"
    "base/"
    "programs/"
  ];

  exclude = [
    "src/Parsers/Prometheus/grammar/generated/"
    ".*/tests/"
    ".*/examples/"
    ".*/benchmarks/"
    ".*/fuzzers/"
  ];
}
