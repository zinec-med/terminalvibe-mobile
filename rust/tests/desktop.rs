//! Against the real desktop app, started by tool/e2e/desktop.sh. Without it (TV_E2E_URL isn't set) there is nothing to test.
use serde_json::{json, Value};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tv_link::api::types::*;
use tv_link::cache::Cache;
use tv_link::link::Link;
use tv_link::sync::{path, rows, Live};
use tv_link::term::{look, Term};

fn desktop() -> Option<Arc<Live>> {
    let Ok(url) = std::env::var("TV_E2E_URL") else {
        eprintln!("skipped: no TV_E2E_URL");
        return None;
    };
    Some(Live::start(
        Link::new(vec![url], std::env::var("TV_E2E_TOKEN").unwrap()),
        Cache::new("", "e2e"),
        "Desktop".into(),
    ))
}
fn folder() -> String {
    format!(
        "{}/home/projects/hello",
        std::env::var("TV_E2E_DIR").unwrap()
    )
}
fn until<T>(what: &str, f: impl Fn() -> Option<T>) -> T {
    let end = Instant::now() + Duration::from_secs(20);
    loop {
        if let Some(v) = f() {
            return v;
        }
        assert!(Instant::now() < end, "never came: {what}");
        std::thread::sleep(Duration::from_millis(30));
    }
}

/// A thread as Flutter keeps it: what is told is put onto what was there.
#[derive(Clone)]
struct Chat {
    live: Arc<Live>,
    id: String,
    now: Arc<Mutex<(Option<ThreadHead>, Vec<Entry>)>>,
}
impl Chat {
    fn new(live: &Arc<Live>) -> Chat {
        let id = live
            .post("/api/threads", &json!({ "cwd": folder() }))
            .unwrap()["id"]
            .as_str()
            .unwrap()
            .to_owned();
        Chat::of(live, id)
    }
    fn of(live: &Arc<Live>, id: String) -> Chat {
        let c = Chat {
            live: live.clone(),
            id: id.clone(),
            now: Arc::default(),
        };
        let now = c.now.clone();
        live.watch(
            id,
            Box::new(move |u| {
                let mut n = now.lock().unwrap();
                assert!(!u.gone);
                n.1.truncate(u.from as usize);
                n.1.extend(u.entries);
                n.0 = Some(u.head);
            }),
        );
        c
    }
    fn act(&self, a: &str, b: Value) -> Value {
        self.live.post(&path(&self.id, a), &b).unwrap()
    }
    fn say(&self, t: &str) {
        self.act("send", json!({ "text": t }));
    }
    fn head<T>(&self, what: &str, f: impl Fn(&ThreadHead) -> Option<T>) -> T {
        until(what, || self.now.lock().unwrap().0.as_ref().and_then(&f))
    }
    fn reply(&self, what: &str) -> Vec<Entry> {
        until(what, || {
            let n = self.now.lock().unwrap();
            (n.1.iter()
                .any(|e| e.kind == EntryKind::Reply && e.text.contains(what))
                && n.0.as_ref().is_some_and(|h| !h.working))
            .then(|| n.1.clone())
        })
    }
}

