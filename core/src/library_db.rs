use crate::models::{TrackItem, TrackSource};
use crate::i18n::tr;
use crate::security::snutify_appdata_dir;
use rusqlite::{params, Connection, OpenFlags, OptionalExtension};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::{HashMap, HashSet};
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
    pub description: String,
    pub cover_art: Option<String>,
    pub track_count: u32,
    pub created_at: i64,
}

/// Playlist của Vesper được ghim là một album có id bắt đầu như vậy, nhờ đó đi
/// theo tài khoản như mọi album khác. Giao diện không xếp nó vào Thư viện.
const VESPER_PIN_PREFIX: &str = "vesper_";

pub fn is_vesper_pin(album_id: &str) -> bool {
    album_id.starts_with(VESPER_PIN_PREFIX)
}

/// Playlist của Vesper mà người dùng đã ghim.
#[derive(Debug, Clone)]
pub struct VesperPinDto {
    pub title: String,
    pub tracks: Vec<TrackItem>,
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

/// Tên album dùng để so khớp, không phân biệt chữ hoa.
pub fn album_key(name: &str) -> String {
    name.trim().to_lowercase()
}

/// Album chưa thuộc tài khoản nào: tạo lúc chưa đăng nhập, hoặc có từ bản cũ.
/// Tài khoản nào cũng thấy, cho tới khi lần đồng bộ đầu tiên gán chủ.
pub const NO_OWNER: &str = "";
/// Máy chủ báo album là của tài khoản khác nhưng không cho biết là ai. Album
/// được giữ lại và ẩn đi, tới khi đúng chủ đăng nhập.
pub const OTHER_OWNER: &str = "?";

/// Album đầy đủ, dùng khi đồng bộ.
#[derive(Debug, Clone)]
pub struct StoredAlbum {
    pub id: String,
    pub name: String,
    pub description: String,
    pub cover_art: Option<String>,
    pub created_at: i64,
    pub owner: String,
    /// Nội dung trên đám mây ở lần đồng bộ gần nhất.
    pub synced: Option<String>,
    pub tracks: Vec<TrackItem>,
}

/// Mục đã xóa của từng tài khoản, để album bị xóa ở tài khoản này không bị xóa
/// theo ở tài khoản khác.
pub(crate) fn removed_favorite_kind(owner: &str) -> String {
    format!("favorite:{owner}")
}

fn removed_album_kind(owner: &str) -> String {
    format!("album:{owner}")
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
        db.add_favorite_owner()?;
        if !db.albums_have_owner()? {
            // Tên và mô tả đã sửa trước đây nằm riêng trong mục này.
            let meta = crate::local_store::load("album_meta")?;
            db.add_album_owner(meta.as_deref())?;
        }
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
        db.add_favorite_owner()?;
        db.add_album_owner(None)?;
        Ok(db)
    }

