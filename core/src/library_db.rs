use crate::models::{TrackItem, TrackSource};
use crate::i18n::tr;
use crate::security::snutify_appdata_dir;
use rusqlite::{params, Connection, OpenFlags, OptionalExtension};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::fs::File;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};
use symphonia::core::codecs::CODEC_TYPE_NULL;
use symphonia::core::formats::FormatOptions;
use symphonia::core::io::MediaSourceStream;
use symphonia::core::meta::{MetadataOptions, StandardTagKey, Visual};
use symphonia::core::probe::Hint;

const MAX_HISTORY_ROWS: usize = 200;
const SUPPORTED_EXTS: &[&str] = &["mp3", "flac", "wav", "ogg", "m4a", "aac", "opus", "mp4"];

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AlbumSummary {
    pub id: String,
    pub name: String,
    pub cover_art: Option<String>,
    pub track_count: u32,
    pub created_at: i64,
}

fn library_db_path() -> PathBuf {
    snutify_appdata_dir().join("ferrum_library.db")
}

fn now_unix_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

/// Thư viện của Spytify 1.x. Bản cũ chỉ lưu ở vị trí cố định này trên Windows.
fn legacy_library_db_path() -> Option<PathBuf> {
    let base = std::env::var("LOCALAPPDATA").ok()?;
    Some(PathBuf::from(base).join("Spytify").join("spytify.db"))
}

/// Bản 1.x ghi nguồn nhạc bằng chữ thường nên không đọc thẳng vào [`TrackItem`].
fn parse_legacy_track(raw: &str) -> Option<TrackItem> {
    let value: serde_json::Value = serde_json::from_str(raw).ok()?;
    let text = |key: &str| value[key].as_str().unwrap_or_default().to_string();
    let track = TrackItem {
        id: text("id"),
        title: text("title"),
        artist: text("artist"),
        album: text("album"),
        duration_secs: value["duration_secs"].as_u64().unwrap_or(0),
        path_or_url: text("path_or_url"),
        cover_art: value["cover_art"].as_str().map(str::to_string),
        source: TrackSource::from_str_lossy(value["source"].as_str()?),
        file_size_bytes: value["file_size_bytes"].as_u64(),
    };
    (!track.id.is_empty() && !track.title.is_empty()).then_some(track)
}

type LegacyRow = (TrackItem, i64);

fn read_legacy_rows(old: &Connection, sql: &str, user: &str) -> Result<Vec<LegacyRow>, String> {
    let mut stmt = old.prepare(sql).map_err(|e| e.to_string())?;
    let rows = stmt
        .query_map(params![user], |r| {
            Ok((r.get::<_, Option<String>>(0)?, r.get::<_, Option<i64>>(1)?))
        })
        .map_err(|e| e.to_string())?;
    let mut out = Vec::new();
    for row in rows {
        let (json, at) = row.map_err(|e| e.to_string())?;
        if let Some(track) = json.as_deref().and_then(parse_legacy_track) {
            out.push((track, at.unwrap_or(0) * 1000));
        }
    }
    Ok(out)
}

/// Một lần bài hát được phát. Khác `history`, mỗi lần nghe lại là một dòng mới.
#[derive(Debug, Clone)]
pub struct Play {
    pub track_id: String,
    pub title: String,
    pub artist: String,
    pub duration_secs: u64,
    pub cover_art: Option<String>,
    pub listened_at_ms: i64,
}

pub struct LibraryDb {
    conn: Connection,
}

/// Tên album dùng để so khớp với đám mây.
pub fn album_key(name: &str) -> String {
    name.trim().to_lowercase()
}

impl LibraryDb {
    /// Chép bài yêu thích và lịch sử nghe từ Spytify 1.x, đúng một lần.
    ///
    /// Máy có thể có nhiều tài khoản: chỉ lấy tài khoản dùng gần nhất để không
    /// trộn nhạc của người khác vào. File cũ được mở chỉ đọc.
    fn import_legacy_library(&self, legacy: &Path) -> Result<(), String> {
        const IMPORTED: i64 = 1;
        let version: i64 = self
            .conn
            .query_row("PRAGMA user_version", [], |r| r.get(0))
            .map_err(|e| e.to_string())?;
        if version >= IMPORTED || !legacy.exists() {
            return Ok(());
        }
        let old = Connection::open_with_flags(legacy, OpenFlags::SQLITE_OPEN_READ_ONLY)
            .map_err(|e| e.to_string())?;
        let user: Option<String> = old
            .query_row(
                "SELECT user_id FROM (
                    SELECT user_id, listened_at AS at FROM playback_history
                    UNION ALL
                    SELECT user_id, created_at AS at FROM user_favorites
                 ) ORDER BY at DESC LIMIT 1",
                [],
                |r| r.get(0),
            )
            .optional()
            .map_err(|e| e.to_string())?;

