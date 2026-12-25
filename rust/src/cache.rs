//! What was last seen of each desktop, so that the app opens with something in it, also away from home.
use serde_json::Value;
use std::path::PathBuf;

/// Threads kept beside the list; the ones not opened for longest go first.
const KEPT: usize = 40;

pub struct Cache {
    dir: Option<PathBuf>,
}
impl Cache {
    pub fn new(root: &str, desktop: &str) -> Cache {
        let dir = (!root.is_empty()).then(|| PathBuf::from(root).join(safe(desktop)));
        if let Some(d) = &dir {
            let _ = std::fs::create_dir_all(d);
        }
        Cache { dir }
    }
    pub fn read(&self, name: &str) -> Option<Value> {
        serde_json::from_slice(&std::fs::read(self.file(name)?).ok()?).ok()
    }
    pub fn write(&self, name: &str, body: &str) {
        let Some(f) = self.file(name) else { return };
        // Whole or not at all: the system may end the app at any moment.
        let new = f.with_extension("new");
        if std::fs::write(&new, body).is_ok() {
            let _ = std::fs::rename(new, f);
        }
        self.tidy();
    }
    pub fn forget(&self, name: &str) {
        if let Some(f) = self.file(name) {
            let _ = std::fs::remove_file(f);
        }
    }
    fn file(&self, name: &str) -> Option<PathBuf> {
        Some(self.dir.as_ref()?.join(format!("{}.json", safe(name))))
    }
    fn tidy(&self) {
        let Some(d) = &self.dir else { return };
        let mut l: Vec<_> = std::fs::read_dir(d)
            .into_iter()
            .flatten()
            .flatten()
            .filter(|e| e.file_name().to_string_lossy().starts_with("thread-"))
            .filter_map(|e| Some((e.metadata().ok()?.modified().ok()?, e.path())))
            .collect();
        if l.len() <= KEPT {
            return;
        }
        l.sort();
        for (_, p) in &l[..l.len() - KEPT] {
            let _ = std::fs::remove_file(p);
        }
    }
}
pub fn remove(root: &str, desktop: &str) {
    if !root.is_empty() && !desktop.is_empty() {
        let _ = std::fs::remove_dir_all(PathBuf::from(root).join(safe(desktop)));
    }
}
/// Ids come from the network: as a file's name, never a path.
fn safe(id: &str) -> String {
    id.chars()
        .take(100)
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '-' {
                c
            } else {
                '_'
            }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn keeps_and_tidies() {
        let root = std::env::temp_dir().join(format!("tv-cache-{}", std::process::id()));
        let root = root.to_str().unwrap();
        let c = Cache::new(root, "../desk");
        c.write("threads", "[1]");
        assert_eq!(c.read("threads"), Some(serde_json::json!([1])));
        for i in 0..KEPT + 5 {
            c.write(&format!("thread-{i}"), "{}");
        }
        let n = std::fs::read_dir(PathBuf::from(root).join("___desk"))
            .unwrap()
            .count();
        assert_eq!(n, KEPT + 1);
        c.forget("threads");
        assert_eq!(c.read("threads"), None);
        remove(root, "../desk");
        assert!(!PathBuf::from(root).join("___desk").exists());
        let _ = std::fs::remove_dir_all(root);
    }
}
