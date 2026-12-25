//! A thread's history as the desktop tells it, made into the entries of a chat: what was said, the steps between,
//! the files a turn changed.
use crate::api::types::*;
use crate::json::*;
use serde_json::Value;

pub fn head(v: &Value) -> ThreadHead {
    let parent = |k: &str, side| {
        some(&v[k], "parentId").map(|id| Parent {
            id,
            title: text(&v[k], "parentTitle"),
            side,
        })
    };
    ThreadHead {
        id: text(v, "id"),
        title: text(v, "title"),
        cwd: text(v, "cwd"),
        branch: text(v, "branch"),
        working: yes(&v["working"]),
        starting: yes(&v["starting"]),
        since: int(&v["since"]),
        label: text(v, "label"),
        ask: ask(&v["ask"]),
        picks: {
            let o = &v["opts"];
            Picks {
                harness: text(o, "harness"),
                model: text(o, "model"),
                effort: text(o, "effort"),
                access: text(o, "access"),
                model_name: text(o, "modelName"),
            }
        },
        agent: text(v, "agent"),
        queued: list(&v["queued"])
            .iter()
            .map(|q| Queued {
                id: text(q, "id"),
                text: text(q, "text"),
                send_at: int(&q["sendAt"]),
            })
            .collect(),
        queue_paused: yes(&v["queuePaused"]),
        pinned: yes(&v["pinned"]),
        settled: yes(&v["settled"]),
        interrupted: yes(&v["interrupted"]),
        fork_of: some(v, "forkOf"),
        parent: parent("side", true).or_else(|| parent("subagent", false)),
        sides: list(&v["sides"])
            .iter()
            .map(|s| Side {
                id: text(s, "id"),
                title: text(s, "title"),
                state: text(s, "state"),
            })
            .collect(),
        brought_back: v["bringBack"]
            .is_object()
            .then(|| text(&v["bringBack"], "title")),
        tasks: list(&v["tasks"])
            .iter()
            .map(|t| {
                let (session, call) = (text(t, "sessionId"), text(t, "toolUseId"));
                let own = yes(&t["delegated"]);
                let sub =
                    ((own || t["kind"] == "subagent") && !session.is_empty() && !call.is_empty())
                        .then(|| SubRef {
                            call,
                            harness: some(t, "harness").unwrap_or(text(&v["opts"], "harness")),
                            session,
                            title: text(t, "description"),
                            model: String::new(),
                            delegated: own,
                            since: text(t, "startedAt"),
                            status: "running".into(),
                        });
                Task {
                    id: text(t, "id"),
                    description: text(t, "description"),
                    started_at: time(&t["startedAt"]),
                    sub,
                }
            })
            .collect(),
        procs: list(&v["procs"])
            .iter()
            .map(|p| Proc {
                pid: int(&p["pid"]),
                command: text(p, "command"),
                urls: strings(&p["urls"]),
            })
            .collect(),
    }
}
fn ask(a: &Value) -> Option<Ask> {
    a.is_object().then(|| Ask {
        id: text(a, "id"),
        question: text(a, "question"),
        detail: strings(&a["detail"]),
        multi: yes(&a["multi"]),
        options: list(&a["options"])
            .iter()
            .map(|o| AskOption {
                label: text(o, "label"),
                desc: text(o, "desc"),
                submit: yes(&o["submit"]),
                input: yes(&o["input"]),
                checked: yes(&o["checked"]),
            })
            .collect(),
    })
}

fn blank(kind: EntryKind, key: String, at: i64) -> Entry {
    Entry {
        kind,
        key,
        at,
        text: String::new(),
        images: vec![],
        answers: vec![],
        pending: false,
        steered: false,
        blocks: vec![],
        fork: None,
        steps: vec![],
        files: vec![],
        tag: String::new(),
        status: String::new(),
    }
}

