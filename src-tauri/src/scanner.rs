use crate::models::{Track, TrackSource};
use base64::engine::general_purpose::STANDARD as BASE64;
use base64::Engine;
use lofty::config::WriteOptions;
use lofty::file::{AudioFile, TaggedFileExt};
use lofty::picture::{MimeType, Picture, PictureType};
use lofty::probe::Probe;
use lofty::tag::{Accessor, Tag, TagExt};
use rayon::prelude::*;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};
use walkdir::WalkDir;

const SUPPORTED_EXTENSIONS: &[&str] = &["mp3", "flac", "wav", "ogg", "m4a", "mp4", "aac", "opus", "wma", "webm"];
const SCAN_CACHE_MAX_ENTRIES: usize = 20_000;

#[derive(Clone, Serialize, Deserialize)]
struct CachedTrackEntry {
    mtime_secs: u64,
    mtime_nanos: u32,
    size: u64,
    track: Track,
}

#[derive(Default)]
struct ScanCacheState {
    entries: HashMap<String, CachedTrackEntry>,
    loaded: bool,
    dirty: bool,
}

static SCAN_CACHE: OnceLock<Mutex<ScanCacheState>> = OnceLock::new();

fn scan_cache_state() -> &'static Mutex<ScanCacheState> {
    SCAN_CACHE.get_or_init(|| Mutex::new(ScanCacheState::default()))
}

fn scan_cache_path() -> PathBuf {
    if let Ok(local_app_data) = std::env::var("LOCALAPPDATA") {
        return PathBuf::from(local_app_data)
            .join("Spytify")
            .join("scanner_cache.json");
    }
    if let Ok(app_data) = std::env::var("APPDATA") {
        return PathBuf::from(app_data)
            .join("Spytify")
            .join("scanner_cache.json");
    }
    if let Ok(home) = std::env::var("HOME") {
        return PathBuf::from(home)
            .join(".spytify")
            .join("scanner_cache.json");
    }
    std::env::temp_dir().join("Spytify").join("scanner_cache.json")
}

fn ensure_scan_cache_loaded(state: &mut ScanCacheState) {
    if state.loaded {
        return;
    }
    state.loaded = true;
    if let Ok(raw) = fs::read_to_string(scan_cache_path()) {
        if let Ok(entries) = serde_json::from_str::<HashMap<String, CachedTrackEntry>>(&raw) {
            state.entries = entries;
        }
    }
}

fn scan_file_cache_key(file_path: &Path) -> String {
    file_path.to_string_lossy().to_lowercase()
}

fn system_time_parts(time: std::time::SystemTime) -> (u64, u32) {
    match time.duration_since(std::time::UNIX_EPOCH) {
        Ok(duration) => (duration.as_secs(), duration.subsec_nanos()),
        Err(_) => (0, 0),
    }
}

fn cached_cover_still_exists(track: &Track) -> bool {
    let Some(cover) = track.cover_art.as_deref() else {
        return true;
    };
    if !cover.contains("/cover/") || !cover.starts_with("http://127.0.0.1:") {
        return true;
    }
    let Some(filename) = cover.rsplit('/').next() else {
        return true;
    };
    if !crate::proxy::is_valid_cover_filename(filename) {
        return true;
    }
    crate::proxy::get_cover_cache_dir().join(filename).exists()
}

fn get_cached_track(
    file_path: &Path,
    mtime: std::time::SystemTime,
    size: u64,
) -> Option<Track> {
    let (mtime_secs, mtime_nanos) = system_time_parts(mtime);
    let mut guard = scan_cache_state().lock().ok()?;
    ensure_scan_cache_loaded(&mut guard);
    let entry = guard.entries.get(&scan_file_cache_key(file_path))?;
    if entry.mtime_secs == mtime_secs
        && entry.mtime_nanos == mtime_nanos
        && entry.size == size
        && cached_cover_still_exists(&entry.track)
    {
        return Some(entry.track.clone());
    }
    None
}

fn put_cached_track(
    file_path: &Path,
    mtime: std::time::SystemTime,
    size: u64,
    track: &Track,
) {
    let (mtime_secs, mtime_nanos) = system_time_parts(mtime);
    if let Ok(mut guard) = scan_cache_state().lock() {
        ensure_scan_cache_loaded(&mut guard);
        if guard.entries.len() >= SCAN_CACHE_MAX_ENTRIES {
            guard.entries.clear();
        }
        guard.entries.insert(
            scan_file_cache_key(file_path),
            CachedTrackEntry {
                mtime_secs,
                mtime_nanos,
                size,
                track: track.clone(),
            },
        );
        guard.dirty = true;
    }
}

