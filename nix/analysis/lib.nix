# Shared helpers for analysis derivations.
#
# Every report derivation writes at least:
#   $out/report.txt   human-readable findings
#   $out/count.txt    one integer, read by the composite summaries
#
{ pkgs, lib, src }:

{
  # Tool that scans raw source. Runner receives: <source-dir> <output-dir>
  mkSourceReport =
    name: runner:
    pkgs.runCommand "analysis-${name}" { nativeBuildInputs = [ runner ]; } ''
      mkdir -p $out
      ${lib.getExe runner} ${src} $out
    '';

  # Tool that scans another source set (e.g. the shell scripts).
  mkReport =
    name: input: runner:
    pkgs.runCommand "analysis-${name}" { nativeBuildInputs = [ runner ]; } ''
      mkdir -p $out
      ${lib.getExe runner} ${input} $out
    '';

  # Tool that needs compile_commands.json.
  # Runner receives: <compile-db-dir> <output-dir>
  mkCompileDbReport =
    name: runner: compileDb:
    pkgs.runCommand "analysis-${name}" {
      nativeBuildInputs = [ runner ];
      requiredSystemFeatures = [ "big-parallel" ];
    } ''
      mkdir -p $out
      ${lib.getExe runner} ${compileDb} $out
    '';

  # Runner snippet: count unique "file:line:col: warning|error" lines in
  # report.txt. Headers are compiled once per TU, so raw counts overstate.
  countUnique = ''
    grep -E ': (warning|error): ' "$output_dir/report.txt" \
      | sort -u > "$output_dir/unique.txt" || true
    wc -l < "$output_dir/unique.txt" | tr -d ' ' > "$output_dir/count.txt"
  '';
}
