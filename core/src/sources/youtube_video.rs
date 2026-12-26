//! Lấy luồng video YouTube và tải video về máy.

use crate::i18n::tr;
use crate::tr_format;
use super::youtube::fetch_visionos_player;
use crate::offline_dl::{default_offline_dir, fetch_yt_chunk, fetch_yt_length, sanitize_filename};
use serde_json::Value;
use std::collections::HashMap;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock, PoisonError};
use std::time::{Duration, Instant};

const STREAMS_TTL: Duration = Duration::from_secs(30 * 60);
const PREVIEW_MAX_HEIGHT: u64 = 720;
/// Bản có sẵn tiếng thấp hơn mức này thì ưu tiên bản chỉ có hình nhưng nét hơn.
const MIN_MUXED_HEIGHT: u64 = 360;
const DOWNLOAD_CHUNK_BYTES: u64 = 4 * 1024 * 1024;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct YoutubeVideoStreamsDto {
    pub mp4_url: Option<String>,
    pub hls_url: Option<String>,
}

struct VideoFormat<'a> {
    url: &'a str,
    mime: &'a str,
    height: u64,
}

fn formats<'a>(player: &'a Value, list: &str) -> Vec<VideoFormat<'a>> {
    player
        .pointer(&format!("/streamingData/{list}"))
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .filter_map(|entry| {
            Some(VideoFormat {
                url: entry.get("url")?.as_str().filter(|url| !url.is_empty())?,
                mime: entry.get("mimeType")?.as_str()?,
                height: entry.get("height").and_then(Value::as_u64).unwrap_or(0),
            })
        })
        .collect()
}

/// Bản chỉ có hình: H.264 nét nhất trong giới hạn, không có thì lấy bản MP4 đầu tiên.
fn best_video_only<'a>(player: &'a Value, max_height: u64) -> Option<VideoFormat<'a>> {
    let mut mp4: Vec<_> = formats(player, "adaptiveFormats")
        .into_iter()
        .filter(|f| f.mime.starts_with("video/mp4"))
        .collect();
    let best = mp4
        .iter()
        .enumerate()
        .filter(|(_, f)| f.mime.contains("avc1") && f.height <= max_height)
        .max_by_key(|(_, f)| f.height)
        .map_or(0, |(i, _)| i);
    (!mp4.is_empty()).then(|| mp4.swap_remove(best))
}

fn pick_streams(player: &Value) -> YoutubeVideoStreamsDto {
    let mp4_url = best_video_only(player, PREVIEW_MAX_HEIGHT)
        .or_else(|| {
            formats(player, "formats")
                .into_iter()
                .find(|f| f.mime.contains("mp4"))
        })
        .map(|f| f.url.to_string());
    let hls_url = player
        .pointer("/streamingData/hlsManifestUrl")
        .and_then(Value::as_str)
        .filter(|url| !url.is_empty())
        .map(str::to_string);
    YoutubeVideoStreamsDto { mp4_url, hls_url }
}

fn pick_download(player: &Value, max_height: u64) -> Option<String> {
    let muxed = formats(player, "formats")
        .into_iter()
        .filter(|f| f.mime.contains("mp4") && f.height <= max_height)
        .max_by_key(|f| f.height);
    let sharp_enough = muxed.as_ref().is_some_and(|f| f.height >= MIN_MUXED_HEIGHT);
    let picked = if sharp_enough {
        muxed
    } else {
        best_video_only(player, max_height).or(muxed)
    };
    picked.map(|f| f.url.to_string())
}

fn is_video_id(id: &str) -> bool {
    id.len() == 11
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

pub(super) async fn fetch_player(video_id: &str) -> Result<Value, String> {
    if !is_video_id(video_id) {
        return Err(tr("Mã video YouTube không hợp lệ", "Invalid YouTube video ID").to_string());
    }
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;
    fetch_visionos_player(&client, video_id, "")
        .await?
        .ok_or_else(|| tr("YouTube không cho phát video này", "YouTube doesn't allow this video to play here").to_string())
}

type StreamCache = Mutex<HashMap<String, (YoutubeVideoStreamsDto, Instant)>>;

fn stream_cache() -> &'static StreamCache {
    static CACHE: OnceLock<StreamCache> = OnceLock::new();
    CACHE.get_or_init(StreamCache::default)
}

