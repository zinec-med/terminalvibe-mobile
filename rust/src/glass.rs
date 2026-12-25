//! The desktop's window as it comes: a head of JSON with its length before it, then the pictures it tells of.
use crate::api::types::{Look, Patch};
use crate::json::*;
use serde_json::Value;

pub fn unpacked(b: &[u8]) -> Option<Look> {
    let n = u32::from_le_bytes(b.get(..4)?.try_into().ok()?) as usize;
    let mut at = n.checked_add(4)?;
    let v: Value = serde_json::from_slice(b.get(4..at)?).ok()?;
    let side = |v: &Value, k: &str| int(&v[k]).clamp(0, 1 << 15) as i32;
    let mut parts = vec![];
    for p in list(&v["parts"]) {
        let to = at.checked_add(int(&p["size"]).max(0) as usize)?;
        parts.push(Patch {
            x: side(p, "x"),
            y: side(p, "y"),
            w: side(p, "w"),
            h: side(p, "h"),
            bytes: b.get(at..to)?.to_vec(),
        });
        at = to;
    }
    Some(Look {
        n: int(&v["n"]),
        w: side(&v, "w"),
        h: side(&v, "h"),
        by: side(&v, "by").max(1),
        whole: v["whole"] == true,
        about: v["about"].to_string(),
        parts,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn a_picture_in_parts() {
        let head = r#"{"n":7,"w":4,"h":3,"by":2,"whole":true,"about":{"scale":1},"parts":[{"x":0,"y":0,"w":4,"h":3,"size":2},{"x":1,"y":1,"w":1,"h":1,"size":3}]}"#;
        let mut b = (head.len() as u32).to_le_bytes().to_vec();
        b.extend(head.as_bytes());
        b.extend([1, 2, 3, 4, 5]);
        let l = unpacked(&b).unwrap();
        assert_eq!((l.n, l.w, l.h, l.by, l.whole), (7, 4, 3, 2, true));
        assert_eq!(l.parts[1].bytes, [3, 4, 5]);
        assert_eq!(l.about, r#"{"scale":1}"#);
        // Cut short on the way, or not ours at all.
        assert!(unpacked(&b[..b.len() - 1]).is_none());
        assert!(unpacked(&[255; 9]).is_none());
        assert!(unpacked(b"").is_none());
    }
}
