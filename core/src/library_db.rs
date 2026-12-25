use crate::models::{TrackItem, TrackSource};
use crate::security::snutify_appdata_dir;
use rusqlite::{params, Connection};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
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

pub struct LibraryDb {
    conn: Connection,
}

impl LibraryDb {
    pub fn open_default() -> Result<Self, String> {
        let path = library_db_path();
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
        }
        let conn = Connection::open(path).map_err(|e| e.to_string())?;
        let db = Self { conn };
        db.init_schema()?;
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
                );",
            )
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
                    now_unix_ms(),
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
            return Err("Tên album không được để trống".to_string());
        }
        let ts = now_unix_ms();
        let id = format!("alb_{ts}");
        self.conn
            .execute(
                "INSERT INTO albums (id, name, cover_art, created_at) VALUES (?1, ?2, NULL, ?3)",
                params![id, clean, ts],
            )
            .map_err(|e| e.to_string())?;
        Ok(AlbumSummary {
            id,
            name: clean.to_string(),
            cover_art: None,
            track_count: 0,
            created_at: ts,
        })
    }

    pub fn album_delete(&self, album_id: &str) -> Result<(), String> {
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
            return Err("Album không tồn tại".to_string());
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
        return Err("Thư mục không tồn tại hoặc không hợp lệ".to_string());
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
