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

pub fn build_base_filename(artist: &str, title: &str) -> String {
    let safe_title = sanitize_filename(title);
    let safe_artist = sanitize_filename(artist);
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
) -> Result<TrackItem, String> {
    if track.source == TrackSource::Local {
        return Ok(track.clone());
    }

    queue_mark_downloading(&track.id, -1.0);
    let res = match download_from_source(track, target_dir).await {
        Ok(saved) => Ok(saved),
        Err(err) => {
            let mut recovered = None;
            for sub in sources::substitute::find_substitutes(track).await {
                if let Ok(saved) = download_from_source(&sub.track, target_dir).await {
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

    let dir = match target_dir {
        Some(raw) if !raw.trim().is_empty() => {
            let pb = PathBuf::from(raw.trim().trim_matches('"'));
            fs::create_dir_all(&pb).map_err(|e| tr_format!("Không tạo được thư mục tải: {e}", "Couldn't create the download folder: {e}"))?;
            pb
        }
        _ => default_offline_dir(),
    };

    let base_name = build_base_filename(&track.artist, &track.title);
    let final_path = unique_output_path(&dir, &base_name, ext);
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

    let full_path = final_path.to_string_lossy().to_string();
    Ok(TrackItem {
        id: format!("loc_{}", full_path.to_lowercase()),
        title: track.title.clone(),
        artist: track.artist.clone(),
        album: ext.to_ascii_uppercase(),
        duration_secs: resolved_dur,
        path_or_url: full_path,
        cover_art: track.cover_art.clone(),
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
}
