//! What is asked again and again, and only told when it changed. One thread asks for the lists, one more for each chat
//! that is open. Out of sight the app asks seldom; a desktop that can't be reached is looked for ever more rarely.
use crate::api::types::*;
use crate::cache::Cache;
use crate::chat;
use crate::json::*;
use crate::link::{esc, Fail, Found, Link, News, Res};
use serde_json::Value;
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering::SeqCst};
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};

const LISTS: Duration = Duration::from_millis(2500);
const TYPING: Duration = Duration::from_millis(900);
const RESTING: Duration = Duration::from_millis(2500);
const AWAY: Duration = Duration::from_secs(10);
const LONGEST: Duration = Duration::from_secs(15);
const THREADS: &str = "/api/threads";
const TERMINALS: &str = "/api/terminals";

pub type Tell<T> = Box<dyn Fn(T) + Send + Sync>;

/// A sleep that something can end.
#[derive(Default)]
struct Pulse {
    beat: Mutex<u64>,
    bell: Condvar,
}
impl Pulse {
    fn ring(&self) {
        *self.beat.lock().unwrap() += 1;
        self.bell.notify_all();
    }
    fn now(&self) -> u64 {
        *self.beat.lock().unwrap()
    }
    /// Rings since `seen` count: one that came while the question was out isn't missed.
    fn wait(&self, seen: u64, time: Duration) {
        let end = Instant::now() + time;
        let mut b = self.beat.lock().unwrap();
        while *b == seen {
            let left = end.saturating_duration_since(Instant::now());
            if left.is_zero() {
                return;
            }
            b = self.bell.wait_timeout(b, left).unwrap().0;
        }
    }
}

#[derive(Default)]
struct Told {
    status: Option<Tell<LinkStatus>>,
    threads: Option<Tell<Threads>>,
    terminals: Option<Tell<Vec<TerminalRow>>>,
    attention: Option<Tell<Attention>>,
}
pub struct Live {
    pub link: Link,
    cache: Cache,
    told: Mutex<Told>,
    status: Mutex<LinkStatus>,
    rows: Mutex<Option<Vec<ThreadRow>>>,
    chats: Mutex<HashMap<String, u64>>, // open ones, and which watch is the newest
    pulse: Pulse,
    count: AtomicU64,
    awake: AtomicBool,
    over: AtomicBool,
}

impl Live {
    pub fn start(link: Link, cache: Cache, name: String) -> Arc<Live> {
        let s = Arc::new(Live {
            link,
            cache,
            told: Mutex::default(),
            status: Mutex::new(LinkStatus {
                state: LinkState::Connecting,
                name,
                address: String::new(),
                error: String::new(),
            }),
            rows: Mutex::default(),
            chats: Mutex::default(),
            pulse: Pulse::default(),
            count: AtomicU64::new(0),
            awake: AtomicBool::new(true),
            over: AtomicBool::new(false),
        });
        let me = s.clone();
        std::thread::spawn(move || me.lists());
        s
    }
    pub fn stop(&self) {
        self.over.store(true, SeqCst);
        self.chats.lock().unwrap().clear();
        *self.told.lock().unwrap() = Told::default();
        self.pulse.ring();
    }
    /// Ask everything now.
    pub fn nudge(&self) {
        self.pulse.ring();
    }
    pub fn set_awake(&self, on: bool) {
        if self.awake.swap(on, SeqCst) != on && on {
            self.nudge();
        }
    }
    pub fn status(&self) -> LinkStatus {
        self.status.lock().unwrap().clone()
    }