        let tx = self.conn.unchecked_transaction().map_err(|e| e.to_string())?;
        if let Some(user) = user {
            let favorites = read_legacy_rows(
                &old,
                "SELECT track_json, CAST(strftime('%s', created_at) AS INTEGER)
                 FROM user_favorites WHERE user_id = ?1",
                &user,
            )?;
            for (t, at) in favorites {
                tx.execute(
                    "INSERT OR IGNORE INTO favorites
                        (id, title, artist, album, duration_secs, path_or_url, cover_art, source, file_size_bytes, added_at)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
                    params![
                        t.id, t.title, t.artist, t.album, t.duration_secs as i64, t.path_or_url,
                        t.cover_art, t.source.as_str(), t.file_size_bytes.map(|v| v as i64), at,
                    ],
                )
                .map_err(|e| e.to_string())?;
            }

            // Lịch sử xếp theo `seq`: ghi bài cũ trước, và bỏ qua nếu app mới đã
            // có lịch sử riêng để không đẩy bài cũ lên đầu.
            let has_history: bool = tx
                .query_row("SELECT EXISTS(SELECT 1 FROM history)", [], |r| r.get(0))
                .map_err(|e| e.to_string())?;
            if !has_history {
                let mut history = read_legacy_rows(
                    &old,
                    "SELECT track_json, CAST(strftime('%s', MAX(listened_at)) AS INTEGER) AS at
                     FROM playback_history WHERE user_id = ?1
                     GROUP BY track_id ORDER BY at DESC, MAX(id) DESC LIMIT 200",
                    &user,
                )?;
                history.reverse();
                for (t, at) in history {
                    tx.execute(
                        "INSERT INTO history
                            (track_id, title, artist, album, duration_secs, path_or_url, cover_art, source, file_size_bytes, listened_at)
                         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
                        params![
                            t.id, t.title, t.artist, t.album, t.duration_secs as i64, t.path_or_url,
                            t.cover_art, t.source.as_str(), t.file_size_bytes.map(|v| v as i64), at,
                        ],
                    )
                    .map_err(|e| e.to_string())?;
                }
            }
        }
        tx.pragma_update(None, "user_version", IMPORTED)
            .map_err(|e| e.to_string())?;
        tx.commit().map_err(|e| e.to_string())
    }

    /// Chép từng lượt nghe của Spytify 1.x cho Recap, đúng một lần. Chạy sau
    /// [`Self::import_legacy_library`].
    fn import_legacy_plays(&self, legacy: &Path) -> Result<(), String> {
        const IMPORTED: i64 = 2;
        let version: i64 = self
            .conn
            .query_row("PRAGMA user_version", [], |r| r.get(0))
            .map_err(|e| e.to_string())?;
        if version != IMPORTED - 1 || !legacy.exists() {
            return Ok(());
        }
        let old = Connection::open_with_flags(legacy, OpenFlags::SQLITE_OPEN_READ_ONLY)
            .map_err(|e| e.to_string())?;
        let mut stmt = old
            .prepare(
                "SELECT track_id, track_title, artist, duration_secs, track_json,
                        CAST(strftime('%s', listened_at) AS INTEGER) * 1000
                 FROM playback_history
                 WHERE listened_at IS NOT NULL AND user_id = (
                    SELECT user_id FROM playback_history ORDER BY listened_at DESC LIMIT 1
                 )",
            )
            .map_err(|e| e.to_string())?;
        let mut rows = stmt.query([]).map_err(|e| e.to_string())?;

        let tx = self.conn.unchecked_transaction().map_err(|e| e.to_string())?;
        let mut latest = 0;
        let mut plays = Vec::new();
        while let Some(r) = rows.next().map_err(|e| e.to_string())? {
            let Ok(Some(at)) = r.get::<_, Option<i64>>(5) else {
                continue;
            };
            let text = |i: usize| r.get::<_, Option<String>>(i).ok().flatten().unwrap_or_default();
            let cover = serde_json::from_str::<serde_json::Value>(&text(4))
                .ok()
                .and_then(|v| v["cover_art"].as_str().map(str::to_string));
            let secs = r.get::<_, Option<i64>>(3).ok().flatten().unwrap_or(0);
            latest = latest.max(at);
            plays.push((text(0), text(1), text(2), secs, cover, at));
        }
        // Lượt tạm lấy từ `history` trong lúc chưa đọc được file cũ bị thay bằng lượt thật.
        tx.execute("DELETE FROM plays WHERE listened_at <= ?1", params![latest])
            .map_err(|e| e.to_string())?;
        for (id, title, artist, secs, cover, at) in plays {
            if id.is_empty() || title.is_empty() {
                continue;
            }
            tx.execute(
                "INSERT INTO plays (track_id, title, artist, duration_secs, cover_art, listened_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![id, title, artist, secs, cover, at],
            )
            .map_err(|e| e.to_string())?;
        }
        tx.pragma_update(None, "user_version", IMPORTED)
            .map_err(|e| e.to_string())?;
        tx.commit().map_err(|e| e.to_string())
    }

    /// Bản beta đầu chỉ có `history`, mỗi bài một dòng: lấy đó làm lượt nghe ban đầu.
    fn seed_plays(&self) -> Result<(), String> {
        self.conn
            .execute(
                "INSERT INTO plays (track_id, title, artist, duration_secs, cover_art, listened_at)
                 SELECT track_id, title, artist, duration_secs, cover_art, listened_at FROM history
                 WHERE listened_at > (SELECT COALESCE(MAX(listened_at), 0) FROM plays)",
                [],
            )
            .map(|_| ())
            .map_err(|e| e.to_string())
    }

    /// Mọi lượt nghe, cũ trước.
    pub fn get_plays(&self) -> Result<Vec<Play>, String> {
        let mut stmt = self
            .conn
            .prepare(
                "SELECT track_id, title, artist, duration_secs, cover_art, listened_at
                 FROM plays ORDER BY listened_at",
            )
            .map_err(|e| e.to_string())?;
        let rows = stmt
            .query_map([], |r| {
                Ok(Play {
                    track_id: r.get(0)?,
                    title: r.get(1)?,
                    artist: r.get(2)?,
                    duration_secs: r.get::<_, i64>(3)?.max(0) as u64,
                    cover_art: r.get(4)?,
                    listened_at_ms: r.get(5)?,
                })
            })
            .map_err(|e| e.to_string())?;
        rows.collect::<Result<_, _>>().map_err(|e| e.to_string())
    }

    pub fn open_default() -> Result<Self, String> {
        let path = library_db_path();
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
        }
        let conn = Connection::open(path).map_err(|e| e.to_string())?;
        let db = Self { conn };
        db.init_schema()?;
        // Lỗi đọc dữ liệu cũ không được chặn thư viện mới; lần mở sau sẽ thử lại.
        if let Some(legacy) = legacy_library_db_path() {
            let _ = db.import_legacy_library(&legacy);
            let _ = db.import_legacy_plays(&legacy);
        }
        db.seed_plays()?;
        Ok(db)
    }

    #[cfg(test)]
    pub fn open_in_memory() -> Result<Self, String> {
        let conn = Connection::open_in_memory().map_err(|e| e.to_string())?;
        let db = Self { conn };
        db.init_schema()?;
        Ok(db)
    }

    fn init_schema(&self) -> Result<(), String> {
        self.conn
            .execute_batch(
                "CREATE TABLE IF NOT EXISTS favorites (
                    id TEXT PRIMARY KEY,
                    title TEXT NOT NULL,
                    artist TEXT NOT NULL,
                    album TEXT NOT NULL,
                    duration_secs INTEGER NOT NULL,
                    path_or_url TEXT NOT NULL,
                    cover_art TEXT,
                    source TEXT NOT NULL,
                    file_size_bytes INTEGER,
                    added_at INTEGER NOT NULL
                );
                CREATE TABLE IF NOT EXISTS history (
                    seq INTEGER PRIMARY KEY AUTOINCREMENT,
                    track_id TEXT NOT NULL,
                    title TEXT NOT NULL,
                    artist TEXT NOT NULL,
                    album TEXT NOT NULL,
                    duration_secs INTEGER NOT NULL,
                    path_or_url TEXT NOT NULL,
                    cover_art TEXT,
                    source TEXT NOT NULL,
                    file_size_bytes INTEGER,
                    listened_at INTEGER NOT NULL
                );
                CREATE TABLE IF NOT EXISTS plays (
                    id INTEGER PRIMARY KEY,
                    track_id TEXT NOT NULL,
                    title TEXT NOT NULL,
                    artist TEXT NOT NULL,
                    duration_secs INTEGER NOT NULL,
                    cover_art TEXT,
                    listened_at INTEGER NOT NULL
                );
                CREATE INDEX IF NOT EXISTS plays_listened_at ON plays (listened_at);
                CREATE TABLE IF NOT EXISTS albums (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    cover_art TEXT,
                    created_at INTEGER NOT NULL
                );
                CREATE TABLE IF NOT EXISTS album_tracks (
                    album_id TEXT NOT NULL,
                    track_id TEXT NOT NULL,
                    title TEXT NOT NULL,
                    artist TEXT NOT NULL,
                    album TEXT NOT NULL,
                    duration_secs INTEGER NOT NULL,
                    path_or_url TEXT NOT NULL,
                    cover_art TEXT,
                    source TEXT NOT NULL,
                    file_size_bytes INTEGER,
                    position INTEGER NOT NULL,
                    PRIMARY KEY (album_id, track_id)
                );
                CREATE TABLE IF NOT EXISTS removed_items (
                    kind TEXT NOT NULL,
                    id TEXT NOT NULL,
                    sent INTEGER NOT NULL DEFAULT 0,
                    PRIMARY KEY (kind, id)
                );",
            )
            .map_err(|e| e.to_string())
    }

    /// Ghi nhớ mục người dùng đã xóa, để lần đồng bộ sau không kéo nó về lại.
    fn mark_removed(&self, kind: &str, id: &str) -> Result<(), String> {
        self.conn
            .execute(
                "INSERT OR REPLACE INTO removed_items (kind, id, sent) VALUES (?1, ?2, 0)",
                params![kind, id],
            )
            .map(|_| ())
            .map_err(|e| e.to_string())
    }

    fn clear_removed(&self, kind: &str, id: &str) -> Result<(), String> {
        self.conn
            .execute(
                "DELETE FROM removed_items WHERE kind = ?1 AND id = ?2",
                params![kind, id],
            )
            .map(|_| ())
            .map_err(|e| e.to_string())
    }

    /// Các mục đã xóa. Giá trị là `true` khi đám mây đã xóa theo.
    pub fn removed_items(&self, kind: &str) -> Result<HashMap<String, bool>, String> {
        let mut stmt = self
            .conn
            .prepare("SELECT id, sent FROM removed_items WHERE kind = ?1")
            .map_err(|e| e.to_string())?;
        let rows = stmt
            .query_map(params![kind], |r| Ok((r.get(0)?, r.get(1)?)))
            .map_err(|e| e.to_string())?;
        rows.collect::<Result<_, _>>().map_err(|e| e.to_string())
    }

    pub fn mark_removed_sent(&self, kind: &str, id: &str) -> Result<(), String> {
        self.conn
            .execute(
                "UPDATE removed_items SET sent = 1 WHERE kind = ?1 AND id = ?2",
                params![kind, id],
            )
            .map(|_| ())
            .map_err(|e| e.to_string())
    }

    pub fn toggle_favorite(&self, track: &TrackItem) -> Result<bool, String> {
        let exists: i64 = self
            .conn
            .query_row(
                "SELECT COUNT(1) FROM favorites WHERE id = ?1",
                params![track.id],
                |r| r.get(0),
            )
            .map_err(|e| e.to_string())?;

        if exists > 0 {
            self.conn
                .execute("DELETE FROM favorites WHERE id = ?1", params![track.id])
                .map_err(|e| e.to_string())?;
            self.mark_removed("favorite", &track.id)?;
            return Ok(false);
        }

        self.conn
            .execute(
                "INSERT INTO favorites
                    (id, title, artist, album, duration_secs, path_or_url, cover_art, source, file_size_bytes, added_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
                params![
                    track.id,
                    track.title,
                    track.artist,
                    track.album,
                    track.duration_secs as i64,
                    track.path_or_url,
                    track.cover_art,
                    track.source.as_str(),
                    track.file_size_bytes.map(|v| v as i64),
                    now_unix_ms(),
                ],
            )
            .map_err(|e| e.to_string())?;
        self.clear_removed("favorite", &track.id)?;
        Ok(true)
    }

    pub fn get_favorites(&self) -> Result<Vec<TrackItem>, String> {
        let mut stmt = self
            .conn
            .prepare(
                "SELECT id, title, artist, album, duration_secs, path_or_url, cover_art, source, file_size_bytes
                 FROM favorites ORDER BY added_at DESC",
            )
            .map_err(|e| e.to_string())?;
        let rows = stmt
            .query_map([], map_track_row)
            .map_err(|e| e.to_string())?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row.map_err(|e| e.to_string())?);
        }
        Ok(out)
    }

    pub fn record_history(&self, track: &TrackItem) -> Result<(), String> {
        let now = now_unix_ms();
        self.conn
            .execute(
                "INSERT INTO plays (track_id, title, artist, duration_secs, cover_art, listened_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![
                    track.id,
                    track.title,
                    track.artist,
                    track.duration_secs as i64,
                    track.cover_art,
                    now,
                ],
            )
            .map_err(|e| e.to_string())?;
        self.conn
            .execute("DELETE FROM history WHERE track_id = ?1", params![track.id])
            .map_err(|e| e.to_string())?;
        self.conn
            .execute(
                "INSERT INTO history
                    (track_id, title, artist, album, duration_secs, path_or_url, cover_art, source, file_size_bytes, listened_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
                params![
                    track.id,
                    track.title,
                    track.artist,
                    track.album,
                    track.duration_secs as i64,
                    track.path_or_url,
                    track.cover_art,
                    track.source.as_str(),
                    track.file_size_bytes.map(|v| v as i64),
                    now,
                ],
            )
            .map_err(|e| e.to_string())?;

        self.conn
            .execute(
                "DELETE FROM history WHERE seq NOT IN (
                    SELECT seq FROM history ORDER BY seq DESC LIMIT ?1
                )",
                params![MAX_HISTORY_ROWS as i64],
            )
            .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn get_history(&self, limit: usize) -> Result<Vec<TrackItem>, String> {
        let capped = limit.clamp(1, MAX_HISTORY_ROWS) as i64;
        let mut stmt = self
            .conn
            .prepare(
                "SELECT track_id, title, artist, album, duration_secs, path_or_url, cover_art, source, file_size_bytes
                 FROM history ORDER BY seq DESC LIMIT ?1",
            )
            .map_err(|e| e.to_string())?;
        let rows = stmt
            .query_map(params![capped], map_track_row)
            .map_err(|e| e.to_string())?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row.map_err(|e| e.to_string())?);
        }
        Ok(out)
    }

    pub fn album_create(&self, name: &str) -> Result<AlbumSummary, String> {
        let clean = name.trim();
        if clean.is_empty() {
            return Err(tr("Tên album không được để trống", "Enter an album name").to_string());
        }
        let ts = now_unix_ms();
        let id = format!("alb_{ts}");
        self.conn
            .execute(
                "INSERT INTO albums (id, name, cover_art, created_at) VALUES (?1, ?2, NULL, ?3)",
                params![id, clean, ts],
            )
            .map_err(|e| e.to_string())?;
        self.clear_removed("album", &album_key(clean))?;
        Ok(AlbumSummary {
            id,
            name: clean.to_string(),
            cover_art: None,
            track_count: 0,
            created_at: ts,
        })
    }

    pub fn album_delete(&self, album_id: &str) -> Result<(), String> {
        // Album kéo từ đám mây có id khác ở máy này, nên nhớ theo tên.
        let name: Option<String> = self
            .conn
            .query_row(
                "SELECT name FROM albums WHERE id = ?1",
                params![album_id],
                |r| r.get(0),
            )
            .ok();
        if let Some(name) = name {
            self.mark_removed("album", &album_key(&name))?;
        }
        self.conn
            .execute("DELETE FROM album_tracks WHERE album_id = ?1", params![album_id])
            .map_err(|e| e.to_string())?;
        self.conn
            .execute("DELETE FROM albums WHERE id = ?1", params![album_id])
            .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn album_set_cover(
        &self,
        album_id: &str,
        cover_art: Option<String>,
    ) -> Result<AlbumSummary, String> {
        let clean = cover_art.and_then(|value| {
            let trimmed = value.trim().to_string();
            if trimmed.is_empty() {
                None
            } else {
                Some(trimmed)
            }
        });
        let updated = self
            .conn
            .execute(
                "UPDATE albums SET cover_art = ?1 WHERE id = ?2",
                params![clean, album_id],
            )
            .map_err(|e| e.to_string())?;
        if updated == 0 {
            return Err(tr("Album không tồn tại", "This album no longer exists").to_string());
        }
        self.conn
            .query_row(
                "SELECT a.id, a.name, a.cover_art, COUNT(t.track_id) AS cnt, a.created_at
                 FROM albums a
                 LEFT JOIN album_tracks t ON t.album_id = a.id
                 WHERE a.id = ?1
                 GROUP BY a.id",
                params![album_id],
                |r| {
                    Ok(AlbumSummary {
                        id: r.get(0)?,
                        name: r.get(1)?,
                        cover_art: r.get(2)?,
                        track_count: r.get::<_, i64>(3)?.max(0) as u32,
                        created_at: r.get(4)?,
                    })
                },
            )
            .map_err(|e| e.to_string())
    }

    pub fn album_list(&self) -> Result<Vec<AlbumSummary>, String> {
        let mut stmt = self
            .conn
            .prepare(
                "SELECT a.id, a.name, a.cover_art, COUNT(t.track_id) AS cnt, a.created_at
                 FROM albums a
                 LEFT JOIN album_tracks t ON t.album_id = a.id
                 GROUP BY a.id
                 ORDER BY a.created_at DESC",
            )
            .map_err(|e| e.to_string())?;
        let rows = stmt
            .query_map([], |r| {
                Ok(AlbumSummary {
                    id: r.get(0)?,
                    name: r.get(1)?,
                    cover_art: r.get(2)?,
                    track_count: r.get::<_, i64>(3)?.max(0) as u32,
                    created_at: r.get(4)?,
                })
            })
            .map_err(|e| e.to_string())?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row.map_err(|e| e.to_string())?);
        }
        Ok(out)
    }

    pub fn album_add_track(&self, album_id: &str, track: &TrackItem) -> Result<(), String> {
        let pos: i64 = self
            .conn
            .query_row(
                "SELECT COALESCE(MAX(position) + 1, 0) FROM album_tracks WHERE album_id = ?1",
                params![album_id],
                |r| r.get(0),
            )
            .map_err(|e| e.to_string())?;

        self.conn
            .execute(
                "INSERT OR REPLACE INTO album_tracks
                    (album_id, track_id, title, artist, album, duration_secs, path_or_url, cover_art, source, file_size_bytes, position)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)",
                params![
                    album_id,
                    track.id,
                    track.title,
                    track.artist,
                    track.album,
                    track.duration_secs as i64,
                    track.path_or_url,
                    track.cover_art,
                    track.source.as_str(),
                    track.file_size_bytes.map(|v| v as i64),
                    pos,
                ],
            )
            .map_err(|e| e.to_string())?;

        if let Some(ref art) = track.cover_art {
            let _ = self.conn.execute(
                "UPDATE albums SET cover_art = COALESCE(cover_art, ?1) WHERE id = ?2",
                params![art, album_id],
            );
        }
        Ok(())
    }

    pub fn album_remove_track(&self, album_id: &str, track_id: &str) -> Result<(), String> {
        self.conn
            .execute(
                "DELETE FROM album_tracks WHERE album_id = ?1 AND track_id = ?2",
                params![album_id, track_id],
            )
            .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn album_get_tracks(&self, album_id: &str) -> Result<Vec<TrackItem>, String> {
        let mut stmt = self
            .conn
            .prepare(
                "SELECT track_id, title, artist, album, duration_secs, path_or_url, cover_art, source, file_size_bytes
                 FROM album_tracks WHERE album_id = ?1 ORDER BY position ASC",
            )
            .map_err(|e| e.to_string())?;
        let rows = stmt
            .query_map(params![album_id], map_track_row)
            .map_err(|e| e.to_string())?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row.map_err(|e| e.to_string())?);
        }
        Ok(out)
    }
}

