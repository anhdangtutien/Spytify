use crate::i18n::tr;
use crate::tr_format;
use crate::models::{TrackItem, TrackSource};
use crate::sources::{audius, soundcloud, youtube};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::HashSet;
use std::time::Duration;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ExternalPlaylistResult {
    pub provider: String,
    pub title: String,
    pub tracks: Vec<TrackItem>,
}

fn is_valid_yt_video_id(id: &str) -> bool {
    id.len() == 11
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

fn is_valid_yt_playlist_id(id: &str) -> bool {
    id.len() >= 12
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

pub fn extract_youtube_playlist_id(url: &str) -> Option<String> {
    let trimmed = url.trim();
    let lower = trimmed.to_ascii_lowercase();
    if !lower.contains("youtube.com/") && !lower.contains("youtu.be/") {
        return None;
    }
    for marker in ["?list=", "&list="] {
        if let Some(pos) = trimmed.find(marker) {
            let candidate = trimmed[pos + marker.len()..]
                .split(['&', '#', '/', '?'])
                .next()
                .unwrap_or("")
                .trim();
            if is_valid_yt_playlist_id(candidate) {
                return Some(candidate.to_string());
            }
        }
    }
    None
}

pub fn extract_spotify_target(url: &str) -> Option<(String, String)> {
    let trimmed = url.trim();
    if !trimmed.to_ascii_lowercase().contains("open.spotify.com/") {
        return None;
    }
    let without_query = trimmed.split(['?', '#']).next().unwrap_or(trimmed);
    let segments: Vec<&str> = without_query.split('/').filter(|s| !s.is_empty()).collect();
    for i in 0..segments.len() {
        let seg = segments[i].to_ascii_lowercase();
        if (seg == "playlist" || seg == "album") && i + 1 < segments.len() {
            let id = segments[i + 1].trim();
            if id.len() >= 10 && id.chars().all(|c| c.is_ascii_alphanumeric()) {
                return Some((seg, id.to_string()));
            }
        }
    }
    None
}

pub fn detect_external_playlist_provider(url: &str) -> Option<&'static str> {
    let trimmed = url.trim();
    let lower = trimmed.to_ascii_lowercase();
    if trimmed.is_empty() {
        return None;
    }
    if extract_youtube_playlist_id(trimmed).is_some() {
        return Some("youtube");
    }
    if extract_spotify_target(trimmed).is_some()
        || lower.contains("spotify.link/")
        || lower.contains("spoti.fi/")
    {
        return Some("spotify");
    }
    if soundcloud::is_soundcloud_url(trimmed) {
        return Some("soundcloud");
    }
    if audius::is_audius_url(trimmed) {
        return Some("audius");
    }
    None
}

pub async fn import_external_playlist(url: &str) -> Result<ExternalPlaylistResult, String> {
    let provider = detect_external_playlist_provider(url).ok_or_else(|| {
        tr("Chỉ hỗ trợ link playlist/album từ YouTube, Spotify, SoundCloud hoặc Audius.", "Use a playlist or album link from YouTube, Spotify, SoundCloud or Audius.").to_string()
    })?;

    match provider {
        "youtube" => {
            let list_id = extract_youtube_playlist_id(url)
                .ok_or_else(|| tr("Không tìm thấy YouTube Playlist ID hợp lệ.", "This link has no valid YouTube playlist.").to_string())?;
            import_youtube_playlist(&list_id).await
        }
        "spotify" => import_spotify_playlist(url).await,
        "soundcloud" => {
            let items = soundcloud::resolve_soundcloud_url(url).await?;
            let tracks: Vec<TrackItem> = items
                .into_iter()
                .map(|r| {
                    let mut t = r.to_track_item();
                    t.id = format!("sc_{}", t.path_or_url);
                    t
                })
                .collect();
            Ok(ExternalPlaylistResult {
                provider: "soundcloud".to_string(),
                title: "SoundCloud Playlist".to_string(),
                tracks,
            })
        }
        "audius" => {
            let items = audius::resolve_audius_url(url).await?;
            let tracks: Vec<TrackItem> = items
                .into_iter()
                .map(|r| {
                    let mut t = r.to_track_item();
                    t.id = format!("aud_{}", t.path_or_url);
                    t
                })
                .collect();
            Ok(ExternalPlaylistResult {
                provider: "audius".to_string(),
                title: "Audius Playlist".to_string(),
                tracks,
            })
        }
        _ => unreachable!(),
    }
}

async fn import_youtube_playlist(list_id: &str) -> Result<ExternalPlaylistResult, String> {
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(12))
        .build()
        .map_err(|e| e.to_string())?;

    let payload = json!({
        "context": {
            "client": {
                "clientName": "WEB",
                "clientVersion": "2.20250101.00.00",
                "hl": "en",
                "gl": "US"
            }
        },
        "browseId": format!("VL{list_id}")
    });

    let resp = client
        .post("https://www.youtube.com/youtubei/v1/browse?prettyPrint=false")
        .json(&payload)
        .send()
        .await
        .map_err(|e| tr_format!("Không tải được YouTube Playlist: {e}", "Couldn't load the YouTube playlist: {e}"))?;

    if !resp.status().is_success() {
        return Err(tr_format!("YouTube trả về HTTP {}", "YouTube returned HTTP {}", resp.status()));
    }

    let val: Value = resp
        .json()
        .await
        .map_err(|e| tr_format!("Lỗi đọc JSON YouTube Playlist: {e}", "Couldn't read the YouTube playlist: {e}"))?;

    let title = val
        .pointer("/metadata/playlistMetadataRenderer/title")
        .or_else(|| val.pointer("/header/pageHeaderRenderer/pageTitle"))
        .and_then(|v| v.as_str())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "YouTube Playlist".to_string());

    let mut seen = HashSet::new();
    let mut tracks = Vec::new();
    collect_yt_videos(&val, &mut seen, &mut tracks);

    if tracks.is_empty() {
        return Err(tr("Không tìm thấy bài hát công khai nào trong YouTube Playlist.", "This YouTube playlist has no public songs.").to_string());
    }

    Ok(ExternalPlaylistResult {
        provider: "youtube".to_string(),
        title,
        tracks,
    })
}

