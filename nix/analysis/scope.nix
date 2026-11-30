# Translation units the compile-DB tools analyse.
#
# A full ClickHouse compile DB has ~9000 TUs of heavy template C++; running
# clang-tidy, the static analyser and the lifetime checker over all of them
# takes most of a day. The default scope is the code that parses untrusted
# bytes (network protocols, formats, compression, SQL) plus the core
# utilities it relies on. Paths are prefixes relative to the source root.
#
# Override for a one-off run without editing this file:
#   nix build .#analysis-clang-tidy --override-input ... (or edit and rebuild)
#
{
  # Regex over the path relative to the source root (python `re.match`).
  include = [
    "src/IO/"
    "src/Compression/"
    "src/Parsers/"
    "src/Formats/"
    "src/Processors/Formats/"
    "src/Server/"
    "src/Client/"
    "src/Core/"
    "src/Common/"
    "src/DataTypes/Serializations/"
    "src/Columns/"
    "base/"
  ];

  exclude = [
    "src/Parsers/Prometheus/grammar/generated/"
    ".*/tests/"
    ".*/examples/"
    ".*/benchmarks/"
    ".*/fuzzers/"
  ];
}