    pub fn on_status(&self, f: Tell<LinkStatus>) {
        let mut told = self.told.lock().unwrap(); // held, so that nothing newer is told in between and lost
        f(self.status());
        told.status = Some(f);
    }
    pub fn on_threads(&self, f: Tell<Threads>) {
        let mut told = self.told.lock().unwrap();
        match &*self.rows.lock().unwrap() {
            Some(rows) => f(Threads {
                rows: rows.clone(),
                old: false,
            }),
            None => {
                if let Some(v) = self.cache.read("threads") {
                    f(Threads {
                        rows: rows(&v),
                        old: true,
                    });
                }
            }
        }
        told.threads = Some(f);
    }
    pub fn on_terminals(&self, f: Option<Tell<Vec<TerminalRow>>>) {
        self.link.forget(TERMINALS);
        self.told.lock().unwrap().terminals = f;
        self.nudge();
    }
    pub fn on_attention(&self, f: Tell<Attention>) {
        self.told.lock().unwrap().attention = Some(f);
    }

    /// Every answer says something about the link.
    pub fn heard<T>(&self, r: Res<T>) -> Res<T> {
        let mut s = self.status.lock().unwrap();
        let was = s.clone();
        match &r {
            Err(Fail::Offline(e)) => {
                s.state = LinkState::Offline;
                s.error = e.clone();
            }
            Err(Fail::Unpaired) => {
                s.state = LinkState::Unpaired;
                s.error = Fail::Unpaired.to_string();
            }
            _ => {
                s.state = LinkState::Online;
                s.error.clear();
                if let Some(Found { address, name }) = self.link.found() {
                    s.address = address;
                    s.name = name;
                }
            }
        }
        if *s != was {
            let now = s.clone();
            drop(s);
            if let Some(f) = &self.told.lock().unwrap().status {
                f(now);
            }
        }
        r
    }
    pub fn post(&self, path: &str, body: &Value) -> Res<Value> {
        let r = self.heard(self.link.post(path, body));
        self.nudge(); // what it did is seen at once
        r
    }
    pub fn get(&self, path: &str) -> Res<Value> {
        self.heard(self.link.get(path))
    }
    /// What may take the desktop long: Git's network, an update, a search through all chats.
    pub fn post_in(&self, path: &str, body: &Value, time: Duration) -> Res<Value> {
        self.heard(self.link.post_in(path, body, time))
    }
    pub fn bytes_in(&self, path: &str, time: Duration) -> Res<Vec<u8>> {
        self.heard(self.link.bytes_in(path, time))
    }

    // ── The lists ──
    fn lists(&self) {
        let mut missed = 0;
        while !self.over.load(SeqCst) {
            let seen = self.pulse.now();
            let r = self.ask_lists();
            let time = match r {
                Ok(()) => {
                    missed = 0;
                    if self.awake.load(SeqCst) {
                        LISTS
                    } else {
                        AWAY
                    }
                }
                Err(Fail::Unpaired) => LONGEST * 2,
                Err(_) => {
                    missed += 1;
                    LONGEST.min(Duration::from_secs(1 << missed.min(4)))
                }
            };
            self.pulse.wait(seen, time);
        }
    }
    fn ask_lists(&self) -> Res<()> {
        if let News::New(b) = self.heard(self.link.poll(THREADS))? {
            let v: Value = serde_json::from_str(&b).unwrap_or_default();
            let new = rows(&v);
            self.cache.write("threads", &b);
            let old = self.rows.lock().unwrap().replace(new.clone());
            if let Some(f) = &self.told.lock().unwrap().threads {
                f(Threads {
                    rows: new.clone(),
                    old: false,
                });
            }
            if let Some(old) = old {
                for a in self.attention(&old, &new) {
                    if let Some(f) = &self.told.lock().unwrap().attention {
                        f(a);
                    }
                }
            }
        }
        if self.told.lock().unwrap().terminals.is_some() {
            if let News::New(b) = self.heard(self.link.poll(TERMINALS))? {
                let l = terminals(&serde_json::from_str(&b).unwrap_or_default());
                if let Some(f) = &self.told.lock().unwrap().terminals {
                    f(l);
                }
            }
        }
        Ok(())
    }
    fn attention(&self, old: &[ThreadRow], new: &[ThreadRow]) -> Vec<Attention> {
        news(old, new)
            .into_iter()
            .map(|(kind, r)| {
                // The list only says that there is a question.
                let ask = (kind == AttentionKind::Asks)
                    .then(|| self.link.get(&path(&r.id, "")).ok())
                    .flatten()
                    .and_then(|v| chat::head(&v).ask);
                let text = match (kind, ask) {
                    (_, Some(a)) => std::iter::once(a.question)
                        .chain(a.detail)
                        .collect::<Vec<_>>()
                        .join("\n"),
                    (AttentionKind::Asks, None) => "Waiting for your answer".into(),
                    (AttentionKind::Done, _) => "Finished".into(),
                };
                Attention {
                    kind,
                    thread: r.id.clone(),
                    title: r.title.clone(),
                    text,
                }
            })
            .collect()
    }