fn map_track_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<TrackItem> {
    let source_raw: String = row.get(7)?;
    let size_opt: Option<i64> = row.get(8)?;
    Ok(TrackItem {
        id: row.get(0)?,
        title: row.get(1)?,
        artist: row.get(2)?,
        album: row.get(3)?,
        duration_secs: row.get::<_, i64>(4)?.max(0) as u64,
        path_or_url: row.get(5)?,
        cover_art: row.get(6)?,
        source: TrackSource::from_str_lossy(&source_raw),
        file_size_bytes: size_opt.map(|v| v.max(0) as u64),
    })
}

pub fn scan_local_folder(dir_path: &str) -> Result<Vec<TrackItem>, String> {
    let clean = dir_path.trim().trim_matches('"');
    let root = Path::new(clean);
    if !root.exists() || !root.is_dir() {
        return Err(tr("Thư mục không tồn tại hoặc không hợp lệ", "This folder doesn't exist or can't be read").to_string());
    }
    let mut tracks = Vec::new();
    collect_audio_files(root, &mut tracks, 0);
    tracks.sort_by(|a, b| a.title.to_lowercase().cmp(&b.title.to_lowercase()));
    Ok(tracks)
}

fn cover_ext_from_visual(visual: &Visual) -> &'static str {
    let mt = visual.media_type.to_ascii_lowercase();
    if mt.contains("png") {
        return "png";
    }
    if mt.contains("webp") {
        return "webp";
    }
    if mt.contains("jpeg") || mt.contains("jpg") {
        return "jpg";
    }
    let data = &visual.data;
    if data.starts_with(&[0x89, b'P', b'N', b'G']) {
        return "png";
    }
    if data.len() >= 12 && &data[0..4] == b"RIFF" && &data[8..12] == b"WEBP" {
        return "webp";
    }
    "jpg"
}