    pub(crate) fn begin(&self) -> Result<rusqlite::Transaction<'_>, String> {
        rusqlite::Transaction::new_unchecked(&self.conn, rusqlite::TransactionBehavior::Immediate)
            .map_err(|e| e.to_string())
    }

    fn albums_have_owner(&self) -> Result<bool, String> {
        self.conn
            .query_row(
                "SELECT EXISTS(SELECT 1 FROM pragma_table_info('albums') WHERE name = 'owner')",
                [],
                |r| r.get(0),
            )
            .map_err(|e| e.to_string())
    }

    /// Bảng yêu thích của bản cũ chỉ giữ mỗi bài một lần cho cả máy. Dựng lại để
    /// mỗi tài khoản có danh sách riêng, bài cũ bắt đầu ở trạng thái chưa có chủ.
    fn add_favorite_owner(&self) -> Result<(), String> {
        const HAS_OWNER: &str =
            "SELECT EXISTS(SELECT 1 FROM pragma_table_info('favorites') WHERE name = 'owner')";
        let done = || {
            self.conn
                .query_row(HAS_OWNER, [], |r| r.get::<_, bool>(0))
                .map_err(|e| e.to_string())
        };
        if done()? {
            return Ok(());
        }
        let tx = self.begin()?;
        // Một kết nối khác có thể vừa làm xong trong lúc chờ.
        if done()? {
            return Ok(());
        }
        tx.execute_batch(
            "CREATE TABLE favorites_new (
                id TEXT NOT NULL,
                title TEXT NOT NULL,
                artist TEXT NOT NULL,
                album TEXT NOT NULL,
                duration_secs INTEGER NOT NULL,
                path_or_url TEXT NOT NULL,
                cover_art TEXT,
                source TEXT NOT NULL,
                file_size_bytes INTEGER,
                added_at INTEGER NOT NULL,
                owner TEXT NOT NULL DEFAULT '',
                PRIMARY KEY (owner, id)
             );
             INSERT INTO favorites_new
                (id, title, artist, album, duration_secs, path_or_url, cover_art, source, file_size_bytes, added_at)
             SELECT id, title, artist, album, duration_secs, path_or_url, cover_art, source, file_size_bytes, added_at
             FROM favorites ORDER BY rowid;
             DROP TABLE favorites;
             ALTER TABLE favorites_new RENAME TO favorites;",
        )
        .map_err(|e| e.to_string())?;
        tx.commit().map_err(|e| e.to_string())
    }

    /// Thêm chủ sở hữu cho album của bản cũ, đúng một lần. Album cũ bắt đầu ở
    /// trạng thái chưa có chủ. `meta` là tên và mô tả đã sửa, theo id album.
    fn add_album_owner(&self, meta: Option<&str>) -> Result<(), String> {
        let tx = self.begin()?;
        // Một kết nối khác có thể vừa làm xong trong lúc chờ.
        if self.albums_have_owner()? {
            return Ok(());
        }
        tx.execute_batch(
            "ALTER TABLE albums ADD COLUMN owner TEXT NOT NULL DEFAULT '';
             ALTER TABLE albums ADD COLUMN description TEXT NOT NULL DEFAULT '';
             ALTER TABLE albums ADD COLUMN synced TEXT;",
        )
        .map_err(|e| e.to_string())?;
        let meta: serde_json::Value = meta
            .and_then(|raw| serde_json::from_str(raw).ok())
            .unwrap_or_default();
        for (id, fields) in meta.as_object().into_iter().flatten() {
            let text = |key: &str| fields[key].as_str().unwrap_or_default().trim();
            tx.execute(
                "UPDATE albums SET name = COALESCE(NULLIF(?2, ''), name), description = ?3
                 WHERE id = ?1",
                params![id, text("name"), text("description")],
            )
            .map_err(|e| e.to_string())?;
        }
        tx.commit().map_err(|e| e.to_string())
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
                );
                CREATE TABLE IF NOT EXISTS dm_contacts (
                    owner TEXT NOT NULL,
                    lower_name TEXT NOT NULL,
                    display_name TEXT NOT NULL,
                    updated_at INTEGER NOT NULL,
                    PRIMARY KEY (owner, lower_name)
                );
                CREATE TABLE IF NOT EXISTS spyjam_messages (
                    channel_key TEXT NOT NULL,
                    id TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    msg_json TEXT NOT NULL,
                    updated_at INTEGER NOT NULL,
                    PRIMARY KEY (channel_key, id)
                );
                CREATE INDEX IF NOT EXISTS idx_spyjam_messages_channel_time
                    ON spyjam_messages (channel_key, created_at);",
            )
            .map_err(|e| e.to_string())
    }

    /// Đọc các tin nhắn Spy Jam đã cache trong SQLite theo thứ tự thời gian tăng dần.
    pub fn spyjam_list_messages(
        &self,
        channel_key: &str,
        limit: usize,
    ) -> Result<Vec<crate::spyjam::SpyJamMessageDto>, String> {
        let key = channel_key.trim();
        if key.is_empty() {
            return Ok(Vec::new());
        }
        let lim = (limit.clamp(1, 500)) as i64;
        let mut stmt = self
            .conn
            .prepare(
                "SELECT msg_json FROM (
                    SELECT msg_json, created_at, rowid
                    FROM spyjam_messages
                    WHERE channel_key = ?1
                    ORDER BY created_at DESC, rowid DESC
                    LIMIT ?2
                 ) ORDER BY created_at ASC, rowid ASC",
            )
            .map_err(|e| e.to_string())?;
        let rows = stmt
            .query_map(params![key, lim], |row| row.get::<_, String>(0))
            .map_err(|e| e.to_string())?;
        let mut out = Vec::new();
        for row in rows {
            let raw = row.map_err(|e| e.to_string())?;
            if let Ok(msg) = serde_json::from_str::<crate::spyjam::SpyJamMessageDto>(&raw) {
                out.push(msg);
            }
        }
        Ok(out)
    }

    /// Đối chiếu server-first: ghi mới / cập nhật tin từ server vào SQLite,
    /// gỡ tin đã bị xóa trên server trong cửa sổ đồng bộ, và giữ tối đa 500 tin/kênh.
    pub fn spyjam_sync_channel_messages(
        &self,
        channel_key: &str,
        server_msgs: &[crate::spyjam::SpyJamMessageDto],
    ) -> Result<(), String> {
        let key = channel_key.trim();
        if key.is_empty() {
            return Ok(());
        }
        let now_ms = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_millis() as i64)
            .unwrap_or(0);
        let tx = self.begin()?;

        if server_msgs.is_empty() {
            tx.execute(
                "DELETE FROM spyjam_messages WHERE channel_key = ?1",
                params![key],
            )
            .map_err(|e| e.to_string())?;
            tx.commit().map_err(|e| e.to_string())?;
            return Ok(());
        }

        let oldest_created = server_msgs
            .iter()
            .map(|m| m.created_at.as_str())
            .filter(|s| !s.is_empty())
            .min()
            .unwrap_or("");

        let server_ids: std::collections::HashSet<&str> = server_msgs
            .iter()
            .map(|m| m.id.as_str())
            .filter(|id| !id.is_empty())
            .collect();

        // Xóa các tin trong cửa sổ thời gian từ server đã bị xóa phía server.
        let mut existing_ids: Vec<String> = Vec::new();
        {
            let mut stmt = tx
                .prepare(
                    "SELECT id FROM spyjam_messages
                     WHERE channel_key = ?1 AND (?2 = '' OR created_at >= ?2)",
                )
                .map_err(|e| e.to_string())?;
            let rows = stmt
                .query_map(params![key, oldest_created], |row| row.get::<_, String>(0))
                .map_err(|e| e.to_string())?;
            for row in rows {
                let id = row.map_err(|e| e.to_string())?;
                if !server_ids.contains(id.as_str()) {
                    existing_ids.push(id);
                }
            }
        }
        for stale_id in existing_ids {
            tx.execute(
                "DELETE FROM spyjam_messages WHERE channel_key = ?1 AND id = ?2",
                params![key, stale_id],
            )
            .map_err(|e| e.to_string())?;
        }

        for msg in server_msgs {
            if msg.id.trim().is_empty() {
                continue;
            }
            let json = serde_json::to_string(msg).map_err(|e| e.to_string())?;
            tx.execute(
                "INSERT INTO spyjam_messages (channel_key, id, created_at, msg_json, updated_at)
                 VALUES (?1, ?2, ?3, ?4, ?5)
                 ON CONFLICT(channel_key, id) DO UPDATE SET
                   created_at = excluded.created_at,
                   msg_json = excluded.msg_json,
                   updated_at = excluded.updated_at",
                params![key, msg.id, msg.created_at, json, now_ms],
            )
            .map_err(|e| e.to_string())?;
        }

        // Giữ tối đa 500 tin gần nhất cho mỗi kênh.
        tx.execute(
            "DELETE FROM spyjam_messages
             WHERE channel_key = ?1 AND id NOT IN (
                 SELECT id FROM spyjam_messages
                 WHERE channel_key = ?1
                 ORDER BY created_at DESC, rowid DESC
                 LIMIT 500
             )",
            params![key],
        )
        .map_err(|e| e.to_string())?;

        tx.commit().map_err(|e| e.to_string())
    }

    pub fn spyjam_upsert_message(
        &self,
        channel_key: &str,
        msg: &crate::spyjam::SpyJamMessageDto,
    ) -> Result<(), String> {
        let key = channel_key.trim();
        if key.is_empty() || msg.id.trim().is_empty() {
            return Ok(());
        }
        let now_ms = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_millis() as i64)
            .unwrap_or(0);
        let json = serde_json::to_string(msg).map_err(|e| e.to_string())?;
        self.conn
            .execute(
                "INSERT INTO spyjam_messages (channel_key, id, created_at, msg_json, updated_at)
                 VALUES (?1, ?2, ?3, ?4, ?5)
                 ON CONFLICT(channel_key, id) DO UPDATE SET
                   created_at = excluded.created_at,
                   msg_json = excluded.msg_json,
                   updated_at = excluded.updated_at",
                params![key, msg.id, msg.created_at, json, now_ms],
            )
            .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn spyjam_delete_message(
        &self,
        channel_key: &str,
        message_id: &str,
    ) -> Result<(), String> {
        let key = channel_key.trim();
        let id = message_id.trim();
        if key.is_empty() || id.is_empty() {
            return Ok(());
        }
        self.conn
            .execute(
                "DELETE FROM spyjam_messages WHERE channel_key = ?1 AND id = ?2",
                params![key, id],
            )
            .map_err(|e| e.to_string())?;
        Ok(())
    }

    /// Danh sách người đã nhắn tin riêng (kể cả chưa kết bạn), mới nhất ở đầu.
    pub fn dm_list_contacts(&self, owner: &str) -> Result<Vec<String>, String> {
        let key = if owner.trim().is_empty() { "guest" } else { owner.trim() };
        let mut stmt = self
            .conn
            .prepare(
                "SELECT display_name FROM dm_contacts WHERE owner = ?1 ORDER BY updated_at DESC, rowid DESC",
            )
            .map_err(|e| e.to_string())?;
        let rows = stmt
            .query_map(params![key], |row| row.get::<_, String>(0))
            .map_err(|e| e.to_string())?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row.map_err(|e| e.to_string())?);
        }
        Ok(out)
    }

    /// Lưu người nhận vào danh sách đoạn chat riêng và đẩy lên đầu danh sách.
    pub fn dm_record_contact(
        &self,
        owner: &str,
        display_name: &str,
    ) -> Result<Vec<String>, String> {
        let clean = display_name.trim();
        if clean.is_empty() {
            return self.dm_list_contacts(owner);
        }
        let key = if owner.trim().is_empty() { "guest" } else { owner.trim() };
        let lower = clean.to_lowercase();
        let now_ms = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_millis() as i64)
            .unwrap_or(0);
        self.conn
            .execute(
                "INSERT INTO dm_contacts (owner, lower_name, display_name, updated_at)
                 VALUES (?1, ?2, ?3, ?4)
                 ON CONFLICT(owner, lower_name) DO UPDATE SET
                   display_name = excluded.display_name,
                   updated_at = excluded.updated_at",
                params![key, lower, clean, now_ms],
            )
            .map_err(|e| e.to_string())?;
        self.dm_list_contacts(key)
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

    /// Thích hoặc bỏ thích cho tài khoản `owner`. Bài chưa có chủ cũng được tính,
    /// vì tài khoản nào cũng đang thấy nó.
    pub fn toggle_favorite(&self, owner: &str, track: &TrackItem) -> Result<bool, String> {
        let tx = self.begin()?;
        let removed = tx
            .execute(
                "DELETE FROM favorites WHERE id = ?1 AND owner IN (?2, '')",
                params![track.id, owner],
            )
            .map_err(|e| e.to_string())?;
        if removed > 0 {
            self.mark_removed(&removed_favorite_kind(owner), &track.id)?;
        } else {
            self.add_favorite(owner, track)?;
            self.clear_removed(&removed_favorite_kind(owner), &track.id)?;
        }
        tx.commit().map_err(|e| e.to_string())?;
        Ok(removed == 0)
    }

    pub(crate) fn remove_favorite_synced(&self, owner: &str, track_id: &str) -> Result<(), String> {
        self.conn
            .execute(
                "DELETE FROM favorites WHERE id = ?1 AND owner IN (?2, '')",
                params![track_id, owner],
            )
            .map(|_| ())
            .map_err(|e| e.to_string())
    }

    pub(crate) fn add_favorite(&self, owner: &str, track: &TrackItem) -> Result<(), String> {
        self.conn
            .execute(
                "INSERT OR IGNORE INTO favorites
                    (id, title, artist, album, duration_secs, path_or_url, cover_art, source, file_size_bytes, added_at, owner)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)",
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
                    owner,
                ],
            )
            .map(|_| ())
            .map_err(|e| e.to_string())
    }

    /// Bài yêu thích mà tài khoản `owner` được thấy, kể cả bài chưa có chủ.
    pub fn get_favorites(&self, owner: &str) -> Result<Vec<TrackItem>, String> {
        let mut stmt = self
            .conn
            .prepare(
                "SELECT id, title, artist, album, duration_secs, path_or_url, cover_art, source, file_size_bytes
                 FROM favorites f
                 WHERE owner = ?1 OR (owner = '' AND NOT EXISTS (
                    SELECT 1 FROM favorites mine WHERE mine.id = f.id AND mine.owner = ?1
                 ))
                 ORDER BY added_at DESC, rowid DESC",
            )
            .map_err(|e| e.to_string())?;
        let rows = stmt
            .query_map(params![owner], map_track_row)
            .map_err(|e| e.to_string())?;
        rows.collect::<Result<_, _>>().map_err(|e| e.to_string())
    }

    /// Giao bài yêu thích chưa có chủ, và những bài đã bỏ thích của bản cũ, cho
    /// tài khoản vừa đồng bộ.
    pub(crate) fn claim_favorites(&self, owner: &str) -> Result<(), String> {
        let tx = self.begin()?;
        tx.execute("UPDATE OR IGNORE favorites SET owner = ?1 WHERE owner = ''", params![owner])
            .map_err(|e| e.to_string())?;
        tx.execute("DELETE FROM favorites WHERE owner = ''", [])
            .map_err(|e| e.to_string())?;
        let kind = removed_favorite_kind(owner);
        for old in ["favorite".to_string(), removed_favorite_kind(NO_OWNER)] {
            // Tài khoản này đã thích lại thì thôi.
            tx.execute(
                "UPDATE OR IGNORE removed_items SET kind = ?1 WHERE kind = ?2
                 AND id NOT IN (SELECT id FROM favorites WHERE owner = ?3)",
                params![kind, old, owner],
            )
            .map_err(|e| e.to_string())?;
            tx.execute("DELETE FROM removed_items WHERE kind = ?1", params![old])
                .map_err(|e| e.to_string())?;
        }
        tx.commit().map_err(|e| e.to_string())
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
            .execute(
                "DELETE FROM history
                 WHERE track_id = ?1
                    OR (LOWER(TRIM(title)) = LOWER(TRIM(?2)) AND LOWER(TRIM(artist)) = LOWER(TRIM(?3)))",
                params![track.id, track.title, track.artist],
            )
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
        let mut seen = std::collections::HashSet::<(String, String)>::new();
        for row in rows {
            let track = row.map_err(|e| e.to_string())?;
            let key = (
                track.title.trim().to_lowercase(),
                track.artist.trim().to_lowercase(),
            );
            if seen.insert(key) {
                out.push(track);
            }
        }
        Ok(out)
    }

    pub fn album_create(&self, owner: &str, name: &str) -> Result<AlbumSummary, String> {
        let clean = name.trim();
        if clean.is_empty() {
            return Err(tr("Tên album không được để trống", "Enter an album name").to_string());
        }
        // Id dùng chung trên đám mây cho mọi tài khoản, nên không được trùng.
        let id = format!("alb_{}", uuid::Uuid::new_v4());
        self.album_insert(&id, owner, clean)?;
        self.album_summary(&id)
    }

    fn album_insert(&self, id: &str, owner: &str, name: &str) -> Result<(), String> {
        self.conn
            .execute(
                "INSERT INTO albums (id, name, cover_art, created_at, owner)
                 VALUES (?1, ?2, NULL, ?3, ?4)",
                params![id, name, now_unix_ms(), owner],
            )
            .map(|_| ())
            .map_err(|e| e.to_string())
    }

    /// Các playlist đã ghim, mới nhất trước. Hai máy cùng ghim một tên thì chỉ
    /// lấy bản mới hơn.
    pub fn vesper_pins(&self, owner: &str) -> Result<Vec<VesperPinDto>, String> {
        let mut pins: Vec<VesperPinDto> = Vec::new();
        for album in self.album_list(owner)? {
            if !is_vesper_pin(&album.id) || pins.iter().any(|p| p.title == album.name) {
                continue;
            }
            let tracks = self.album_get_tracks(&album.id)?;
            if !tracks.is_empty() {
                pins.push(VesperPinDto { title: album.name, tracks });
            }
        }
        Ok(pins)
    }

    /// Ghim một playlist, thay cho bản đang ghim cùng tên.
    pub fn vesper_pin(&self, owner: &str, title: &str, tracks: &[TrackItem]) -> Result<(), String> {
        let title = Some(title.trim()).filter(|t| !t.is_empty()).unwrap_or("Vesper-07");
        let tx = self.begin()?;
        self.drop_vesper_pins(owner, title)?;
        let id = format!("{VESPER_PIN_PREFIX}{}", uuid::Uuid::new_v4());
        self.album_insert(&id, owner, title)?;
        for track in tracks {
            self.album_add_track(&id, track)?;
        }
        tx.commit().map_err(|e| e.to_string())
    }

    pub fn vesper_unpin(&self, owner: &str, title: &str) -> Result<(), String> {
        let tx = self.begin()?;
        self.drop_vesper_pins(owner, title)?;
        tx.commit().map_err(|e| e.to_string())
    }

    /// Bỏ mọi bản ghim trùng tên, kể cả bản do máy khác ghim.
    fn drop_vesper_pins(&self, owner: &str, title: &str) -> Result<(), String> {
        for album in self.album_list(owner)? {
            if is_vesper_pin(&album.id) && album.name == title {
                self.mark_album_removed(owner, &album.id)?;
                self.album_drop(&album.id)?;
            }
        }
        Ok(())
    }

    /// Xóa album và ghi nhớ để lần đồng bộ sau xóa theo trên tài khoản `owner`.
    pub fn album_delete(&self, owner: &str, album_id: &str) -> Result<(), String> {
        let tx = self.begin()?;
        self.mark_removed(&removed_album_kind(owner), album_id)?;
        self.album_drop(album_id)?;
        tx.commit().map_err(|e| e.to_string())
    }

    /// Chỉ xóa bản trên máy.
    pub(crate) fn album_drop(&self, album_id: &str) -> Result<(), String> {
        for sql in [
            "DELETE FROM album_tracks WHERE album_id = ?1",
            "DELETE FROM albums WHERE id = ?1",
        ] {
            self.conn
                .execute(sql, params![album_id])
                .map_err(|e| e.to_string())?;
        }
        Ok(())
    }

    /// Id các album mà tài khoản này đã xóa.
    pub(crate) fn removed_albums(&self, owner: &str) -> Result<HashSet<String>, String> {
        Ok(self.removed_items(&removed_album_kind(owner))?.into_keys().collect())
    }

    /// Bản cũ nhớ album đã xóa theo tên. Lấy ra những tên chưa kịp gửi lên đám
    /// mây rồi bỏ cách nhớ cũ đó.
    pub(crate) fn take_removed_album_names(&self) -> Result<HashSet<String>, String> {
        let names = self
            .removed_items("album")?
            .into_iter()
            .filter_map(|(name, sent)| (!sent).then_some(name))
            .collect();
        self.conn
            .execute("DELETE FROM removed_items WHERE kind = 'album'", [])
            .map_err(|e| e.to_string())?;
        Ok(names)
    }

    pub(crate) fn mark_album_removed(&self, owner: &str, album_id: &str) -> Result<(), String> {
        self.mark_removed(&removed_album_kind(owner), album_id)
    }

    pub fn album_update(
        &self,
        album_id: &str,
        name: &str,
        description: &str,
    ) -> Result<AlbumSummary, String> {
        self.conn
            .execute(
                "UPDATE albums SET name = COALESCE(NULLIF(?2, ''), name), description = ?3
                 WHERE id = ?1",
                params![album_id, name.trim(), description.trim()],
            )
            .map_err(|e| e.to_string())?;
        self.album_summary(album_id)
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
        self.conn
            .execute(
                "UPDATE albums SET cover_art = ?1 WHERE id = ?2",
                params![clean, album_id],
            )
            .map_err(|e| e.to_string())?;
        self.album_summary(album_id)
    }

    fn album_summary(&self, album_id: &str) -> Result<AlbumSummary, String> {
        self.conn
            .query_row(
                &format!("{SELECT_ALBUM} WHERE a.id = ?1 GROUP BY a.id"),
                params![album_id],
                map_album_row,
            )
            .optional()
            .map_err(|e| e.to_string())?
            .ok_or_else(|| tr("Album không tồn tại", "This album no longer exists").to_string())
    }

    /// Album mà tài khoản `owner` được thấy, kể cả album chưa có chủ.
    pub fn album_list(&self, owner: &str) -> Result<Vec<AlbumSummary>, String> {
        let mut stmt = self
            .conn
            .prepare(&format!(
                "{SELECT_ALBUM} WHERE a.owner IN (?1, '')
                 GROUP BY a.id ORDER BY a.created_at DESC, a.rowid DESC"
            ))
            .map_err(|e| e.to_string())?;
        let rows = stmt
            .query_map(params![owner], map_album_row)
            .map_err(|e| e.to_string())?;
        rows.collect::<Result<_, _>>().map_err(|e| e.to_string())
    }

    /// Một album đầy đủ, của bất kỳ tài khoản nào.
    pub(crate) fn album_stored(&self, album_id: &str) -> Result<Option<StoredAlbum>, String> {
        let album = self
            .conn
            .query_row(
                "SELECT id, name, description, cover_art, created_at, owner, synced
                 FROM albums WHERE id = ?1",
                params![album_id],
                |r| {
                    Ok(StoredAlbum {
                        id: r.get(0)?,
                        name: r.get(1)?,
                        description: r.get(2)?,
                        cover_art: r.get(3)?,
                        created_at: r.get(4)?,
                        owner: r.get(5)?,
                        synced: r.get(6)?,
                        tracks: Vec::new(),
                    })
                },
            )
            .optional()
            .map_err(|e| e.to_string())?;
        album
            .map(|mut album| {
                album.tracks = self.album_get_tracks(album_id)?;
                Ok(album)
            })
            .transpose()
    }

    /// Thêm album trống lấy từ đám mây. `created_at` theo dạng ISO của máy chủ.
    pub(crate) fn album_insert_pulled(
        &self,
        id: &str,
        name: &str,
        created_at: &str,
    ) -> Result<(), String> {
        self.conn
            .execute(
                "INSERT INTO albums (id, name, created_at)
                 VALUES (?1, ?2, COALESCE(CAST(strftime('%s', ?3) AS INTEGER) * 1000, ?4))",
                params![id, name, created_at, now_unix_ms()],
            )
            .map(|_| ())
            .map_err(|e| e.to_string())
    }

    pub(crate) fn album_set_created_at(&self, album_id: &str, at: i64) -> Result<(), String> {
        self.conn
            .execute(
                "UPDATE albums SET created_at = ?2 WHERE id = ?1",
                params![album_id, at],
            )
            .map(|_| ())
            .map_err(|e| e.to_string())
    }

    /// Gán chủ và nội dung đã khớp với đám mây.
    pub(crate) fn album_set_sync(
        &self,
        album_id: &str,
        owner: &str,
        synced: Option<&str>,
    ) -> Result<(), String> {
        self.conn
            .execute(
                "UPDATE albums SET owner = ?2, synced = ?3 WHERE id = ?1",
                params![album_id, owner, synced],
            )
            .map(|_| ())
            .map_err(|e| e.to_string())
    }

    /// Ghi thẳng bài vào album, chỉ chống trùng theo `track_id` (dùng cho đồng bộ).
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

    /// Thêm bài khi người dùng tự chọn. Trả `Ok(false)` nếu bài đã có sẵn.
    pub fn album_add_track_checked(
        &self,
        album_id: &str,
        track: &TrackItem,
    ) -> Result<bool, String> {
        let exists_id: bool = self
            .conn
            .query_row(
                "SELECT EXISTS(
                    SELECT 1 FROM album_tracks
                    WHERE album_id = ?1 AND track_id = ?2
                )",
                params![album_id, track.id],
                |r| r.get(0),
            )
            .unwrap_or(false);
        if exists_id {
            return Ok(false);
        }

        // Hạn chế trùng cùng bài hát từ cùng nguồn khi có tên rõ ràng.
        if !track.title.trim().is_empty() {
            let exists_same_song: bool = self
                .conn
                .query_row(
                    "SELECT EXISTS(
                        SELECT 1 FROM album_tracks
                        WHERE album_id = ?1
                          AND track_id != ?2
                          AND source = ?3
                          AND LOWER(TRIM(title)) = LOWER(TRIM(?4))
                          AND LOWER(TRIM(artist)) = LOWER(TRIM(?5))
                    )",
                    params![
                        album_id,
                        track.id,
                        track.source.as_str(),
                        track.title,
                        track.artist
                    ],
                    |r| r.get(0),
                )
                .unwrap_or(false);
            if exists_same_song {
                return Ok(false);
            }
        }

        self.album_add_track(album_id, track)?;
        Ok(true)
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

