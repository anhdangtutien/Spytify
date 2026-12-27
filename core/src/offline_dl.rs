use crate::i18n::tr;
use crate::tr_format;
use crate::models::{TrackItem, TrackSource};
use crate::sources::{self, hls::{self, OnlineAudio}};
use std::fs;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};

#[derive(Debug, Clone)]
pub struct DownloadTaskStatus {
    pub track_id: String,
    pub state: String,
    pub progress: f64,
}

fn download_queue_store() -> &'static Mutex<HashMap<String, DownloadTaskStatus>> {
    static STORE: OnceLock<Mutex<HashMap<String, DownloadTaskStatus>>> = OnceLock::new();
    STORE.get_or_init(|| Mutex::new(HashMap::new()))
}

pub fn queue_enqueue(track_ids: &[String]) {
    if let Ok(mut map) = download_queue_store().lock() {
        for id in track_ids {
            let clean = id.trim();
            if clean.is_empty() {
                continue;
            }
            map.entry(clean.to_string()).or_insert_with(|| DownloadTaskStatus {
                track_id: clean.to_string(),
                state: "queued".to_string(),
                progress: 0.0,
            });
        }
    }
}

pub fn queue_mark_downloading(track_id: &str, progress: f64) {
    let clean = track_id.trim();
    if clean.is_empty() {
        return;
    }
    if let Ok(mut map) = download_queue_store().lock() {
        map.insert(
            clean.to_string(),
            DownloadTaskStatus {
                track_id: clean.to_string(),
                state: "downloading".to_string(),
                progress,
            },
        );
    }
}

pub fn queue_mark_done(track_id: &str) {
    let clean = track_id.trim();
    if clean.is_empty() {
        return;
    }
    if let Ok(mut map) = download_queue_store().lock() {
        map.remove(clean);
    }
}

pub fn queue_clear(track_ids: &[String]) {
    if let Ok(mut map) = download_queue_store().lock() {
        for id in track_ids {
            map.remove(id.trim());
        }
    }
}

pub fn queue_snapshot() -> Vec<DownloadTaskStatus> {
    download_queue_store()
        .lock()
        .map(|map| map.values().cloned().collect())
        .unwrap_or_default()
}
use std::time::Duration;

#[cfg(target_os = "ios")]
pub fn default_offline_dir() -> PathBuf {
    // Documents is writable and visible in the Files app; the container root is not.
    let target = std::env::var("HOME")
        .map(|home| PathBuf::from(home).join("Documents"))
        .unwrap_or_else(|_| std::env::temp_dir())
        .join("Spytify");
    let _ = fs::create_dir_all(&target);
    target
}

/// `NativeCore.kt` chooses the folder: apps can't write next to HOME.
#[cfg(target_os = "android")]
pub fn default_offline_dir() -> PathBuf {
    let target = std::env::var("SPYTIFY_USER_FILES")
        .map(PathBuf::from)
        .unwrap_or_else(|_| std::env::temp_dir().join("Spytify"));
    let _ = fs::create_dir_all(&target);
    target
}

#[cfg(not(any(target_os = "ios", target_os = "android")))]
pub fn default_offline_dir() -> PathBuf {
    let base = std::env::var("USERPROFILE")
        .or_else(|_| std::env::var("HOME"))
        .map(|p| PathBuf::from(p).join("Music"))
        .unwrap_or_else(|_| std::env::temp_dir());
    let target = base.join("Spytify");
    let _ = fs::create_dir_all(&target);
    target
}

pub fn sanitize_filename(name: &str) -> String {
    let forbidden = ['\\', '/', ':', '*', '?', '"', '<', '>', '|'];
    let mut clean = String::with_capacity(name.len());
    for c in name.chars() {
        if forbidden.contains(&c) || c.is_control() {
            clean.push('_');
        } else {
            clean.push(c);
        }
    }
    let trimmed = clean.trim().trim_matches('.').trim().to_string();
    if trimmed.is_empty() {
        "track".to_string()
    } else {
        trimmed
    }
}

pub fn normalize_artist(raw: &str) -> String {
    let mut s = raw.trim().to_string();
    if s.is_empty() {
        return String::new();
    }
    let lower = s.to_lowercase();
    if lower.starts_with("the official ") {
        s = s[13..].trim().to_string();
    } else if lower.starts_with("official ") {
        s = s[9..].trim().to_string();
    }
    for suffix in [
        " - topic",
        " official music channel",
        " official channel",
        " official music",
        " official",
        " vevo",
        "vevo",
    ] {
        let low = s.to_lowercase();
        if low.ends_with(suffix) && s.len() > suffix.len() {
            s = s[..s.len() - suffix.len()].trim().to_string();
        }
    }
    let collapsed = s.split_whitespace().collect::<Vec<_>>().join(" ");
    if collapsed.is_empty() {
        raw.trim().to_string()
    } else {
        collapsed
    }
}

