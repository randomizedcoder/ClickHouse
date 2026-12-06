# borrIR (github:fzakaria/borrir): an ownership and borrow checker for LLVM IR.
#
#   borrir           the default scope (../scope.nix)
#   borrir-full      every ClickHouse TU (../scope-full.nix)
#   borrir-selftest  ../borrir/fixtures; unlike a report, fails on a mismatch
#
# ../borrir/borrir-check.py says how a TU is checked and which codes count as
# findings. The driver is not in ../drivers: every compile-DB tool depends on
# that directory, so a change there runs all of them again.
#
{
  pkgs,
  lib,
  analysisLib,
  compileDb,
  scope,
  scopeFull,
  borrir,
}:

let
  # The compile DB's own clang writes the IR; opt must be the same version.
  llvm = pkgs.llvmPackages_22;

  runnerFor =
    name: scope:
    pkgs.writeShellApplication {
      name = "run-${name}";
      runtimeInputs = [ pkgs.python3 pkgs.coreutils pkgs.util-linux llvm.llvm ];
      text = ''
        export PYTHONPATH=${../drivers}
        python3 ${../borrir/borrir-check.py} "$1" "$2" \
          ${pkgs.writeText "${name}-scope.json" (builtins.toJSON scope)} ${lib.getExe borrir}
      '';
    };

  mkReport = name: scope: analysisLib.mkCompileDbReport name (runnerFor name scope) compileDb;

  fixtures = ../borrir/fixtures;
  selftestRunner = runnerFor "borrir-selftest" selftestScope;
  selftestScope = {
    include = [ "src/" ];
    exclude = [ ".*/tests/" ];
  };
in
{
  borrir = mkReport "borrir" scope;
  borrir-full = mkReport "borrir-full" scopeFull;

  borrir-selftest =
    pkgs.runCommand "analysis-borrir-selftest"
      {
        nativeBuildInputs = [ llvm.clang pkgs.jq pkgs.python3 ];
      }
      ''
        mkdir -p db $out
        cp -r ${fixtures}/tree db/tree
        cd db
        # -O2 -g: the driver must override the flags of the real build.
        jq -n --arg dir "$PWD" '[
          ("c_cases.c", "cases.cpp", "broken.cpp", "tests/excluded.cpp")
          | ($dir + "/tree/src/" + .) as $file
          | { directory: $dir, file: $file, arguments: [
                (if endswith(".c") then "clang" else "clang++" end),
                "-O2", "-g", "-o", "x.o", "-c", $file ] }
        ]' > compile_commands.json
        ${lib.getExe selftestRunner} . $out
        python3 ${../borrir/selftest.py} ${fixtures}/expected.json tree $out | tee $out/result.txt
      '';
}
