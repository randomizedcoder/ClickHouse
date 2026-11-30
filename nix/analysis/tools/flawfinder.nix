# flawfinder — CWE-tagged risky-call scan over src/, base/, programs/
# (no build needed).
#
{ pkgs, analysisLib }:

let
  runner = pkgs.writeShellApplication {
    name = "run-flawfinder";
    runtimeInputs = with pkgs; [ flawfinder coreutils gnugrep ];
    text = ''
      source_dir="$1"
      output_dir="$2"
      cd "$source_dir"

      flawfinder --minlevel=2 --columns --context --singleline \
        src base programs > "$output_dir/report.txt" 2>&1 || true
      flawfinder --minlevel=2 --dataonly --csv \
        src base programs > "$output_dir/report.csv" 2>/dev/null || true

      grep -oP 'Hits = \K[0-9]+' "$output_dir/report.txt" \
        > "$output_dir/count.txt" || echo 0 > "$output_dir/count.txt"
      grep -oE '\(([a-z]+)\) [A-Za-z_0-9]+:' "$output_dir/report.txt" \
        | sort | uniq -c | sort -rn > "$output_dir/by-check.txt" || true
      echo "flawfinder: $(cat "$output_dir/count.txt") hits (level >= 2)"
    '';
  };
in
analysisLib.mkSourceReport "flawfinder" runner