pub fn normalize_title(raw_title: &str, clean_artist: &str) -> String {
    let mut s = raw_title.trim().to_string();
    if s.is_empty() {
        return String::new();
    }
    // Bỏ tiền tố "Artist - " nếu lặp lại tên nghệ sĩ ở đầu tiêu đề.
    if !clean_artist.is_empty() {
        let prefix = format!("{} - ", clean_artist.to_lowercase());
        if s.to_lowercase().starts_with(&prefix) && s.len() > prefix.len() {
            s = s[prefix.len()..].trim().to_string();
        }
    }
    // Bỏ các nhãn đuôi thừa kiểu YouTube như (Official Video), [Official Audio]...
    loop {
        let low = s.to_lowercase();
        let mut stripped = false;
        for tag in [
            "(official music video)",
            "[official music video]",
            "(official video)",
            "[official video]",
            "(official audio)",
            "[official audio]",
            "(official lyric video)",
            "[official lyric video]",
            "(lyric video)",
            "[lyric video]",
            "(lyrics)",
            "[lyrics]",
            "(official mv)",
            "[official mv]",
        ] {
            if low.ends_with(tag) && s.len() > tag.len() {
                s = s[..s.len() - tag.len()].trim().to_string();
                stripped = true;
                break;
            }
        }
        if !stripped {
            break;
        }
    }
    let collapsed = s.split_whitespace().collect::<Vec<_>>().join(" ");
    if collapsed.is_empty() {
        raw_title.trim().to_string()
    } else {
        collapsed
    }
}

pub fn build_base_filename(artist: &str, title: &str) -> String {
    let clean_artist = normalize_artist(artist);
    let clean_title = normalize_title(title, &clean_artist);
    let safe_title = sanitize_filename(&clean_title);
    let safe_artist = sanitize_filename(&clean_artist);
    let lower_title = safe_title.to_lowercase();
    let lower_artist = safe_artist.to_lowercase();

    if safe_artist.is_empty()
        || lower_artist == "unknown artist"
        || lower_artist == "youtube artist"
        || lower_artist == "local file"
        || lower_artist == "local audio"
        || lower_artist == "track"
        || lower_title.starts_with(&format!("{lower_artist} - "))
    {
        safe_title
    } else {
        format!("{safe_artist} - {safe_title}")
    }
}

/// Kiểm tra xem bài hát đã được tải sẵn trong thư mục đích chưa (theo tên chuẩn
/// hóa, không phân biệt hoa thường và không phân biệt đuôi m4a/mp3/flac...).
fn find_existing_offline_file(dir: &Path, base_name: &str) -> Option<PathBuf> {
    let target_lower = base_name.to_lowercase();
    let audio_exts = ["m4a", "mp3", "flac", "wav", "ogg", "opus", "aac"];
    if let Ok(entries) = fs::read_dir(dir) {
        for entry in entries.flatten() {
            let path = entry.path();
            if !path.is_file() {
                continue;
            }
            let ext = path
                .extension()
                .and_then(|e| e.to_str())
                .map(|e| e.to_ascii_lowercase())
                .unwrap_or_default();
            if !audio_exts.contains(&ext.as_str()) {
                continue;
            }
            let stem = path
                .file_stem()
                .and_then(|s| s.to_str())
                .map(|s| s.trim().to_lowercase())
                .unwrap_or_default();
            if stem == target_lower {
                if let Ok(meta) = fs::metadata(&path) {
                    if meta.len() >= 1024 {
                        return Some(path);
                    }
                }
            }
        }
    }
    None
}

const YT_USER_AGENT: &str =
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15";
const YT_CHUNK_BYTES: u64 = 512 * 1024;

