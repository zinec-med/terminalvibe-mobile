//! One desktop, over whichever of its addresses answers. The phone changes networks and the desktop its address, so
//! which one is asked anew when a request can't get through.
use crate::api::types::{FailKind, LinkError};
use serde_json::Value;
use std::collections::HashMap;
use std::sync::mpsc::channel;
use std::sync::{Arc, Mutex};
use std::time::Duration;
use ureq::{Agent, Body, Error};

const CONNECT: Duration = Duration::from_secs(4);
/// The desktop itself waits up to 12 seconds for an agent's answer (models, commands).
const USUAL: Duration = Duration::from_secs(25);
/// A sleeping computer keeps its connections and says nothing. The lists come from its memory, so it starts at once
/// or not at all; how long the rest takes is up to the signal.
const SILENT: Duration = Duration::from_secs(6);
/// The desktop sends files of up to 100 MB.
const MAX_BODY: u64 = 101 << 20;

#[derive(Debug, Clone, PartialEq)]
pub enum Fail {
    /// No address answers.
    Offline(String),
    /// The desktop has another key now.
    Unpaired,
    /// It answered, and said no.
    Said(u16, String),
}
impl std::fmt::Display for Fail {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Fail::Offline(_) => f.write_str("Can’t reach the desktop"),
            Fail::Unpaired => f.write_str("The desktop has a new key. Pair again."),
            Fail::Said(503, _) => f.write_str("TerminalVibe’s window isn’t ready on the desktop"),
            Fail::Said(_, e) => f.write_str(e),
        }
    }
}
impl From<Fail> for LinkError {
    fn from(f: Fail) -> Self {
        let kind = match f {
            Fail::Offline(_) => FailKind::Offline,
            Fail::Unpaired => FailKind::Unpaired,
            Fail::Said(..) => FailKind::Refused,
        };
        LinkError {
            kind,
            message: f.to_string(),
        }
    }
}
pub type Res<T> = Result<T, Fail>;

#[derive(Debug, Clone, PartialEq)]
pub struct Found {
    pub address: String,
    pub name: String,
}
/// An answer to a poll.
pub enum News {
    Same,
    New(Arc<str>),
}

pub struct Link {
    urls: Vec<String>,
    token: String,
    agent: Agent,
    at: Mutex<Option<Found>>,
    tags: Mutex<HashMap<String, String>>,
}

impl Link {
    pub fn new(urls: Vec<String>, token: String) -> Link {
        let agent = Agent::config_builder()
            .http_status_as_error(false)
            .timeout_connect(Some(CONNECT))
            .timeout_global(Some(USUAL))
            .proxy(None) // The desktop is next door, whatever the phone's way out is.
            .max_redirects(0) // The key goes to the paired addresses only.
            .user_agent("TerminalVibe-mobile")
            .build()
            .new_agent();
        Link {
            urls,
            token,
            agent,
            at: Mutex::default(),
            tags: Mutex::default(),
        }
    }
    pub fn found(&self) -> Option<Found> {
        self.at.lock().unwrap().clone()
    }
    pub fn token(&self) -> &str {
        &self.token
    }

    /// The first address to answer with our key accepted.
    pub fn find(&self) -> Res<Found> {
        let (tx, rx) = channel();
        for u in &self.urls {
            let (u, agent, token, tx) = (
                u.clone(),
                self.agent.clone(),
                self.token.clone(),
                tx.clone(),
            );
            std::thread::spawn(move || {
                let r = agent
                    .get(format!("{u}/api/ping"))
                    .config()
                    .timeout_global(Some(CONNECT))
                    .build()
                    .header("Authorization", format!("Bearer {token}"))
                    .call()
                    .map_err(|e| Fail::Offline(e.to_string()))
                    .and_then(|r| answer(r).map(|(b, _)| b.unwrap_or_default()));
                let _ = tx.send(r.and_then(|b| {
                    let v: Value = serde_json::from_slice(&b).unwrap_or_default();
                    // Something else may live at this address on another network.
                    if v["ok"] != true {
                        return Err(Fail::Offline("Something else answers there".into()));
                    }
                    Ok(Found {
                        address: u,
                        name: v["name"].as_str().unwrap_or("Desktop").to_owned(),
                    })
                }));
            });
        }
        drop(tx);
        let mut worst = Fail::Offline("No address".into());
        for r in rx {
            match r {
                Ok(f) => {
                    *self.at.lock().unwrap() = Some(f.clone());
                    return Ok(f);
                }
                Err(Fail::Unpaired) => worst = Fail::Unpaired,
                Err(e) if worst != Fail::Unpaired => worst = e,
                Err(_) => {}
            }
        }
        *self.at.lock().unwrap() = None;
        Err(worst)
    }
    fn address(&self) -> Res<String> {
        if let Some(f) = self.found() {
            return Ok(f.address);
        }
        self.find().map(|f| f.address)
    }

