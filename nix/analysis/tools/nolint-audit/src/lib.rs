//! Index, strip and classify clang-tidy `NOLINT` markers.
//!
//! clang-tidy has no option to ignore `NOLINT`, so the audit removes the
//! markers from a copy of the tree, runs clang-tidy again, and keeps only the
//! findings on lines that a marker covered: those are the findings the
//! markers were hiding.
//!
//! Marker forms, as clang-tidy reads them (anywhere on the line):
//!   `NOLINT`                 this line
//!   `NOLINTNEXTLINE`         the next line
//!   `NOLINTBEGIN`/`NOLINTEND` every line from BEGIN to END
//! each optionally followed by `(check,glob-*,...)`. Without a list, or with
//! an empty one, the marker is "bare" and hides every check.

use std::collections::{BTreeMap, BTreeSet, HashMap};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Form {
    Same,
    NextLine,
    Begin,
    End,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Marker {
    pub form: Form,
    /// `None`: a bare marker, which hides every check.
    pub checks: Option<Vec<String>>,
    /// Byte range of the marker text in the line, for stripping.
    pub start: usize,
    pub end: usize,
}

fn is_ident(b: u8) -> bool {
    b.is_ascii_alphanumeric() || b == b'_'
}

/// All markers on one line.
pub fn parse_line(line: &str) -> Vec<Marker> {
    let b = line.as_bytes();
    let mut out = Vec::new();
    let mut i = 0;
    while let Some(off) = line[i..].find("NOLINT") {
        let start = i + off;
        let mut p = start + "NOLINT".len();
        i = p;
        if start > 0 && is_ident(b[start - 1]) {
            continue;
        }
        let rest = &line[p..];
        let form = if rest.starts_with("NEXTLINE") {
            p += "NEXTLINE".len();
            Form::NextLine
        } else if rest.starts_with("BEGIN") {
            p += "BEGIN".len();
            Form::Begin
        } else if rest.starts_with("END") {
            p += "END".len();
            Form::End
        } else {
            Form::Same
        };
        // `NOLINTED`, `NOLINTENDED`: a longer identifier, not a marker.
        if p < b.len() && is_ident(b[p]) {
            continue;
        }
        let mut checks = None;
        if p < b.len() && b[p] == b'(' {
            if let Some(close) = line[p..].find(')') {
                let list: Vec<String> = line[p + 1..p + close]
                    .split(',')
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(String::from)
                    .collect();
                if !list.is_empty() {
                    checks = Some(list);
                }
                p += close + 1;
            }
        }
        out.push(Marker { form, checks, start, end: p });
        i = p;
    }
    out
}

/// Lines `first..=last` (1-based) hidden by the marker on `marker_line`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Range {
    pub first: usize,
    pub last: usize,
    pub marker_line: usize,
    pub checks: Option<Vec<String>>,
}

/// Every range covered by a marker in one file.
pub fn index(text: &str) -> Vec<Range> {
    let lines: Vec<&str> = text.lines().collect();
    let n = lines.len();
    let mut out = Vec::new();
    let mut open: Vec<(usize, Option<Vec<String>>)> = Vec::new();
    for (idx, line) in lines.iter().enumerate() {
        let ln = idx + 1;
        for m in parse_line(line) {
            match m.form {
                Form::Same => out.push(Range { first: ln, last: ln, marker_line: ln, checks: m.checks }),
                Form::NextLine => {
                    if ln < n {
                        out.push(Range { first: ln + 1, last: ln + 1, marker_line: ln, checks: m.checks });
                    }
                }
                Form::Begin => open.push((ln, m.checks)),
                Form::End => {
                    // Close the innermost BEGIN with the same list, else the innermost one.
                    let pos = open.iter().rposition(|(_, c)| *c == m.checks).or(open.len().checked_sub(1));
                    if let Some(pos) = pos {
                        let (begin, checks) = open.remove(pos);
                        out.push(Range { first: begin, last: ln, marker_line: begin, checks });
                    }
                }
            }
        }
    }
    // An unmatched BEGIN is taken to run to the end of the file. That may
    // over-report, which is the safe side for an audit.
    for (begin, checks) in open {
        out.push(Range { first: begin, last: n.max(begin), marker_line: begin, checks });
    }
    out.sort_by_key(|r| (r.first, r.marker_line));
    out
}