pub fn entries(v: &Value) -> Vec<Entry> {
    let mut out: Vec<Entry> = vec![];
    let mut turn: Vec<FileChange> = vec![]; // what the running turn changed so far
    let mut last = String::new();
    for (s, seg) in list(&v["segments"]).iter().enumerate() {
        let harness = text(seg, "harness");
        if !last.is_empty() && harness != last {
            close(&mut out, &mut turn);
            let mut e = blank(EntryKind::Handover, format!("{s}:agent"), 0);
            e.tag = harness.clone();
            out.push(e);
        }
        last = harness.clone();
        let trimmed = int(&seg["trimmed"]);
        if trimmed > 0 {
            let mut e = blank(EntryKind::Trimmed, format!("{s}:trimmed"), 0);
            e.text = trimmed.to_string();
            out.push(e);
        }
        for (i, m) in list(&seg["items"]).iter().enumerate() {
            let item = i as i64 + trimmed;
            let (key, at) = (format!("{s}:{item}"), time(&m["ts"]));
            match m["role"].as_str().unwrap_or("") {
                "user" => {
                    close(&mut out, &mut turn);
                    out.push(user(m, key, at));
                }
                "assistant" => {
                    let t = text(m, "text");
                    if t.trim().is_empty() {
                        continue;
                    }
                    let mut e = blank(EntryKind::Reply, key, at);
                    e.blocks = blocks(&t);
                    e.text = t;
                    e.fork = Some(ForkPoint {
                        segment: s as i64,
                        item,
                    });
                    out.push(e);
                }
                "thinking" | "tool" if m["qa"].is_array() => {
                    let mut e = blank(EntryKind::Questions, key, at);
                    e.answers = list(&m["qa"])
                        .iter()
                        .map(|q| Answered {
                            question: text(q, "question"),
                            answer: text(q, "answer"),
                        })
                        .collect();
                    out.push(e);
                }
                "thinking" | "tool" => {
                    let step = step(m, seg, &harness);
                    for f in &step.files {
                        merge(&mut turn, f);
                    }
                    match out.last_mut().filter(|e| e.kind == EntryKind::Steps) {
                        Some(e) => e.steps.push(step),
                        None => {
                            let mut e = blank(EntryKind::Steps, key, at);
                            e.steps.push(step);
                            out.push(e);
                        }
                    }
                }
                "event" => {
                    let mut e = blank(EntryKind::Event, key, at);
                    (e.tag, e.status) = (text(m, "kind"), text(m, "status"));
                    // A compacted conversation's summary is the agent's note to itself.
                    e.text = if e.tag == "compact" {
                        String::new()
                    } else {
                        some(m, "title").unwrap_or(text(m, "text"))
                    };
                    out.push(e);
                }
                _ => {}
            }
        }
    }
    if !yes(&v["working"]) {
        close(&mut out, &mut turn);
    }
    for (i, x) in list(&v["errors"]).iter().enumerate() {
        let at = time(&x["at"]);
        let mut e = blank(EntryKind::Error, format!("error:{at}:{i}"), at);
        e.text = text(x, "message");
        // Where it happened; entries without a time stay with what is before them.
        let i = out
            .iter()
            .rposition(|o| o.at > 0 && o.at <= at)
            .map_or(if out.is_empty() { 0 } else { out.len() }, |i| i + 1);
        out.insert(i, e);
    }
    for (i, p) in list(&v["pending"]).iter().enumerate() {
        let mut e = user(p, format!("pending:{}:{i}", int(&p["at"])), int(&p["at"]));
        e.pending = true;
        e.steered = yes(&p["steer"]);
        if yes(&p["resume"]) {
            e.text = "Continue".into();
        }
        out.push(e);
    }
    out
}
/// The end of a turn: what it did to files, in one place.
fn close(out: &mut Vec<Entry>, turn: &mut Vec<FileChange>) {
    if turn.is_empty() {
        return;
    }
    let (key, at) = out
        .last()
        .map_or_else(Default::default, |e| (e.key.clone(), e.at));
    let mut e = blank(EntryKind::Changes, format!("{key}:changes"), at);
    e.files = std::mem::take(turn);
    out.push(e);
}
fn merge(l: &mut Vec<FileChange>, f: &FileChange) {
    match l.iter_mut().find(|x| x.path == f.path) {
        Some(x) => {
            x.added += f.added;
            x.removed += f.removed;
            if !f.patch.is_empty() {
                if !x.patch.is_empty() {
                    x.patch.push('\n');
                }
                x.patch += &f.patch;
            }
        }
        None => l.push(f.clone()),
    }
}

