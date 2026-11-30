# shellcheck — tracked shell scripts outside contrib/ and tests/queries/.
#
# tests/queries/0_stateless/*.sh (5000+ files) already go through the
# style check in CI with its own exclusions, so they are left out. Severity
# "warning" and up.
#
{ pkgs, analysisLib, scripts }:

let
  runner = pkgs.writeShellApplication {
    name = "run-shellcheck";
    runtimeInputs = with pkgs; [ shellcheck coreutils findutils gnugrep gnused ];
    text = ''
      source_dir="$1"
      output_dir="$2"
      cd "$source_dir"

      find . -type f -name '*.sh' ! -path './contrib/*' ! -path './tests/queries/*' \
        | sed 's|^\./||' | sort > "$output_dir/files.txt"

      xargs -a "$output_dir/files.txt" \
        shellcheck --severity=warning --format=gcc \
        > "$output_dir/report.txt" 2>&1 || true

      grep -c ': \(warning\|error\):' "$output_dir/report.txt" \
        > "$output_dir/count.txt" || echo 0 > "$output_dir/count.txt"
      grep -oE '\[SC[0-9]+\]$' "$output_dir/report.txt" | sort | uniq -c | sort -rn \
        > "$output_dir/by-check.txt" || true
      echo "shellcheck: $(cat "$output_dir/count.txt") findings in $(wc -l < "$output_dir/files.txt") files"
    '';
  };
in
analysisLib.mkReport "shellcheck" scripts runner
