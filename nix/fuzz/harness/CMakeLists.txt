# Harnesses from nix/fuzz/harness/, copied to src/IO/fuzzers/ by the nix
# fuzz build (nix/fuzz/default.nix). Same shape as the in-tree fuzzers.
clickhouse_add_executable(read_helpers_fuzzer read_helpers_fuzzer.cpp)
target_link_libraries(read_helpers_fuzzer PRIVATE dbms)
