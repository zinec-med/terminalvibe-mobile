//! The link on bad days: wrong addresses, a desktop that goes away and comes back elsewhere, another key.
use serde_json::json;
use std::io::{BufRead, BufReader, Read, Write};
use std::net::{Shutdown, TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering::SeqCst};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tv_link::api::types::*;
use tv_link::cache::Cache;
use tv_link::link::{Fail, Link, News};
use tv_link::sync::Live;

const KEY: &str = "0123456789abcdef";

/// A desktop of a few answers.
struct Fake {
    url: String,
    asked: Arc<Mutex<Vec<String>>>,
    threads: Arc<Mutex<String>>,
    up: Arc<AtomicBool>,
    sent: Arc<AtomicUsize>,
}
fn fake(key: &'static str) -> Fake {
    let l = TcpListener::bind("127.0.0.1:0").unwrap();
    let f = Fake {
        url: format!("http://{}", l.local_addr().unwrap()),
        asked: Arc::default(),
        threads: Arc::new(Mutex::new("[]".into())),
        up: Arc::new(AtomicBool::new(true)),
        sent: Arc::default(),
    };
    let (asked, threads, up, sent) = (
        f.asked.clone(),
        f.threads.clone(),
        f.up.clone(),
        f.sent.clone(),
    );
    std::thread::spawn(move || {
        for s in l.incoming().flatten() {
            let (asked, threads, up, sent) =
                (asked.clone(), threads.clone(), up.clone(), sent.clone());
            std::thread::spawn(move || serve(s, key, &asked, &threads, &up, &sent));
        }
    });
    f
}
fn serve(
    s: TcpStream,
    key: &str,
    asked: &Mutex<Vec<String>>,
    threads: &Mutex<String>,
    up: &AtomicBool,
    sent: &AtomicUsize,
) {
    let mut r = BufReader::new(s.try_clone().unwrap());
    let mut s = s;
    loop {
        let mut head = vec![];
        loop {
            let mut l = String::new();
            if r.read_line(&mut l).unwrap_or(0) == 0 {
                return;
            }
            let l = l.trim_end().to_owned();
            if l.is_empty() {
                break;
            }
            head.push(l);
        }
        let find = |k: &str| {
            head.iter()
                .find_map(|l| {
                    l.split_once(':')
                        .filter(|h| h.0.eq_ignore_ascii_case(k))
                        .map(|h| h.1.trim().to_owned())
                })
                .unwrap_or_default()
        };
        let mut body = vec![0; find("content-length").parse().unwrap_or(0)];
        r.read_exact(&mut body).unwrap();
        if !up.load(SeqCst) {
            let _ = s.shutdown(Shutdown::Both);
            return;
        }
        asked.lock().unwrap().push(head[0].clone());
        let path = head[0].split(' ').nth(1).unwrap().to_owned();
        let mut say = |code: &str, more: &str, b: &str| {
            write!(
                s,
                "HTTP/1.1 {code}\r\nContent-Length: {}\r\n{more}\r\n{b}",
                b.len()
            )
            .unwrap()
        };
        if find("authorization") != format!("Bearer {key}") {
            say("401 Unauthorized", "", r#"{"error":"Bad token"}"#);
            continue;
        }
        match &*path {
            "/api/ping" => say("200 OK", "", r#"{"ok":true,"name":"fake"}"#),
            "/api/threads" => {
                let b = threads.lock().unwrap().clone();
                let tag = format!("\"{}\"", b.len());
                if find("if-none-match") == tag {
                    say("304 Not Modified", "", "");
                } else {
                    say("200 OK", &format!("ETag: {tag}\r\n"), &b);
                }
            }
            "/api/threads/a/send" => {
                sent.fetch_add(1, SeqCst);
                let _ = s.shutdown(Shutdown::Both);
                return;
            } // took it, and was gone
            _ => say("404 Not Found", "", r#"{"error":"Not found"}"#),
        }
    }
}
fn nowhere() -> String {
    format!(
        "http://{}",
        TcpListener::bind("127.0.0.1:0")
            .unwrap()
            .local_addr()
            .unwrap()
    )
}

#[test]
fn finds_the_address_that_answers() {
    let (f, other) = (fake(KEY), fake("another key of someone"));
    let l = Link::new(
        vec![nowhere(), other.url.clone(), f.url.clone()],
        KEY.into(),
    );
    let found = l.find().unwrap();
    assert_eq!((found.address, found.name), (f.url.clone(), "fake".into()));
    // Nobody has our key: say so, rather than that nobody is there.
    assert_eq!(
        Link::new(vec![nowhere(), other.url], KEY.into()).find(),
        Err(Fail::Unpaired)
    );
    assert!(matches!(
        Link::new(vec![nowhere()], KEY.into()).find(),
        Err(Fail::Offline(_))
    ));
}
#[test]
fn polls_only_for_news() {
    let f = fake(KEY);
    let l = Link::new(vec![f.url.clone()], KEY.into());
    assert!(matches!(l.poll("/api/threads").unwrap(), News::New(b) if &*b == "[]"));
    assert!(matches!(l.poll("/api/threads").unwrap(), News::Same));
    l.forget("/api/threads");
    assert!(matches!(l.poll("/api/threads").unwrap(), News::New(_)));
    assert_eq!(
        l.get("/api/nothing"),
        Err(Fail::Said(404, "Not found".into()))
    );
}
#[test]
fn never_sends_a_message_twice() {
    let f = fake(KEY);
    let l = Link::new(vec![f.url.clone()], KEY.into());
    l.find().unwrap();
    assert!(matches!(
        l.post("/api/threads/a/send", &json!({ "text": "hi" })),
        Err(Fail::Offline(_))
    ));
    assert_eq!(f.sent.load(SeqCst), 1);
}
#[test]
fn comes_back_by_itself() {
    let f = fake(KEY);
    let live = Live::start(
        Link::new(vec![f.url.clone()], KEY.into()),
        Cache::new("", "x"),
        "Saved name".into(),
    );
    let (states, lists) = (Arc::new(Mutex::new(vec![])), Arc::new(Mutex::new(vec![])));
    let (s, t) = (states.clone(), lists.clone());
    live.on_status(Box::new(move |v| s.lock().unwrap().push(v)));
    live.on_threads(Box::new(move |v| t.lock().unwrap().push(v)));
    until("online", || {
        states
            .lock()
            .unwrap()
            .last()
            .is_some_and(|s| s.state == LinkState::Online && s.name == "fake")
    });
    f.up.store(false, SeqCst);
    live.nudge();
    until("offline", || {
        states
            .lock()
            .unwrap()
            .last()
            .is_some_and(|s| s.state == LinkState::Offline)
    });
    *f.threads.lock().unwrap() = r#"[{"id":"n","title":"New","working":true}]"#.into();
    f.up.store(true, SeqCst);
    live.nudge();
    until("the list", || {
        lists
            .lock()
            .unwrap()
            .last()
            .is_some_and(|l| l.rows.len() == 1 && !l.old)
    });
    assert_eq!(live.status().state, LinkState::Online);
    live.stop();
    std::thread::sleep(Duration::from_millis(100));
    let n = f.asked.lock().unwrap().len();
    std::thread::sleep(Duration::from_millis(300));
    assert_eq!(f.asked.lock().unwrap().len(), n);
}
fn until(what: &str, f: impl Fn() -> bool) {
    let end = Instant::now() + Duration::from_secs(10);
    while !f() {
        assert!(Instant::now() < end, "never came: {what}");
        std::thread::sleep(Duration::from_millis(10));
    }
}
/// A computer that sleeps: the connection stands, and nothing comes over it.
#[test]
fn does_not_wait_long_for_a_sleeping_desktop() {
    let f = fake(KEY);
    let l = Link::new(vec![f.url.clone()], KEY.into());
    l.find().unwrap();
    let asleep = f.threads.lock().unwrap();
    let t = Instant::now();
    // Its ping still answers here, so this is the longest way: asked, found again, asked again.
    assert!(matches!(l.poll("/api/threads"), Err(Fail::Offline(_))));
    assert!(t.elapsed() < Duration::from_secs(15), "{:?}", t.elapsed());
    drop(asleep);
    assert!(l.poll("/api/threads").is_ok());
}