    // ── A chat ──
    pub fn watch(self: &Arc<Self>, id: String, f: Tell<ThreadUpdate>) {
        let n = self.count.fetch_add(1, SeqCst);
        self.chats.lock().unwrap().insert(id.clone(), n);
        let me = self.clone();
        std::thread::spawn(move || me.follow(id, n, f));
    }
    pub fn unwatch(&self, id: &str) {
        self.chats.lock().unwrap().remove(id);
        self.pulse.ring();
    }
    fn follow(&self, id: String, n: u64, f: Tell<ThreadUpdate>) {
        let (at, kept) = (path(&id, ""), format!("thread-{id}"));
        let current = || !self.over.load(SeqCst) && self.chats.lock().unwrap().get(&id) == Some(&n);
        let mut last: Vec<Entry> = vec![];
        let mut busy = true;
        // Told only by its difference: a reply that grows in a long thread is one entry.
        let mut tell = |v: &Value, old: bool| {
            let (head, new) = (chat::head(v), chat::entries(v));
            let from = chat::same(&last, &new);
            let busy = head.working || head.starting || new.last().is_some_and(|e| e.pending);
            let tail = new[from..].to_vec();
            last = new;
            f(ThreadUpdate {
                head,
                from: from as u32,
                entries: tail,
                old,
                gone: false,
            });
            busy
        };
        if let Some(v) = self.cache.read(&kept) {
            tell(&v, true);
        }
        self.link.forget(&at);
        let mut missed = 0;
        while current() {
            let seen = self.pulse.now();
            let r = self.heard(self.link.poll(&at));
            if !current() {
                return;
            }
            let time = match r {
                Ok(news) => {
                    missed = 0;
                    if let News::New(b) = news {
                        busy = tell(&serde_json::from_str(&b).unwrap_or_default(), false);
                        self.cache.write(&kept, &b);
                    }
                    if !self.awake.load(SeqCst) {
                        AWAY
                    } else if busy {
                        TYPING
                    } else {
                        RESTING
                    }
                }
                Err(Fail::Said(_, e)) if e.contains("not found") => {
                    self.cache.forget(&kept);
                    self.chats.lock().unwrap().remove(&id);
                    return f(ThreadUpdate {
                        head: chat::head(&Value::Null),
                        from: 0,
                        entries: vec![],
                        old: false,
                        gone: true,
                    });
                }
                Err(Fail::Unpaired) => LONGEST * 2,
                Err(_) => {
                    missed += 1;
                    LONGEST.min(Duration::from_secs(1 << missed.min(4)))
                }
            };
            self.pulse.wait(seen, time);
        }
    }
}