pub(crate) async fn fetch_yt_chunk(
    client: &reqwest::Client,
    base_url: &str,
    start: u64,
    end: u64,
) -> Result<Vec<u8>, String> {
    let sep = if base_url.contains('?') { '&' } else { '?' };
    let ranged_url = format!("{base_url}{sep}range={start}-{end}");
    let mut last_err = String::new();
    for attempt in 0..2 {
        let res = client
            .get(&ranged_url)
            .header("Accept", "*/*")
            .header("User-Agent", YT_USER_AGENT)
            .header("Referer", "https://music.youtube.com/")
            .send()
            .await;
        match res {
            Ok(resp) if resp.status().is_success() => {
                let data = resp
                    .bytes()
                    .await
                    .map_err(|e| tr_format!("Lỗi đọc dữ liệu tải về: {e}", "Couldn't read the download: {e}"))?;
                return Ok(data.to_vec());
            }
            Ok(resp) => {
                last_err = tr_format!("Máy chủ tải trả về HTTP {}", "The download server returned HTTP {}", resp.status());
            }
            Err(e) => {
                last_err = tr_format!("Lỗi tải luồng offline: {e}", "Couldn't download the song: {e}");
            }
        }
        if attempt == 0 {
            tokio::time::sleep(Duration::from_millis(250)).await;
        }
    }
    Err(last_err)
}

pub(crate) async fn fetch_yt_length(client: &reqwest::Client, stream_url: &str) -> Option<u64> {
    client
        .head(stream_url)
        .header("User-Agent", YT_USER_AGENT)
        .header("Referer", "https://music.youtube.com/")
        .send()
        .await
        .ok()
        .and_then(|r| {
            r.headers()
                .get(reqwest::header::CONTENT_LENGTH)
                .and_then(|v| v.to_str().ok())
                .and_then(|s| s.parse::<u64>().ok())
        })
}

async fn download_youtube_bytes(
    client: &reqwest::Client,
    stream_url: &str,
) -> Result<Vec<u8>, String> {
    let total_len = fetch_yt_length(client, stream_url).await;

    let first_end = total_len
        .map(|t| t.saturating_sub(1).min(YT_CHUNK_BYTES - 1))
        .unwrap_or(YT_CHUNK_BYTES - 1);

    let mut out = match fetch_yt_chunk(client, stream_url, 0, first_end).await {
        Ok(chunk) => chunk,
        Err(_) => {
            let resp = client
                .get(stream_url)
                .header("Accept", "*/*")
                .header("User-Agent", YT_USER_AGENT)
                .header("Referer", "https://music.youtube.com/")
                .send()
                .await
                .map_err(|e| tr_format!("Lỗi tải luồng offline: {e}", "Couldn't download the song: {e}"))?;
            if !resp.status().is_success() {
                return Err(tr_format!("Máy chủ tải trả về HTTP {}", "The download server returned HTTP {}", resp.status()));
            }
            return resp
                .bytes()
                .await
                .map(|b| b.to_vec())
                .map_err(|e| tr_format!("Lỗi đọc dữ liệu tải về: {e}", "Couldn't read the download: {e}"));
        }
    };

    let mut offset = out.len() as u64;
    if total_len.map(|t| offset < t).unwrap_or(out.len() as u64 >= YT_CHUNK_BYTES) {
        while total_len.map(|t| offset < t).unwrap_or(true) {
            let end = total_len
                .map(|t| (offset + YT_CHUNK_BYTES - 1).min(t.saturating_sub(1)))
                .unwrap_or(offset + YT_CHUNK_BYTES - 1);
            if end < offset {
                break;
            }
            let chunk = fetch_yt_chunk(client, stream_url, offset, end).await?;
            let got = chunk.len() as u64;
            if got == 0 {
                break;
            }
            out.extend_from_slice(&chunk);
            offset += got;
            if got < YT_CHUNK_BYTES && total_len.is_none() {
                break;
            }
        }
    }

    Ok(out)
}

pub async fn download_track_offline(
    track: &TrackItem,
    target_dir: Option<&str>,
    skip_duplicates: bool,
) -> Result<TrackItem, String> {
    if track.source == TrackSource::Local {
        return Ok(track.clone());
    }

    queue_mark_downloading(&track.id, -1.0);
    let res = match download_from_source(track, target_dir, skip_duplicates).await {
        Ok(saved) => Ok(saved),
        Err(err) => {
            let mut recovered = None;
            for sub in sources::substitute::find_substitutes(track).await {
                if let Ok(saved) =
                    download_from_source(&sub.track, target_dir, skip_duplicates).await
                {
                    recovered = Some(TrackItem {
                        title: track.title.clone(),
                        artist: track.artist.clone(),
                        ..saved
                    });
                    break;
                }
            }
            recovered.ok_or(err)
        }
    };
    queue_mark_done(&track.id);
    res
}

