//! Pairing: `terminalvibe://connect?url=http%3A%2F%2F192.168.1.10%3A7690&url=…&token=…`, as the desktop's
//! Settings › Phone shows it as a QR code; or an address and a key typed by hand.
use url::Url;

pub const PORT: u16 = 7690;
/// The desktop makes 24 digits and takes no fewer than 16.
const SHORTEST_KEY: usize = 16;

#[derive(Debug, PartialEq)]
pub struct Pairing {
    pub urls: Vec<String>,
    pub token: String,
}

pub fn parse(link: &str) -> Result<Pairing, String> {
    let not_ours = "This isn’t a TerminalVibe code. On the desktop, open Settings › Phone.";
    let u = Url::parse(link.trim()).map_err(|_| not_ours)?;
    if u.scheme() != "terminalvibe" || u.host_str() != Some("connect") {
        return Err(not_ours.into());
    }
    let (mut urls, mut token) = (vec![], String::new());
    for (k, v) in u.query_pairs() {
        match &*k {
            "url" => {
                let a = address(&v)?;
                if !urls.contains(&a) {
                    urls.push(a);
                }
            }
            "token" => token = key(&v)?,
            _ => {}
        }
    }
    if urls.is_empty() || token.is_empty() {
        return Err("The code is incomplete. Make a new one on the desktop.".into());
    }
    Ok(Pairing { urls, token })
}

/// An address as the link uses it: scheme, host and port, nothing after. What is typed may leave out all but the host.
pub fn address(typed: &str) -> Result<String, String> {
    let bad = || {
        format!(
            "“{}” isn’t an address like 192.168.1.10:{PORT}",
            typed.trim()
        )
    };
    let t = typed.trim();
    let bare = !t.contains("://");
    let u = Url::parse(&if bare {
        format!("http://{t}")
    } else {
        t.to_owned()
    })
    .map_err(|_| bad())?;
    if !matches!(u.scheme(), "http" | "https") || !u.username().is_empty() || u.password().is_some()
    {
        return Err(bad());
    }
    let host = u.host_str().filter(|h| !h.is_empty()).ok_or_else(bad)?;
    // Url forgets a port that is the scheme's own; a bare host means the desktop's port.
    let port = match u.port() {
        Some(p) => format!(":{p}"),
        None if bare && !t.ends_with(":80") => format!(":{PORT}"),
        None => String::new(),
    };
    Ok(format!("{}://{host}{port}", u.scheme()))
}

pub fn key(typed: &str) -> Result<String, String> {
    let k: String = typed.split_whitespace().collect();
    if k.chars().count() < SHORTEST_KEY || !k.bytes().all(|b| b.is_ascii_graphic()) {
        return Err("The key is the long code under the address in Settings › Phone.".into());
    }
    Ok(k)
}

#[cfg(test)]
mod tests {
    use super::*;
    const KEY: &str = "0123456789abcdef01234567";
    #[test]
    fn codes() {
        let l = format!("terminalvibe://connect?url=http%3A%2F%2F192.168.1.10%3A7690&url=http%3A%2F%2F10.0.0.2%3A7690&token={KEY}");
        assert_eq!(
            parse(&l).unwrap(),
            Pairing {
                urls: vec![
                    "http://192.168.1.10:7690".into(),
                    "http://10.0.0.2:7690".into()
                ],
                token: KEY.into()
            }
        );
        assert!(parse("https://example.com").is_err());
        assert!(parse("terminalvibe://connect?url=http%3A%2F%2F1.2.3.4").is_err());
        assert!(parse(&format!("terminalvibe://connect?token={KEY}")).is_err());
        assert!(parse(&format!(
            "terminalvibe://connect?url=file%3A%2F%2F%2Fetc&token={KEY}"
        ))
        .is_err());
        assert!(parse(&format!(
            "terminalvibe://other?url=http%3A%2F%2F1.2.3.4&token={KEY}"
        ))
        .is_err());
    }
    #[test]
    fn addresses() {
        for (typed, is) in [
            ("192.168.1.5", "http://192.168.1.5:7690"),
            (" mac.local ", "http://mac.local:7690"),
            ("192.168.1.5:8000", "http://192.168.1.5:8000"),
            ("http://192.168.1.5:7690/x?y", "http://192.168.1.5:7690"),
            ("https://tv.example.net", "https://tv.example.net"),
            ("[fd00::1]", "http://[fd00::1]:7690"),
        ] {
            assert_eq!(address(typed).unwrap(), is, "{typed}");
        }
        for bad in ["", "ftp://a", "http://me:pw@host", "a b"] {
            assert!(address(bad).is_err(), "{bad}");
        }
    }
    #[test]
    fn keys() {
        assert_eq!(key(" 01234567 89abcdef\n01234567 ").unwrap(), KEY);
        assert!(key("short").is_err());
    }
}