/// The text with every marker token removed, or `None` when there is none.
/// Only the marker is removed, never a line, so line numbers stay the same.
pub fn strip(text: &str) -> Option<String> {
    let mut out = String::with_capacity(text.len());
    let mut changed = false;
    for line in text.split_inclusive('\n') {
        let markers = parse_line(line);
        if markers.is_empty() {
            out.push_str(line);
            continue;
        }
        changed = true;
        let mut pos = 0;
        for m in markers {
            out.push_str(&line[pos..m.start]);
            pos = m.end;
        }
        out.push_str(&line[pos..]);
    }
    changed.then_some(out)
}

/// `*` matches any run of characters, as in clang-tidy check globs.
pub fn glob_match(pattern: &str, name: &str) -> bool {
    let parts: Vec<&str> = pattern.split('*').collect();
    if parts.len() == 1 {
        return pattern == name;
    }
    let (first, last) = (parts[0], parts[parts.len() - 1]);
    if !name.starts_with(first) || name.len() < first.len() + last.len() || !name.ends_with(last) {
        return false;
    }
    let mut rest = &name[first.len()..name.len() - last.len()];
    for part in &parts[1..parts.len() - 1] {
        match rest.find(part) {
            Some(at) => rest = &rest[at + part.len()..],
            None => return false,
        }
    }
    true
}

/// One diagnostic line: `path:line:col: warning: message [check,...]`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Finding {
    pub path: String,
    pub line: usize,
    pub checks: Vec<String>,
}

/// clang-tidy names for the checks in the trailing `[...]`:
/// `-Wfoo` is `clang-diagnostic-foo`, and an analyser checker such as
/// `core.BitwiseShift` (no `-`) is `clang-analyzer-core.BitwiseShift`.
pub fn parse_finding(text: &str) -> Option<Finding> {
    let mut it = text.splitn(4, ':');
    let path = it.next()?.to_string();
    let line = it.next()?.parse().ok()?;
    let checks = match (text.rfind('['), text.ends_with(']')) {
        (Some(open), true) => text[open + 1..text.len() - 1]
            .split(',')
            .filter_map(|c| {
                if let Some(w) = c.strip_prefix("-W") {
                    Some(format!("clang-diagnostic-{w}"))
                } else if c.starts_with('-') || c.is_empty() {
                    None // e.g. `-warnings-as-errors`
                } else if !c.contains('-') {
                    Some(format!("clang-analyzer-{c}"))
                } else {
                    Some(c.to_string())
                }
            })
            .collect(),
        _ => Vec::new(),
    };
    Some(Finding { path, line, checks })
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum Label {
    /// Hidden by a bare marker: nobody chose to hide this check.
    Bare,
    /// Hidden by a marker that names this check: hidden on purpose.
    NamedMatch,
}

impl Label {
    pub fn as_str(self) -> &'static str {
        match self {
            Label::Bare => "bare",
            Label::NamedMatch => "named-match",
        }
    }
}

/// How a finding on `line` with `checks` was hidden, and by which marker line.
/// `None`: no marker hid it (the normal run reported it already).
pub fn label(ranges: &[Range], line: usize, checks: &[String]) -> Option<(Label, usize)> {
    let mut best: Option<(Label, usize)> = None;
    for r in ranges.iter().filter(|r| r.first <= line && line <= r.last) {
        let l = match &r.checks {
            None => Label::Bare,
            Some(globs) if checks.iter().any(|c| globs.iter().any(|g| glob_match(g, c))) => Label::NamedMatch,
            Some(_) => continue,
        };
        if best.is_none_or(|(b, _)| l < b) {
            best = Some((l, r.marker_line));
        }
    }
    best
}

/// One row of index.tsv: `path first last marker_line checks` (`*` = bare).
pub fn format_range(path: &str, r: &Range) -> String {
    let checks = r.checks.as_ref().map_or_else(|| "*".to_string(), |c| c.join(","));
    format!("{path}\t{}\t{}\t{}\t{checks}", r.first, r.last, r.marker_line)
}

pub fn parse_index(tsv: &str) -> HashMap<String, Vec<Range>> {
    let mut map: HashMap<String, Vec<Range>> = HashMap::new();
    for row in tsv.lines() {
        let f: Vec<&str> = row.split('\t').collect();
        if f.len() != 5 {
            continue;
        }
        let (Ok(first), Ok(last), Ok(marker_line)) = (f[1].parse(), f[2].parse(), f[3].parse()) else {
            continue;
        };
        let checks = (f[4] != "*").then(|| f[4].split(',').map(String::from).collect());
        map.entry(f[0].to_string()).or_default().push(Range { first, last, marker_line, checks });
    }
    map
}