fn cache_embedded_cover(visual: &Visual) -> Option<String> {
    if visual.data.is_empty() {
        return None;
    }
    let ext = cover_ext_from_visual(visual);
    let mut hasher = Sha256::new();
    hasher.update(&visual.data);
    let digest = hasher.finalize();
    let hex_prefix: String = digest.iter().take(8).map(|b| format!("{b:02x}")).collect();
    let dir = snutify_appdata_dir().join("local_covers");
    let _ = std::fs::create_dir_all(&dir);
    let out_path = dir.join(format!("{hex_prefix}.{ext}"));
    if !out_path.exists() {
        if std::fs::write(&out_path, &visual.data).is_err() {
            return None;
        }
    }
    Some(out_path.to_string_lossy().to_string())
}

fn find_sidecar_cover(path: &Path) -> Option<String> {
    let parent = path.parent()?;
    let exts = ["jpg", "jpeg", "png", "webp"];
    if let Some(stem) = path.file_stem().and_then(|s| s.to_str()) {
        for ext in exts {
            let candidate = parent.join(format!("{stem}.{ext}"));
            if candidate.is_file() {
                return Some(candidate.to_string_lossy().to_string());
            }
        }
    }
    for base in ["cover", "folder", "front", "Cover", "Folder", "Front"] {
        for ext in exts {
            let candidate = parent.join(format!("{base}.{ext}"));
            if candidate.is_file() {
                return Some(candidate.to_string_lossy().to_string());
            }
        }
    }
    None
}