async fn download_from_source(
    track: &TrackItem,
    target_dir: Option<&str>,
    skip_duplicates: bool,
) -> Result<TrackItem, String> {
    let (audio, ext, resolved_dur) = match track.source {
        TrackSource::YouTube => {
            let resolved = sources::youtube::resolve_youtube_music_stream(
                &track.path_or_url,
                &track.title,
                &track.artist,
            )
            .await?;
            let url = resolved
                .stream_url
                .ok_or_else(|| tr("Không lấy được URL luồng audio từ YouTube", "Couldn't get the audio stream from YouTube").to_string())?;
            let dur = if resolved.duration_secs > 0 {
                resolved.duration_secs
            } else {
                track.duration_secs
            };
            (OnlineAudio::File(url), "m4a", dur)
        }
        TrackSource::Audius => {
            let url = if !track.path_or_url.starts_with("http") {
                format!(
                    "https://api.audius.co/v1/tracks/{}/stream?app_name=Spytify",
                    track.path_or_url
                )
            } else {
                track.path_or_url.clone()
            };
            (OnlineAudio::File(url), "mp3", track.duration_secs)
        }
        TrackSource::SoundCloud => {
            let audio = sources::soundcloud::resolve_soundcloud_stream(&track.path_or_url).await?;
            let ext = if matches!(audio, OnlineAudio::Parts(_)) { "m4a" } else { "mp3" };
            (audio, ext, track.duration_secs)
        }
        TrackSource::Catalog => {
            let url = crate::catalog::resolve_catalog_stream_url(
                &track.id,
                &track.path_or_url,
            )
            .await?;
            (OnlineAudio::File(url), "mp3", track.duration_secs)
        }
        TrackSource::Local => unreachable!(),
    };

    let clean_artist = normalize_artist(&track.artist);
    let clean_title = normalize_title(&track.title, &clean_artist);
    let display_artist = if clean_artist.is_empty() {
        track.artist.trim().to_string()
    } else {
        clean_artist
    };
    let display_title = if clean_title.is_empty() {
        track.title.trim().to_string()
    } else {
        clean_title
    };

    let dir = match target_dir {
        Some(raw) if !raw.trim().is_empty() => {
            let pb = PathBuf::from(raw.trim().trim_matches('"'));
            fs::create_dir_all(&pb).map_err(|e| tr_format!("Không tạo được thư mục tải: {e}", "Couldn't create the download folder: {e}"))?;
            pb
        }
        _ => default_offline_dir(),
    };

    let base_name = build_base_filename(&display_artist, &display_title);

    // Chặn tải trùng khi người dùng bật tùy chọn (mặc định bật).
    if skip_duplicates {
        if let Some(existing) = find_existing_offline_file(&dir, &base_name) {
            let full_path = existing.to_string_lossy().to_string();
            let file_size = fs::metadata(&existing).ok().map(|m| m.len());
            let sidecar_cover = existing.with_extension("jpg");
            let cover_art = if sidecar_cover.is_file() {
                Some(sidecar_cover.to_string_lossy().to_string())
            } else {
                track.cover_art.clone()
            };
            let existing_ext = existing
                .extension()
                .and_then(|e| e.to_str())
                .unwrap_or(ext)
                .to_ascii_uppercase();
            return Ok(TrackItem {
                id: format!("loc_{}", full_path.to_lowercase()),
                title: display_title,
                artist: display_artist,
                album: existing_ext,
                duration_secs: resolved_dur,
                path_or_url: full_path,
                cover_art,
                source: TrackSource::Local,
                file_size_bytes: file_size,
            });
        }
    }

    let final_path = if skip_duplicates {
        dir.join(format!("{base_name}.{ext}"))
    } else {
        unique_output_path(&dir, &base_name, ext)
    };
    let tmp_path = final_path.with_extension(format!("{ext}.part"));

    let client = reqwest::Client::builder()
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")
        .redirect(reqwest::redirect::Policy::limited(10))
        .timeout(Duration::from_secs(60))
        .build()
        .map_err(|e| e.to_string())?;

    let bytes = match audio {
        OnlineAudio::Parts(parts) => {
            let mut bytes = Vec::new();
            for part in &parts {
                bytes.extend(hls::fetch_part(&client, part).await?);
            }
            bytes
        }
        OnlineAudio::File(url)
            if track.source == TrackSource::YouTube || url.contains("googlevideo.com") =>
        {
            download_youtube_bytes(&client, &url).await?
        }
        OnlineAudio::File(url) => {
            let resp = client
                .get(&url)
                .send()
                .await
                .map_err(|e| tr_format!("Lỗi tải luồng offline: {e}", "Couldn't download the song: {e}"))?;

            if !resp.status().is_success() {
                return Err(tr_format!("Máy chủ tải trả về HTTP {}", "The download server returned HTTP {}", resp.status()));
            }

            resp.bytes()
                .await
                .map(|b| b.to_vec())
                .map_err(|e| tr_format!("Lỗi đọc dữ liệu tải về: {e}", "Couldn't read the download: {e}"))?
        }
    };
    if bytes.len() < 1024 {
        return Err(tr("File âm thanh tải về không hợp lệ (quá ngắn)", "The downloaded audio file is too short").to_string());
    }

    fs::write(&tmp_path, &bytes).map_err(|e| tr_format!("Không ghi được file tạm: {e}", "Couldn't write the temporary file: {e}"))?;
    fs::rename(&tmp_path, &final_path).map_err(|e| {
        let _ = fs::remove_file(&tmp_path);
        tr_format!("Không hoàn tất lưu file offline: {e}", "Couldn't save the download: {e}")
    })?;

    // Lưu kèm ảnh bìa thật (<base_name>.jpg) để Bộ nhớ máy tự đọc ra ảnh bìa.
    let mut saved_cover = track.cover_art.clone();
    if let Some(cover_url) = track.cover_art.as_deref() {
        let trimmed = cover_url.trim();
        if trimmed.starts_with("http://") || trimmed.starts_with("https://") {
            let cover_path = final_path.with_extension("jpg");
            if !cover_path.exists() {
                if let Ok(resp) = client.get(trimmed).send().await {
                    if resp.status().is_success() {
                        if let Ok(img_bytes) = resp.bytes().await {
                            if img_bytes.len() >= 512 && fs::write(&cover_path, &img_bytes).is_ok()
                            {
                                saved_cover = Some(cover_path.to_string_lossy().to_string());
                            }
                        }
                    }
                }
            } else {
                saved_cover = Some(cover_path.to_string_lossy().to_string());
            }
        }
    }

    let full_path = final_path.to_string_lossy().to_string();
    Ok(TrackItem {
        id: format!("loc_{}", full_path.to_lowercase()),
        title: display_title,
        artist: display_artist,
        album: ext.to_ascii_uppercase(),
        duration_secs: resolved_dur,
        path_or_url: full_path,
        cover_art: saved_cover,
        source: TrackSource::Local,
        file_size_bytes: Some(bytes.len() as u64),
    })
}