/// Luồng để xem trong app, gồm cả luồng trực tiếp nếu có.
pub async fn resolve_streams(video_id: &str) -> Result<YoutubeVideoStreamsDto, String> {
    let cached = stream_cache()
        .lock()
        .unwrap_or_else(PoisonError::into_inner)
        .get(video_id)
        .filter(|(_, at)| at.elapsed() < STREAMS_TTL)
        .map(|(streams, _)| streams.clone());
    if let Some(streams) = cached {
        return Ok(streams);
    }

    let streams = pick_streams(&fetch_player(video_id).await?);
    if streams.mp4_url.is_none() && streams.hls_url.is_none() {
        return Err(tr("Video này không có luồng phát được", "This video has no playable stream").to_string());
    }
    let mut cache = stream_cache().lock().unwrap_or_else(PoisonError::into_inner);
    cache.retain(|_, (_, at)| at.elapsed() < STREAMS_TTL);
    cache.insert(video_id.to_string(), (streams.clone(), Instant::now()));
    Ok(streams)
}

pub async fn resolve_mp4_url(video_id: &str, max_height: u32) -> Result<String, String> {
    pick_download(&fetch_player(video_id).await?, u64::from(max_height))
        .ok_or_else(|| tr("Video này không có bản MP4", "This video has no MP4 version").to_string())
}

/// Tải video về thư mục đã chọn, trả về đường dẫn file.
pub async fn download_mp4(
    video_id: &str,
    title: &str,
    max_height: u32,
    target_dir: Option<&str>,
) -> Result<String, String> {
    let url = resolve_mp4_url(video_id, max_height).await?;
    let dir = match target_dir.map(|d| d.trim().trim_matches('"')) {
        Some(dir) if !dir.is_empty() => PathBuf::from(dir),
        _ => default_offline_dir(),
    };
    std::fs::create_dir_all(&dir).map_err(|e| tr_format!("Không tạo được thư mục tải: {e}", "Couldn't create the download folder: {e}"))?;
    let final_path = dir.join(format!("{}_{max_height}p.mp4", sanitize_filename(title)));
    let part_path = final_path.with_extension("mp4.part");

    let saved = match write_video(&url, &part_path).await {
        Ok(()) => std::fs::rename(&part_path, &final_path)
            .map_err(|e| tr_format!("Không hoàn tất lưu video: {e}", "Couldn't save the video: {e}")),
        Err(err) => Err(err),
    };
    if let Err(err) = saved {
        let _ = std::fs::remove_file(&part_path);
        return Err(err);
    }
    Ok(final_path.to_string_lossy().into_owned())
}