fn user(m: &Value, key: String, at: i64) -> Entry {
    let mut e = blank(EntryKind::User, key, at);
    let (said, answers) = answered(&text(m, "text"));
    let (said, named) = pictures(&said);
    // The transcript's own copies are the same pictures once more.
    let own: Vec<String> = list(&m["images"])
        .iter()
        .filter_map(|i| i.as_str().map(str::to_owned).or_else(|| some(i, "path")))
        .collect();
    let images = if own.is_empty() { named } else { own };
    (e.text, e.answers, e.images, e.steered) = (said, answers, images, yes(&m["steered"]));
    e
}
/// What a live block sent: its message, and the form's values in a fence after it.
fn answered(t: &str) -> (String, Vec<Answered>) {
    let Some((said, rest)) = t.split_once("```openui-action\n") else {
        return (t.trim().to_owned(), vec![]);
    };
    let (body, after) = rest.split_once("\n```").unwrap_or((rest, ""));
    let v: Value = serde_json::from_str(body).unwrap_or_default();
    let flat = |x: &Value| match x {
        Value::String(s) => s.clone(),
        Value::Array(a) => a
            .iter()
            .map(|x| x.as_str().map_or(x.to_string(), str::to_owned))
            .collect::<Vec<_>>()
            .join(", "),
        Value::Null => String::new(),
        x => x.to_string(),
    };
    let mut l: Vec<Answered> = list(&v["answers"])
        .iter()
        .filter(|p| p.is_array())
        .map(|p| Answered {
            question: flat(&p[0]),
            answer: flat(&p[1]),
        })
        .collect();
    if l.is_empty() {
        l = v["values"]
            .as_object()
            .into_iter()
            .flatten()
            .map(|(k, x)| Answered {
                question: k.clone(),
                answer: flat(x),
            })
            .collect();
    }
    l.retain(|a| !a.answer.is_empty());
    (
        format!("{}{}", said.trim(), after.trim_end())
            .trim()
            .to_owned(),
        l,
    )
}
/// The desktop puts sent pictures into the text as paths of its own folder: out of the text, into the pictures.
fn pictures(t: &str) -> (String, Vec<String>) {
    if !t.contains(".terminalvibe") {
        return (t.to_owned(), vec![]);
    }
    let (mut kept, mut found, mut rest) = (String::new(), vec![], t);
    while !rest.is_empty() {
        let start = rest
            .find(|c: char| !c.is_whitespace())
            .unwrap_or(rest.len());
        kept += &rest[..start];
        rest = &rest[start..];
        let Some(first) = rest.chars().next() else {
            break;
        };
        // A path with spaces stands in quotes.
        let (word, len) = match (matches!(first, '"' | '\''))
            .then(|| rest[1..].find(first))
            .flatten()
        {
            Some(end) => (&rest[1..=end], end + 2),
            None => {
                let end = rest.find(char::is_whitespace).unwrap_or(rest.len());
                (&rest[..end], end)
            }
        };
        if word.contains(".terminalvibe") && word.contains(['/', '\\']) && picture(word) {
            found.push(word.to_owned());
        } else {
            kept += &rest[..len];
        }
        rest = &rest[len..];
    }
    (kept.trim().to_owned(), found)
}
pub fn picture(p: &str) -> bool {
    p.rsplit_once('.').is_some_and(|(_, e)| {
        ["png", "jpg", "jpeg", "gif", "webp", "bmp"].contains(&&*e.to_ascii_lowercase())
    })
}

