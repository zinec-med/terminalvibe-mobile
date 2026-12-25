//! A paired desktop, and all the app can ask of it.
use super::types::*;
use crate::frb_generated::StreamSink;
use crate::json::*;
use crate::link::{esc, Fail, Link};
use crate::sync::{path, Live};
use crate::term::{self, Term};
use crate::{cache, chat, glass};
use flutter_rust_bridge::frb;
use serde_json::{json, Value};
use std::sync::{Arc, OnceLock};
use std::time::Duration;

fn read(args: &str) -> Result<Value, LinkError> {
    serde_json::from_str(args).map_err(|e| LinkError {
        kind: FailKind::Refused,
        message: e.to_string(),
    })
}

#[frb(opaque)]
pub struct Desktop {
    live: Arc<Live>,
}

/// Forget what was kept of a desktop that is no longer paired.
pub fn forget_desktop(cache_dir: String, id: String) {
    cache::remove(&cache_dir, &id);
}

impl Desktop {
    /// Starts at once, and goes on by itself through lost connections until `close`.
    #[frb(sync)]
    pub fn connect(
        id: String,
        name: String,
        urls: Vec<String>,
        token: String,
        cache_dir: String,
    ) -> Desktop {
        Desktop {
            live: Live::start(
                Link::new(urls, token),
                cache::Cache::new(&cache_dir, &id),
                name,
            ),
        }
    }
    #[frb(sync)]
    pub fn close(&self) {
        self.live.stop();
    }
    /// In sight or not: out of it the desktop is asked less often.
    #[frb(sync)]
    pub fn set_awake(&self, on: bool) {
        self.live.set_awake(on);
    }
    /// Look now.
    #[frb(sync)]
    pub fn refresh(&self) {
        self.live.nudge();
    }
    #[frb(sync)]
    pub fn status(&self) -> LinkStatus {
        self.live.status()
    }
    /// Where the desktop's own pages are, once it was found.
    #[frb(sync)]
    pub fn web_access(&self) -> Option<WebAccess> {
        self.live.link.found().map(|f| WebAccess {
            base: f.address,
            token: self.live.link.token().to_owned(),
        })
    }

    pub fn watch_status(&self, sink: StreamSink<LinkStatus>) {
        self.live.on_status(Box::new(move |v| {
            let _ = sink.add(v);
        }));
    }
    pub fn watch_threads(&self, sink: StreamSink<Threads>) {
        self.live.on_threads(Box::new(move |v| {
            let _ = sink.add(v);
        }));
    }
    pub fn watch_attention(&self, sink: StreamSink<Attention>) {
        self.live.on_attention(Box::new(move |v| {
            let _ = sink.add(v);
        }));
    }
    pub fn watch_terminals(&self, sink: StreamSink<Vec<TerminalRow>>) {
        self.live.on_terminals(Some(Box::new(move |v| {
            let _ = sink.add(v);
        })));
    }
    #[frb(sync)]
    pub fn unwatch_terminals(&self) {
        self.live.on_terminals(None);
    }
    pub fn watch_thread(&self, id: String, sink: StreamSink<ThreadUpdate>) {
        self.live.watch(
            id,
            Box::new(move |v| {
                let _ = sink.add(v);
            }),
        );
    }
    #[frb(sync)]
    pub fn unwatch_thread(&self, id: String) {
        self.live.unwatch(&id);
    }

    fn post(&self, thread: &str, action: &str, b: Value) -> Result<Value, Fail> {
        self.live.post(&path(thread, action), &b)
    }
    fn act(&self, thread: &str, act: &str, value: Value) -> Result<(), LinkError> {
        Ok(self
            .post(thread, "act", json!({ "act": act, "value": value }))
            .map(drop)?)
    }
    fn id(v: Value) -> Result<String, LinkError> {
        some(&v, "id").ok_or_else(|| LinkError {
            kind: FailKind::Refused,
            message: "The desktop couldn’t open it".into(),
        })
    }

