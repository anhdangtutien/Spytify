//! Dữ liệu nhỏ dạng JSON của app, giữ trong cùng file SQLite với thư viện nhạc.
//!
//! Trước đây mỗi loại là một file `<tên>.json`, app tắt đúng lúc ghi là hỏng
//! file. SQLite hoặc ghi trọn vẹn, hoặc giữ nguyên bản cũ. File cũ được chép vào
//! đúng một lần và không bị xóa.

use crate::security::snutify_appdata_dir;
use rusqlite::{params, Connection, OptionalExtension};
use std::path::{Path, PathBuf};
use std::sync::Mutex;

struct LocalStore {
    conn: Connection,
    /// Các thư mục có thể còn file JSON của bản trước.
    old_dirs: Vec<PathBuf>,
}

impl LocalStore {
    fn open_default() -> Result<Self, String> {
        let dir = snutify_appdata_dir();
        std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
        #[cfg_attr(not(windows), allow(unused_mut))]
        let mut old_dirs = vec![dir.clone()];
        // Riêng lịch sử nghe theo tài khoản trên Windows từng nằm ở thư mục khác.
        #[cfg(windows)]
        if let Ok(roaming) = std::env::var("APPDATA") {
            old_dirs.push(Path::new(&roaming).join("Spytify Ferrum"));
        }
        Self::open(&dir.join("ferrum_library.db"), old_dirs)
    }

    fn open(db: &Path, old_dirs: Vec<PathBuf>) -> Result<Self, String> {
        let conn = Connection::open(db).map_err(|e| e.to_string())?;
        conn.execute_batch(
            "CREATE TABLE IF NOT EXISTS documents (
                name TEXT PRIMARY KEY,
                body TEXT NOT NULL
            );",
        )
        .map_err(|e| e.to_string())?;
        Ok(Self { conn, old_dirs })
    }

    fn load(&self, name: &str) -> Result<Option<String>, String> {
        let saved = self
            .conn
            .query_row("SELECT body FROM documents WHERE name = ?1", [name], |r| r.get(0))
            .optional()
            .map_err(|e| e.to_string())?;
        if saved.is_some() {
            return Ok(saved);
        }
        // File đã hỏng từ trước thì bỏ qua, app bắt đầu lại từ trống như trước giờ.
        let old = self
            .old_dirs
            .iter()
            .filter_map(|dir| std::fs::read_to_string(dir.join(format!("{name}.json"))).ok())
            .find(|text| serde_json::from_str::<serde::de::IgnoredAny>(text).is_ok());
        if let Some(old) = &old {
            self.save(name, old)?;
        }
        Ok(old)
    }

    fn save(&self, name: &str, json: &str) -> Result<(), String> {
        self.conn
            .execute(
                "INSERT INTO documents (name, body) VALUES (?1, ?2)
                 ON CONFLICT (name) DO UPDATE SET body = excluded.body",
                params![name, json],
            )
            .map(|_| ())
            .map_err(|e| e.to_string())
    }
}

/// Giữ kết nối mở, vì vài mục được đọc ngay lúc dựng giao diện.
fn with_store<T>(run: impl FnOnce(&LocalStore) -> Result<T, String>) -> Result<T, String> {
    static STORE: Mutex<Option<LocalStore>> = Mutex::new(None);
    let mut store = STORE.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
    if store.is_none() {
        *store = Some(LocalStore::open_default()?);
    }
    store.as_ref().ok_or_else(String::new).and_then(run)
}

pub fn load(name: &str) -> Result<Option<String>, String> {
    with_store(|store| store.load(name))
}

pub fn save(name: &str, json: &str) -> Result<(), String> {
    with_store(|store| store.save(name, json))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn copies_the_old_file_once_and_keeps_it() {
        let dir = std::env::temp_dir().join(format!("ferrum_store_{}", uuid::Uuid::new_v4()));
        let other = dir.join("other");
        std::fs::create_dir_all(&other).unwrap();
        let old = dir.join("album_meta.json");
        std::fs::write(&old, r#"{"a":1}"#).unwrap();
        std::fs::write(dir.join("broken.json"), r#"{"a":"#).unwrap();
        std::fs::write(other.join("account_history_me.json"), "[]").unwrap();
        let open = || LocalStore::open(&dir.join("test.db"), vec![dir.clone(), other.clone()]).unwrap();

        let store = open();
        assert_eq!(store.load("album_meta").unwrap().as_deref(), Some(r#"{"a":1}"#));
        assert_eq!(store.load("account_history_me").unwrap().as_deref(), Some("[]"));
        store.save("album_meta", r#"{"a":2}"#).unwrap();
        drop(store);
        assert_eq!(open().load("album_meta").unwrap().as_deref(), Some(r#"{"a":2}"#));
        assert_eq!(std::fs::read_to_string(&old).unwrap(), r#"{"a":1}"#);

        assert_eq!(open().load("broken").unwrap(), None);
        assert_eq!(open().load("missing").unwrap(), None);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
