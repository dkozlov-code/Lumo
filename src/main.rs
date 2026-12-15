use serde::{Deserialize, Serialize};
use std::{collections::BTreeMap, fs, io, path::PathBuf};
mod model;
#[cfg(target_os = "macos")]
mod ui;
#[cfg(target_os = "macos")]
fn main() {
    if std::env::args().any(|a| a == "--install-smoke-model") {
        model::install(0, 0).expect("ONNX install");
        eprintln!("Model installation and ONNX session ready");
        return;
    }
    ui::run()
}
#[cfg(not(target_os = "macos"))]
fn main() {
    eprintln!("Lumo requires macOS")
}

#[derive(Default, Serialize, Deserialize)]
struct Book {
    days: BTreeMap<String, BTreeMap<String, u64>>,
    labels: BTreeMap<String, i8>,
    automatic: BTreeMap<String, i8>,
    sites: bool,
    paused: bool,
    model: String,
}
fn path() -> PathBuf {
    PathBuf::from(std::env::var_os("HOME").expect("HOME"))
        .join("Library/Application Support/Lumo/activity.json")
}
impl Book {
    fn load() -> io::Result<Self> {
        match fs::read(path()) {
            Ok(data) => Ok(serde_json::from_slice(&data)?),
            Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(Self::default()),
            Err(e) => Err(e),
        }
    }
    fn save(&self) -> io::Result<()> {
        use std::io::Write;
        use std::os::unix::fs::OpenOptionsExt;
        let p = path();
        fs::create_dir_all(p.parent().unwrap())?;
        let tmp = p.with_extension("tmp");
        let mut file = fs::OpenOptions::new()
            .create(true)
            .truncate(true)
            .write(true)
            .mode(0o600)
            .open(&tmp)?;
        file.write_all(&serde_json::to_vec(self)?)?;
        fs::rename(tmp, p)
    }
    fn record(&mut self, day: String, key: String, elapsed: u64) {
        if self.paused || key.is_empty() || elapsed > 4 || elapsed == 0 {
            return;
        }
        *self.days.entry(day).or_default().entry(key).or_default() += elapsed;
        while self.days.len() > 30 {
            self.days.pop_first();
        }
    }
    fn class(&self, key: &str) -> i8 {
        if let Some(v) = self.labels.get(key).or_else(|| self.automatic.get(key)) {
            return *v;
        }
        match key.to_lowercase().as_str() {
            "github.com"
            | "docs.rs"
            | "visual studio code"
            | "code"
            | "xcode"
            | "terminal"
            | "zed"
            | "figma"
            | "developer.apple.com" => 1,
            "tiktok.com" | "instagram.com" | "reddit.com" | "x.com" | "netflix.com" => -1,
            _ => 0,
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn gaps() {
        let mut b = Book::default();
        for n in [2, 90, 2] {
            b.record("day".into(), "Xcode".into(), n)
        }
        b.paused = true;
        b.record("day".into(), "Xcode".into(), 2);
        assert_eq!(b.days["day"]["Xcode"], 4)
    }
    #[test]
    fn overrides() {
        let mut b = Book::default();
        assert_eq!(b.class("Xcode"), 1);
        b.automatic.insert("Xcode".into(), -1);
        assert_eq!(b.class("Xcode"), -1);
        b.labels.insert("Xcode".into(), 0);
        assert_eq!(b.class("Xcode"), 0)
    }
    #[test]
    fn retention() {
        let mut b = Book::default();
        for i in 1..=31 {
            b.record(format!("{i:02}"), "Zed".into(), 2)
        }
        assert_eq!(b.days.len(), 30);
        assert!(!b.days.contains_key("01"));
        let bytes = serde_json::to_vec(&b).unwrap();
        assert_eq!(serde_json::from_slice::<Book>(&bytes).unwrap().days, b.days)
    }
}
