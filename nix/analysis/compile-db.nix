# compile_commands.json for the full ClickHouse build.
#
# Configures exactly like ../clickhouse.nix (CMAKE_EXPORT_COMPILE_COMMANDS)
# and then runs only the CMake custom commands that generate sources and
# headers (protobuf, embedded resources, config headers), so that most TUs
# compile without building ClickHouse itself.
#
# Output:
#   $out/tree/                   the configured source tree (contrib/ links
#                                into the store, build/ holds generated
#                                files), which every entry points into
#   $out/compile_commands.json   clang commands, paths rewritten to $out/tree
#   $out/generated.txt           custom-command outputs that were built
#
{ pkgs, lib, clickhouse }:

clickhouse.mkClickHouse {
  pname = "clickhouse-compile-db";

  extraCmakeFlags = [ "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON" ];
  extraNativeBuildInputs = [
    pkgs.jq
    pkgs.cpio
  ];

  buildPhase = ''
    runHook preBuild
    ninja -t targets all \
      | awk -F': ' '$2 == "CUSTOM_COMMAND" && $1 ~ /\.(h|hh|hpp|hxx|inc|def|c|cc|cpp|cxx)$/ { print $1 }' \
      | sort -u > generated.txt
    echo "generating $(wc -l < generated.txt) sources"
    xargs -a generated.txt ninja -k 0 > generate.log 2>&1 \
      || { tail -50 generate.log; echo "some generators failed, see generate.log"; }
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    srcdir=$(cd .. && pwd)
    mkdir -p $out/tree
    # Sources plus contrib symlinks; build/ keeps generated files only.
    (cd "$srcdir" && find . -path ./build -prune -o -print0 \
      | cpio -0pdm --quiet $out/tree)
    (cd "$srcdir/build" && find . -type f \
      ! -name '*.o' ! -name '*.a' ! -name '*.so' ! -name '*.ninja' ! -name '.ninja_*' \
      -print0 | cpio -0pdm --quiet $out/tree/build)
    jq --arg from "$srcdir" --arg to "$out/tree" \
      'map(.directory |= sub($from; $to) | .file |= sub($from; $to) | .command |= gsub($from; $to)
           | .output |= (if . then sub($from; $to) else . end))' \
      compile_commands.json > $out/compile_commands.json
    cp generated.txt generate.log $out/
    echo "compile_commands.json: $(jq length $out/compile_commands.json) entries"
    runHook postInstall
  '';
}