fn unique_output_path(dir: &Path, base_name: &str, ext: &str) -> PathBuf {
    let first = dir.join(format!("{base_name}.{ext}"));
    if !first.exists() {
        return first;
    }
    for i in 2..100 {
        let candidate = dir.join(format!("{base_name} ({i}).{ext}"));
        if !candidate.exists() {
            return candidate;
        }
    }
    dir.join(format!("{base_name}_dl.{ext}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sanitizes_forbidden_windows_filename_chars() {
        assert_eq!(sanitize_filename(r#"A/B:C*?"<>|"#), "A_B_C______");
        assert_eq!(sanitize_filename("..."), "track");
    }

    #[test]
    fn avoids_duplicate_artist_prefix_in_filename() {
        assert_eq!(
            build_base_filename("Kavinsky", "Kavinsky - Nightcall"),
            "Kavinsky - Nightcall"
        );
        assert_eq!(
            build_base_filename("Kavinsky", "Nightcall"),
            "Kavinsky - Nightcall"
        );
    }

    #[test]
    fn normalizes_official_artist_and_video_title_format() {
        assert_eq!(
            normalize_artist("Official Arctic Monkeys"),
            "Arctic Monkeys"
        );
        assert_eq!(
            normalize_artist("Arctic Monkeys - Topic"),
            "Arctic Monkeys"
        );
        assert_eq!(
            build_base_filename(
                "Official Arctic Monkeys",
                "Arctic Monkeys - Do I Wanna Know? (Official Video)"
            ),
            "Arctic Monkeys - Do I Wanna Know_"
        );
    }

    #[test]
    fn detects_existing_offline_file_to_prevent_duplicates() {
        let dir = std::env::temp_dir().join("spytify_test_dedup_offline");
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let file = dir.join("Arctic Monkeys - Do I Wanna Know_.m4a");
        fs::write(&file, vec![0u8; 2048]).unwrap();

        let found = find_existing_offline_file(&dir, "arctic monkeys - do i wanna know_");
        assert!(found.is_some());
        let _ = fs::remove_dir_all(&dir);
    }
}