fn persist_scan_cache() {
    if let Ok(mut guard) = scan_cache_state().lock() {
        ensure_scan_cache_loaded(&mut guard);
        if !guard.dirty {
            return;
        }
        if let Ok(raw) = serde_json::to_string(&guard.entries) {
            let path = scan_cache_path();
            if let Some(parent) = path.parent() {
                let _ = fs::create_dir_all(parent);
            }
            if fs::write(&path, raw).is_ok() {
                guard.dirty = false;
            }
        }
    }
}

fn extract_track_info_cached(
    file_path: &Path,
    mtime: std::time::SystemTime,
    size: u64,
) -> Option<Track> {
    if let Some(cached) = get_cached_track(file_path, mtime, size) {
        return Some(cached);
    }
    let track = extract_track_info(file_path)?;
    put_cached_track(file_path, mtime, size, &track);
    Some(track)
}


fn cover_ext_for_mime(mime: &str) -> &'static str {
    let lower = mime.to_lowercase();
    if lower.contains("png") {
        "png"
    } else if lower.contains("webp") {
        "webp"
    } else {
        "jpg"
    }
}

fn cache_local_cover_art(data: &[u8], mime: &str) -> Option<String> {
    if data.is_empty() || data.len() > 5 * 1024 * 1024 {
        return None;
    }

    let ext = cover_ext_for_mime(mime);
    let digest = Sha256::digest(data);
    let mut hex_prefix = String::with_capacity(16);
    for b in &digest[..8] {
        use std::fmt::Write;
        let _ = write!(&mut hex_prefix, "{:02x}", b);
    }
    let filename = format!("{}.{}", hex_prefix, ext);
    let dir = crate::proxy::get_cover_cache_dir();

    if fs::create_dir_all(&dir).is_ok() {
        let dest = dir.join(&filename);
        if dest.exists() || fs::write(&dest, data).is_ok() {
            return Some(crate::proxy::get_local_cover_url(&filename));
        }
    }

    if data.len() <= 256 * 1024 {
        return Some(format!("data:{};base64,{}", mime, BASE64.encode(data)));
    }
    None
}

fn track_cover_cache_stem(file_path: &Path) -> String {
    let normalized = file_path.to_string_lossy().to_lowercase();
    let mut hasher = Sha256::new();
    hasher.update(b"spytify_track_cover:");
    hasher.update(normalized.as_bytes());
    let digest = hasher.finalize();
    let mut stem = String::with_capacity(24);
    for b in &digest[..12] {
        use std::fmt::Write;
        let _ = write!(&mut stem, "{:02x}", b);
    }
    stem
}

pub fn save_track_cover_cache(file_path: &Path, data: &[u8], mime: &str) -> Option<String> {
    if data.is_empty() || data.len() > 5 * 1024 * 1024 {
        return None;
    }
    let ext = cover_ext_for_mime(mime);
    let stem = track_cover_cache_stem(file_path);
    let filename = format!("{}.{}", stem, ext);
    let dir = crate::proxy::get_cover_cache_dir();
    if fs::create_dir_all(&dir).is_ok() {
        // Remove stale variant extensions for the same track before writing updated cover art
        for other_ext in ["jpg", "png", "webp"] {
            if other_ext != ext {
                let stale = dir.join(format!("{}.{}", stem, other_ext));
                if stale.exists() {
                    let _ = fs::remove_file(stale);
                }
            }
        }
        let dest = dir.join(&filename);
        if fs::write(&dest, data).is_ok() {
            return Some(crate::proxy::get_local_cover_url(&filename));
        }
    }
    None
}

pub fn load_track_cover_cache(file_path: &Path) -> Option<String> {
    let dir = crate::proxy::get_cover_cache_dir();
    let stem = track_cover_cache_stem(file_path);
    for ext in ["jpg", "png", "webp"] {
        let filename = format!("{}.{}", stem, ext);
        let candidate = dir.join(&filename);
        if candidate.exists() && candidate.is_file() {
            return Some(crate::proxy::get_local_cover_url(&filename));
        }
    }
    None
}

