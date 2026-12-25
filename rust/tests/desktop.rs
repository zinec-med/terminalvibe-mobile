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