#[test]
fn a_chat() {
    let Some(d) = desktop() else { return };
    let c = Chat::new(&d);
    c.say("hello from the phone");
    let e = c.reply("You said: hello from the phone");
    assert_eq!(
        e.iter().map(|e| e.kind).collect::<Vec<_>>(),
        [EntryKind::User, EntryKind::Reply]
    );
    assert!(!e[0].pending && e[0].at > 1_700_000_000_000);

    c.say("edit the greeting");
    let e = c.reply("greets **Ann**");
    let steps = &e[3];
    assert_eq!(
        steps.steps.iter().map(|s| s.kind).collect::<Vec<_>>(),
        [
            StepKind::Thinking,
            StepKind::Read,
            StepKind::Edit,
            StepKind::Command
        ]
    );
    assert_eq!(steps.steps[3].output, "Hello, Ann");
    let changes = e.iter().find(|e| e.kind == EntryKind::Changes).unwrap();
    assert_eq!((changes.files[0].added, changes.files[0].removed), (1, 1));
    assert!(changes.files[0].path.ends_with("main.rs"));
    let reply = e.iter().rfind(|e| e.kind == EntryKind::Reply).unwrap();
    assert_eq!(
        reply.blocks.iter().map(|b| b.kind).collect::<Vec<_>>(),
        [BlockKind::Text, BlockKind::Code, BlockKind::Text]
    );

    // A file it names, and a fork from its reply.
    let f = c.act("chip-file", json!({ "path": "main.rs:2" }));
    assert_eq!(
        (
            f["line"].as_i64(),
            f["text"].as_str().unwrap().contains("println")
        ),
        (Some(2), true)
    );
    let at = reply.fork.clone().unwrap();
    let fork = Chat::of(
        &d,
        c.act("fork", json!({ "seg": at.segment, "item": at.item }))["id"]
            .as_str()
            .unwrap()
            .into(),
    );
    fork.reply("greets **Ann**");
    assert_eq!(fork.head("its origin", |h| h.fork_of.clone()), c.id);

    // The list knows it, and what is done to it there.
    c.act("act", json!({ "act": "rename", "value": "Greeting" }));
    c.act("act", json!({ "act": "pin", "value": true }));
    let row = || {
        rows(&d.get("/api/threads").unwrap())
            .into_iter()
            .find(|r| r.id == c.id)
    };
    let r = until("the row", || {
        row().filter(|r| r.title == "Greeting" && r.pinned)
    });
    assert_eq!(
        (r.folder.as_str(), r.harness.as_str(), r.asks, r.working),
        ("hello", "claude", false, false)
    );
    fork.act("act", json!({ "act": "delete" }));
    until("the fork to go", || {
        (!rows(&d.get("/api/threads").unwrap())
            .iter()
            .any(|r| r.id == fork.id))
        .then_some(())
    });
    d.stop();
}
#[test]
fn asks_and_answers() {
    let Some(d) = desktop() else { return };
    let told = Arc::new(Mutex::new(vec![]));
    let t = told.clone();
    d.on_attention(Box::new(move |a| t.lock().unwrap().push(a)));
    let c = Chat::new(&d);
    c.act("opts", json!({ "access": "default" }));
    c.head("asking first", |h| {
        (h.picks.access == "default").then_some(())
    });
    c.say("needs permission");
    let a = c.head("the question", |h| h.ask.clone());
    assert_eq!(a.question, "Allow Bash?");
    assert_eq!(
        a.options.iter().map(|o| &*o.label).collect::<Vec<_>>(),
        ["Yes", "No"]
    );
    let n = until("word of it", || {
        told.lock()
            .unwrap()
            .iter()
            .find(|n: &&Attention| n.thread == c.id)
            .cloned()
    });
    assert!(
        n.kind == AttentionKind::Asks && n.text.contains("echo hello"),
        "{n:?}"
    );
    assert_eq!(c.act("respond", json!({ "answer": { "index": 0 } })), true);
    c.reply("Allowed, and done.");

    c.say("a question please");
    let a = c.head("the choices", |h| h.ask.clone());
    assert!(
        a.multi && a.options.iter().any(|o| o.submit) && a.options.iter().any(|o| o.input),
        "{a:?}"
    );
    c.act("respond", json!({ "answer": { "indices": [0, 2] } }));
    let e = c.reply("You chose: Red, Green");
    let q = e.iter().find(|e| e.kind == EntryKind::Questions).unwrap();
    assert_eq!(
        q.answers,
        [Answered {
            question: "Which colours?".into(),
            answer: "Red, Green".into()
        }]
    );
    d.stop();
}
#[test]
fn stops_and_queues() {
    let Some(d) = desktop() else { return };
    let c = Chat::new(&d);
    c.say("slow please");
    c.head("work", |h| (h.working && h.since > 0).then_some(()));
    c.act("send", json!({ "text": "after that", "mode": "queue" }));
    c.act("send", json!({ "text": "tomorrow", "mode": "schedule", "sendAt": 4_102_444_800_000i64, "scheduleMode": "clock" }));
    let q = c.head("the queue", |h| {
        (h.queued.len() == 2).then(|| h.queued.clone())
    });
    assert_eq!(
        (&*q[0].text, q[0].send_at, q[1].send_at),
        ("after that", 0, 4_102_444_800_000)
    );
    assert_eq!(
        c.act("queue", json!({ "act": "edit", "msgId": q[0].id })),
        "after that"
    );
    c.act("queue", json!({ "act": "remove", "msgId": q[1].id }));
    c.head("an empty queue", |h| h.queued.is_empty().then_some(()));
    c.act("stop", json!({}));
    c.head("the end", |h| (!h.working && h.interrupted).then_some(()));
    d.stop();
}
#[test]
fn a_photo() {
    let Some(d) = desktop() else { return };
    let c = Chat::new(&d);
    let png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==";
    c.act(
        "send",
        json!({ "text": "see this", "images": [{ "name": "a photo.png", "base64": png }] }),
    );
    let e = c.reply("You said");
    assert_eq!(e[0].text, "see this");
    assert_eq!(e[0].images.len(), 1, "{:?}", e[0]);
    let b = d
        .link
        .bytes(&format!(
            "/api/image?path={}",
            tv_link::link::esc(&e[0].images[0])
        ))
        .unwrap();
    assert_eq!(tv_link::json::b64(&b), png);
    d.stop();
}
#[test]
fn a_terminal() {
    let Some(d) = desktop() else { return };
    let l = look(&String::from_utf8_lossy(&d.link.bytes("/term/").unwrap())).unwrap();
    assert_eq!(l.palette.len(), 16);
    let id = d
        .post("/api/terminals", &json!({ "cwd": folder() }))
        .unwrap()["id"]
        .as_str()
        .unwrap()
        .to_owned();
    let (screen, all) = (
        Arc::new(Mutex::new((0, 0))),
        Arc::new(Mutex::new(String::new())),
    );
    let (s, a) = (screen.clone(), all.clone());
    let closed = Arc::new(Mutex::new(false));
    let over = closed.clone();
    let t = Term::open(
        d.clone(),
        &id,
        50,
        20,
        Box::new(move |e| match e.kind {
            TermKind::Screen => {
                *s.lock().unwrap() = (e.cols, e.rows);
                a.lock().unwrap().push_str(&e.text);
            }
            TermKind::Output => a.lock().unwrap().push_str(&e.text),
            TermKind::Closed => *over.lock().unwrap() = true,
            TermKind::Offline => panic!("offline"),
        }),
    );
    until("the screen", || {
        (*screen.lock().unwrap() == (50, 20)).then_some(())
    });
    // One key at a time, as they are typed: the order holds.
    for c in "echo héllo-$((40+2)); tput cols\r".chars() {
        t.keys(c.into());
    }
    until("the output", || {
        let a = all.lock().unwrap();
        (a.contains("héllo-42") && a.contains("50")).then_some(())
    });
    t.resize(64, 20);
    std::thread::sleep(Duration::from_millis(400));
    t.keys("tput cols\r".into());
    until("the new size", || {
        all.lock().unwrap().contains("64").then_some(())
    });
    // Away and back: the whole screen again, with what was there.
    all.lock().unwrap().clear();
    t.wake();
    until("the screen again", || {
        all.lock().unwrap().contains("héllo-42").then_some(())
    });
    assert_eq!(
        d.post(&format!("/api/terminals/{id}/close"), &json!({}))
            .unwrap(),
        true
    );
    t.wake();
    until("word that it closed", || {
        closed.lock().unwrap().then_some(())
    });
    d.stop();
}
#[test]
fn hints_and_agents() {
    let Some(d) = desktop() else { return };
    let c = Chat::new(&d);
    let l = c.act("complete", json!({ "kind": "at", "query": "mai" }));
    assert_eq!(l[0]["rel"], "main.rs");
    let l = c.act("complete", json!({ "kind": "slash", "query": "comp" }));
    assert!(
        l.as_array().unwrap().iter().any(|x| x["name"] == "compact"),
        "{l}"
    );
    let a = d
        .get(&format!("/api/agents?id={}&harness=claude", c.id))
        .unwrap();
    assert!(!a["agents"][0]["models"].as_array().unwrap().is_empty());
    let w = d
        .post("/api/workspaces", &json!({ "label": "From the phone" }))
        .unwrap();
    assert!(d
        .get("/api/workspaces")
        .unwrap()
        .as_array()
        .unwrap()
        .iter()
        .any(|x| x["id"] == w["id"]));
    d.stop();
}