pub fn extract_sibling_audio_cover_bytes(file_path: &Path) -> Option<(Vec<u8>, String)> {
    let self_ext = file_path
        .extension()
        .and_then(|e| e.to_str())
        .map(|e| e.to_lowercase());
    for ext in ["m4a", "mp3", "flac", "ogg", "opus"] {
        if self_ext.as_deref() == Some(ext) {
            continue;
        }
        let sibling = file_path.with_extension(ext);
        if !sibling.exists() || !sibling.is_file() {
            continue;
        }
        if let Ok(tagged) = Probe::open(&sibling).and_then(|p| p.read()) {
            if let Some(tag) = tagged.primary_tag().or_else(|| tagged.first_tag()) {
                if let Some(pic) = tag.pictures().first() {
                    let data = pic.data();
                    if !data.is_empty() && data.len() <= 5 * 1024 * 1024 {
                        let mime = pic
                            .mime_type()
                            .map(|m| m.as_str())
                            .unwrap_or("image/jpeg")
                            .to_string();
                        return Some((data.to_vec(), mime));
                    }
                }
            }
        }
    }
    None
}

pub fn scan_folder<P: AsRef<Path>>(folder_path: P) -> Vec<Track> {
    let path = folder_path.as_ref();
    if !path.exists() || !path.is_dir() {
        return Vec::new();
    }
    crate::proxy::register_allowed_audio_root(path);

    // Step 1: Collect all audio candidate file paths recursively (following symlinks/junctions)
    // paired with modified timestamp so newest downloaded/added files stay at the top.
    let mut audio_files_with_mtime: Vec<(PathBuf, std::time::SystemTime)> = WalkDir::new(path)
        .follow_links(true)
        .into_iter()
        .filter_map(|e| e.ok())
        .filter(|e| e.file_type().is_file())
        .filter_map(|e| {
            let file_path = e.path();
            if let Some(ext) = file_path.extension().and_then(|s| s.to_str()) {
                if SUPPORTED_EXTENSIONS.contains(&ext.to_lowercase().as_str()) {
                    let mtime = e
                        .metadata()
                        .ok()
                        .and_then(|m| m.modified().ok())
                        .or_else(|| fs::metadata(file_path).and_then(|m| m.modified()).ok())
                        .unwrap_or(std::time::UNIX_EPOCH);
                    return Some((file_path.to_path_buf(), mtime));
                }
            }
            None
        })
        .collect();

    audio_files_with_mtime.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));

    // Step 2: Extract metadata in parallel across all CPU cores with Rayon (preserves sorted order)
    let tracks: Vec<Track> = audio_files_with_mtime
        .par_iter()
        .filter_map(|(file_path, mtime)| {
            let size = fs::metadata(file_path).map(|m| m.len()).unwrap_or(0);
            extract_track_info_cached(file_path, *mtime, size)
        })
        .collect();

    persist_scan_cache();
    crate::proxy::prune_cover_cache(400, 80 * 1024 * 1024);
    tracks
}

pub fn scan_files(file_paths: Vec<String>) -> Vec<Track> {
    let valid_files: Vec<PathBuf> = file_paths
        .into_iter()
        .map(|s| PathBuf::from(s.trim()))
        .filter(|p| p.exists() && p.is_file())
        .filter(|p| {
            p.extension()
                .and_then(|s| s.to_str())
                .map(|ext| SUPPORTED_EXTENSIONS.contains(&ext.to_lowercase().as_str()))
                .unwrap_or(false)
        })
        .collect();

    for p in &valid_files {
        crate::proxy::register_allowed_audio_file(p);
    }

    let tracks: Vec<Track> = valid_files
        .par_iter()
        .filter_map(|file_path| {
            let mtime = fs::metadata(file_path)
                .and_then(|m| m.modified())
                .unwrap_or(std::time::UNIX_EPOCH);
            let size = fs::metadata(file_path).map(|m| m.len()).unwrap_or(0);
            extract_track_info_cached(file_path, mtime, size)
        })
        .collect();

    persist_scan_cache();
    crate::proxy::prune_cover_cache(400, 80 * 1024 * 1024);
    tracks
}

