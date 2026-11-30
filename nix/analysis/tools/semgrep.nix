# semgrep — rule packs over src/, base/, programs/. Runs offline: local
# rules only, no registry, no metrics.
#
#   semgrep         ../rules/semgrep-clickhouse.yaml (untrusted sizes,
#                   unaligned loads, swallowed exceptions, ...)
#   escape-semgrep  ../rules/semgrep-escape.yaml (references escaping into
#                   threads, stored callbacks and return values)
#
{ pkgs, analysisLib }:

let
  mkSemgrep =
    name: rules:
    let
      runner = pkgs.writeShellApplication {
        name = "run-${name}";
        runtimeInputs = with pkgs; [ semgrep coreutils jq ];
        text = ''
          source_dir="$1"
          output_dir="$2"

          # semgrep loads a CA bundle at start-up even when fully offline.
          export HOME="$TMPDIR" SEMGREP_ENABLE_VERSION_CHECK=0 SEMGREP_SEND_METRICS=off
          export SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt
          cd "$source_dir"

          semgrep scan --config ${rules} --metrics=off --disable-version-check \
            --no-git-ignore --jobs "''${NIX_BUILD_CORES:-4}" --timeout 60 \
            --max-target-bytes 2000000 \
            --json --output "$output_dir/report.json" src base programs || true

          # A crash is not "0 findings".
          [ -s "$output_dir/report.json" ] || { echo "semgrep produced no report" >&2; exit 1; }
          jq -r '.results[] | "\(.path):\(.start.line):\(.start.col): \(.extra.severity | ascii_downcase): \(.extra.message | gsub("\n"; " ")) [\(.check_id | split(".") | last)]"' \
            "$output_dir/report.json" | sort > "$output_dir/report.txt"
          jq '.results | length' "$output_dir/report.json" > "$output_dir/count.txt"
          jq -r '.results | group_by(.check_id)[] | "\(length)\t\(.[0].check_id | split(".") | last)"' \
            "$output_dir/report.json" | sort -rn > "$output_dir/by-rule.txt" || true
          jq -r '.errors[] | "\(.type // "error"): \(.path // "") \(.message // "" | .[0:200])"' \
            "$output_dir/report.json" > "$output_dir/errors.txt" || true
          echo "${name}: $(cat "$output_dir/count.txt") findings, $(wc -l < "$output_dir/errors.txt") parse errors"
        '';
      };
    in
    analysisLib.mkSourceReport name runner;
in
{
  semgrep = mkSemgrep "semgrep" ../rules/semgrep-clickhouse.yaml;
  escape-semgrep = mkSemgrep "escape-semgrep" ../rules/semgrep-escape.yaml;
}