fn extract_local_metadata(
    path: &Path,
) -> (Option<String>, Option<String>, Option<String>, u64, Option<String>) {
    let mut title: Option<String> = None;
    let mut artist: Option<String> = None;
    let mut album: Option<String> = None;
    let mut duration_secs: u64 = 0;
    let mut cover_art: Option<String> = None;

    if let Ok(file) = File::open(path) {
        let mss = MediaSourceStream::new(Box::new(file), Default::default());
        let mut hint = Hint::new();
        if let Some(ext) = path.extension().and_then(|e| e.to_str()) {
            hint.with_extension(&ext.to_ascii_lowercase());
        }
        if let Ok(mut probed) = symphonia::default::get_probe().format(
            &hint,
            mss,
            &FormatOptions {
                enable_gapless: true,
                ..Default::default()
            },
            &MetadataOptions::default(),
        ) {
            if let Some(track) = probed.format.tracks().iter().find(|t| {
                t.codec_params.codec != CODEC_TYPE_NULL
                    && (t.codec_params.sample_rate.is_some()
                        || t.codec_params.channels.is_some())
            }) {
                if let (Some(base), Some(frames)) =
                    (track.codec_params.time_base, track.codec_params.n_frames)
                {
                    let time = base.calc_time(frames);
                    duration_secs = time.seconds + if time.frac >= 0.5 { 1 } else { 0 };
                }
            }

            let mut apply_rev = |rev: &symphonia::core::meta::MetadataRevision| {
                for tag in rev.tags() {
                    if let Some(key) = tag.std_key {
                        let val = tag.value.to_string();
                        let trimmed = val.trim();
                        if trimmed.is_empty() {
                            continue;
                        }
                        match key {
                            StandardTagKey::TrackTitle if title.is_none() => {
                                title = Some(trimmed.to_string());
                            }
                            StandardTagKey::Artist if artist.is_none() => {
                                artist = Some(trimmed.to_string());
                            }
                            StandardTagKey::Album if album.is_none() => {
                                album = Some(trimmed.to_string());
                            }
                            _ => {}
                        }
                    }
                }
                if cover_art.is_none() {
                    if let Some(visual) = rev.visuals().first() {
                        cover_art = cache_embedded_cover(visual);
                    }
                }
            };

            if let Some(meta) = probed.metadata.get() {
                if let Some(rev) = meta.current() {
                    apply_rev(rev);
                }
            }
            if let Some(rev) = probed.format.metadata().current() {
                apply_rev(rev);
            }
        }
    }

    if cover_art.is_none() {
        cover_art = find_sidecar_cover(path);
    }

    (title, artist, album, duration_secs, cover_art)
}