    // ── A thread ──
    /// The side chat's id, if the message opened one (`/side …`).
    pub fn send(
        &self,
        thread: String,
        text: String,
        photos: Vec<Photo>,
        mode: SendMode,
        send_at: i64,
    ) -> Result<Option<String>, LinkError> {
        let images: Vec<Value> = photos
            .iter()
            .map(|p| json!({ "name": p.name, "base64": b64(&p.bytes) }))
            .collect();
        let mode = match mode {
            SendMode::Send => "send",
            SendMode::Steer => "steer",
            SendMode::Queue => "queue",
            SendMode::Schedule => "schedule",
        };
        let r = self.post(&thread, "send", json!({ "text": text, "images": images, "mode": mode, "sendAt": send_at, "scheduleMode": "clock" }))?;
        Ok(some(&r, "side"))
    }
    pub fn stop(&self, thread: String) -> Result<(), LinkError> {
        Ok(self.post(&thread, "stop", json!({})).map(drop)?)
    }
    /// Go on after an interruption.
    pub fn resume(&self, thread: String) -> Result<(), LinkError> {
        Ok(self.post(&thread, "continue", json!({})).map(drop)?)
    }
    pub fn answer_choice(&self, thread: String, index: u32) -> Result<bool, LinkError> {
        self.answer(&thread, json!({ "index": index }))
    }
    pub fn answer_choices(&self, thread: String, indices: Vec<u32>) -> Result<bool, LinkError> {
        self.answer(&thread, json!({ "indices": indices }))
    }
    pub fn answer_text(&self, thread: String, text: String) -> Result<bool, LinkError> {
        self.answer(&thread, json!({ "text": text }))
    }
    /// False: the question was gone already.
    fn answer(&self, thread: &str, a: Value) -> Result<bool, LinkError> {
        Ok(self.post(thread, "respond", json!({ "answer": a }))? == true)
    }
    pub fn queue_send(&self, thread: String, message: String) -> Result<(), LinkError> {
        self.queue(&thread, "send", &message).map(drop)
    }
    pub fn queue_remove(&self, thread: String, message: String) -> Result<(), LinkError> {
        self.queue(&thread, "remove", &message).map(drop)
    }
    /// Takes it out of the queue: its text, to go on writing it. None: it was sent in the meantime.
    pub fn queue_edit(&self, thread: String, message: String) -> Result<Option<String>, LinkError> {
        Ok(self
            .queue(&thread, "edit", &message)?
            .as_str()
            .map(str::to_owned))
    }
    /// Holds the queue, or lets it go on.
    pub fn queue_pause(&self, thread: String) -> Result<(), LinkError> {
        self.queue(&thread, "pause", "").map(drop)
    }
    fn queue(&self, thread: &str, act: &str, message: &str) -> Result<Value, LinkError> {
        Ok(self.post(thread, "queue", json!({ "act": act, "msgId": message }))?)
    }
    #[allow(clippy::too_many_arguments)]
    pub fn set_picks(
        &self,
        thread: String,
        harness: Option<String>,
        model: Option<String>,
        effort: Option<String>,
        access: Option<String>,
        fast: Option<bool>,
        ultra: Option<bool>,
    ) -> Result<(), LinkError> {
        let mut o: serde_json::Map<String, Value> = [
            ("harness", harness),
            ("model", model),
            ("effort", effort),
            ("access", access),
        ]
        .into_iter()
        .filter_map(|(k, v)| Some((k.to_owned(), v?.into())))
        .collect();
        for (k, v) in [("fast", fast), ("ultra", ultra)] {
            if let Some(v) = v {
                o.insert(k.into(), v.into());
            }
        }
        Ok(self.post(&thread, "opts", o.into()).map(drop)?)
    }
    pub fn settle(&self, thread: String, on: bool) -> Result<(), LinkError> {
        Ok(self
            .post(&thread, "settle", json!({ "on": on }))
            .map(drop)?)
    }
    pub fn pin(&self, thread: String, on: bool) -> Result<(), LinkError> {
        self.act(&thread, "pin", on.into())
    }
    pub fn rename(&self, thread: String, title: String) -> Result<(), LinkError> {
        self.act(&thread, "rename", title.into())
    }
    /// The agent finds a title.
    pub fn retitle(&self, thread: String) -> Result<(), LinkError> {
        self.act(&thread, "retitle", Value::Null)
    }
    pub fn stop_agent(&self, thread: String) -> Result<(), LinkError> {
        self.act(&thread, "stop-agent", Value::Null)
    }
    pub fn delete(&self, thread: String) -> Result<(), LinkError> {
        self.act(&thread, "delete", Value::Null)
    }
    pub fn side_chat(&self, thread: String, text: String) -> Result<String, LinkError> {
        Self::id(self.post(&thread, "side", json!({ "text": text }))?)
    }
    /// A side chat's outcome goes to its main thread.
    pub fn bring_back(&self, thread: String) -> Result<(), LinkError> {
        Ok(self.post(&thread, "bring-back", json!({})).map(drop)?)
    }
    pub fn fork(&self, thread: String, at: ForkPoint) -> Result<String, LinkError> {
        Self::id(self.post(
            &thread,
            "fork",
            json!({ "seg": at.segment, "item": at.item }),
        )?)
    }
    pub fn open_subagent(&self, thread: String, sub: SubRef) -> Result<String, LinkError> {
        let s = json!({ "subCall": sub.call, "subHarness": sub.harness, "subSession": sub.session, "subTitle": sub.title, "subModel": sub.model, "subDelegated": if sub.delegated { "1" } else { "" }, "subSince": sub.since, "subStatus": sub.status });
        Self::id(self.post(&thread, "subagent", json!({ "sub": s }))?)
    }
    pub fn stop_task(&self, thread: String, task: String) -> Result<(), LinkError> {
        Ok(self
            .post(&thread, "stop-task", json!({ "task": task }))
            .map(drop)?)
    }
    pub fn stop_proc(&self, thread: String, pid: i64) -> Result<(), LinkError> {
        Ok(self
            .post(&thread, "stop-proc", json!({ "pid": pid }))
            .map(drop)?)
    }