/// The outputs of `classify`, as text.
#[derive(Debug, Default, PartialEq, Eq)]
pub struct Report {
    /// `label  path:marker_line  finding`, sorted.
    pub hidden: Vec<String>,
    /// `count  label  check`, most frequent first.
    pub by_check: Vec<String>,
    /// For each bare marker: the checks it really hides, `none-found` when
    /// its file had findings but none under the marker (likely stale), or
    /// `not-analysed` when its file had no findings at all.
    pub suggest: Vec<String>,
}

pub fn classify(index: &HashMap<String, Vec<Range>>, findings: &str) -> Report {
    let mut hidden = BTreeSet::new();
    let mut counts: BTreeMap<(Label, String), usize> = BTreeMap::new();
    let mut hides: BTreeMap<(String, usize), BTreeSet<String>> = BTreeMap::new();
    let mut seen_files = BTreeSet::new();
    for text in findings.lines() {
        let Some(f) = parse_finding(text) else { continue };
        seen_files.insert(f.path.clone());
        let Some(ranges) = index.get(&f.path) else { continue };
        let Some((l, marker)) = label(ranges, f.line, &f.checks) else { continue };
        hidden.insert(format!("{}\t{}:{}\t{}", l.as_str(), f.path, marker, text));
        for c in &f.checks {
            *counts.entry((l, c.clone())).or_default() += 1;
            if l == Label::Bare {
                hides.entry((f.path.clone(), marker)).or_default().insert(c.clone());
            }
        }
    }
    let mut by_check: Vec<_> = counts.into_iter().collect();
    by_check.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    let by_check = by_check.into_iter().map(|((l, c), n)| format!("{n:7}\t{}\t{c}", l.as_str())).collect();

    let mut bare: BTreeSet<(String, usize)> = BTreeSet::new();
    for (path, ranges) in index {
        for r in ranges.iter().filter(|r| r.checks.is_none()) {
            bare.insert((path.clone(), r.marker_line));
        }
    }
    let suggest = bare
        .into_iter()
        .map(|(path, line)| {
            let what = match hides.get(&(path.clone(), line)) {
                Some(checks) => format!("NOLINT({})", checks.iter().cloned().collect::<Vec<_>>().join(",")),
                None if seen_files.contains(&path) => "none-found".to_string(),
                None => "not-analysed".to_string(),
            };
            format!("{path}:{line}\t{what}")
        })
        .collect();
    Report { hidden: hidden.into_iter().collect(), by_check, suggest }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn r(first: usize, last: usize, marker_line: usize, checks: Option<&[&str]>) -> Range {
        Range { first, last, marker_line, checks: checks.map(|c| c.iter().map(|s| s.to_string()).collect()) }
    }

    struct IndexCase {
        description: &'static str,
        source: &'static str,
        expected: Vec<Range>,
    }

    #[test]
    fn index_table() {
        let cases = vec![
            // positive
            IndexCase { description: "bare NOLINT", source: "a\nx; // NOLINT\n", expected: vec![r(2, 2, 2, None)] },
            IndexCase {
                description: "named NOLINT with two checks",
                source: "x; // NOLINT(a-b, c-*)\n",
                expected: vec![r(1, 1, 1, Some(&["a-b", "c-*"]))],
            },
            IndexCase {
                description: "NOLINTNEXTLINE covers the next line",
                source: "// NOLINTNEXTLINE(x-y)\nx;\n",
                expected: vec![r(2, 2, 1, Some(&["x-y"]))],
            },
            IndexCase {
                description: "BEGIN/END range",
                source: "// NOLINTBEGIN\na\nb\n// NOLINTEND\nc\n",
                expected: vec![r(1, 4, 1, None)],
            },
            IndexCase {
                description: "named BEGIN/END nested in a bare one",
                source: "// NOLINTBEGIN\n// NOLINTBEGIN(a-b)\nx\n// NOLINTEND(a-b)\n// NOLINTEND\n",
                expected: vec![r(1, 5, 1, None), r(2, 4, 2, Some(&["a-b"]))],
            },
            // negative
            IndexCase { description: "no marker", source: "int x = 0;\n", expected: vec![] },
            IndexCase { description: "NOLINTED is a word, not a marker", source: "// NOLINTED\n", expected: vec![] },
            IndexCase { description: "XNOLINT is a word, not a marker", source: "XNOLINT\n", expected: vec![] },
            // boundary
            IndexCase { description: "NOLINTNEXTLINE on the last line", source: "a\n// NOLINTNEXTLINE", expected: vec![] },
            IndexCase { description: "empty NOLINT() is bare", source: "x; // NOLINT()\n", expected: vec![r(1, 1, 1, None)] },
            IndexCase {
                description: "unmatched BEGIN runs to the end of the file",
                source: "a\n// NOLINTBEGIN\nb\nc\n",
                expected: vec![r(2, 4, 2, None)],
            },
            IndexCase { description: "unmatched END is ignored", source: "// NOLINTEND\n", expected: vec![] },
            // corner
            IndexCase { description: "block comment", source: "x; /* NOLINT */\n", expected: vec![r(1, 1, 1, None)] },
            IndexCase {
                description: "marker followed by more comment",
                source: "x = (x << p); // NOLINT /// For binary suffixes\n",
                expected: vec![r(1, 1, 1, None)],
            },
            IndexCase {
                description: "unclosed paren is a bare marker",
                source: "x; // NOLINT(a-b\n",
                expected: vec![r(1, 1, 1, None)],
            },
            IndexCase { description: "CRLF line endings", source: "a\r\nx; // NOLINT\r\n", expected: vec![r(2, 2, 2, None)] },
        ];
        for c in cases {
            assert_eq!(index(c.source), c.expected, "{}", c.description);
        }
    }

    struct StripCase {
        description: &'static str,
        source: &'static str,
        expected: Option<&'static str>,
    }

    #[test]
    fn strip_table() {
        let cases = [
            // positive
            StripCase { description: "bare", source: "x; // NOLINT\n", expected: Some("x; // \n") },
            StripCase { description: "named", source: "x; // NOLINT(a-b,c)\n", expected: Some("x; // \n") },
            StripCase { description: "NEXTLINE", source: "// NOLINTNEXTLINE(a)\nx;\n", expected: Some("// \nx;\n") },
            StripCase {
                description: "BEGIN and END",
                source: "// NOLINTBEGIN\nx;\n// NOLINTEND\n",
                expected: Some("// \nx;\n// \n"),
            },
            // negative
            StripCase { description: "no marker: unchanged", source: "x;\n", expected: None },
            StripCase { description: "NOLINTED kept", source: "// NOLINTED\n", expected: None },
            // boundary
            StripCase { description: "empty file", source: "", expected: None },
            StripCase { description: "no final newline", source: "x; // NOLINT", expected: Some("x; // ") },
            // corner
            StripCase {
                description: "rest of the comment is kept",
                source: "x = (x << p); // NOLINT /// For binary suffixes\n",
                expected: Some("x = (x << p); //  /// For binary suffixes\n"),
            },
            StripCase { description: "block comment", source: "x; /* NOLINT */\n", expected: Some("x; /*  */\n") },
            StripCase { description: "two markers on a line", source: "a /* NOLINT */ b // NOLINT(x)\n", expected: Some("a /*  */ b // \n") },
        ];
        for c in cases {
            let got = strip(c.source);
            assert_eq!(got.as_deref(), c.expected, "{}", c.description);
            if let Some(out) = got {
                assert_eq!(out.lines().count(), c.source.lines().count(), "{}: line count", c.description);
                assert!(!out.contains("NOLINT"), "{}: marker left", c.description);
            }
        }
    }

    struct GlobCase {
        description: &'static str,
        pattern: &'static str,
        name: &'static str,
        expected: bool,
    }

    #[test]
    fn glob_table() {
        let cases = [
            GlobCase { description: "exact", pattern: "a-b", name: "a-b", expected: true },
            GlobCase { description: "prefix glob", pattern: "bugprone-*", name: "bugprone-empty-catch", expected: true },
            GlobCase { description: "different check", pattern: "a-b", name: "a-c", expected: false },
            GlobCase { description: "glob in the middle", pattern: "cert-*-cpp", name: "cert-err58-cpp", expected: true },
            GlobCase { description: "star alone", pattern: "*", name: "anything", expected: true },
            GlobCase { description: "too short for prefix and suffix", pattern: "ab*ba", name: "aba", expected: false },
        ];
        for c in cases {
            assert_eq!(glob_match(c.pattern, c.name), c.expected, "{}", c.description);
        }
    }

    struct FindingCase {
        description: &'static str,
        text: &'static str,
        expected: Option<(&'static str, usize, &'static [&'static str])>,
    }

    #[test]
    fn finding_table() {
        let cases = [
            FindingCase {
                description: "clang-tidy finding",
                text: "src/a.h:3:5: warning: msg [bugprone-x]",
                expected: Some(("src/a.h", 3, &["bugprone-x"])),
            },
            FindingCase {
                description: "analyser checker gets the clang-analyzer- prefix",
                text: "src/IO/ReadHelpers.h:2095:15: warning: Left shift overflows [core.BitwiseShift]",
                expected: Some(("src/IO/ReadHelpers.h", 2095, &["clang-analyzer-core.BitwiseShift"])),
            },
            FindingCase {
                description: "compiler warning maps to clang-diagnostic-",
                text: "src/a.cpp:1:1: warning: dangling [-Wdangling]",
                expected: Some(("src/a.cpp", 1, &["clang-diagnostic-dangling"])),
            },
            FindingCase {
                description: "-warnings-as-errors is dropped",
                text: "src/a.cpp:1:1: error: m [a-b,-warnings-as-errors]",
                expected: Some(("src/a.cpp", 1, &["a-b"])),
            },
            FindingCase { description: "not a finding", text: "== src/a.cpp (ok) ==", expected: None },
        ];
        for c in cases {
            let got = parse_finding(c.text);
            let want = c.expected.map(|(p, l, cs)| Finding {
                path: p.to_string(),
                line: l,
                checks: cs.iter().map(|s| s.to_string()).collect(),
            });
            assert_eq!(got, want, "{}", c.description);
        }
    }

    struct LabelCase {
        description: &'static str,
        ranges: Vec<Range>,
        line: usize,
        check: &'static str,
        expected: Option<(Label, usize)>,
    }

    #[test]
    fn label_table() {
        let cases = vec![
            // positive
            LabelCase {
                description: "bare marker hides any check",
                ranges: vec![r(5, 5, 5, None)],
                line: 5,
                check: "bugprone-x",
                expected: Some((Label::Bare, 5)),
            },
            LabelCase {
                description: "named marker hides its check",
                ranges: vec![r(5, 5, 5, Some(&["bugprone-*"]))],
                line: 5,
                check: "bugprone-x",
                expected: Some((Label::NamedMatch, 5)),
            },
            // negative
            LabelCase {
                description: "named marker, other check: already visible",
                ranges: vec![r(5, 5, 5, Some(&["cert-x"]))],
                line: 5,
                check: "bugprone-x",
                expected: None,
            },
            LabelCase {
                description: "line not covered",
                ranges: vec![r(5, 5, 5, None)],
                line: 6,
                check: "bugprone-x",
                expected: None,
            },
            // boundary
            LabelCase {
                description: "first line of a range",
                ranges: vec![r(3, 9, 3, None)],
                line: 3,
                check: "a-b",
                expected: Some((Label::Bare, 3)),
            },
            LabelCase {
                description: "last line of a range",
                ranges: vec![r(3, 9, 3, None)],
                line: 9,
                check: "a-b",
                expected: Some((Label::Bare, 3)),
            },
            // corner
            LabelCase {
                description: "bare wins over named on the same line",
                ranges: vec![r(1, 9, 1, Some(&["a-b"])), r(4, 4, 4, None)],
                line: 4,
                check: "a-b",
                expected: Some((Label::Bare, 4)),
            },
        ];
        for c in cases {
            assert_eq!(label(&c.ranges, c.line, &[c.check.to_string()]), c.expected, "{}", c.description);
        }
    }

    #[test]
    fn classify_end_to_end() {
        let tsv = [
            format_range("src/a.h", &r(10, 10, 10, None)),
            format_range("src/a.h", &r(20, 20, 20, None)),
            format_range("src/a.h", &r(30, 30, 30, Some(&["cert-x"]))),
            format_range("src/b.h", &r(1, 1, 1, None)),
        ]
        .join("\n");
        let index = parse_index(&tsv);
        let findings = "src/a.h:10:1: warning: m [bugprone-x]\n\
                        src/a.h:30:1: warning: m [bugprone-y]\n\
                        src/a.h:40:1: warning: m [bugprone-z]\n";
        let rep = classify(&index, findings);
        assert_eq!(rep.hidden, vec!["bare\tsrc/a.h:10\tsrc/a.h:10:1: warning: m [bugprone-x]".to_string()]);
        assert_eq!(rep.by_check, vec![format!("{:7}\tbare\tbugprone-x", 1)]);
        assert_eq!(
            rep.suggest,
            vec![
                "src/a.h:10\tNOLINT(bugprone-x)".to_string(),
                "src/a.h:20\tnone-found".to_string(),
                "src/b.h:1\tnot-analysed".to_string(),
            ]
        );
    }
}