pub fn extract_track_info(file_path: &Path) -> Option<Track> {
    let file_size = fs::metadata(file_path).map(|m| m.len()).ok();
    let filename = file_path
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or("Unknown Track")
        .to_string();

    let path_str = file_path.to_string_lossy().to_string();
    let id = format!("local_{:x}", md5_hash(&path_str));

    // Try reading metadata tags with lofty
    match Probe::open(file_path).and_then(|p| p.read()) {
        Ok(tagged_file) => {
            let duration = tagged_file.properties().duration().as_secs();
            let tag = tagged_file.primary_tag().or_else(|| tagged_file.first_tag());

            let mut title = filename.clone();
            let mut artist = "Unknown Artist".to_string();
            let mut album = "Unknown Album".to_string();
            let mut cover_art = None;

            if let Some(t) = tag {
                if let Some(t_title) = t.title() {
                    let s = t_title.trim();
                    if !s.is_empty() {
                        title = s.to_string();
                    }
                }
                if let Some(t_artist) = t.artist() {
                    let s = t_artist.trim();
                    if !s.is_empty() {
                        artist = s.to_string();
                    }
                }
                if let Some(t_album) = t.album() {
                    let s = t_album.trim();
                    if !s.is_empty() {
                        album = s.to_string();
                    }
                }

                if let Some(pic) = t.pictures().first() {
                    let mime = pic.mime_type().map(|m| m.as_str()).unwrap_or("image/jpeg");
                    cover_art = cache_local_cover_art(pic.data(), mime);
                }
            }

            // Fallback for cover art if not embedded in audio tags: check per-track cover cache,
            // companion image files in folder, or sibling downloaded audio files (.m4a/.mp3/...)
            if cover_art.is_none() {
                cover_art = load_track_cover_cache(file_path);
            }
            if cover_art.is_none() {
                if let Some(parent) = file_path.parent() {
                    let candidates = [
                        file_path.with_extension("jpg"),
                        file_path.with_extension("jpeg"),
                        file_path.with_extension("png"),
                        parent.join("cover.jpg"),
                        parent.join("cover.png"),
                        parent.join("folder.jpg"),
                    ];
                    for c in &candidates {
                        if c.exists() && c.is_file() {
                            if let Ok(data) = fs::read(c) {
                                if !data.is_empty() && data.len() <= 5 * 1024 * 1024 {
                                    let mime = cover_ext_for_mime(
                                        c.extension().and_then(|e| e.to_str()).unwrap_or("jpg"),
                                    );
                                    let mime_full = match mime {
                                        "png" => "image/png",
                                        "webp" => "image/webp",
                                        _ => "image/jpeg",
                                    };
                                    cover_art = cache_local_cover_art(&data, mime_full);
                                    if cover_art.is_some() {
                                        break;
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if cover_art.is_none() {
                if let Some((sibling_bytes, sibling_mime)) = extract_sibling_audio_cover_bytes(file_path) {
                    cover_art = save_track_cover_cache(file_path, &sibling_bytes, &sibling_mime)
                        .or_else(|| cache_local_cover_art(&sibling_bytes, &sibling_mime));
                }
            }

            // Fallback: If artist is unknown, missing, or generic ("Unknown Artist", "Local File", etc.), parse from filename
            let is_artist_generic = artist == "Unknown Artist" || artist == "Local File" || artist.trim().is_empty();
            let is_title_generic = title == "Unknown Track" || title == filename || title.trim().is_empty();

            if is_artist_generic {
                let (parsed_artist, parsed_title) = parse_artist_title_from_filename(&filename);
                artist = parsed_artist;
                if is_title_generic {
                    title = parsed_title;
                }
                // Save resolved metadata to file tags so future scans & external music players recognize it
                let _ = write_metadata(file_path, &title, &artist, &album, None);
            }

            if album == "Unknown Album" || album.trim().is_empty() {
                album = "Spytify Library".to_string();
            }

            Some(Track {
                id,
                title,
                artist,
                album,
                duration_secs: duration,
                path_or_url: path_str,
                cover_art,
                source: TrackSource::Local,
                file_size_bytes: file_size,
            })
        }
        Err(_) => {
            // Fallback for audio/video files without readable tags (e.g. untagged .mp4)
            let (parsed_artist, parsed_title) = parse_artist_title_from_filename(&filename);
            let album = "Spytify Library".to_string();
            let is_mp4_container = file_path
                .extension()
                .and_then(|e| e.to_str())
                .map(|e| e.eq_ignore_ascii_case("mp4"))
                .unwrap_or(false);
            if !is_mp4_container {
                let _ = write_metadata(file_path, &parsed_title, &parsed_artist, &album, None);
            }
            let cover_art = load_track_cover_cache(file_path).or_else(|| {
                extract_sibling_audio_cover_bytes(file_path).and_then(|(bytes, mime)| {
                    save_track_cover_cache(file_path, &bytes, &mime)
                        .or_else(|| cache_local_cover_art(&bytes, &mime))
                })
            });

            Some(Track {
                id,
                title: parsed_title,
                artist: parsed_artist,
                album,
                duration_secs: 0,
                path_or_url: path_str,
                cover_art,
                source: TrackSource::Local,
                file_size_bytes: file_size,
            })
        }
    }
}

pub fn parse_artist_title_from_filename(filename: &str) -> (String, String) {
    let raw = filename.trim();
    if raw.is_empty() {
        return ("Local Artist".to_string(), "Unknown Track".to_string());
    }

    // Split by common delimiters: " - ", " -- ", or " – "
    let delimiter = if raw.contains(" - ") {
        " - "
    } else if raw.contains(" -- ") {
        " -- "
    } else if raw.contains(" – ") {
        " – "
    } else {
        ""
    };

    if delimiter.is_empty() {
        return ("Local Artist".to_string(), raw.to_string());
    }

    let parts: Vec<&str> = raw
        .split(delimiter)
        .map(|s| s.trim())
        .filter(|s| !s.is_empty())
        .collect();

    if parts.len() == 1 {
        return ("Local Artist".to_string(), parts[0].to_string());
    }

    if parts.len() == 2 {
        return clean_artist_title_pair(parts[0], parts[1]);
    }

    // parts.len() >= 3:
    // Check if parts[0] duplicates parts[1] (e.g. "The Weeknd - The Weeknd - The Hills" or "Ngọt - Ngọt - HẾT THỜI")
    let p0_lower = parts[0].to_lowercase();
    let p1_lower = parts[1].to_lowercase();

    if p0_lower == p1_lower || p0_lower.contains(&p1_lower) || p1_lower.contains(&p0_lower) {
        let artist_part = if parts[1].len() <= parts[0].len() { parts[1] } else { parts[0] };
        let rest_title = parts[2..].join(" - ");
        return clean_artist_title_pair(artist_part, &rest_title);
    }

    // Check if parts[0] is an aggregator/channel/label name:
    // e.g. "BBCRadio1VEVO", "R&BHype", "HYBE LABELS", "1 Giờ Chill", "Lofi Fruits Music", "K8V"
    let is_curator = p0_lower.contains("vevo")
        || p0_lower.contains("official")
        || p0_lower.contains("hype")
        || p0_lower.contains("labels")
        || p0_lower.contains("records")
        || p0_lower.contains("fruits")
        || p0_lower.contains("chill")
        || p0_lower.contains("studio")
        || p0_lower.contains("channel")
        || p0_lower.contains("và ")
        || p0_lower.contains(" & ")
        || parts[0].len() <= 4;

    if is_curator {
        let rest_title = parts[2..].join(" - ");
        return clean_artist_title_pair(parts[1], &rest_title);
    }

    // Default 3+ parts: parts[0] is artist, parts[1..] is title
    clean_artist_title_pair(parts[0], &parts[1..].join(" - "))
}

fn clean_artist_title_pair(raw_artist: &str, raw_title: &str) -> (String, String) {
    let mut artist = raw_artist.trim().to_string();
    let mut title = raw_title.trim().to_string();

    // Clean artist:
    let lower_artist = artist.to_lowercase();
    if lower_artist.starts_with("official ") {
        artist = artist[9..].trim().to_string();
    } else if lower_artist.ends_with(" official") {
        let len = artist.len();
        artist = artist[..len - 9].trim().to_string();
    } else if lower_artist.ends_with(" vevo") {
        let len = artist.len();
        artist = artist[..len - 5].trim().to_string();
    }

    // Clean title:
    let lower_title = title.to_lowercase();
    let lower_artist_clean = artist.to_lowercase();
    let redundant_prefix = format!("{} - ", lower_artist_clean);
    if lower_title.starts_with(&redundant_prefix) {
        title = title[redundant_prefix.len()..].trim().to_string();
    }

    if artist.is_empty() {
        artist = "Local Artist".to_string();
    }
    if title.is_empty() {
        title = "Unknown Track".to_string();
    }

    (artist, title)
}

// Simple fast hash for track IDs
fn md5_hash(input: &str) -> u64 {
    let mut hash: u64 = 5381;
    for byte in input.bytes() {
        hash = ((hash << 5).wrapping_add(hash)).wrapping_add(byte as u64);
    }
    hash
}

pub fn write_metadata(
    file_path: &Path,
    title: &str,
    artist: &str,
    album: &str,
    cover_art_bytes: Option<(&[u8], &str)>,
) -> Result<(), Box<dyn std::error::Error>> {
    let probe = Probe::open(file_path)?;
    let mut tagged_file = probe.read()?;

    let tag = if let Some(t) = tagged_file.primary_tag_mut() {
        t
    } else if let Some(t) = tagged_file.first_tag_mut() {
        t
    } else {
        let tag_type = tagged_file.primary_tag_type();
        tagged_file.insert_tag(Tag::new(tag_type));
        match tagged_file.primary_tag_mut() {
            Some(t) => t,
            None => return Ok(()),
        }
    };

    tag.set_title(title.to_string());
    tag.set_artist(artist.to_string());
    tag.set_album(album.to_string());

    if let Some((bytes, mime_str)) = cover_art_bytes {
        if !bytes.is_empty() {
            let mime = if mime_str.contains("png") {
                MimeType::Png
            } else {
                MimeType::Jpeg
            };
            let pic = Picture::new_unchecked(
                PictureType::CoverFront,
                Some(mime),
                None,
                bytes.to_vec(),
            );
            tag.push_picture(pic);
        }
    }

    let _ = tag.save_to_path(file_path, WriteOptions::default());
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{scan_files, scan_folder};
    use std::fs;
    use std::time::{SystemTime, UNIX_EPOCH};

    #[test]
    fn scan_folder_discovers_nested_m4a_and_scan_files_filters_audio_extensions() {
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(1);
        let root = std::env::temp_dir().join(format!("spytify_scanner_test_{}", nonce));
        let nested = root.join("sub").join("deep");
        fs::create_dir_all(&nested).expect("create temp test folders");

        let m4a_path = nested.join("Joji - Glimpse of Us.m4a");
        let mp4_path = nested.join("Daft Punk - One More Time.mp4");
        let mp3_upper_path = root.join("Coldplay - Yellow.MP3");
        let txt_path = nested.join("readme.txt");

        fs::write(&m4a_path, b"not-a-valid-m4a-header").expect("write dummy m4a");
        fs::write(&mp4_path, b"not-a-valid-mp4-header").expect("write dummy mp4");
        fs::write(&mp3_upper_path, b"not-a-valid-mp3-header").expect("write dummy mp3");
        fs::write(&txt_path, b"ignore me").expect("write dummy txt");

        let folder_tracks = scan_folder(&root);
        let folder_paths: Vec<String> = folder_tracks
            .iter()
            .map(|t| t.path_or_url.to_lowercase())
            .collect();
        assert_eq!(folder_tracks.len(), 3);
        assert!(folder_paths.iter().any(|p| p.ends_with("glimpse of us.m4a")));
        assert!(folder_paths.iter().any(|p| p.ends_with("one more time.mp4")));
        assert!(folder_paths.iter().any(|p| p.ends_with("yellow.mp3")));

        let file_tracks = scan_files(vec![
            m4a_path.to_string_lossy().to_string(),
            mp4_path.to_string_lossy().to_string(),
            txt_path.to_string_lossy().to_string(),
        ]);
        let file_paths: Vec<String> = file_tracks
            .iter()
            .map(|t| t.path_or_url.to_lowercase())
            .collect();
        assert_eq!(file_tracks.len(), 2);
        assert!(file_paths.iter().any(|p| p.ends_with("glimpse of us.m4a")));
        assert!(file_paths.iter().any(|p| p.ends_with("one more time.mp4")));

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn mp4_track_cover_cache_persists_and_loads_during_rescan() {
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(2);
        let root = std::env::temp_dir().join(format!("spytify_mp4_cover_test_{}", nonce));
        fs::create_dir_all(&root).expect("create temp test folder");

        let mp4_path = root.join("Tatsuya Kitani - Where Our Blue Is.mp4");
        fs::write(&mp4_path, b"not-a-valid-mp4-header").expect("write dummy mp4");

        let fake_png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
        let saved_url = super::save_track_cover_cache(&mp4_path, &fake_png, "image/png")
            .expect("save track cover cache");
        assert!(saved_url.ends_with(".png"));

        let loaded_url = super::load_track_cover_cache(&mp4_path).expect("load track cover cache");
        assert_eq!(loaded_url, saved_url);

        let extracted = super::extract_track_info(&mp4_path).expect("extract untagged mp4 info");
        assert_eq!(extracted.cover_art.as_deref(), Some(saved_url.as_str()));

        let stem = super::track_cover_cache_stem(&mp4_path);
        let _ = fs::remove_file(crate::proxy::get_cover_cache_dir().join(format!("{}.png", stem)));
        let _ = fs::remove_dir_all(&root);
    }
}
