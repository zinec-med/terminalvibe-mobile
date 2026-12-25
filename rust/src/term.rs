//! A terminal of the desktop on the phone: its screen, then all it prints, and the keys the other way. While the phone
//! shows it, the desktop keeps it at the phone's size; letting go gives it back.
use crate::api::types::*;
use crate::json::*;
use crate::link::{esc, Fail, Res};
use crate::sync::{Live, Tell};
use serde_json::{json, Value};
use std::sync::atomic::{AtomicU64, Ordering::SeqCst};
use std::sync::mpsc::{channel, Receiver, Sender};
use std::sync::{Arc, Mutex};
use std::time::Duration;

/// The desktop holds a question for news open for 25 seconds.
const LISTEN: Duration = Duration::from_secs(40);
const AGAIN: Duration = Duration::from_secs(2);
/// What the desktop takes at once is 64 Ki; a long paste goes in parts.
const PART: usize = 16 << 10;

enum Do {
    Keys(String),
    Size(u32, u32),
    Stop,
}
pub struct Term {
    live: Arc<Live>,
    path: String,
    hands: Mutex<Sender<Do>>,
    ear: AtomicU64, // which listener is the newest; 0: none any more
    size: Mutex<(u32, u32)>,
    tell: Tell<TermEvent>,
}

impl Term {
    pub fn open(
        live: Arc<Live>,
        id: &str,
        cols: u32,
        rows: u32,
        tell: Tell<TermEvent>,
    ) -> Arc<Term> {
        let (tx, rx) = channel();
        let t = Arc::new(Term {
            live,
            path: format!("/api/terminals/{}", esc(id)),
            hands: Mutex::new(tx),
            ear: AtomicU64::new(1),
            size: Mutex::new((cols, rows)),
            tell,
        });
        let me = t.clone();
        std::thread::spawn(move || me.work(rx));
        let me = t.clone();
        std::thread::spawn(move || me.listen(1));
        t
    }
    fn send(&self, d: Do) {
        let _ = self.hands.lock().unwrap().send(d);
    }
    pub fn keys(&self, t: String) {
        if !t.is_empty() {
            self.send(Do::Keys(t));
        }
    }
    pub fn resize(&self, cols: u32, rows: u32) {
        let mut s = self.size.lock().unwrap();
        if *s != (cols, rows) {
            *s = (cols, rows);
            self.send(Do::Size(cols, rows));
        }
    }
    /// The app was away: the connection may be dead without knowing, and the desktop has taken its size back.
    pub fn wake(self: &Arc<Self>) {
        let Ok(n) = self
            .ear
            .fetch_update(SeqCst, SeqCst, |n| (n > 0).then_some(n + 1))
        else {
            return;
        };
        let me = self.clone();
        std::thread::spawn(move || me.listen(n + 1));
    }
    pub fn close(&self) {
        self.ear.store(0, SeqCst);
        self.send(Do::Stop);
    }

    /// Keys and sizes, one after the other: what is typed arrives in the order it was typed.
    fn work(&self, rx: Receiver<Do>) {
        let mut next: Option<Do> = None;
        while let Some(d) = next.take().or_else(|| rx.recv().ok()) {
            match d {
                Do::Keys(mut t) => {
                    // What came in while the last was on its way goes together.
                    while t.len() < PART {
                        match rx.try_recv() {
                            Ok(Do::Keys(k)) => t += &k,
                            Ok(d) => {
                                next = Some(d);
                                break;
                            }
                            Err(_) => break,
                        }
                    }
                    for p in parts(&t, PART) {
                        // Lost keys aren't sent later, when nobody expects them.
                        if self.post("input", json!({ "text": p })).is_err() {
                            break;
                        }
                    }
                }
                Do::Size(mut c, mut r) => {
                    loop {
                        match rx.try_recv() {
                            Ok(Do::Size(a, b)) => (c, r) = (a, b),
                            Ok(d) => {
                                next = Some(d);
                                break;
                            }
                            Err(_) => break,
                        }
                    }
                    let _ = self.post("resize", json!({ "cols": c, "rows": r }));
                }
                Do::Stop => {
                    let _ = self.post("release", json!({}));
                    return;
                }
            }
        }
    }
    fn post(&self, what: &str, b: Value) -> Res<Value> {
        self.live
            .heard(self.live.link.post(&format!("{}/{what}", self.path), &b))
    }

