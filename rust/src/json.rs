//! Reading the desktop's JSON: it was JavaScript's once, so "empty" has many shapes.
use base64::Engine;
use serde_json::Value;

pub fn text(v: &Value, key: &str) -> String {
    match &v[key] {
        Value::String(s) => s.clone(),
        Value::Number(n) => n.to_string(),
        _ => String::new(),
    }
}
/// A text that says something, or nothing.
pub fn some(v: &Value, key: &str) -> Option<String> {
    Some(text(v, key)).filter(|s| !s.is_empty())
}
pub fn yes(v: &Value) -> bool {
    match v {
        Value::Null => false,
        Value::Bool(b) => *b,
        Value::Number(n) => n.as_f64() != Some(0.0),
        Value::String(s) => !s.is_empty(),
        _ => true,
    }
}
pub fn int(v: &Value) -> i64 {
    v.as_i64()
        .or_else(|| v.as_f64().map(|f| f as i64))
        .unwrap_or(0)
}
pub fn list(v: &Value) -> &[Value] {
    v.as_array().map_or(&[], Vec::as_slice)
}
pub fn strings(v: &Value) -> Vec<String> {
    list(v)
        .iter()
        .filter_map(|s| s.as_str().map(Into::into))
        .collect()
}
/// A moment as milliseconds: the desktop writes ISO texts in histories, numbers elsewhere.
pub fn time(v: &Value) -> i64 {
    match v {
        Value::String(s) => iso(s).unwrap_or(0),
        v => int(v),
    }
}
fn iso(s: &str) -> Option<i64> {
    let n = |from: usize, to: usize| s.get(from..to)?.parse::<i64>().ok();
    let (y, m, d) = (n(0, 4)?, n(5, 7)?, n(8, 10)?);
    let (h, min, sec) = (
        n(11, 13).unwrap_or(0),
        n(14, 16).unwrap_or(0),
        n(17, 19).unwrap_or(0),
    );
    let rest = s.get(19..).unwrap_or("");
    let digits: String = rest
        .strip_prefix('.')
        .unwrap_or("")
        .chars()
        .take_while(char::is_ascii_digit)
        .collect();
    let ms = format!("{digits:0<3}")[..3].parse::<i64>().unwrap_or(0);
    // +02:00 or -0530: what is left after the fraction.
    let zone = rest
        .trim_start_matches('.')
        .trim_start_matches(|c: char| c.is_ascii_digit());
    let shift = match zone.as_bytes().first() {
        Some(sign @ (b'+' | b'-')) => {
            let z: String = zone[1..].chars().filter(char::is_ascii_digit).collect();
            let z = z.parse::<i64>().unwrap_or(0);
            (z / 100 * 60 + z % 100) * if *sign == b'-' { -1 } else { 1 }
        }
        _ => 0,
    };
    // Days since 1970 of a date (Howard Hinnant's algorithm).
    let y = if m <= 2 { y - 1 } else { y };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let doy = (153 * (m + if m > 2 { -3 } else { 9 }) + 2) / 5 + d - 1;
    let days = era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468;
    Some(((days * 24 + h) * 60 + min - shift) * 60_000 + sec * 1000 + ms)
}
/// `data:image/png;base64,…` as its kind and bytes.
pub fn data_url(s: &str) -> Option<(String, Vec<u8>)> {
    let (head, data) = s.strip_prefix("data:")?.split_once(',')?;
    let kind = head.strip_suffix(";base64")?;
    Some((kind.to_owned(), unb64(data)?))
}
pub fn unb64(s: &str) -> Option<Vec<u8>> {
    base64::engine::general_purpose::STANDARD
        .decode(s.trim())
        .ok()
}
pub fn b64(b: &[u8]) -> String {
    base64::engine::general_purpose::STANDARD.encode(b)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    #[test]
    fn times() {
        assert_eq!(time(&json!("1970-01-01T00:00:00.000Z")), 0);
        assert_eq!(time(&json!("2026-12-25T10:03:04.5Z")), 1_798_192_984_500);
        assert_eq!(time(&json!("2026-12-25T12:03:04+02:00")), 1_798_192_984_000);
        assert_eq!(
            time(&json!("2026-12-25T04:33:04.123456-0530")),
            1_798_192_984_123
        );
        assert_eq!(time(&json!(42.0)), 42);
        assert_eq!(time(&json!("junk")), 0);
        assert_eq!(time(&json!("é2026-12")), 0);
    }
    #[test]
    fn data_urls() {
        assert_eq!(
            data_url("data:image/png;base64,aGk="),
            Some(("image/png".into(), b"hi".to_vec()))
        );
        assert_eq!(data_url("https://x"), None);
    }
}