fn step(m: &Value, seg: &Value, harness: &str) -> Step {
    if m["role"] == "thinking" {
        let t = text(m, "text");
        return Step {
            kind: StepKind::Thinking,
            name: "Thinking".into(),
            summary: t
                .split_whitespace()
                .collect::<Vec<_>>()
                .join(" ")
                .chars()
                .take(160)
                .collect(),
            detail: t,
            output: String::new(),
            failed: false,
            running: false,
            files: vec![],
            sub: None,
        };
    }
    let (name, a) = (text(m, "name"), &m["agent"]);
    let sub = a
        .is_object()
        .then(|| {
            let other = some(a, "harness");
            SubRef {
                call: text(a, "toolUseId"),
                session: some(a, "sessionId").unwrap_or(if other.is_some() {
                    String::new()
                } else {
                    text(seg, "sessionId")
                }),
                title: some(a, "description").unwrap_or("Subagent".into()),
                model: text(a, "model"),
                delegated: other.is_some(),
                since: text(a, "since"),
                status: text(a, "status"),
                harness: other.unwrap_or(harness.into()),
            }
        })
        .filter(|s| !s.call.is_empty());
    let running = a["status"] == "running" || m["bg"]["status"] == "running";
    let summary = match &sub {
        Some(s) => s.title.clone(),
        None => text(m, "summary"),
    };
    Step {
        kind: if a.is_object() {
            StepKind::Agent
        } else {
            kind(&name)
        },
        name: short_name(&name),
        summary,
        detail: text(m, "detail"),
        output: text(m, "output"),
        failed: yes(&m["error"]) || a["status"] == "failed" || m["bg"]["status"] == "failed",
        running,
        files: list(&m["files"])
            .iter()
            .map(|f| FileChange {
                path: text(f, "path"),
                added: int(&f["add"]),
                removed: int(&f["del"]),
                patch: text(f, "patch"),
            })
            .collect(),
        sub,
    }
}
/// `mcp__github__get_issue` is `github get_issue` to a reader.
fn short_name(n: &str) -> String {
    match n.strip_prefix("mcp__") {
        Some(r) => r.replacen("__", " ", 1),
        None => n.to_owned(),
    }
}
/// The same words the desktop goes by for its icons.
fn kind(name: &str) -> StepKind {
    let n = name.to_lowercase();
    let has = |l: &[&str]| l.iter().any(|w| n.contains(w));
    if has(&[
        "view_image",
        "viewimage",
        "image_view",
        "imageview",
        "screenshot",
    ]) {
        StepKind::Look
    } else if has(&["browser"]) {
        StepKind::Web
    } else if has(&["bash", "shell", "exec", "command", "terminal"]) {
        StepKind::Command
    } else if has(&["read", "view", "cat"]) {
        StepKind::Read
    } else if has(&["edit", "write", "patch", "update", "create"]) {
        StepKind::Edit
    } else if has(&["grep", "glob", "search", "find", "list"]) {
        StepKind::Search
    } else if has(&["web", "fetch", "url"]) {
        StepKind::Web
    } else if has(&["task", "agent"]) {
        StepKind::Agent
    } else {
        StepKind::Tool
    }
}

/// A reply in parts: text, code, and the blocks the desktop draws live.
pub fn blocks(t: &str) -> Vec<Block> {
    let (mut out, mut words): (Vec<Block>, Vec<&str>) = (vec![], vec![]);
    let flush = |out: &mut Vec<Block>, words: &mut Vec<&str>| {
        let s = words.join("\n");
        if !s.trim().is_empty() {
            out.push(Block {
                kind: BlockKind::Text,
                text: s.trim_matches('\n').to_owned(),
                lang: String::new(),
                open: false,
            });
        }
        words.clear();
    };
    let mut lines = t.lines();
    while let Some(l) = lines.next() {
        let Some((mark, n, lang)) = fence(l) else {
            words.push(l);
            continue;
        };
        flush(&mut out, &mut words);
        let (mut body, mut open) = (vec![], true);
        for l in lines.by_ref() {
            let c = l.trim();
            if c.len() >= n && l.len() - l.trim_start().len() <= 3 && c.chars().all(|x| x == mark) {
                open = false;
                break;
            }
            body.push(l);
        }
        out.push(Block {
            kind: if lang == "openui" {
                BlockKind::Live
            } else {
                BlockKind::Code
            },
            text: body.join("\n"),
            lang,
            open,
        });
    }
    flush(&mut out, &mut words);
    out
}
/// The start of a fence: its mark, how many, and the language. Those deeper in, as in a list, stay with their text.
fn fence(l: &str) -> Option<(char, usize, String)> {
    let t = l.trim_start();
    if l.len() - t.len() > 1 {
        return None;
    }
    let mark = t.chars().next().filter(|c| matches!(c, '`' | '~'))?;
    let n = t.chars().take_while(|c| *c == mark).count();
    let info = &t[n..];
    (n >= 3 && !(mark == '`' && info.contains('`'))).then(|| {
        (
            mark,
            n,
            info.split_whitespace().next().unwrap_or("").to_lowercase(),
        )
    })
}