/// Ghi thẳng từng phần xuống đĩa để video dài không chiếm RAM.
async fn write_video(url: &str, path: &Path) -> Result<(), String> {
    let client = reqwest::Client::builder()
        .connect_timeout(Duration::from_secs(15))
        .read_timeout(Duration::from_secs(30))
        .build()
        .map_err(|e| e.to_string())?;
    let mut file =
        std::fs::File::create(path).map_err(|e| tr_format!("Không ghi được file video: {e}", "Couldn't write the video file: {e}"))?;
    let total = fetch_yt_length(&client, url).await.filter(|len| *len > 0);
    let mut offset = 0;
    while total.is_none_or(|total| offset < total) {
        let end = (offset + DOWNLOAD_CHUNK_BYTES).min(total.unwrap_or(u64::MAX)) - 1;
        let chunk = fetch_yt_chunk(&client, url, offset, end).await?;
        file.write_all(&chunk)
            .map_err(|e| tr_format!("Không ghi được file video: {e}", "Couldn't write the video file: {e}"))?;
        offset += chunk.len() as u64;
        if chunk.is_empty() || (total.is_none() && (chunk.len() as u64) < DOWNLOAD_CHUNK_BYTES) {
            break;
        }
    }
    if offset == 0 || total.is_some_and(|total| offset < total) {
        return Err(tr("Video tải về bị thiếu", "The video download is incomplete").to_string());
    }
    file.sync_all()
        .map_err(|e| tr_format!("Không ghi được file video: {e}", "Couldn't write the video file: {e}"))
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn player(formats: Value, adaptive: Value) -> Value {
        json!({ "streamingData": { "formats": formats, "adaptiveFormats": adaptive } })
    }

    fn adaptive() -> Value {
        json!([
            { "url": "av1-1080", "mimeType": "video/mp4; codecs=\"av01\"", "height": 1080 },
            { "url": "avc-1080", "mimeType": "video/mp4; codecs=\"avc1\"", "height": 1080 },
            { "url": "avc-720", "mimeType": "video/mp4; codecs=\"avc1\"", "height": 720 },
            { "url": "audio", "mimeType": "audio/mp4" },
        ])
    }

    #[test]
    fn preview_takes_the_sharpest_h264_within_720p() {
        let streams = pick_streams(&player(json!([]), adaptive()));
        assert_eq!(streams.mp4_url.as_deref(), Some("avc-720"));
        assert_eq!(streams.hls_url, None);
    }

    #[test]
    fn live_video_keeps_its_hls_link() {
        let live = json!({ "streamingData": { "hlsManifestUrl": "live.m3u8" } });
        assert_eq!(pick_streams(&live).hls_url.as_deref(), Some("live.m3u8"));
    }

    #[test]
    fn download_prefers_video_with_sound_unless_it_is_too_small() {
        let muxed = |height: u64| {
            json!([{ "url": "muxed", "mimeType": "video/mp4", "height": height }])
        };
        let pick = |height| pick_download(&player(muxed(height), adaptive()), 1080);
        assert_eq!(pick(360).as_deref(), Some("muxed"));
        assert_eq!(pick(240).as_deref(), Some("avc-1080"));
        assert_eq!(
            pick_download(&player(muxed(240), json!([])), 1080).as_deref(),
            Some("muxed")
        );
        assert_eq!(pick_download(&player(json!([]), json!([])), 1080), None);
    }

    #[test]
    fn rejects_ids_that_are_not_youtube_videos() {
        assert!(is_video_id("dQw4w9WgXcQ"));
        assert!(!is_video_id("mock_vid_1"));
        assert!(!is_video_id("dQw4w9WgXc?"));
    }

    /// Máy chủ giả trả đúng đoạn được hỏi qua `?range=a-b`, giống googlevideo.
    fn serve_ranges(body: Vec<u8>) -> String {
        use std::io::{BufRead, BufReader};
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}/video", listener.local_addr().unwrap());
        std::thread::spawn(move || {
            for stream in listener.incoming().flatten() {
                let mut lines = BufReader::new(&stream).lines().map_while(Result::ok);
                let request = lines.next().unwrap_or_default();
                lines.find(|line| line.is_empty());
                let range = request
                    .split_once("range=")
                    .and_then(|(_, rest)| rest.split_whitespace().next()?.split_once('-'))
                    .map(|(a, b)| (a.parse().unwrap(), b.parse::<usize>().unwrap() + 1));
                let (from, to) = range.unwrap_or((0, body.len()));
                let part = &body[from..to.min(body.len())];
                let mut out = &stream;
                let _ = write!(
                    out,
                    "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                    part.len()
                );
                if !request.starts_with("HEAD") {
                    let _ = out.write_all(part);
                }
            }
        });
        url
    }

    #[tokio::test]
    async fn long_video_is_joined_from_its_parts() {
        let size = DOWNLOAD_CHUNK_BYTES as usize * 2;
        for len in [size, size + 123] {
            let body: Vec<u8> = (0..len).map(|i| (i % 251) as u8).collect();
            let path = std::env::temp_dir().join(format!("spytify_parts_{}_{len}", std::process::id()));
            write_video(&serve_ranges(body.clone()), &path).await.expect("write");
            let saved = std::fs::read(&path).unwrap();
            let _ = std::fs::remove_file(&path);
            assert!(saved == body, "{} of {len} bytes", saved.len());
        }
    }

    #[tokio::test]
    #[ignore = "cần mạng YouTube"]
    async fn live_download_writes_a_playable_file() {
        let dir = std::env::temp_dir().join(format!("spytify_video_{}", std::process::id()));
        let path = download_mp4("jNQXAC9IVRw", "Me at the zoo", 720, dir.to_str())
            .await
            .expect("download");
        let bytes = std::fs::read(&path).unwrap();
        assert_eq!(&bytes[4..8], b"ftyp");
        let _ = std::fs::remove_dir_all(&dir);
    }
}