/// What the window itself lets the phone do; `None` where the desktop is older than that.
fn window(d: &Arc<Live>, what: &str, args: Value) -> Value {
    d.post(&format!("/api/window/{what}"), &json!({ "args": args }))
        .unwrap_or_else(|e| panic!("{what}: {e:?}"))
}
fn backend(d: &Arc<Live>, what: &str, args: Value) -> Value {
    d.post("/api/do", &json!({ "what": what, "args": args }))
        .unwrap_or_else(|e| panic!("{what}: {e:?}"))
}
fn newer(d: &Arc<Live>) -> bool {
    let new = d.get("/api/can").is_ok_and(|v| v["window"].is_object());
    // The new desktop is asked for by name, so that a broken one isn't taken for an old one.
    assert_eq!(new, std::env::var("TV_E2E_OLD").is_err());
    new
}

#[test]
fn the_window() {
    let Some(d) = desktop() else { return };
    if !newer(&d) {
        return d.stop();
    }
    let can = d.get("/api/can").unwrap();
    for m in [
        "tree",
        "go",
        "menu",
        "pick",
        "answer",
        "settings",
        "set",
        "commands",
        "run",
        "bind",
        "themes",
        "import",
        "snippets",
        "snippet",
        "history",
        "page",
        "new",
        "profile",
        "secrets",
        "secret",
        "providers",
        "provider",
        "login",
        "quota",
        "hand",
        "clip",
        "chosen",
    ] {
        let l = can["window"]["methods"].as_array().unwrap();
        assert!(l.iter().any(|x| x == m), "{m} is missing");
    }

    // A tab, its menu, and what the menu does.
    let made = window(&d, "new", json!(["terminal"]));
    let (ws, tab) = (
        made["workspace"].as_str().unwrap().to_owned(),
        made["tab"].as_str().unwrap().to_owned(),
    );
    let find = |tab: &str| {
        let t = window(&d, "tree", json!([]));
        t.to_string().contains(&format!("\"id\":\"{tab}\""))
    };
    assert!(find(&tab));
    let menu = window(&d, "menu", json!(["tab", tab]));
    let l = menu["menu"]["items"]
        .as_array()
        .or(menu["menu"].as_array())
        .unwrap_or_else(|| panic!("{menu}"));
    assert!(l.len() > 3, "{menu}");
    window(&d, "go", json!([ws, tab]));

    // A setting: told, changed, and put back.
    let value = |key: &str| {
        let l = window(&d, "settings", json!([]));
        let found = l
            .as_array()
            .unwrap()
            .iter()
            .flat_map(|c| c["groups"].as_array().unwrap())
            .flat_map(|g| g["rows"].as_array().unwrap())
            .find(|r| r["key"] == key)
            .cloned();
        found.unwrap_or_else(|| panic!("no {key}"))["value"].clone()
    };
    let was = value("cursorBlink");
    window(
        &d,
        "set",
        json!(["cursorBlink", !was.as_bool().unwrap_or(true)]),
    );
    assert_ne!(value("cursorBlink"), was);
    window(&d, "set", json!(["cursorBlink", was]));
    assert_eq!(value("cursorBlink"), was);

    // What isn't the phone's stays closed.
    assert!(d
        .post("/api/do", &json!({ "what": "app:quit", "args": [] }))
        .is_err());
    assert!(d
        .post("/api/window/nonsense", &json!({ "args": [] }))
        .is_err());
    d.stop();
}