    /// What `@`, `/` and `$` offer while a message is written.
    pub fn hints(
        &self,
        thread: String,
        kind: HintKind,
        query: String,
    ) -> Result<Vec<Hint>, LinkError> {
        let k = match kind {
            HintKind::File => "at",
            HintKind::Command => "slash",
            HintKind::Skill => "skill",
        };
        let v = self.post(&thread, "complete", json!({ "kind": k, "query": query }))?;
        Ok(list(&v)
            .iter()
            .map(|h| Hint {
                name: some(h, "rel").unwrap_or(text(h, "name")),
                description: text(h, "description"),
                folder: yes(&h["dir"]),
                skill: yes(&h["skill"]),
            })
            .collect())
    }
    pub fn command_info(
        &self,
        thread: String,
        name: String,
    ) -> Result<Option<CommandInfo>, LinkError> {
        let v = self.post(&thread, "chip-info", json!({ "ref": name }))?;
        Ok(v.is_object().then(|| CommandInfo {
            name: text(&v, "name"),
            description: some(&v, "description"),
            skill: yes(&v["skill"]),
            agent: text(&v, "harnessName"),
            path: text(&v, "path"),
        }))
    }
    /// A file a message names, `path` or `path:line`, from the thread's folder.
    pub fn file(&self, thread: String, name: String) -> Result<FileView, LinkError> {
        let v = self.post(&thread, "chip-file", json!({ "path": name }))?;
        let state = if yes(&v["dir"]) {
            FileState::Folder
        } else if yes(&v["missing"]) {
            FileState::Missing
        } else if v["text"].is_string() {
            FileState::Text
        } else {
            FileState::Unreadable
        };
        Ok(FileView {
            state,
            path: text(&v, "path"),
            line: int(&v["line"]),
            text: some(&v, "text").unwrap_or(text(&v, "error")),
            truncated: yes(&v["truncated"]),
        })
    }
    /// A picture's bytes. None: it can't be shown.
    pub fn image(&self, thread: String, name: String) -> Result<Option<Vec<u8>>, LinkError> {
        // Those sent along are the desktop's own files, and come as they are; others go through the thread.
        if name.contains(".terminalvibe") {
            if let Ok(b) = self
                .live
                .link
                .bytes(&format!("/api/image?path={}", esc(&name)))
            {
                return Ok(Some(b));
            }
        }
        let v = self.post(&thread, "chip-image", json!({ "path": name }))?;
        // SVG isn't a picture to Flutter.
        Ok(v["src"]
            .as_str()
            .and_then(data_url)
            .filter(|p| !p.0.contains("svg"))
            .map(|p| p.1))
    }

