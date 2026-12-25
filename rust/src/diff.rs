//! A patch as rows with line numbers.
use crate::api::types::{DiffRow, RowKind};

pub fn rows(patch: &str) -> Vec<DiffRow> {
    // A new file's patch is only its lines: they count from 1.
    let (mut old, mut new) = (1u32, 1u32);
    let mut known = !patch.lines().any(|l| l.starts_with("@@")) && !patch.is_empty();
    let mut out = vec![];
    for l in patch.lines() {
        let mut add = |kind, line, text: &str| {
            out.push(DiffRow {
                kind,
                line,
                text: text.to_owned(),
            })
        };
        if l.starts_with("@@") {
            let at = starts(l);
            known = at.is_some();
            if let Some((o, n)) = at {
                (old, new) = (o, n);
            }
            add(RowKind::Hunk, 0, l);
            continue;
        }
        let no = |n: u32| if known { n } else { 0 };
        match l.as_bytes().first() {
            Some(b'+') => {
                add(RowKind::Added, no(new), &l[1..]);
                new += 1;
            }
            Some(b'-') if l == "-(file deleted)" => add(RowKind::Note, 0, "File deleted"),
            Some(b'-') => {
                add(RowKind::Removed, no(old), &l[1..]);
                old += 1;
            }
            Some(b' ') => {
                add(RowKind::Same, no(new), &l[1..]);
                old += 1;
                new += 1;
            }
            None => {
                add(RowKind::Same, no(new), "");
                old += 1;
                new += 1;
            }
            _ => add(RowKind::Note, 0, l.trim_start_matches(['\\', ' '])),
        }
    }
    out
}
/// `@@ -12,7 +12,9 @@` : 12 and 12.
fn starts(l: &str) -> Option<(u32, u32)> {
    let mut p = l.split_whitespace().skip(1);
    let mut n = |c: char| p.next()?.strip_prefix(c)?.split(',').next()?.parse().ok();
    Some((n('-')?, n('+')?))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn numbers_lines() {
        let r = rows("@@ -10,3 +20,3 @@ fn x\n a\n-b\n+c\n+d\n e\n\\ No newline at end of file\n… 5 more lines");
        let l: Vec<_> = r.iter().map(|r| (r.kind, r.line, &*r.text)).collect();
        use RowKind::*;
        assert_eq!(
            l,
            [
                (Hunk, 0, "@@ -10,3 +20,3 @@ fn x"),
                (Same, 20, "a"),
                (Removed, 11, "b"),
                (Added, 21, "c"),
                (Added, 22, "d"),
                (Same, 23, "e"),
                (Note, 0, "No newline at end of file"),
                (Note, 0, "… 5 more lines")
            ]
        );
        assert_eq!(
            rows("+one\n+two")
                .iter()
                .map(|r| r.line)
                .collect::<Vec<_>>(),
            [1, 2]
        );
        assert_eq!(rows("-(file deleted)")[0].kind, Note);
        assert_eq!(rows("@@\n+x")[1].line, 0); // Codex names no lines
        assert!(rows("").is_empty());
    }
}