    fn listen(&self, n: u64) {
        let mine = || self.ear.load(SeqCst) == n;
        let say = |kind, text: String, cols, rows| {
            if mine() {
                (self.tell)(TermEvent {
                    kind,
                    text,
                    cols,
                    rows,
                });
            }
        };
        let mut since: Option<u64> = None;
        let mut lost = false;
        while mine() {
            let r = match since {
                None => self.screen().map(|v| {
                    since = Some(int(&v["seq"]) as u64);
                    say(
                        TermKind::Screen,
                        text(&v, "text"),
                        int(&v["cols"]) as u32,
                        int(&v["rows"]) as u32,
                    );
                }),
                Some(from) => self
                    .live
                    .heard(
                        self.live
                            .link
                            .get_in(&format!("{}/stream?since={from}", self.path), LISTEN),
                    )
                    .map(|v| {
                        let now = int(&v["seq"]) as u64;
                        // Too much was missed, or the desktop began to count anew: the whole screen again.
                        if yes(&v["reset"]) || now < from {
                            since = None;
                            return;
                        }
                        since = Some(now);
                        let t: String =
                            list(&v["chunks"]).iter().map(|c| text(c, "text")).collect();
                        if !t.is_empty() {
                            say(TermKind::Output, t, 0, 0);
                        }
                    }),
            };
            match r {
                Ok(()) => lost = false,
                Err(Fail::Said(_, e)) if e.contains("not found") => {
                    say(TermKind::Closed, String::new(), 0, 0);
                    self.close();
                    return;
                }
                Err(_) => {
                    if !lost {
                        say(TermKind::Offline, String::new(), 0, 0);
                    }
                    (lost, since) = (true, None);
                    std::thread::sleep(AGAIN);
                }
            }
        }
    }
    fn screen(&self) -> Res<Value> {
        let (c, r) = *self.size.lock().unwrap();
        self.post("resize", json!({ "cols": c, "rows": r }))?;
        self.live.get(&self.path)
    }
}
/// Pieces of at most `n` bytes, never within a character.
fn parts(mut t: &str, n: usize) -> Vec<&str> {
    let mut out = vec![];
    while t.len() > n {
        let at = (0..=n).rev().find(|i| t.is_char_boundary(*i)).unwrap_or(n);
        let (a, b) = t.split_at(at);
        out.push(a);
        t = b;
    }
    if !t.is_empty() {
        out.push(t);
    }
    out
}

/// The desktop's own look, which it writes into its terminal page.
pub fn look(page: &str) -> Option<TermLook> {
    let v: Value = serde_json::Deserializer::from_str(page.split_once("window.TV_OPTS = ")?.1)
        .into_iter()
        .next()?
        .ok()?;
    let t = &v["theme"];
    let c = |k: &str| u32::from_str_radix(t[k].as_str()?.strip_prefix('#')?.get(..6)?, 16).ok();
    let names = [
        "black",
        "red",
        "green",
        "yellow",
        "blue",
        "magenta",
        "cyan",
        "white",
        "brightBlack",
        "brightRed",
        "brightGreen",
        "brightYellow",
        "brightBlue",
        "brightMagenta",
        "brightCyan",
        "brightWhite",
    ];
    Some(TermLook {
        background: c("background")?,
        foreground: c("foreground")?,
        cursor: c("cursor").or(c("foreground"))?,
        selection: c("selectionBackground").unwrap_or(0x44475a),
        palette: names.iter().map(|n| c(n)).collect::<Option<_>>()?,
        cursor_style: text(&v, "cursorStyle"),
        cursor_blink: yes(&v["cursorBlink"]),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn cuts_between_characters() {
        assert_eq!(parts("aéb", 2), ["a", "é", "b"]);
        assert_eq!(parts("abcd", 2), ["ab", "cd"]);
        assert!(parts("", 2).is_empty());
    }
    #[test]
    fn reads_the_look() {
        let names = [
            "black",
            "red",
            "green",
            "yellow",
            "blue",
            "magenta",
            "cyan",
            "white",
            "brightBlack",
            "brightRed",
            "brightGreen",
            "brightYellow",
            "brightBlue",
            "brightMagenta",
            "brightCyan",
            "brightWhite",
            "background",
            "foreground",
            "cursor",
        ];
        let theme: serde_json::Map<_, _> = names
            .iter()
            .enumerate()
            .map(|(i, n)| (n.to_string(), json!(format!("#{i:06x}"))))
            .collect();
        let page = format!(
            "<script>window.TV_OPTS = {};</script></head>",
            json!({ "theme": theme, "cursorStyle": "bar" })
        );
        let l = look(&page).unwrap();
        assert_eq!(
            (l.palette[1], l.background, &*l.cursor_style),
            (1, 16, "bar")
        );
        assert_eq!(look("<html>"), None);
    }
}
