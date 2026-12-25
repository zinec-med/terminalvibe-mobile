//! Projects have their logos as drawings and Windows icons, too, which Flutter doesn't show: they become PNGs here.
use resvg::{tiny_skia, usvg};
use std::io::Cursor;

/// Pixels on a side: enough for the largest place on the sharpest screen.
const SIDE: u32 = 160;

/// A picture the phone can show, or none.
pub fn shown(kind: &str, data: Vec<u8>) -> Option<Vec<u8>> {
    match kind {
        "image/png" | "image/jpeg" | "image/webp" | "image/gif" => Some(data),
        "image/svg+xml" => drawing(&data),
        "image/x-icon" | "image/vnd.microsoft.icon" => icon(&data),
        _ => None,
    }
}
fn drawing(data: &[u8]) -> Option<Vec<u8>> {
    let tree = usvg::Tree::from_data(data, &usvg::Options::default()).ok()?;
    let (w, h) = (tree.size().width(), tree.size().height());
    let k = SIDE as f32 / w.max(h);
    let mut to = tiny_skia::Pixmap::new(SIDE, SIDE)?;
    let at = tiny_skia::Transform::from_scale(k, k)
        .post_translate((SIDE as f32 - w * k) / 2.0, (SIDE as f32 - h * k) / 2.0);
    resvg::render(&tree, at, &mut to.as_mut());
    // Nothing but words in it, for which there are no letters here: better none than an empty place.
    if to.pixels().iter().all(|p| p.alpha() == 0) {
        return None;
    }
    to.encode_png().ok()
}
fn icon(data: &[u8]) -> Option<Vec<u8>> {
    let dir = ico::IconDir::read(Cursor::new(data)).ok()?;
    // The smallest that is large enough, or else the largest.
    let best = dir.entries().iter().max_by_key(|e| {
        let w = e.width() as i64;
        if w >= SIDE as i64 {
            10_000 - w
        } else {
            w
        }
    })?;
    let mut out = Vec::new();
    best.decode().ok()?.write_png(&mut out).ok()?;
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn drawings_become_pictures() {
        let svg = r##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 10"><rect width="20" height="10" fill="#f00"/></svg>"##;
        let png = shown("image/svg+xml", svg.into()).unwrap();
        let p = tiny_skia::Pixmap::decode_png(&png).unwrap();
        assert_eq!((p.width(), p.height()), (SIDE, SIDE));
        // Not square: it stands in the middle.
        assert_eq!(p.pixel(80, 4).unwrap().alpha(), 0);
        assert_eq!(p.pixel(80, 80).unwrap().red(), 255);
        let empty = r#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 9 9"/>"#;
        assert_eq!(shown("image/svg+xml", empty.into()), None);
        assert_eq!(shown("image/svg+xml", b"nonsense".to_vec()), None);
    }
    #[test]
    fn icons_become_pictures() {
        let mut dir = ico::IconDir::new(ico::ResourceType::Icon);
        for n in [16, 48, 32] {
            let i = ico::IconImage::from_rgba_data(n, n, vec![200; (n * n * 4) as usize]);
            dir.add_entry(ico::IconDirEntry::encode(&i).unwrap());
        }
        let mut file = Vec::new();
        dir.write(&mut file).unwrap();
        let png = shown("image/x-icon", file).unwrap();
        assert_eq!(tiny_skia::Pixmap::decode_png(&png).unwrap().width(), 48);
        assert_eq!(shown("image/x-icon", vec![0, 0, 1, 0]), None);
        assert_eq!(shown("text/html", vec![1]), None);
    }
}