    // ── New threads, projects, agents ──
    /// Without a folder the thread gets one of its own.
    pub fn create_thread(&self, folder: Option<String>) -> Result<String, LinkError> {
        Self::id(self.live.post("/api/threads", &json!({ "cwd": folder }))?)
    }
    pub fn projects(&self) -> Result<Vec<Project>, LinkError> {
        Ok(list(&self.live.get("/api/projects")?)
            .iter()
            .map(|p| Project {
                path: text(p, "path"),
                name: text(p, "name"),
            })
            .collect())
    }
    pub fn project_icon(&self, folder: String) -> Result<Option<Vec<u8>>, LinkError> {
        let v = self
            .live
            .get(&format!("/api/project-icon?cwd={}", esc(&folder)))?;
        Ok(v["src"]
            .as_str()
            .and_then(data_url)
            .filter(|p| {
                matches!(
                    &*p.0,
                    "image/png" | "image/jpeg" | "image/webp" | "image/gif"
                )
            })
            .map(|p| p.1))
    }
    /// The agents a thread can use. Models come with one agent's name only: finding them out takes the desktop a while.
    pub fn agents(
        &self,
        thread: String,
        harness: Option<String>,
    ) -> Result<Vec<AgentInfo>, LinkError> {
        let light = harness.is_none();
        let v = self.live.get(&format!(
            "/api/agents?id={}&harness={}&light={}",
            esc(&thread),
            esc(&harness.unwrap_or_default()),
            if light { "1" } else { "0" }
        ))?;
        let effort = |e: &str| Choice {
            id: e.into(),
            name: some(&v["efforts"], e).unwrap_or(e.into()),
        };
        let models = |l: &Value| {
            list(l)
                .iter()
                .map(|m| Model {
                    id: text(m, "id"),
                    name: some(m, "name").unwrap_or(text(m, "id")),
                    efforts: strings(&m["efforts"]).iter().map(|e| effort(e)).collect(),
                    default_effort: text(m, "defaultEffort"),
                })
                .collect()
        };
        Ok(list(&v["agents"])
            .iter()
            .map(|a| AgentInfo {
                id: text(a, "id"),
                name: text(a, "name"),
                icon: text(a, "bin"),
                models: models(&a["models"]),
                access: list(&a["access"])
                    .iter()
                    .map(|x| Choice {
                        id: text(x, "id"),
                        name: text(x, "name"),
                    })
                    .collect(),
            })
            .collect())
    }
    pub fn workspaces(&self) -> Result<Vec<Workspace>, LinkError> {
        Ok(list(&self.live.get("/api/workspaces")?)
            .iter()
            .map(workspace)
            .collect())
    }
    pub fn create_workspace(&self, name: String) -> Result<Workspace, LinkError> {
        Ok(workspace(
            &self
                .live
                .post("/api/workspaces", &json!({ "label": name }))?,
        ))
    }

    // ── The desktop itself ──
    /// What this desktop lets a phone do besides chats and terminals, as JSON. None: it is older than that.
    pub fn can(&self) -> Result<Option<String>, LinkError> {
        match self.live.get("/api/can") {
            Ok(v) => Ok(v["window"].is_object().then(|| v.to_string())),
            Err(Fail::Said(404, _)) => Ok(None),
            Err(e) => Err(e.into()),
        }
    }
    /// One of the window's own things: `args` and the answer are JSON.
    pub fn ask(&self, what: String, args: String) -> Result<String, LinkError> {
        Ok(self
            .live
            .post_in(
                &format!("/api/window/{}", esc(&what)),
                &json!({ "args": read(&args)? }),
                Duration::from_secs(30),
            )?
            .to_string())
    }
    /// One of its backend's: Git, files, tasks, usage…
    pub fn run(&self, what: String, args: String) -> Result<String, LinkError> {
        Ok(self
            .live
            .post_in(
                "/api/do",
                &json!({ "what": what, "args": read(&args)? }),
                Duration::from_secs(600),
            )?
            .to_string())
    }
    /// What changed in the window since the picture `since`. Waits until something does.
    pub fn look(&self, viewer: String, since: i64, width: u32) -> Result<Look, LinkError> {
        let b = self.live.bytes_in(
            &format!(
                "/api/screen?viewer={}&since={since}&width={width}",
                esc(&viewer)
            ),
            Duration::from_secs(20),
        )?;
        glass::unpacked(&b).ok_or_else(|| LinkError {
            kind: FailKind::Refused,
            message: "The desktop’s picture can’t be read".into(),
        })
    }
    /// A file of the desktop, as it is.
    pub fn download(&self, path: String) -> Result<Vec<u8>, LinkError> {
        Ok(self.live.bytes_in(
            &format!("/api/file?path={}", esc(&path)),
            Duration::from_secs(600),
        )?)
    }
    /// Puts a file of the phone onto the desktop, among its temporary ones. Its path there.
    pub fn upload(&self, name: String, bytes: Vec<u8>) -> Result<String, LinkError> {
        let v = self.live.post_in(
            "/api/do",
            &json!({ "what": "file:save-temp", "args": [name, b64(&bytes)] }),
            Duration::from_secs(300),
        )?;
        v.as_str()
            .filter(|p| !p.is_empty())
            .map(Into::into)
            .ok_or_else(|| LinkError {
                kind: FailKind::Refused,
                message: "The desktop couldn’t keep the file".into(),
            })
    }

