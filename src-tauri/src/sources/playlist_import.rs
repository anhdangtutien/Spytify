use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ImportedPlaylistTrack {
    pub title: String,
    pub artist: String,
    pub duration_secs: u64,
    pub video_id: Option<String>,
    #[serde(default)]
    pub source_url: Option<String>,
    pub thumbnail: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ImportedPlaylistMetadata {
    pub provider: String, // "youtube" | "spotify" | "soundcloud"
    pub title: String,
    pub description: String,
    pub cover_art: Option<String>,
    pub tracks: Vec<ImportedPlaylistTrack>,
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

/// Extracts a YouTube/YouTube Music playlist ID from `?list=...` or `&list=...`.
pub fn extract_youtube_playlist_id(url: &str) -> Option<String> {
    let trimmed = url.trim();
    let lower = trimmed.to_lowercase();
    if !lower.contains("youtube.com/") && !lower.contains("youtu.be/") {
        return None;
    }

    for marker in ["?list=", "&list="] {
        if let Some(pos) = trimmed.find(marker) {
            let candidate = trimmed[pos + marker.len()..]
                .split(&['&', '#', '/', '?'][..])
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

/// Extracts `("playlist" | "album", spotify_id)` from open.spotify.com URLs (including intl-* and embed paths).
pub fn extract_spotify_target(url: &str) -> Option<(String, String)> {
    let trimmed = url.trim();
    let lower = trimmed.to_lowercase();
    if !lower.contains("open.spotify.com/") {
        return None;
    }

    let without_query = trimmed.split(&['?', '#'][..]).next().unwrap_or(trimmed);
    let segments: Vec<&str> = without_query
        .split('/')
        .filter(|s| !s.is_empty())
        .collect();

    for i in 0..segments.len() {
        let seg = segments[i].to_lowercase();
        if (seg == "playlist" || seg == "album") && i + 1 < segments.len() {
            let id = segments[i + 1].trim();
            if id.len() >= 10 && id.chars().all(|c| c.is_ascii_alphanumeric()) {
                return Some((seg, id.to_string()));
            }
        }
    }

    None
}

fn is_spotify_short_link(url: &str) -> bool {
    let lower = url.trim().to_lowercase();
    lower.contains("spotify.link/") || lower.contains("spoti.fi/")
}

/// Parses `"3:10"` or `"1:02:05"` into total seconds.
pub fn parse_duration_text(text: &str) -> u64 {
    let clean = text.trim();
    if clean.is_empty() {
        return 0;
    }
    let parts: Vec<&str> = clean.split(':').collect();
    match parts.len() {
        2 => {
            let mins = parts[0].trim().parse::<u64>().unwrap_or(0);
            let secs = parts[1].trim().parse::<u64>().unwrap_or(0);
            mins.saturating_mul(60).saturating_add(secs)
        }
        3 => {
            let hrs = parts[0].trim().parse::<u64>().unwrap_or(0);
            let mins = parts[1].trim().parse::<u64>().unwrap_or(0);
            let secs = parts[2].trim().parse::<u64>().unwrap_or(0);
            hrs.saturating_mul(3600)
                .saturating_add(mins.saturating_mul(60))
                .saturating_add(secs)
        }
        _ => 0,
    }
}

fn clean_artist_text(raw: &str) -> String {
    raw.replace('\u{00a0}', " ")
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

fn collect_youtube_playlist_items(
    value: &Value,
    seen_ids: &mut HashSet<String>,
    out_tracks: &mut Vec<ImportedPlaylistTrack>,
    continuation_tokens: &mut Vec<String>,
) {
    match value {
        Value::Object(map) => {
            // Continuation token specifically from the playlist track list pager
            if let Some(token) = map
                .get("continuationItemRenderer")
                .and_then(|c| c.pointer("/continuationEndpoint/continuationCommand/token"))
                .and_then(|t| t.as_str())
            {
                if !token.is_empty() && !continuation_tokens.iter().any(|x| x == token) {
                    continuation_tokens.push(token.to_string());
                }
            }
            if let Some(token) = map
                .get("nextContinuationData")
                .and_then(|c| c.get("continuation"))
                .and_then(|t| t.as_str())
            {
                if !token.is_empty() && !continuation_tokens.iter().any(|x| x == token) {
                    continuation_tokens.push(token.to_string());
                }
            }

            // Schema 1: Modern 2025/2026 lockupViewModel
            if let Some(lockup) = map.get("lockupViewModel").and_then(|v| v.as_object()) {
                if let Some(video_id) = lockup.get("contentId").and_then(|v| v.as_str()) {
                    if is_valid_yt_video_id(video_id) && seen_ids.insert(video_id.to_string()) {
                        let title = lockup
                            .get("metadata")
                            .and_then(|m| m.get("lockupMetadataViewModel"))
                            .and_then(|m| m.get("title"))
                            .and_then(|t| t.get("content"))
                            .and_then(|c| c.as_str())
                            .map(|s| s.trim().to_string())
                            .filter(|s| !s.is_empty())
                            .unwrap_or_else(|| format!("YouTube Track ({})", video_id));

                        let artist = lockup
                            .get("metadata")
                            .and_then(|m| m.get("lockupMetadataViewModel"))
                            .and_then(|m| m.get("metadata"))
                            .and_then(|m| m.get("contentMetadataViewModel"))
                            .and_then(|m| m.get("metadataRows"))
                            .and_then(|rows| rows.as_array())
                            .and_then(|rows| rows.first())
                            .and_then(|row| row.get("metadataParts"))
                            .and_then(|parts| parts.as_array())
                            .and_then(|parts| parts.first())
                            .and_then(|part| part.get("text"))
                            .and_then(|t| t.get("content"))
                            .and_then(|c| c.as_str())
                            .map(clean_artist_text)
                            .filter(|s| !s.is_empty())
                            .unwrap_or_else(|| "YouTube".to_string());

                        let mut duration_secs = 0u64;
                        if let Some(overlays) = lockup
                            .get("contentImage")
                            .and_then(|ci| ci.get("thumbnailViewModel"))
                            .and_then(|tvm| tvm.get("overlays"))
                            .and_then(|ov| ov.as_array())
                        {
                            'outer: for ov in overlays {
                                if let Some(badges) = ov
                                    .get("thumbnailBottomOverlayViewModel")
                                    .and_then(|b| b.get("badges"))
                                    .and_then(|b| b.as_array())
                                {
                                    for badge in badges {
                                        if let Some(txt) = badge
                                            .get("thumbnailBadgeViewModel")
                                            .and_then(|tb| tb.get("text"))
                                            .and_then(|t| t.as_str())
                                        {
                                            let parsed = parse_duration_text(txt);
                                            if parsed > 0 {
                                                duration_secs = parsed;
                                                break 'outer;
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        out_tracks.push(ImportedPlaylistTrack {
                            title,
                            artist,
                            duration_secs,
                            video_id: Some(video_id.to_string()),
                            source_url: None,
                            thumbnail: Some(format!("https://i.ytimg.com/vi/{}/hqdefault.jpg", video_id)),
                        });
                        return;
                    }
                }
            }

            // Schema 2: Legacy playlistVideoRenderer / musicResponsiveListItemRenderer
            if let Some(pvr) = map.get("playlistVideoRenderer").and_then(|v| v.as_object()) {
                if let Some(video_id) = pvr.get("videoId").and_then(|v| v.as_str()) {
                    if is_valid_yt_video_id(video_id) && seen_ids.insert(video_id.to_string()) {
                        let title = pvr
                            .get("title")
                            .and_then(|t| {
                                t.get("runs")
                                    .and_then(|r| r.as_array())
                                    .and_then(|r| r.first())
                                    .and_then(|r| r.get("text"))
                                    .and_then(|s| s.as_str())
                                    .or_else(|| t.get("simpleText").and_then(|s| s.as_str()))
                            })
                            .map(|s| s.trim().to_string())
                            .filter(|s| !s.is_empty())
                            .unwrap_or_else(|| format!("YouTube Track ({})", video_id));

                        let artist = pvr
                            .get("shortBylineText")
                            .and_then(|b| b.get("runs"))
                            .and_then(|r| r.as_array())
                            .and_then(|r| r.first())
                            .and_then(|r| r.get("text"))
                            .and_then(|s| s.as_str())
                            .map(clean_artist_text)
                            .filter(|s| !s.is_empty())
                            .unwrap_or_else(|| "YouTube".to_string());

                        let duration_secs = pvr
                            .get("lengthSeconds")
                            .and_then(|l| l.as_str())
                            .and_then(|s| s.parse::<u64>().ok())
                            .unwrap_or(0);

                        out_tracks.push(ImportedPlaylistTrack {
                            title,
                            artist,
                            duration_secs,
                            video_id: Some(video_id.to_string()),
                            source_url: None,
                            thumbnail: Some(format!("https://i.ytimg.com/vi/{}/hqdefault.jpg", video_id)),
                        });
                        return;
                    }
                }
            }

            for child in map.values() {
                collect_youtube_playlist_items(child, seen_ids, out_tracks, continuation_tokens);
            }
        }
        Value::Array(arr) => {
            for child in arr {
                collect_youtube_playlist_items(child, seen_ids, out_tracks, continuation_tokens);
            }
        }
        _ => {}
    }
}

async fn fetch_youtube_playlist(
    client: &reqwest::Client,
    list_id: &str,
) -> Result<ImportedPlaylistMetadata, String> {
    let browse_url = "https://www.youtube.com/youtubei/v1/browse?prettyPrint=false";
    let context = json!({
        "client": {
            "clientName": "WEB",
            "clientVersion": "2.20250101.00.00",
            "hl": "en",
            "gl": "US"
        }
    });

    let first_payload = json!({
        "context": context,
        "browseId": format!("VL{}", list_id),
    });

    let resp = tokio::time::timeout(
        std::time::Duration::from_secs(12),
        client
            .post(browse_url)
            .header("Content-Type", "application/json")
            .header(
                "User-Agent",
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
            )
            .json(&first_payload)
            .send(),
    )
    .await
    .map_err(|_| "Hết thời gian kết nối tới YouTube Playlist.".to_string())?
    .map_err(|e| format!("Không tải được YouTube Playlist: {}", e))?;

    if !resp.status().is_success() {
        return Err(format!("YouTube trả về mã lỗi {}.", resp.status()));
    }

    let json_val: Value = resp
        .json()
        .await
        .map_err(|e| format!("Lỗi đọc dữ liệu YouTube Playlist: {}", e))?;

    let meta_renderer = json_val
        .get("metadata")
        .and_then(|m| m.get("playlistMetadataRenderer"));

    let mut title = meta_renderer
        .and_then(|r| r.get("title"))
        .and_then(|v| v.as_str())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .or_else(|| {
            json_val
                .get("header")
                .and_then(|h| h.get("pageHeaderRenderer"))
                .and_then(|p| p.get("pageTitle"))
                .and_then(|v| v.as_str())
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty())
        })
        .unwrap_or_else(|| "YouTube Playlist".to_string());

    // Trim trailing boilerplate like " | Playlist"
    if title.is_empty() {
        title = "YouTube Playlist".to_string();
    }

    let description = meta_renderer
        .and_then(|r| r.get("description"))
        .and_then(|v| v.as_str())
        .map(|s| s.trim().to_string())
        .unwrap_or_default();

    let mut cover_art = json_val
        .get("microformat")
        .and_then(|m| m.get("microformatDataRenderer"))
        .and_then(|r| r.get("thumbnail"))
        .and_then(|t| t.get("thumbnails"))
        .and_then(|a| a.as_array())
        .and_then(|a| a.last())
        .and_then(|t| t.get("url"))
        .and_then(|u| u.as_str())
        .map(|s| s.to_string());

    let mut seen_ids = HashSet::new();
    let mut tracks = Vec::new();
    let mut continuation_tokens = Vec::new();

    collect_youtube_playlist_items(
        &json_val,
        &mut seen_ids,
        &mut tracks,
        &mut continuation_tokens,
    );

    // Load up to 10 continuation pages (up to ~1,000 tracks)
    let mut page_idx = 0usize;
    while page_idx < 10 && page_idx < continuation_tokens.len() && tracks.len() < 1000 {
        let token = continuation_tokens[page_idx].clone();
        page_idx += 1;
        let prev_len = tracks.len();

        let cont_payload = json!({
            "context": context,
            "continuation": token,
        });

        if let Ok(Ok(cont_resp)) = tokio::time::timeout(
            std::time::Duration::from_secs(10),
            client
                .post(browse_url)
                .header("Content-Type", "application/json")
                .header(
                    "User-Agent",
                    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
                )
                .json(&cont_payload)
                .send(),
        )
        .await
        {
            if cont_resp.status().is_success() {
                if let Ok(cont_val) = cont_resp.json::<Value>().await {
                    collect_youtube_playlist_items(
                        &cont_val,
                        &mut seen_ids,
                        &mut tracks,
                        &mut continuation_tokens,
                    );
                }
            }
        }

        if tracks.len() == prev_len {
            break;
        }
    }

    if tracks.len() > 1000 {
        tracks.truncate(1000);
    }

    if cover_art.is_none() {
        cover_art = tracks.first().and_then(|t| t.thumbnail.clone());
    }

    if tracks.is_empty() {
        return Err(
            "Không tìm thấy bài hát nào trong YouTube Playlist này (playlist có thể đang ở chế độ Riêng tư hoặc bị trống)."
                .to_string(),
        );
    }

    Ok(ImportedPlaylistMetadata {
        provider: "youtube".to_string(),
        title,
        description,
        cover_art,
        tracks,
    })
}

fn extract_next_data_json(html: &str) -> Option<&str> {
    let marker_idx = html.find("__NEXT_DATA__")?;
    let after_marker = &html[marker_idx..];
    let gt_offset = after_marker.find('>')?;
    let json_start = &after_marker[gt_offset + 1..];
    let end_offset = json_start.find("</script>")?;
    Some(json_start[..end_offset].trim())
}

fn pick_largest_spotify_image(entity: &Value) -> Option<String> {
    let arr = entity
        .get("visualIdentity")
        .and_then(|v| v.get("image"))
        .and_then(|a| a.as_array())
        .or_else(|| {
            entity
                .get("coverArt")
                .and_then(|c| c.get("sources"))
                .and_then(|a| a.as_array())
        })?;

    arr.iter()
        .max_by_key(|img| img.get("maxWidth").and_then(|w| w.as_u64()).unwrap_or(0))
        .or_else(|| arr.first())
        .and_then(|img| img.get("url"))
        .and_then(|u| u.as_str())
        .map(|s| s.to_string())
}

async fn fetch_spotify_embed(
    client: &reqwest::Client,
    kind: &str,
    id: &str,
) -> Result<ImportedPlaylistMetadata, String> {
    let embed_url = format!("https://open.spotify.com/embed/{}/{}", kind, id);

    let resp = tokio::time::timeout(
        std::time::Duration::from_secs(12),
        client
            .get(&embed_url)
            .header(
                "User-Agent",
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
            )
            .header("Accept-Language", "en-US,en;q=0.9")
            .send(),
    )
    .await
    .map_err(|_| "Hết thời gian kết nối tới Spotify.".to_string())?
    .map_err(|e| format!("Không tải được trang Spotify: {}", e))?;

    if !resp.status().is_success() {
        return Err(
            "Không đọc được danh sách từ link Spotify này. Hãy đảm bảo Playlist/Album đang ở chế độ Công khai (Public)."
                .to_string(),
        );
    }

    let html = resp
        .text()
        .await
        .map_err(|e| format!("Lỗi đọc nội dung Spotify: {}", e))?;

    let raw_json = extract_next_data_json(&html).ok_or_else(|| {
        "Không đọc được danh sách từ link Spotify này. Hãy đảm bảo Playlist/Album đang ở chế độ Công khai (Public)."
            .to_string()
    })?;

    let parsed: Value = serde_json::from_str(raw_json)
        .map_err(|e| format!("Lỗi phân tích dữ liệu Spotify: {}", e))?;

    let entity = parsed
        .get("props")
        .and_then(|p| p.get("pageProps"))
        .and_then(|p| p.get("state"))
        .and_then(|s| s.get("data"))
        .and_then(|d| d.get("entity"))
        .ok_or_else(|| {
            "Không đọc được danh sách từ link Spotify này. Hãy đảm bảo Playlist/Album đang ở chế độ Công khai (Public)."
                .to_string()
        })?;

    let title = entity
        .get("name")
        .or_else(|| entity.get("title"))
        .and_then(|v| v.as_str())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| {
            if kind == "album" {
                "Spotify Album".to_string()
            } else {
                "Spotify Playlist".to_string()
            }
        });

    let subtitle_desc = entity
        .get("subtitle")
        .and_then(|v| v.as_str())
        .map(clean_artist_text)
        .filter(|s| !s.is_empty())
        .unwrap_or_default();

    let cover_art = pick_largest_spotify_image(entity);

    let track_list = entity
        .get("trackList")
        .and_then(|t| t.as_array())
        .ok_or_else(|| {
            "Playlist/Album Spotify này không có bài hát nào hoặc đang ở chế độ Riêng tư."
                .to_string()
        })?;

    let mut tracks = Vec::new();
    for item in track_list {
        let track_title = item
            .get("title")
            .and_then(|v| v.as_str())
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty());

        if let Some(t_title) = track_title {
            let artist = item
                .get("subtitle")
                .and_then(|v| v.as_str())
                .map(clean_artist_text)
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| subtitle_desc.clone());

            let duration_secs = item
                .get("duration")
                .and_then(|d| d.as_u64())
                .map(|ms| ms / 1000)
                .unwrap_or(0);

            tracks.push(ImportedPlaylistTrack {
                title: t_title,
                artist: if artist.is_empty() {
                    "Unknown Artist".to_string()
                } else {
                    artist
                },
                duration_secs,
                video_id: None,
                source_url: None,
                thumbnail: cover_art.clone(),
            });
        }
    }

    if tracks.is_empty() {
        return Err(
            "Không đọc được bài hát nào từ link Spotify này. Hãy đảm bảo Playlist/Album đang ở chế độ Công khai (Public)."
                .to_string(),
        );
    }

    Ok(ImportedPlaylistMetadata {
        provider: "spotify".to_string(),
        title,
        description: if subtitle_desc.is_empty() {
            format!("Imported from Spotify ({})", kind)
        } else {
            subtitle_desc
        },
        cover_art,
        tracks,
    })
}

const SOUNDCLOUD_UTILITY_SEGMENTS: &[&str] = &[
    "search",
    "discover",
    "stream",
    "upload",
    "charts",
    "stations",
    "you",
    "settings",
    "terms-of-use",
    "pages",
];

pub fn is_soundcloud_import_url(url: &str) -> bool {
    let trimmed = url.trim();
    if trimmed.is_empty() {
        return false;
    }
    let lower = trimmed.to_lowercase();
    if lower.contains("on.soundcloud.com/") || lower.contains("soundcloud.app.goo.gl/") {
        return true;
    }
    if lower.contains("soundcloud.com/") {
        if let Some(after) = trimmed.split("soundcloud.com/").nth(1).or_else(|| {
            let pos = lower.find("soundcloud.com/")?;
            Some(&trimmed[pos + "soundcloud.com/".len()..])
        }) {
            let path = after.split(&['?', '#'][..]).next().unwrap_or("");
            let segments: Vec<&str> = path.split('/').filter(|s| !s.is_empty()).collect();
            if let Some(first) = segments.first() {
                let first_lower = first.to_lowercase();
                return !SOUNDCLOUD_UTILITY_SEGMENTS.iter().any(|&u| u == first_lower);
            }
        }
    }
    false
}

pub fn sanitize_soundcloud_url(raw_url: &str) -> String {
    let mut url = raw_url.trim().to_string();
    if !url.starts_with("http://") && !url.starts_with("https://") {
        url = format!("https://{}", url);
    }
    if let Some(pos) = url.to_lowercase().find("m.soundcloud.com/") {
        let end = pos + "m.soundcloud.com/".len();
        url.replace_range(pos..end, "soundcloud.com/");
    }

    let without_hash = url.split('#').next().unwrap_or(&url);
    let mut parts = without_hash.splitn(2, '?');
    let base = parts.next().unwrap_or(without_hash).trim_end_matches('/');
    let query = parts.next().unwrap_or("");

    let secret_token = query
        .split('&')
        .find(|kv| kv.starts_with("secret_token="))
        .map(|s| s.to_string());

    if let Some(token_param) = secret_token {
        format!("{}?{}", base, token_param)
    } else {
        base.to_string()
    }
}

fn normalize_sc_artwork(url: &str) -> String {
    url.replace("-large.", "-t500x500.")
        .replace("-t67x67.", "-t500x500.")
        .replace("-large", "-t500x500")
        .replace("-t67x67", "-t500x500")
}

fn parse_sc_imported_track(
    track: &Value,
    fallback_cover: Option<&str>,
) -> Option<ImportedPlaylistTrack> {
    let title = track
        .get("title")
        .and_then(|v| v.as_str())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())?;
    let permalink_url = track
        .get("permalink_url")
        .and_then(|v| v.as_str())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())?;

    let artist = track
        .pointer("/user/username")
        .and_then(|v| v.as_str())
        .map(clean_artist_text)
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "SoundCloud Artist".to_string());

    let duration_secs = track
        .get("duration")
        .and_then(|v| v.as_u64())
        .map(|ms| ms / 1000)
        .unwrap_or(0);

    let thumbnail = track
        .get("artwork_url")
        .and_then(|v| v.as_str())
        .filter(|s| !s.is_empty())
        .map(normalize_sc_artwork)
        .or_else(|| {
            track
                .pointer("/user/avatar_url")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(normalize_sc_artwork)
        })
        .or_else(|| fallback_cover.map(|s| s.to_string()));

    Some(ImportedPlaylistTrack {
        title,
        artist,
        duration_secs,
        video_id: None,
        source_url: Some(permalink_url),
        thumbnail,
    })
}

async fn hydrate_soundcloud_tracks(
    client: &reqwest::Client,
    raw_tracks: &[Value],
    client_id: &str,
    fallback_cover: Option<&str>,
) -> Vec<ImportedPlaylistTrack> {
    enum TrackSlot {
        Full(ImportedPlaylistTrack),
        Stub(u64),
    }

    let capped = &raw_tracks[..raw_tracks.len().min(500)];
    let mut slots: Vec<TrackSlot> = Vec::with_capacity(capped.len());
    let mut stub_ids: Vec<u64> = Vec::new();

    for item in capped {
        if let Some(full) = parse_sc_imported_track(item, fallback_cover) {
            slots.push(TrackSlot::Full(full));
        } else if let Some(id) = item.get("id").and_then(|v| v.as_u64()) {
            slots.push(TrackSlot::Stub(id));
            stub_ids.push(id);
        }
    }

    let mut hydrated_map: HashMap<u64, ImportedPlaylistTrack> = HashMap::new();
    for chunk in stub_ids.chunks(50) {
        let csv = chunk
            .iter()
            .map(|id| id.to_string())
            .collect::<Vec<_>>()
            .join(",");
        let tracks_url = format!(
            "https://api-v2.soundcloud.com/tracks?ids={}&client_id={}",
            csv, client_id
        );
        if let Ok(Ok(res)) = tokio::time::timeout(
            std::time::Duration::from_secs(10),
            client
                .get(&tracks_url)
                .header("Accept", "application/json")
                .header("Origin", "https://soundcloud.com")
                .header("Referer", "https://soundcloud.com/")
                .send(),
        )
        .await
        {
            if res.status().is_success() {
                if let Ok(items) = res.json::<Vec<Value>>().await {
                    for val in items {
                        if let Some(id) = val.get("id").and_then(|v| v.as_u64()) {
                            if let Some(parsed) = parse_sc_imported_track(&val, fallback_cover) {
                                hydrated_map.insert(id, parsed);
                            }
                        }
                    }
                }
            }
        }
    }

    let mut out = Vec::with_capacity(slots.len());
    for slot in slots {
        match slot {
            TrackSlot::Full(track) => out.push(track),
            TrackSlot::Stub(id) => {
                if let Some(track) = hydrated_map.remove(&id) {
                    out.push(track);
                }
            }
        }
    }
    out
}

async fn fetch_soundcloud_collection_paginated(
    client: &reqwest::Client,
    first_url: &str,
    client_id: &str,
    max_tracks: usize,
    fallback_cover: Option<&str>,
) -> Vec<ImportedPlaylistTrack> {
    let mut tracks = Vec::new();
    let mut seen_urls = HashSet::new();
    let mut next_url = Some(first_url.to_string());
    let mut page = 0usize;

    while page < 5 && tracks.len() < max_tracks {
        let Some(current_url) = next_url.take() else {
            break;
        };
        page += 1;

        let request_url = if current_url.contains("client_id=") {
            current_url
        } else if current_url.contains('?') {
            format!("{}&client_id={}", current_url, client_id)
        } else {
            format!("{}?client_id={}", current_url, client_id)
        };

        let Ok(Ok(res)) = tokio::time::timeout(
            std::time::Duration::from_secs(10),
            client
                .get(&request_url)
                .header("Accept", "application/json")
                .header("Origin", "https://soundcloud.com")
                .header("Referer", "https://soundcloud.com/")
                .send(),
        )
        .await
        else {
            break;
        };

        if !res.status().is_success() {
            break;
        }

        let Ok(val) = res.json::<Value>().await else {
            break;
        };

        if let Some(collection) = val.get("collection").and_then(|v| v.as_array()) {
            for item in collection {
                if tracks.len() >= max_tracks {
                    break;
                }
                let candidate = item.get("track").unwrap_or(item);
                if let Some(parsed) = parse_sc_imported_track(candidate, fallback_cover) {
                    if let Some(ref src) = parsed.source_url {
                        if seen_urls.insert(src.clone()) {
                            tracks.push(parsed);
                        }
                    }
                }
            }
        }

        next_url = val
            .get("next_href")
            .and_then(|v| v.as_str())
            .filter(|s| !s.is_empty())
            .map(|s| s.to_string());
    }

    tracks
}

async fn fetch_soundcloud_playlist(
    client: &reqwest::Client,
    raw_url: &str,
) -> Result<ImportedPlaylistMetadata, String> {
    let mut clean_url = raw_url.trim().to_string();
    if !clean_url.starts_with("http://") && !clean_url.starts_with("https://") {
        clean_url = format!("https://{}", clean_url);
    }

    let lower_initial = clean_url.to_lowercase();
    if lower_initial.contains("on.soundcloud.com/") || lower_initial.contains("soundcloud.app.goo.gl/") {
        if let Ok(Ok(res)) = tokio::time::timeout(
            std::time::Duration::from_secs(10),
            client
                .get(&clean_url)
                .header(
                    "User-Agent",
                    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
                )
                .send(),
        )
        .await
        {
            let final_url = res.url().as_str().to_string();
            if final_url.to_lowercase().contains("soundcloud.com/") {
                clean_url = final_url;
            }
        }
    }

    clean_url = sanitize_soundcloud_url(&clean_url);

    let (base_no_query, _) = clean_url.split_once('?').unwrap_or((&clean_url, ""));
    let wants_likes = base_no_query.ends_with("/likes");
    let resolve_target = if wants_likes {
        base_no_query.trim_end_matches("/likes").to_string()
    } else {
        clean_url.clone()
    };

    let encoded_url = super::soundcloud::urlencoding_simple(&resolve_target);
    let candidate_ids = super::soundcloud::get_candidate_client_ids(client).await;

    for cid in &candidate_ids {
        let resolve_api = format!(
            "https://api-v2.soundcloud.com/resolve?url={}&client_id={}",
            encoded_url, cid
        );
        let Ok(Ok(res)) = tokio::time::timeout(
            std::time::Duration::from_secs(10),
            client
                .get(&resolve_api)
                .header("Accept", "application/json")
                .header("Origin", "https://soundcloud.com")
                .header("Referer", "https://soundcloud.com/")
                .send(),
        )
        .await
        else {
            continue;
        };

        if !res.status().is_success() {
            continue;
        }

        let Ok(val) = res.json::<Value>().await else {
            continue;
        };

        let kind = val.get("kind").and_then(|v| v.as_str()).unwrap_or("");
        if kind == "playlist" || kind == "system-playlist" {
            let title = val
                .get("title")
                .and_then(|v| v.as_str())
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| "SoundCloud Playlist".to_string());

            let description = val
                .get("description")
                .and_then(|v| v.as_str())
                .map(|s| s.trim().to_string())
                .unwrap_or_default();

            let cover_art = val
                .get("artwork_url")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(normalize_sc_artwork)
                .or_else(|| {
                    val.pointer("/user/avatar_url")
                        .and_then(|v| v.as_str())
                        .filter(|s| !s.is_empty())
                        .map(normalize_sc_artwork)
                });

            let raw_tracks = val
                .get("tracks")
                .and_then(|v| v.as_array())
                .cloned()
                .unwrap_or_default();

            let tracks = hydrate_soundcloud_tracks(
                client,
                &raw_tracks,
                cid,
                cover_art.as_deref(),
            )
            .await;

            if !tracks.is_empty() {
                let final_cover = cover_art.or_else(|| tracks.first().and_then(|t| t.thumbnail.clone()));
                return Ok(ImportedPlaylistMetadata {
                    provider: "soundcloud".to_string(),
                    title,
                    description,
                    cover_art: final_cover,
                    tracks,
                });
            }
        } else if kind == "track" {
            if let Some(track) = parse_sc_imported_track(&val, None) {
                let title = track.title.clone();
                let cover_art = track.thumbnail.clone();
                let description = format!("Imported from SoundCloud • {}", track.artist);
                return Ok(ImportedPlaylistMetadata {
                    provider: "soundcloud".to_string(),
                    title,
                    description,
                    cover_art,
                    tracks: vec![track],
                });
            }
        } else if kind == "user" {
            if let Some(user_id) = val.get("id").and_then(|v| v.as_u64()) {
                let username = val
                    .get("username")
                    .and_then(|v| v.as_str())
                    .map(clean_artist_text)
                    .filter(|s| !s.is_empty())
                    .unwrap_or_else(|| "SoundCloud".to_string());
                let avatar_url = val
                    .get("avatar_url")
                    .and_then(|v| v.as_str())
                    .filter(|s| !s.is_empty())
                    .map(normalize_sc_artwork);

                let first_url = if wants_likes {
                    format!(
                        "https://api-v2.soundcloud.com/users/{}/track_likes?client_id={}&limit=100&linked_partitioning=1",
                        user_id, cid
                    )
                } else {
                    format!(
                        "https://api-v2.soundcloud.com/users/{}/tracks?client_id={}&limit=100&linked_partitioning=1",
                        user_id, cid
                    )
                };

                let tracks = fetch_soundcloud_collection_paginated(
                    client,
                    &first_url,
                    cid,
                    500,
                    avatar_url.as_deref(),
                )
                .await;

                if !tracks.is_empty() {
                    let album_title = if wants_likes {
                        format!("{} — SoundCloud Likes", username)
                    } else {
                        format!("{} — SoundCloud", username)
                    };
                    let cover_art = avatar_url.or_else(|| tracks.first().and_then(|t| t.thumbnail.clone()));
                    return Ok(ImportedPlaylistMetadata {
                        provider: "soundcloud".to_string(),
                        title: album_title,
                        description: format!("Imported from SoundCloud ({} tracks)", tracks.len()),
                        cover_art,
                        tracks,
                    });
                }
            }
        }
    }

    // HTML Hydration fallback when API v2 /resolve fails across client IDs
    if let Ok(Ok(res)) = tokio::time::timeout(
        std::time::Duration::from_secs(10),
        client
            .get(&clean_url)
            .header(
                "User-Agent",
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
            )
            .send(),
    )
    .await
    {
        if res.status().is_success() {
            if let Ok(html) = res.text().await {
                let marker = "window.__sc_hydration = ";
                if let Some(start) = html.find(marker) {
                    let after_marker = &html[start + marker.len()..];
                    if after_marker.starts_with('[') {
                        let json_slice = if let Some(end_script) = after_marker.find("</script>") {
                            let s = after_marker[..end_script].trim();
                            s.strip_suffix(';').unwrap_or(s)
                        } else {
                            after_marker
                        };

                        if let Ok(Value::Array(items)) = serde_json::from_str::<Value>(json_slice) {
                            for entry in items {
                                let hydratable = entry
                                    .get("hydratable")
                                    .and_then(|v| v.as_str())
                                    .unwrap_or("");
                                if hydratable == "playlist" {
                                    if let Some(data) = entry.get("data") {
                                        let title = data
                                            .get("title")
                                            .and_then(|v| v.as_str())
                                            .map(|s| s.trim().to_string())
                                            .filter(|s| !s.is_empty())
                                            .unwrap_or_else(|| "SoundCloud Playlist".to_string());
                                        let cover_art = data
                                            .get("artwork_url")
                                            .and_then(|v| v.as_str())
                                            .filter(|s| !s.is_empty())
                                            .map(normalize_sc_artwork);
                                        let parsed_tracks: Vec<ImportedPlaylistTrack> = data
                                            .get("tracks")
                                            .and_then(|t| t.as_array())
                                            .map(|arr| {
                                                arr.iter()
                                                    .filter_map(|it| {
                                                        parse_sc_imported_track(it, cover_art.as_deref())
                                                    })
                                                    .collect()
                                            })
                                            .unwrap_or_default();
                                        if !parsed_tracks.is_empty() {
                                            return Ok(ImportedPlaylistMetadata {
                                                provider: "soundcloud".to_string(),
                                                title,
                                                description: String::new(),
                                                cover_art: cover_art.or_else(|| {
                                                    parsed_tracks.first().and_then(|t| t.thumbnail.clone())
                                                }),
                                                tracks: parsed_tracks,
                                            });
                                        }
                                    }
                                } else if hydratable == "sound" {
                                    if let Some(data) = entry.get("data") {
                                        if let Some(track) = parse_sc_imported_track(data, None) {
                                            return Ok(ImportedPlaylistMetadata {
                                                provider: "soundcloud".to_string(),
                                                title: track.title.clone(),
                                                description: format!("Imported from SoundCloud • {}", track.artist),
                                                cover_art: track.thumbnail.clone(),
                                                tracks: vec![track],
                                            });
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Err(
        "Không đọc được danh sách bài hát từ link SoundCloud này (playlist có thể ở chế độ Riêng tư hoặc link chưa hợp lệ)."
            .to_string(),
    )
}

pub async fn import_external_playlist(url: &str) -> Result<ImportedPlaylistMetadata, String> {
    let trimmed = url.trim();
    if trimmed.is_empty() {
        return Err(
            "Vui lòng dán đường link YouTube Playlist, Spotify Playlist/Album hoặc SoundCloud."
                .to_string(),
        );
    }

    let client = reqwest::Client::builder()
        .redirect(reqwest::redirect::Policy::limited(6))
        .build()
        .map_err(|e| format!("Lỗi khởi tạo HTTP client: {}", e))?;

    if let Some(yt_list_id) = extract_youtube_playlist_id(trimmed) {
        return fetch_youtube_playlist(&client, &yt_list_id).await;
    }

    if let Some((kind, id)) = extract_spotify_target(trimmed) {
        return fetch_spotify_embed(&client, &kind, &id).await;
    }

    if is_spotify_short_link(trimmed) {
        let resp = tokio::time::timeout(
            std::time::Duration::from_secs(10),
            client
                .get(trimmed)
                .header(
                    "User-Agent",
                    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
                )
                .send(),
        )
        .await
        .map_err(|_| "Hết thời gian mở link rút gọn Spotify.".to_string())?
        .map_err(|e| format!("Không mở được link rút gọn Spotify: {}", e))?;

        let final_url = resp.url().to_string();
        if let Some((kind, id)) = extract_spotify_target(&final_url) {
            return fetch_spotify_embed(&client, &kind, &id).await;
        }
    }

    if is_soundcloud_import_url(trimmed) {
        return fetch_soundcloud_playlist(&client, trimmed).await;
    }

    Err(
        "Link chưa hợp lệ. Hãy dán link YouTube Playlist (?list=...), Spotify Playlist/Album công khai hoặc SoundCloud Playlist/Likes."
            .to_string(),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_youtube_playlist_urls() {
        assert_eq!(
            extract_youtube_playlist_id(
                "https://www.youtube.com/playlist?list=PLRBp0Fe2GpgnIh0AiYKh7o7HnYAej-5ph"
            ),
            Some("PLRBp0Fe2GpgnIh0AiYKh7o7HnYAej-5ph".to_string())
        );
        assert_eq!(
            extract_youtube_playlist_id(
                "https://music.youtube.com/playlist?list=OLAK5uy_nTestPlaylist12345&si=abc"
            ),
            Some("OLAK5uy_nTestPlaylist12345".to_string())
        );
        assert_eq!(
            extract_youtube_playlist_id(
                "https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=RDdQw4w9WgXcQ#t=10"
            ),
            Some("RDdQw4w9WgXcQ".to_string())
        );
        assert_eq!(
            extract_youtube_playlist_id("https://www.youtube.com/watch?v=dQw4w9WgXcQ"),
            None
        );
    }

    #[test]
    fn parses_spotify_urls() {
        assert_eq!(
            extract_spotify_target(
                "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=12345"
            ),
            Some(("playlist".to_string(), "37i9dQZF1DXcBWIGoYBM5M".to_string()))
        );
        assert_eq!(
            extract_spotify_target(
                "https://open.spotify.com/intl-vi/album/65edimIChzNNK8VGn56pIK"
            ),
            Some(("album".to_string(), "65edimIChzNNK8VGn56pIK".to_string()))
        );
        assert_eq!(
            extract_spotify_target("https://open.spotify.com/embed/playlist/37i9dQZF1DXcBWIGoYBM5M"),
            Some(("playlist".to_string(), "37i9dQZF1DXcBWIGoYBM5M".to_string()))
        );
        assert_eq!(
            extract_spotify_target("https://open.spotify.com/track/6gExa9cxGhE0TFvhcZrVfe"),
            None
        );
    }

    #[test]
    fn parses_duration_strings() {
        assert_eq!(parse_duration_text("3:10"), 190);
        assert_eq!(parse_duration_text("1:02:05"), 3725);
        assert_eq!(parse_duration_text("invalid"), 0);
    }

    #[test]
    fn parses_soundcloud_urls_and_sanitizes() {
        assert!(is_soundcloud_import_url(
            "https://soundcloud.com/mrsuicidesheep/sets/chilled-vibes"
        ));
        assert!(is_soundcloud_import_url(
            "https://on.soundcloud.com/xYz123"
        ));
        assert!(is_soundcloud_import_url(
            "https://m.soundcloud.com/joji-official/likes"
        ));
        assert!(!is_soundcloud_import_url("https://soundcloud.com/"));
        assert!(!is_soundcloud_import_url(
            "https://soundcloud.com/search?q=lofi"
        ));

        assert_eq!(
            sanitize_soundcloud_url(
                "https://m.soundcloud.com/artist-name/sets/my-set?si=abc123&utm_source=web#t=10"
            ),
            "https://soundcloud.com/artist-name/sets/my-set"
        );
        assert_eq!(
            sanitize_soundcloud_url(
                "https://soundcloud.com/artist/sets/private-set/s-AbC12?secret_token=s-AbC12&si=track"
            ),
            "https://soundcloud.com/artist/sets/private-set/s-AbC12?secret_token=s-AbC12"
        );
    }

    #[test]
    fn ignores_non_list_youtube_continuation_tokens() {
        let sample = json!({
            "topbar": {
                "continuationCommand": { "token": "UNRELATED_TOPBAR_TOKEN" }
            },
            "contents": [
                {
                    "continuationItemRenderer": {
                        "continuationEndpoint": {
                            "continuationCommand": { "token": "PLAYLIST_PAGE_2_TOKEN" }
                        }
                    }
                }
            ]
        });
        let mut seen = HashSet::new();
        let mut tracks = Vec::new();
        let mut tokens = Vec::new();
        collect_youtube_playlist_items(&sample, &mut seen, &mut tracks, &mut tokens);
        assert_eq!(tokens, vec!["PLAYLIST_PAGE_2_TOKEN".to_string()]);
    }
}