    /// Send a request; if it never got to the desktop, look for it once more.
    fn go<T>(&self, safe: bool, f: impl Fn(&str) -> Result<T, Error>) -> Res<T> {
        let mut again = true;
        loop {
            let had = self.found().is_some();
            let at = self.address()?;
            match f(&at) {
                Ok(v) => return Ok(v),
                Err(e) => {
                    {
                        let mut l = self.at.lock().unwrap();
                        if l.as_ref().is_some_and(|f| f.address == at) {
                            *l = None;
                        }
                    }
                    // A message that may have arrived isn't sent twice.
                    if again && had && (safe || never_sent(&e)) {
                        again = false;
                        continue;
                    }
                    return Err(Fail::Offline(e.to_string()));
                }
            }
        }
    }
    fn auth(&self) -> String {
        format!("Bearer {}", self.token)
    }
    pub fn get(&self, path: &str) -> Res<Value> {
        self.get_in(path, USUAL)
    }
    pub fn get_in(&self, path: &str, time: Duration) -> Res<Value> {
        let r = self.go(true, |at| {
            self.agent
                .get(format!("{at}{path}"))
                .config()
                .timeout_global(Some(time))
                .build()
                .header("Authorization", self.auth())
                .call()
        })?;
        parsed(&answer(r)?.0.unwrap_or_default())
    }
    pub fn bytes(&self, path: &str) -> Res<Vec<u8>> {
        self.bytes_in(path, USUAL)
    }
    pub fn bytes_in(&self, path: &str, time: Duration) -> Res<Vec<u8>> {
        let r = self.go(true, |at| {
            self.agent
                .get(format!("{at}{path}"))
                .config()
                .timeout_global(Some(time))
                .build()
                .header("Authorization", self.auth())
                .call()
        })?;
        Ok(answer(r)?.0.unwrap_or_default())
    }
    pub fn post(&self, path: &str, body: &Value) -> Res<Value> {
        self.post_in(path, body, USUAL)
    }
    pub fn post_in(&self, path: &str, body: &Value, time: Duration) -> Res<Value> {
        let body = body.to_string();
        let r = self.go(false, |at| {
            self.agent
                .post(format!("{at}{path}"))
                .config()
                // Photos take their time over a weak signal.
                .timeout_global(Some(time + Duration::from_secs(body.len() as u64 >> 17)))
                .build()
                .header("Authorization", self.auth())
                .header("Content-Type", "application/json")
                .send(&body)
        })?;
        parsed(&answer(r)?.0.unwrap_or_default())
    }
    /// The same question again and again: only what changed since the last answer comes back.
    pub fn poll(&self, path: &str) -> Res<News> {
        let tag = self.tags.lock().unwrap().get(path).cloned();
        let r = self.go(true, |at| {
            let mut q = self
                .agent
                .get(format!("{at}{path}"))
                .config()
                .timeout_recv_response(Some(SILENT))
                .build()
                .header("Authorization", self.auth());
            if let Some(t) = &tag {
                q = q.header("If-None-Match", t);
            }
            q.call()
        })?;
        let (body, new) = answer(r)?;
        let Some(body) = body else {
            return Ok(News::Same);
        };
        let body = String::from_utf8(body)
            .map_err(|_| Fail::Said(200, "The desktop’s answer can’t be read".into()))?;
        if let Some(t) = new {
            self.tags.lock().unwrap().insert(path.into(), t);
        }
        Ok(News::New(body.into()))
    }
    /// The next poll gets the whole answer.
    pub fn forget(&self, path: &str) {
        self.tags.lock().unwrap().remove(path);
    }
}

fn never_sent(e: &Error) -> bool {
    match e {
        Error::HostNotFound
        | Error::ConnectionFailed
        | Error::Timeout(ureq::Timeout::Connect | ureq::Timeout::Resolve) => true,
        Error::Io(e) => e.kind() == std::io::ErrorKind::ConnectionRefused,
        _ => false,
    }
}
/// The body (none: not modified) and its tag.
fn answer(mut r: ureq::http::Response<Body>) -> Res<(Option<Vec<u8>>, Option<String>)> {
    let status = r.status().as_u16();
    if status == 304 {
        return Ok((None, None));
    }
    let tag = r
        .headers()
        .get("etag")
        .and_then(|t| t.to_str().ok())
        .map(str::to_owned);
    let body = r
        .body_mut()
        .with_config()
        .limit(MAX_BODY)
        .read_to_vec()
        .map_err(|e| Fail::Offline(e.to_string()))?;
    match status {
        200..=299 => Ok((Some(body), tag)),
        401 => Err(Fail::Unpaired),
        s => {
            let v: Value = serde_json::from_slice(&body).unwrap_or_default();
            Err(Fail::Said(
                s,
                v["error"].as_str().filter(|e| !e.is_empty()).map_or(
                    format!("The desktop answered with error {s}"),
                    str::to_owned,
                ),
            ))
        }
    }
}
fn parsed(b: &[u8]) -> Res<Value> {
    serde_json::from_slice(b)
        .map_err(|_| Fail::Said(200, "The desktop’s answer can’t be read".into()))
}
/// A part of a path, or a query's value.
pub fn esc(s: &str) -> String {
    s.bytes()
        .map(|b| {
            if b.is_ascii_alphanumeric() || b"-_.~".contains(&b) {
                (b as char).to_string()
            } else {
                format!("%{b:02X}")
            }
        })
        .collect()
}