pub fn extract_local_cover_path(path: &str) -> Option<String> {
    let (_, _, _, _, cover) = extract_local_metadata(Path::new(path));
    cover
}

fn collect_audio_files(dir: &Path, out: &mut Vec<TrackItem>, depth: usize) {
    if depth > 6 || out.len() >= 2000 {
        return;
    }
    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_dir() {
            collect_audio_files(&path, out, depth + 1);
            continue;
        }
        let Some(ext) = path.extension().and_then(|e| e.to_str()) else {
            continue;
        };
        let ext_lower = ext.to_ascii_lowercase();
        if !SUPPORTED_EXTS.contains(&ext_lower.as_str()) {
            continue;
        }
        let stem = path
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("Local Track")
            .trim();
        let (fallback_artist, fallback_title) = if let Some((a, t)) = stem.split_once(" - ") {
            (a.trim().to_string(), t.trim().to_string())
        } else {
            ("Local Audio".to_string(), stem.to_string())
        };
        let (meta_title, meta_artist, meta_album, duration_secs, cover_art) =
            extract_local_metadata(&path);
        let size = entry.metadata().ok().map(|m| m.len());
        let full_path = path.to_string_lossy().to_string();
        out.push(TrackItem {
            id: format!("loc_{}", full_path.to_lowercase()),
            title: meta_title.unwrap_or(fallback_title),
            artist: meta_artist.unwrap_or(fallback_artist),
            album: meta_album.unwrap_or_else(|| ext_lower.to_ascii_uppercase()),
            duration_secs,
            path_or_url: full_path,
            cover_art,
            source: TrackSource::Local,
            file_size_bytes: size,
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_track(id: &str) -> TrackItem {
        TrackItem {
            id: id.to_string(),
            title: format!("Track {id}"),
            artist: "Spytify Artist".to_string(),
            album: "Test Album".to_string(),
            duration_secs: 200,
            path_or_url: format!("id_{id}"),
            cover_art: None,
            source: TrackSource::YouTube,
            file_size_bytes: None,
        }
    }

    #[test]
    fn imports_latest_legacy_account_once() {
        let dir = std::env::temp_dir().join(format!("spytify_legacy_{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("spytify.db");
        let old = Connection::open(&path).unwrap();
        old.execute_batch(
            r#"CREATE TABLE user_favorites (user_id TEXT, track_id TEXT, track_json TEXT, created_at DATETIME);
            CREATE TABLE playback_history (id INTEGER PRIMARY KEY, user_id TEXT, track_id TEXT,
                listened_at DATETIME, track_json TEXT, track_title TEXT, artist TEXT, duration_secs INTEGER);
            INSERT INTO user_favorites VALUES
                ('me', 'a', '{"id":"a","title":"A","artist":"X","album":"","duration_secs":10,"path_or_url":"u","cover_art":null,"source":"soundcloud","file_size_bytes":null}', '2026-01-02 00:00:00'),
                ('other', 'z', '{"id":"z","title":"Z","source":"youtube"}', '2025-01-02 00:00:00');
            INSERT INTO playback_history VALUES
                (1, 'me', 'a', '2026-01-01 00:00:00', '{"id":"a","title":"A","source":"soundcloud","cover_art":"c"}', 'A', 'X', 60),
                (4, 'me', 'a', '2026-01-01 05:00:00', '{"id":"a","title":"A","source":"soundcloud"}', 'A', 'X', 60),
                (2, 'me', 'b', '2026-01-03 00:00:00', '{"id":"b","title":"B","source":"youtube"}', 'B', 'Y', NULL),
                (3, 'me', 'c', '2026-01-02 00:00:00', NULL, 'C', 'Y', 90);"#,
        )
        .unwrap();

        let db = LibraryDb::open_in_memory().unwrap();
        db.import_legacy_library(&path).unwrap();
        let favorites = db.get_favorites().unwrap();
        assert_eq!(favorites.len(), 1);
        assert_eq!(favorites[0].source, TrackSource::SoundCloud);
        let ids: Vec<_> = db.get_history(10).unwrap().into_iter().map(|t| t.id).collect();
        assert_eq!(ids, ["b", "a"]);

        // Lượt nghe giữ đủ từng lần, kể cả khi trước đó đã tạm lấy từ lịch sử.
        db.seed_plays().unwrap();
        db.record_history(&sample_track("new")).unwrap();
        for _ in 0..2 {
            db.import_legacy_plays(&path).unwrap();
            db.seed_plays().unwrap();
            let plays: Vec<_> = db.get_plays().unwrap().into_iter().map(|p| p.track_id).collect();
            assert_eq!(plays, ["a", "a", "c", "b", "new"]);
        }
        assert_eq!(db.get_plays().unwrap()[0].cover_art.as_deref(), Some("c"));

        // Bỏ thích rồi mở lại app thì bài không được quay về.
        db.toggle_favorite(&favorites[0]).unwrap();
        db.import_legacy_library(&path).unwrap();
        assert!(db.get_favorites().unwrap().is_empty());
        drop(old);
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn removed_items_are_remembered_until_added_again() {
        let db = LibraryDb::open_in_memory().unwrap();
        let t = sample_track("yt_1");
        db.toggle_favorite(&t).unwrap();
        db.toggle_favorite(&t).unwrap();
        assert_eq!(db.removed_items("favorite").unwrap().get("yt_1"), Some(&false));
        db.mark_removed_sent("favorite", "yt_1").unwrap();
        assert_eq!(db.removed_items("favorite").unwrap().get("yt_1"), Some(&true));
        db.toggle_favorite(&t).unwrap();
        assert!(db.removed_items("favorite").unwrap().is_empty());

        let album = db.album_create("Mưa Đêm").unwrap();
        db.album_delete(&album.id).unwrap();
        assert!(db.removed_items("album").unwrap().contains_key("mưa đêm"));
        db.album_create("mưa đêm").unwrap();
        assert!(db.removed_items("album").unwrap().is_empty());
    }

    #[test]
    fn favorites_toggle_roundtrip() {
        let db = LibraryDb::open_in_memory().unwrap();
        let t = sample_track("yt_1");
        assert!(db.toggle_favorite(&t).unwrap());
        assert_eq!(db.get_favorites().unwrap().len(), 1);
        assert!(!db.toggle_favorite(&t).unwrap());
        assert!(db.get_favorites().unwrap().is_empty());
    }

    #[test]
    fn history_keeps_latest_200_deduped() {
        let db = LibraryDb::open_in_memory().unwrap();
        for i in 0..205 {
            db.record_history(&sample_track(&format!("t_{i}"))).unwrap();
        }
        let rows = db.get_history(200).unwrap();
        assert_eq!(rows.len(), 200);
        assert_eq!(rows[0].id, "t_204");
        assert_eq!(rows[199].id, "t_5");
    }

    #[test]
    fn scans_local_audio_files_only() {
        let dir = std::env::temp_dir().join(format!("ferrum_scan_test_{}", now_unix_ms()));
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join("Kavinsky - Nightcall.flac"), b"fakeflac").unwrap();
        std::fs::write(dir.join("notes.txt"), b"ignore").unwrap();

        let scanned = scan_local_folder(dir.to_str().unwrap()).unwrap();
        assert_eq!(scanned.len(), 1);
        assert_eq!(scanned[0].title, "Nightcall");
        assert_eq!(scanned[0].artist, "Kavinsky");
        assert_eq!(scanned[0].album, "FLAC");
        assert_eq!(scanned[0].source, TrackSource::Local);
        assert_eq!(scanned[0].file_size_bytes, Some(8));
        assert!(scanned[0].cover_art.is_none());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn extracts_sidecar_cover_art_for_local_audio() {
        let dir = std::env::temp_dir().join(format!("ferrum_cover_test_{}", now_unix_ms()));
        std::fs::create_dir_all(&dir).unwrap();
        let audio = dir.join("song.mp3");
        let cover = dir.join("cover.jpg");
        std::fs::write(&audio, b"fakemp3").unwrap();
        std::fs::write(&cover, b"\xff\xd8\xff\xe0fakejpg").unwrap();

        let scanned = scan_local_folder(dir.to_str().unwrap()).unwrap();
        assert_eq!(scanned.len(), 1);
        assert_eq!(
            scanned[0].cover_art.as_deref(),
            Some(cover.to_string_lossy().as_ref())
        );
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn album_crud_roundtrip() {
        let db = LibraryDb::open_in_memory().unwrap();
        let alb = db.album_create("Night Vibes").unwrap();
        assert_eq!(alb.name, "Night Vibes");
        assert_eq!(alb.track_count, 0);

        let t1 = sample_track("yt_a");
        let t2 = sample_track("yt_b");
        db.album_add_track(&alb.id, &t1).unwrap();
        db.album_add_track(&alb.id, &t2).unwrap();

        let listed = db.album_list().unwrap();
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].track_count, 2);

        let tracks = db.album_get_tracks(&alb.id).unwrap();
        assert_eq!(tracks.len(), 2);
        assert_eq!(tracks[0].id, "yt_a");

        db.album_remove_track(&alb.id, "yt_a").unwrap();
        assert_eq!(db.album_get_tracks(&alb.id).unwrap().len(), 1);

        db.album_delete(&alb.id).unwrap();
        assert!(db.album_list().unwrap().is_empty());
    }
}
