//! nolint-audit: find what clang-tidy `NOLINT` markers hide.
//!
//! usage:
//!   rg -l0 NOLINT src base programs | nolint-audit index  > index.tsv
//!   rg -l0 NOLINT src base programs | nolint-audit strip
//!   nolint-audit classify index.tsv unique.txt OUT_DIR
//!
//! `index` and `strip` read a NUL- or newline-separated file list on stdin
//! and process the files in parallel. `strip` rewrites files in place.

use nolint_audit::{classify, format_range, index, parse_index, strip};
use std::io::{Read, Write};
use std::path::Path;
use std::{env, fs, process, thread};

fn file_list() -> Vec<String> {
    let mut input = String::new();
    std::io::stdin().read_to_string(&mut input).unwrap_or_else(|e| die(&format!("stdin: {e}")));
    input
        .split(['\0', '\n'])
        .filter(|s| !s.is_empty())
        .map(String::from)
        .collect()
}

fn die(msg: &str) -> ! {
    eprintln!("nolint-audit: {msg}");
    process::exit(1)
}

/// Runs `job` over `files` on all cores; results keep the input order.
fn parallel<T: Send>(files: &[String], job: impl Fn(&str) -> T + Sync) -> Vec<T> {
    let workers = thread::available_parallelism().map_or(4, |n| n.get());
    let chunk = files.len().div_ceil(workers).max(1);
    thread::scope(|s| {
        let handles: Vec<_> = files
            .chunks(chunk)
            .map(|part| s.spawn(|| part.iter().map(|f| job(f)).collect::<Vec<T>>()))
            .collect();
        handles.into_iter().flat_map(|h| h.join().expect("worker panicked")).collect()
    })
}

fn read(path: &str) -> String {
    let bytes = fs::read(path).unwrap_or_else(|e| die(&format!("{path}: {e}")));
    // No lossy fallback: `strip` writes the text back, and a lossy decode
    // would silently change the file.
    String::from_utf8(bytes).unwrap_or_else(|e| die(&format!("{path}: not UTF-8: {e}")))
}

fn main() {
    let args: Vec<String> = env::args().collect();
    match args.get(1).map(String::as_str) {
        Some("index") => {
            let files = file_list();
            let rows = parallel(&files, |f| {
                index(&read(f)).iter().map(|r| format_range(f, r)).collect::<Vec<_>>()
            });
            let mut out = std::io::BufWriter::new(std::io::stdout().lock());
            let mut n = 0;
            for row in rows.into_iter().flatten() {
                writeln!(out, "{row}").unwrap_or_else(|e| die(&format!("stdout: {e}")));
                n += 1;
            }
            eprintln!("index: {n} ranges in {} files", files.len());
        }
        Some("strip") => {
            let files = file_list();
            let changed = parallel(&files, |f| match strip(&read(f)) {
                Some(text) => {
                    fs::write(f, text).unwrap_or_else(|e| die(&format!("{f}: {e}")));
                    1
                }
                None => 0,
            });
            eprintln!("strip: rewrote {} of {} files", changed.iter().sum::<usize>(), files.len());
        }
        Some("classify") if args.len() == 5 => {
            let idx = parse_index(&read(&args[2]));
            let rep = classify(&idx, &read(&args[3]));
            let dir = Path::new(&args[4]);
            fs::create_dir_all(dir).unwrap_or_else(|e| die(&format!("{}: {e}", dir.display())));
            let write = |name: &str, lines: &[String]| {
                let body: String = lines.iter().map(|l| format!("{l}\n")).collect();
                fs::write(dir.join(name), body).unwrap_or_else(|e| die(&format!("{name}: {e}")));
            };
            let bare = rep.hidden.iter().filter(|l| l.starts_with("bare\t")).count();
            let stale = rep.suggest.iter().filter(|l| l.ends_with("\tnone-found")).count();
            write("hidden.txt", &rep.hidden);
            write("by-check.txt", &rep.by_check);
            write("bare-nolint-suggest.txt", &rep.suggest);
            write("count.txt", &[rep.hidden.len().to_string()]);
            let summary = vec![
                format!("hidden findings: {} ({bare} under a bare NOLINT)", rep.hidden.len()),
                format!("bare markers: {} ({stale} hide nothing in analysed files)", rep.suggest.len()),
            ];
            write("summary.txt", &summary);
            println!("{}", summary.join("\n"));
        }
        _ => die("usage: nolint-audit index|strip < FILES, or nolint-audit classify INDEX FINDINGS OUT_DIR"),
    }
}