#[test]
fn files_and_git() {
    let Some(d) = desktop() else { return };
    if !newer(&d) {
        return d.stop();
    }
    let home = backend(&d, "fs:list-dir", json!(["~"]));
    assert!(home
        .as_array()
        .unwrap()
        .iter()
        .any(|f| f["name"] == "projects"));
    let dir = folder();
    assert_ne!(
        backend(&d, "fs:create", json!([dir, "note.txt", false])),
        false
    );
    let has = |n: &str| {
        let l = backend(&d, "fs:list-dir", json!([dir]));
        l.as_array().unwrap().iter().any(|f| f["name"] == n)
    };
    assert!(has("note.txt"));
    assert_ne!(
        backend(
            &d,
            "fs:rename",
            json!([format!("{dir}/note.txt"), "note.md"])
        ),
        false
    );
    assert!(has("note.md") && !has("note.txt"));
    std::fs::remove_file(format!("{dir}/note.md")).unwrap();
    // A file comes over as it is.
    let b = d
        .bytes_in(
            &format!("/api/file?path={}", dir.replace('/', "%2F") + "%2Fmain.rs"),
            Duration::from_secs(20),
        )
        .unwrap();
    assert_eq!(b, std::fs::read(format!("{dir}/main.rs")).unwrap());
    assert!(backend(&d, "tasks:list", json!([]))["system"].is_object());
    d.stop();
}

