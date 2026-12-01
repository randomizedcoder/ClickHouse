# Composite tiers. Each links its reports under $out/<tool> and writes
# summary.txt with the count from every report.
#
{ pkgs, lib, reports }:

let
  mkComposite =
    name: description: names:
    let
      drvs = lib.getAttrs names reports;
    in
    pkgs.runCommand "analysis-${name}" { } ''
      mkdir -p $out
      ${lib.concatMapStringsSep "\n" (t: "ln -s ${drvs.${t}} $out/${t}") names}
      {
        echo "=== ClickHouse analysis: ${name} ==="
        echo "${description}"
        echo ""
        ${lib.concatMapStringsSep "\n" (
          t: ''printf '%-24s %s\n' "${t}" "$(cat ${drvs.${t}}/hidden/count.txt 2>/dev/null || cat ${drvs.${t}}/count.txt 2>/dev/null || echo n/a)"''
        ) names}
        echo ""
        echo "Reports: result/<tool>/report.txt"
      } > $out/summary.txt
      cat $out/summary.txt
    '';

  quick = [
    "flawfinder"
    "semgrep"
    "escape-semgrep"
    "shellcheck"
  ];
  standard = quick ++ [
    "clang-tidy"
    "cppcheck"
    "escape-clang"
  ];
  deep = standard ++ [
    "clang-analyzer"
    "sanitizers"
    "fuzz-run"
  ];
in
{
  quick = mkComposite "quick" "Source scanners, no build." quick;
  standard = mkComposite "standard" "Plus compile-DB linters and clang lifetime/escape analysis (scoped TUs)." standard;
  # Not part of deep: two more clang-tidy runs (hours).
  nolint = mkComposite "nolint" "Findings hidden by NOLINT markers (count = hidden findings; see <tool>/hidden/)." [
    "clang-tidy-nolint"
    "clang-tidy-repo-nolint"
    "analyzer-on-nolint"
  ];
  # Not part of deep either: the same audit over every ClickHouse TU
  # (up to a day for the repo config, plus the full-tree analyser).
  nolint-full = mkComposite "nolint-full" "The NOLINT audit over every ClickHouse TU: src/, base/, programs/ minus tests (count = hidden findings; see <tool>/hidden/)." [
    "clang-tidy-nolint-full"
    "clang-tidy-repo-nolint-full"
    "analyzer-on-nolint-full"
  ];
  deep = mkComposite "deep" "Plus the path-sensitive analyser, ASan/UBSan smoke run and fuzzing." deep;
}