const SELECT_ALBUM: &str =
    "SELECT a.id, a.name, a.description, a.cover_art, COUNT(t.track_id), a.created_at
     FROM albums a LEFT JOIN album_tracks t ON t.album_id = a.id";

fn map_album_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<AlbumSummary> {
    Ok(AlbumSummary {
        id: row.get(0)?,
        name: row.get(1)?,
        description: row.get(2)?,
        cover_art: row.get(3)?,
        track_count: row.get::<_, i64>(4)?.max(0) as u32,
        created_at: row.get(5)?,
    })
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
        let favorites = db.get_favorites("me").unwrap();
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
        db.toggle_favorite("me", &favorites[0]).unwrap();
        db.import_legacy_library(&path).unwrap();
        assert!(db.get_favorites("me").unwrap().is_empty());
        drop(old);
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn removed_items_are_remembered_until_added_again() {
        let db = LibraryDb::open_in_memory().unwrap();
        let t = sample_track("yt_1");
        let kind = &removed_favorite_kind("me");
        db.toggle_favorite("me", &t).unwrap();
        db.toggle_favorite("me", &t).unwrap();
        assert_eq!(db.removed_items(kind).unwrap().get("yt_1"), Some(&false));
        db.mark_removed_sent(kind, "yt_1").unwrap();
        assert_eq!(db.removed_items(kind).unwrap().get("yt_1"), Some(&true));
        db.toggle_favorite("me", &t).unwrap();
        assert!(db.removed_items(kind).unwrap().is_empty());

        let album = db.album_create("me", "Mưa Đêm").unwrap();
        db.album_delete("me", &album.id).unwrap();
        assert!(db.removed_albums("me").unwrap().contains(&album.id));
        assert!(db.removed_albums("other").unwrap().is_empty());
    }

    #[test]
    fn each_account_has_its_own_favorites() {
        let db = LibraryDb { conn: Connection::open_in_memory().unwrap() };
        db.init_schema().unwrap();
        db.conn
            .execute_batch(
                "INSERT INTO favorites VALUES
                    ('old', 'T', 'A', '', 9, 'u', 'c', 'youtube', NULL, 5),
                    ('both', 'T', 'A', '', 9, 'u', NULL, 'youtube', NULL, 6);
                 INSERT INTO removed_items VALUES ('favorite', 'gone', 1), ('favorite', 'again', 0);",
            )
            .unwrap();
        db.add_favorite_owner().unwrap();
        db.add_favorite_owner().unwrap();
        let ids = |owner: &str| -> Vec<String> {
            db.get_favorites(owner).unwrap().into_iter().map(|t| t.id).collect()
        };
        assert_eq!(ids("a"), ["both", "old"]);
        assert_eq!(ids(NO_OWNER), ["both", "old"]);

        db.add_favorite("a", &sample_track("both")).unwrap();
        db.toggle_favorite("a", &sample_track("again")).unwrap();
        assert_eq!(ids("a").len(), 3);
        db.claim_favorites("a").unwrap();
        assert_eq!(ids("a").len(), 3);
        assert!(ids("b").is_empty() && ids(NO_OWNER).is_empty());
        let removed = db.removed_items(&removed_favorite_kind("a")).unwrap();
        assert_eq!(removed, HashMap::from([("gone".to_string(), true)]));

        // Cùng một bài, tài khoản này bỏ thích không ảnh hưởng tài khoản kia.
        assert!(db.toggle_favorite("b", &sample_track("old")).unwrap());
        assert!(!db.toggle_favorite("b", &sample_track("old")).unwrap());
        assert!(ids("a").contains(&"old".to_string()) && ids("b").is_empty());
    }

    #[test]
    fn favorites_toggle_roundtrip() {
        let db = LibraryDb::open_in_memory().unwrap();
        let t = sample_track("yt_1");
        assert!(db.toggle_favorite("me", &t).unwrap());
        assert_eq!(db.get_favorites("me").unwrap().len(), 1);
        assert!(!db.toggle_favorite("me", &t).unwrap());
        assert!(db.get_favorites("me").unwrap().is_empty());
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
        let alb = db.album_create("me", "Night Vibes").unwrap();
        assert_eq!(alb.name, "Night Vibes");
        assert_eq!(alb.track_count, 0);

        let t1 = sample_track("yt_a");
        let t2 = sample_track("yt_b");
        db.album_add_track(&alb.id, &t1).unwrap();
        db.album_add_track(&alb.id, &t2).unwrap();

        let listed = db.album_list("me").unwrap();
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].track_count, 2);

        let tracks = db.album_get_tracks(&alb.id).unwrap();
        assert_eq!(tracks.len(), 2);
        assert_eq!(tracks[0].id, "yt_a");

        db.album_remove_track(&alb.id, "yt_a").unwrap();
        assert_eq!(db.album_get_tracks(&alb.id).unwrap().len(), 1);

        let edited = db.album_update(&alb.id, " Đêm ", "Nghe khuya").unwrap();
        assert_eq!((edited.name.as_str(), edited.description.as_str()), ("Đêm", "Nghe khuya"));
        assert_eq!(db.album_update(&alb.id, "", "").unwrap().name, "Đêm");

        db.album_delete("me", &alb.id).unwrap();
        assert!(db.album_list("me").unwrap().is_empty());
        assert!(db.album_update(&alb.id, "x", "").is_err());
    }

    #[test]
    fn each_account_sees_its_own_albums_and_unclaimed_ones() {
        let db = LibraryDb::open_in_memory().unwrap();
        for owner in ["a", "b", NO_OWNER, OTHER_OWNER] {
            db.album_create(owner, &format!("of {owner}")).unwrap();
        }
        let names = |owner: &str| -> Vec<String> {
            let mut names: Vec<_> =
                db.album_list(owner).unwrap().into_iter().map(|a| a.name).collect();
            names.sort();
            names
        };
        assert_eq!(names("a"), ["of", "of a"]);
        assert_eq!(names("b"), ["of", "of b"]);
        assert_eq!(names(NO_OWNER), ["of"]);
    }

    #[test]
    fn old_albums_are_kept_with_their_edited_names() {
        let db = LibraryDb { conn: Connection::open_in_memory().unwrap() };
        db.init_schema().unwrap();
        db.conn
            .execute_batch("INSERT INTO albums VALUES ('alb_1', 'Cũ', 'c.jpg', 1), ('alb_2', 'Hai', NULL, 2);")
            .unwrap();
        db.album_add_track("alb_1", &sample_track("yt_1")).unwrap();
        let meta = r#"{"alb_1":{"name":"Mới","description":"Ghi chú"},"gone":{"name":"x"}}"#;
        db.add_album_owner(Some(meta)).unwrap();
        db.add_album_owner(Some(r#"{"alb_1":{"name":"Lần hai"}}"#)).unwrap();

        let albums = db.album_list("me").unwrap();
        assert_eq!(albums.len(), 2);
        assert_eq!(albums[0].name, "Hai");
        assert_eq!(albums[1].name, "Mới");
        assert_eq!(albums[1].description, "Ghi chú");
        assert_eq!(albums[1].cover_art.as_deref(), Some("c.jpg"));
        assert_eq!(albums[1].track_count, 1);
    }

    #[test]
    fn spyjam_messages_sync_upserts_edits_and_reconciles_deletes() {
        let db = LibraryDb::open_in_memory().unwrap();
        let make = |id: &str, body: &str, ts: &str| crate::spyjam::SpyJamMessageDto {
            id: id.into(),
            channel_id: "ch_general".into(),
            sender_id: Some("usr_1".into()),
            sender_name: "Agent".into(),
            body: body.into(),
            created_at: ts.into(),
            reply_to_id: None,
            reply_preview: None,
            reactions: Vec::new(),
            shared_album_title: None,
            shared_album_count: 0,
            image_url: None,
            pinned_at: None,
            edited_at: None,
        };

        let ch = "srv_1::ch_general";
        let m1 = make("m1", "Xin chào", "2026-12-28T10:00:00Z");
        let m2 = make("m2", "Tin sẽ xóa", "2026-12-28T10:01:00Z");
        db.spyjam_sync_channel_messages(ch, &[m1.clone(), m2]).unwrap();
        assert_eq!(db.spyjam_list_messages(ch, 50).unwrap().len(), 2);

        // Server chỉnh sửa m1, xóa m2, và thêm m3 -> SQLite đồng bộ đúng theo server.
        let mut m1_edited = m1;
        m1_edited.body = "Xin chào (đã sửa)".into();
        let m3 = make("m3", "Tin mới", "2026-12-28T10:02:00Z");
        db.spyjam_sync_channel_messages(ch, &[m1_edited, m3]).unwrap();

        let synced = db.spyjam_list_messages(ch, 50).unwrap();
        assert_eq!(synced.len(), 2);
        assert_eq!(synced[0].id, "m1");
        assert_eq!(synced[0].body, "Xin chào (đã sửa)");
        assert_eq!(synced[1].id, "m3");

        db.spyjam_delete_message(ch, "m3").unwrap();
        assert_eq!(db.spyjam_list_messages(ch, 50).unwrap().len(), 1);
    }
}