    // ── Terminals ──
    pub fn ssh_hosts(&self) -> Result<Vec<SshHost>, LinkError> {
        Ok(list(&self.live.get("/api/ssh-hosts")?)
            .iter()
            .map(|h| SshHost {
                name: text(h, "name"),
                host: text(h, "hostName"),
                user: text(h, "user"),
            })
            .collect())
    }
    pub fn create_terminal(
        &self,
        workspace: Option<String>,
        ssh_host: Option<String>,
        folder: Option<String>,
    ) -> Result<String, LinkError> {
        Self::id(self.live.post("/api/terminals", &json!({ "wsId": workspace, "shell": ssh_host.map(|h| format!("ssh:{h}")), "cwd": folder }))?)
    }
    fn terminal(&self, id: &str, action: &str, b: Value) -> Result<Value, LinkError> {
        Ok(self
            .live
            .post(&format!("/api/terminals/{}/{action}", esc(id)), &b)?)
    }
    pub fn rename_terminal(&self, id: String, name: String) -> Result<(), LinkError> {
        self.terminal(&id, "act", json!({ "act": "rename", "value": name }))
            .map(drop)
    }
    pub fn lock_terminal(&self, id: String, on: bool) -> Result<(), LinkError> {
        self.terminal(&id, "act", json!({ "act": "lock", "value": on }))
            .map(drop)
    }
    /// False: the desktop keeps it (its workspace's last one).
    pub fn close_terminal(&self, id: String) -> Result<bool, LinkError> {
        Ok(self.terminal(&id, "close", json!({}))? == true)
    }
    /// The last 3000 lines, with their colours.
    pub fn terminal_history(&self, id: String) -> Result<String, LinkError> {
        Ok(text(
            &self
                .live
                .get(&format!("/api/terminals/{}/history", esc(&id)))?,
            "text",
        ))
    }
    pub fn terminal_look(&self) -> Result<Option<TermLook>, LinkError> {
        Ok(term::look(&String::from_utf8_lossy(
            &self.live.link.bytes("/term/")?,
        )))
    }
}
fn workspace(w: &Value) -> Workspace {
    Workspace {
        id: text(w, "id"),
        label: some(w, "label").unwrap_or("Main".into()),
    }
}

/// A terminal shown on the phone. The desktop keeps it at the phone's size until `close`.
#[frb(opaque)]
pub struct TerminalLink {
    live: Arc<Live>,
    id: String,
    size: (u32, u32),
    term: OnceLock<Arc<Term>>,
}
impl TerminalLink {
    #[frb(sync)]
    pub fn open(desktop: &Desktop, id: String, cols: u32, rows: u32) -> TerminalLink {
        TerminalLink {
            live: desktop.live.clone(),
            id,
            size: (cols, rows),
            term: OnceLock::new(),
        }
    }
    /// Listened to once: that connects it.
    #[frb(sync)]
    pub fn events(&self, sink: StreamSink<TermEvent>) {
        self.term.get_or_init(|| {
            Term::open(
                self.live.clone(),
                &self.id,
                self.size.0,
                self.size.1,
                Box::new(move |v| {
                    let _ = sink.add(v);
                }),
            )
        });
    }
    fn with(&self, f: impl FnOnce(&Arc<Term>)) {
        if let Some(t) = self.term.get() {
            f(t)
        }
    }
    #[frb(sync)]
    pub fn keys(&self, text: String) {
        self.with(|t| t.keys(text));
    }
    #[frb(sync)]
    pub fn resize(&self, cols: u32, rows: u32) {
        self.with(|t| t.resize(cols, rows));
    }
    /// After the app was away.
    #[frb(sync)]
    pub fn wake(&self) {
        self.with(|t| t.wake());
    }
    #[frb(sync)]
    pub fn close(&self) {
        self.with(|t| t.close());
    }
}

/// What a user may copy of a reply, without the parts only the desktop draws.
#[frb(sync)]
pub fn plain_reply(text: String) -> String {
    chat::blocks(&text)
        .into_iter()
        .filter(|b| b.kind != BlockKind::Live)
        .map(|b| {
            if b.kind == BlockKind::Code {
                format!("```{}\n{}\n```", b.lang, b.text)
            } else {
                b.text
            }
        })
        .collect::<Vec<_>>()
        .join("\n\n")
}