fn collect_yt_videos(val: &Value, seen: &mut HashSet<String>, out: &mut Vec<TrackItem>) {
    if out.len() >= 100 {
        return;
    }
    match val {
        Value::Object(map) => {
            if let Some(pvr) = map.get("playlistVideoRenderer") {
                if let Some(vid) = pvr.get("videoId").and_then(|v| v.as_str()) {
                    if is_valid_yt_video_id(vid) && seen.insert(vid.to_string()) {
                        let title = pvr
                            .pointer("/title/runs/0/text")
                            .or_else(|| pvr.pointer("/title/simpleText"))
                            .and_then(|v| v.as_str())
                            .unwrap_or("YouTube Track")
                            .trim()
                            .to_string();
                        let artist = pvr
                            .pointer("/shortBylineText/runs/0/text")
                            .and_then(|v| v.as_str())
                            .unwrap_or("YouTube")
                            .trim()
                            .to_string();
                        let duration_secs = pvr
                            .get("lengthSeconds")
                            .and_then(|v| v.as_str())
                            .and_then(|s| s.parse::<u64>().ok())
                            .unwrap_or(0);
                        out.push(TrackItem {
                            id: format!("yt_{vid}"),
                            title,
                            artist,
                            album: "YouTube Playlist".to_string(),
                            duration_secs,
                            path_or_url: vid.to_string(),
                            cover_art: Some(format!("https://i.ytimg.com/vi/{vid}/hqdefault.jpg")),
                            source: TrackSource::YouTube,
                            file_size_bytes: None,
                        });
                        return;
                    }
                }
            }
            for v in map.values() {
                collect_yt_videos(v, seen, out);
            }
        }
        Value::Array(arr) => {
            for v in arr {
                collect_yt_videos(v, seen, out);
            }
        }
        _ => {}
    }
}

