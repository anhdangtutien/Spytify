use crate::models::{Track, TrackSource};
use base64::engine::general_purpose::STANDARD as BASE64;
use base64::Engine;
use lofty::config::WriteOptions;
use lofty::file::{AudioFile, TaggedFileExt};
use lofty::picture::{MimeType, Picture, PictureType};
use lofty::probe::Probe;
use lofty::tag::{Accessor, Tag, TagExt};
use rayon::prelude::*;
use sha2::{Digest, Sha256};
use std::fs;
use std::path::{Path, PathBuf};
use walkdir::WalkDir;

const SUPPORTED_EXTENSIONS: &[&str] = &["mp3", "flac", "wav", "ogg", "m4a", "mp4", "aac", "opus", "wma", "webm"];

fn cache_local_cover_art(data: &[u8], mime: &str) -> Option<String> {
    if data.is_empty() || data.len() > 5 * 1024 * 1024 {
        return None;
    }

    let ext = if mime.contains("png") {
        "png"
    } else if mime.contains("webp") {
        "webp"
    } else {
        "jpg"
    };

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
        .filter_map(|(file_path, _)| extract_track_info(file_path))
        .collect();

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
        .filter_map(|file_path| extract_track_info(file_path))
        .collect();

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

            // Fallback for cover art if not embedded in audio tags: check companion image files in folder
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
                                    let mime = if c.extension().map(|e| e == "png").unwrap_or(false) {
                                        "image/png"
                                    } else {
                                        "image/jpeg"
                                    };
                                    cover_art = cache_local_cover_art(&data, mime);
                                    if cover_art.is_some() {
                                        break;
                                    }
                                }
                            }
                        }
                    }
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
            // Fallback for audio files without valid tags
            let (parsed_artist, parsed_title) = parse_artist_title_from_filename(&filename);
            let album = "Spytify Library".to_string();
            let _ = write_metadata(file_path, &parsed_title, &parsed_artist, &album, None);

            Some(Track {
                id,
                title: parsed_title,
                artist: parsed_artist,
                album,
                duration_secs: 0,
                path_or_url: path_str,
                cover_art: None,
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
}