/// Where the two lists part: what is before is the same.
pub fn same(a: &[Entry], b: &[Entry]) -> usize {
    a.iter().zip(b).take_while(|(a, b)| a == b).count()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    use EntryKind::*;

    fn kinds(v: &Value) -> Vec<EntryKind> {
        entries(v).iter().map(|e| e.kind).collect()
    }

    #[test]
    fn a_turn() {
        let v = json!({ "segments": [{ "harness": "claude", "sessionId": "s1", "trimmed": 4, "items": [
            { "role": "user", "text": "fix it", "ts": "2026-01-01T00:00:00Z" },
            { "role": "thinking", "text": "let me\nsee" },
            { "role": "tool", "name": "Bash", "summary": "ls", "detail": "ls", "output": "a" },
            { "role": "tool", "name": "Edit", "summary": "a.rs", "files": [{ "path": "a.rs", "add": 1, "del": 0, "patch": "+x" }] },
            { "role": "assistant", "text": "Halfway" },
            { "role": "tool", "name": "Write", "summary": "a.rs", "files": [{ "path": "a.rs", "add": 2, "del": 1, "patch": "+y" }], "error": true },
            { "role": "assistant", "text": "Done" }] }] });
        let e = entries(&v);
        assert_eq!(
            e.iter().map(|e| e.kind).collect::<Vec<_>>(),
            [Trimmed, User, Steps, Reply, Steps, Reply, Changes]
        );
        assert_eq!(
            e[2].steps.iter().map(|s| s.kind).collect::<Vec<_>>(),
            [StepKind::Thinking, StepKind::Command, StepKind::Edit]
        );
        assert_eq!(e[2].steps[0].summary, "let me see");
        assert!(e[4].steps[0].failed);
        assert_eq!(
            e[5].fork,
            Some(ForkPoint {
                segment: 0,
                item: 10
            })
        );
        assert_eq!(
            e[6].files,
            [FileChange {
                path: "a.rs".into(),
                added: 3,
                removed: 1,
                patch: "+x\n+y".into()
            }]
        );
        // Still at it: the changes aren't summed up yet.
        let mut w = v.clone();
        w["working"] = json!(true);
        assert_eq!(kinds(&w).last(), Some(&Reply));
        assert_eq!(same(&e, &entries(&w)), 6);
    }
    #[test]
    fn another_agent_errors_and_pending() {
        let v = json!({ "segments": [
            { "harness": "claude", "items": [{ "role": "user", "text": "a", "ts": 10 }, { "role": "event", "kind": "compact", "text": "long", "ts": 20 }] },
            { "harness": "codex", "items": [{ "role": "assistant", "text": "b", "ts": 40 }] }],
            "errors": [{ "at": 30, "message": "limit" }], "pending": [{ "text": "c", "at": 50, "steer": true }] });
        let e = entries(&v);
        assert_eq!(
            e.iter().map(|e| (e.kind, &*e.text)).collect::<Vec<_>>(),
            [
                (User, "a"),
                (Event, ""),
                (Error, "limit"),
                (Handover, ""),
                (Reply, "b"),
                (User, "c")
            ]
        );
        assert!(e[5].pending && e[5].steered);
    }
    #[test]
    fn questions_and_subagents() {
        let v = json!({ "segments": [{ "harness": "claude", "sessionId": "s1", "items": [
            { "role": "tool", "name": "AskUserQuestion", "qa": [{ "question": "Which?", "answer": "A" }, { "question": "Why?", "answer": null }] },
            { "role": "tool", "name": "Agent", "summary": "x", "agent": { "toolUseId": "t1", "description": "Look around", "status": "running" } },
            { "role": "tool", "name": "mcp__terminalvibe__delegate_task", "agent": { "toolUseId": "t2", "harness": "codex", "sessionId": "c9", "description": "Review", "status": "completed", "since": 5 } }] }] });
        let e = entries(&v);
        assert_eq!(
            e[0].answers[1],
            Answered {
                question: "Why?".into(),
                answer: String::new()
            }
        );
        let s: Vec<_> = e[1].steps.iter().map(|s| s.sub.clone().unwrap()).collect();
        assert_eq!(
            (&*s[0].session, &*s[0].harness, s[0].delegated),
            ("s1", "claude", false)
        );
        assert_eq!(
            (&*s[1].session, &*s[1].harness, s[1].delegated, &*s[1].since),
            ("c9", "codex", true, "5")
        );
        assert!(e[1].steps[0].running && !e[1].steps[1].running);
    }
    #[test]
    fn what_was_sent() {
        let p = "/home/me/.terminalvibe/threads/a/photo.jpg";
        assert_eq!(
            pictures(&format!("look here {p}")),
            ("look here".into(), vec![p.into()])
        );
        assert_eq!(
            pictures("see '/home/my me/.terminalvibe/t/a b.png' ok"),
            (
                "see  ok".into(),
                vec!["/home/my me/.terminalvibe/t/a b.png".into()]
            )
        );
        assert_eq!(
            pictures("don't touch .terminalvibe/x.png or it's é").1,
            vec![".terminalvibe/x.png".to_owned()]
        );
        let (t, a) = answered("Submitted\n\n```openui-action\n{\"form\":\"f\",\"answers\":[[\"Name\",\"Ann\"],[\"Tags\",[\"a\",\"b\"]],[\"Empty\",\"\"]]}\n```");
        assert_eq!(t, "Submitted");
        assert_eq!(
            a,
            [
                Answered {
                    question: "Name".into(),
                    answer: "Ann".into()
                },
                Answered {
                    question: "Tags".into(),
                    answer: "a, b".into()
                }
            ]
        );
    }
    #[test]
    fn parts_of_a_reply() {
        let b = blocks(
            "Hi\n\n```rust\nfn a() {}\n```\nthen\n````md\n```\nin\n```\n````\n```openui\nroot = 1",
        );
        let l: Vec<_> = b
            .iter()
            .map(|b| (b.kind, &*b.lang, &*b.text, b.open))
            .collect();
        assert_eq!(
            l,
            [
                (BlockKind::Text, "", "Hi", false),
                (BlockKind::Code, "rust", "fn a() {}", false),
                (BlockKind::Text, "", "then", false),
                (BlockKind::Code, "md", "```\nin\n```", false),
                (BlockKind::Live, "openui", "root = 1", true)
            ]
        );
        // A fence in a list is the list's.
        assert_eq!(blocks("1. a\n   ```sh\n   ls\n   ```\n2. b").len(), 1);
        assert_eq!(blocks("```inline``` text").len(), 1);
    }
    #[test]
    fn the_head() {
        let h = head(
            &json!({ "id": "a", "title": "T", "ask": { "id": "q", "question": "Allow Bash?", "detail": ["ls"], "options": [{ "label": "Yes" }, { "label": "Type something", "input": true }] },
            "side": { "parentId": "p", "parentTitle": "Main" }, "tasks": [{ "id": "1", "description": "d", "kind": "subagent", "sessionId": "s", "toolUseId": "t", "startedAt": 7 }], "procs": [{ "pid": 5, "command": "vite", "urls": ["http://localhost:1"] }] }),
        );
        assert!(h.ask.unwrap().options[1].input);
        assert_eq!(
            h.parent,
            Some(Parent {
                id: "p".into(),
                title: "Main".into(),
                side: true
            })
        );
        assert_eq!(h.tasks[0].sub.as_ref().unwrap().call, "t");
        assert_eq!(h.procs[0].urls, ["http://localhost:1"]);
        assert_eq!(head(&json!({})).ask, None);
    }
}