pub fn path(thread: &str, action: &str) -> String {
    format!(
        "{THREADS}/{}{}{action}",
        esc(thread),
        if action.is_empty() { "" } else { "/" }
    )
}
/// Threads that began to wait for an answer, or came to an end of their work.
fn news<'a>(old: &[ThreadRow], new: &'a [ThreadRow]) -> Vec<(AttentionKind, &'a ThreadRow)> {
    new.iter()
        .filter_map(|r| {
            let was = old.iter().find(|o| o.id == r.id);
            if r.asks && !was.is_some_and(|o| o.asks) {
                return Some((AttentionKind::Asks, r));
            }
            (was.is_some_and(|o| o.working) && !r.working && !r.asks)
                .then_some((AttentionKind::Done, r))
        })
        .collect()
}
/// An older desktop only tells of the last one.
fn agents(r: &Value) -> Vec<String> {
    let all = list(&r["harnesses"]).iter().filter_map(|h| h.as_str());
    let mut l: Vec<String> = all.map(str::to_owned).collect();
    if l.is_empty() {
        l.extend(some(r, "bin"));
    }
    l
}
pub fn rows(v: &Value) -> Vec<ThreadRow> {
    list(v)
        .iter()
        .map(|r| ThreadRow {
            id: text(r, "id"),
            title: some(r, "title").unwrap_or("Untitled".into()),
            folder: text(r, "folder"),
            cwd: text(r, "cwd"),
            branch: text(r, "branch"),
            updated: int(&r["updated"]),
            workspace: text(r, "wsLabel"),
            working: yes(&r["working"]),
            since: int(&r["since"]),
            harness: text(r, "harness"),
            icon: text(r, "bin"),
            agents: agents(r),
            model: text(r, "model"),
            pinned: yes(&r["pinned"]),
            open: yes(&r["open"]),
            settled: yes(&r["settled"]),
            asks: yes(&r["ask"]),
            draft: yes(&r["draft"]),
            done: yes(&r["done"]),
        })
        .collect()
}
pub fn terminals(v: &Value) -> Vec<TerminalRow> {
    list(v)
        .iter()
        .map(|t| TerminalRow {
            id: text(t, "id"),
            workspace_id: text(t, "wsId"),
            workspace: text(t, "wsLabel"),
            label: some(t, "label").unwrap_or("Terminal".into()),
            cwd: text(t, "cwd"),
            shell: text(t, "shell"),
            ssh_host: some(t, "sshHost"),
            locked: yes(&t["locked"]),
            updated: int(&t["updated"]),
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    #[test]
    fn what_deserves_attention() {
        let r = |id: &str, working: bool, ask: bool| json!({ "id": id, "working": working, "ask": ask });
        let old = rows(&json!([
            r("a", true, false),
            r("b", true, false),
            r("c", true, true),
            r("d", false, false)
        ]));
        let new = rows(&json!([
            r("a", false, false),
            r("b", true, true),
            r("c", true, true),
            r("d", false, false),
            r("e", true, false),
            r("f", true, true)
        ]));
        let l: Vec<_> = news(&old, &new)
            .into_iter()
            .map(|(k, r)| (k, &*r.id))
            .collect();
        assert_eq!(
            l,
            [
                (AttentionKind::Done, "a"),
                (AttentionKind::Asks, "b"),
                (AttentionKind::Asks, "f")
            ]
        );
    }
    #[test]
    fn all_agents_of_a_thread() {
        let l = rows(&json!([
            { "id": "a", "bin": "agy", "harnesses": ["antigravity", "kilo"] },
            { "id": "b", "bin": "codex" },
            { "id": "c" }
        ]));
        let l: Vec<_> = l.into_iter().map(|r| r.agents.join(" ")).collect();
        assert_eq!(l, ["antigravity kilo", "codex", ""]);
    }
    #[test]
    fn a_ring_ends_a_wait() {
        let p = Arc::new(Pulse::default());
        let seen = p.now();
        let q = p.clone();
        std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(30));
            q.ring();
        });
        let t = Instant::now();
        p.wait(seen, Duration::from_secs(5));
        assert!(t.elapsed() < Duration::from_secs(2));
        p.wait(seen, Duration::from_secs(5)); // already rung
        assert!(t.elapsed() < Duration::from_secs(2));
    }
}