async fn import_spotify_playlist(raw_url: &str) -> Result<ExternalPlaylistResult, String> {
    let client = reqwest::Client::builder()
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")
        .redirect(reqwest::redirect::Policy::limited(5))
        .timeout(Duration::from_secs(12))
        .build()
        .map_err(|e| e.to_string())?;

    let (kind, id) = match extract_spotify_target(raw_url) {
        Some(target) => target,
        None => {
            let res = client
                .get(raw_url.trim())
                .send()
                .await
                .map_err(|e| tr_format!("Không giải được link rút gọn Spotify: {e}", "Couldn't open the short Spotify link: {e}"))?;
            extract_spotify_target(res.url().as_str())
                .ok_or_else(|| tr("Link Spotify không hợp lệ hoặc không phải Playlist/Album.", "This isn't a Spotify playlist or album link.").to_string())?
        }
    };

    let embed_url = format!("https://open.spotify.com/embed/{kind}/{id}");
    let resp = client
        .get(&embed_url)
        .send()
        .await
        .map_err(|e| tr_format!("Không tải được trang Spotify: {e}", "Couldn't load the Spotify page: {e}"))?;

    if !resp.status().is_success() {
        return Err(tr("Playlist/Album Spotify không công khai hoặc không truy cập được.", "This Spotify playlist or album isn't public or can't be reached.").to_string());
    }

    let html = resp.text().await.map_err(|e| e.to_string())?;
    let marker = html
        .find("__NEXT_DATA__")
        .ok_or_else(|| tr("Không tìm thấy dữ liệu nhúng trên trang Spotify.", "The Spotify page has no song data.").to_string())?;
    let after = &html[marker..];
    let gt = after
        .find('>')
        .ok_or_else(|| tr("Cấu trúc trang Spotify không hợp lệ.", "Couldn't read the Spotify page.").to_string())?;
    let json_part = &after[gt + 1..];
    let end = json_part
        .find("</script>")
        .ok_or_else(|| tr("Cấu trúc script Spotify bị cắt.", "The Spotify page is incomplete.").to_string())?;
    let val: Value =
        serde_json::from_str(json_part[..end].trim()).map_err(|e| e.to_string())?;

    let entity = val
        .pointer("/props/pageProps/state/data/entity")
        .ok_or_else(|| tr("Không đọc được danh sách bài hát Spotify (có thể bị riêng tư).", "Couldn't read the Spotify songs. The playlist may be private.").to_string())?;

    let playlist_title = entity
        .get("name")
        .or_else(|| entity.get("title"))
        .and_then(|v| v.as_str())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "Spotify Import".to_string());

    let track_list = entity
        .get("trackList")
        .and_then(|v| v.as_array())
        .ok_or_else(|| tr("Playlist Spotify trống.", "This Spotify playlist is empty.").to_string())?;

    let mut tracks = Vec::new();
    for item in track_list.iter().take(25) {
        let Some(title) = item.get("title").and_then(|v| v.as_str()) else {
            continue;
        };
        let artist = item
            .get("subtitle")
            .and_then(|v| v.as_str())
            .unwrap_or("Unknown Artist");
        let query = format!("{title} {artist}");
        if let Ok(hits) = youtube::search_youtube(&query).await {
            if let Some(first) = hits.into_iter().next() {
                let mut t = first.to_track_item();
                t.id = format!("yt_{}", t.path_or_url);
                tracks.push(t);
            }
        }
    }

    if tracks.is_empty() {
        return Err(tr("Không đối chiếu được bài hát từ link Spotify này.", "Couldn't match any songs from this Spotify link.").to_string());
    }

    Ok(ExternalPlaylistResult {
        provider: "spotify".to_string(),
        title: playlist_title,
        tracks,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_supported_playlist_providers() {
        assert_eq!(
            detect_external_playlist_provider("https://www.youtube.com/playlist?list=PL1234567890abcdef"),
            Some("youtube")
        );
        assert_eq!(
            detect_external_playlist_provider("https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M"),
            Some("spotify")
        );
        assert_eq!(
            detect_external_playlist_provider("https://soundcloud.com/kavinsky/sets/outrun"),
            Some("soundcloud")
        );
        assert_eq!(
            detect_external_playlist_provider("https://audius.co/artist/playlist/night"),
            Some("audius")
        );
        assert_eq!(detect_external_playlist_provider("https://example.com"), None);
    }

    #[test]
    fn extracts_youtube_and_spotify_ids() {
        assert_eq!(
            extract_youtube_playlist_id("https://music.youtube.com/playlist?list=OLAK5uy_k9XYZ123456"),
            Some("OLAK5uy_k9XYZ123456".to_string())
        );
        assert_eq!(
            extract_spotify_target("https://open.spotify.com/album/4aawyAB9vmqN3uQ7FjRGTy?si=abc"),
            Some(("album".to_string(), "4aawyAB9vmqN3uQ7FjRGTy".to_string()))
        );
    }
}