#[test]
fn the_picture() {
    let Some(d) = desktop() else { return };
    if !newer(&d) {
        return d.stop();
    }
    let look = |since: i64| {
        let b = d
            .bytes_in(
                &format!("/api/screen?viewer=test&since={since}&width=0"),
                Duration::from_secs(20),
            )
            .unwrap();
        tv_link::glass::unpacked(&b).unwrap()
    };
    let a = look(0);
    assert!(a.w > 300 && a.h > 200 && a.whole && !a.parts.is_empty());
    // Something new is on it: only that comes.
    window(&d, "new", json!(["terminal"]));
    let end = Instant::now() + Duration::from_secs(15);
    let mut n = a.n;
    loop {
        let b = look(n);
        n = b.n;
        if !b.parts.is_empty() {
            assert!(!b.whole);
            break;
        }
        assert!(Instant::now() < end, "nothing new came");
    }
    d.stop();
}

/// What a turn did to the files is taken back, and only once.
#[test]
fn a_turn_undone() {
    let Some(d) = desktop() else { return };
    if !newer(&d) {
        return d.stop();
    }
    let dir = format!("{}-undo", folder());
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    let git = std::process::Command::new("git")
        .args(["-C", &dir, "init", "-q"])
        .status();
    assert!(git.unwrap().success());
    std::fs::write(format!("{dir}/kept.txt"), "as it was\n").unwrap();
    let id = d.post("/api/threads", &json!({ "cwd": dir })).unwrap()["id"]
        .as_str()
        .unwrap()
        .to_owned();
    let c = Chat::of(&d, id.clone());
    assert_eq!(window(&d, "undo", json!([id])), Value::Null);
    c.say("really change it");
    let file = format!("{dir}/greeting.txt");
    let u = until("something to undo", || {
        let idle = c.now.lock().unwrap().0.as_ref().is_some_and(|h| !h.working);
        let u = window(&d, "undo", json!([id]));
        (idle && u.is_object() && std::path::Path::new(&file).exists()).then_some(u)
    });
    let to = match &u["to"] {
        Value::Null => backend(&d, "git:snapshot", json!([dir])),
        v => v.clone(),
    };
    let l = backend(&d, "git:turn-diff", json!([dir, u["from"], to]));
    assert_eq!(l.as_array().unwrap().len(), 1);
    let files = json!([l[0]["path"]]);
    let r = backend(&d, "git:undo-turn", json!([dir, u["from"], to, files]));
    assert_eq!(r["ok"], true, "{r}");
    assert!(!std::path::Path::new(&file).exists());
    assert!(std::path::Path::new(&format!("{dir}/kept.txt")).exists());
    window(&d, "undo", json!([id, to]));
    assert_eq!(window(&d, "undo", json!([id])), Value::Null);
    d.stop();
}
