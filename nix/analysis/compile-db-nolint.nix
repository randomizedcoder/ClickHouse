# The compile DB (./compile-db.nix) with every NOLINT marker removed.
#
# clang-tidy has no option to ignore NOLINT, so the audit runs it on this
# copy. Only the marker text is removed, never a line, so findings keep the
# line numbers of the real source.
#
# Output:
#   $out/tree                   copy of the configured tree, markers stripped
#   $out/compile_commands.json  paths rewritten to $out/tree
#   $out/nolint-index.tsv       path, first, last, marker line, checks (* = bare)
#                               for every line a marker covered, from the
#                               original tree
#
{ pkgs, compileDb, nolintAudit }:

let
  # The C/C++ files that can hold a marker. `--no-ignore`: the tree has
  # .gitignore files but no .git.
  listFiles = "rg --no-ignore -l0 -g '*.{h,hpp,cpp,c,cc,inc}' NOLINT src base programs";
in
pkgs.runCommand "clickhouse-compile-db-nolint"
  {
    nativeBuildInputs = [
      pkgs.ripgrep
      pkgs.jq
      nolintAudit
    ];
  }
  ''
    mkdir -p $out
    cp -a ${compileDb}/tree $out/tree
    chmod -R u+w $out/tree/src $out/tree/base $out/tree/programs

    (cd ${compileDb}/tree && ${listFiles}) | (cd ${compileDb}/tree && nolint-audit index) > $out/nolint-index.tsv
    (cd $out/tree && ${listFiles} | nolint-audit strip)

    left=$(cd $out/tree && { rg --no-ignore -l -g '*.{h,hpp,cpp,c,cc,inc}' '\bNOLINT(NEXTLINE|BEGIN|END)?\b' src base programs || true; } | wc -l)
    if [ "$left" != 0 ]; then
      echo "markers left in $left files"; exit 1
    fi

    jq --arg from "${compileDb}" --arg to "$out" \
      'map(.directory |= sub($from; $to) | .file |= sub($from; $to) | .command |= gsub($from; $to)
           | .output |= (if . then sub($from; $to) else . end))' \
      ${compileDb}/compile_commands.json > $out/compile_commands.json
  ''
