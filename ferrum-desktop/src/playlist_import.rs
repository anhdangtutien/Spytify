use crate::models::{SearchResult, TrackSource};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::HashSet;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ImportedPlaylistTrack {
    pub title: String,
    pub artist: String,
    pub duration_secs: u64,
    pub video_id: Option<String>,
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

pub fn extract_youtube_playlist_id(url: &str) -> Option<String> {
    let trimmed = url.trim();
    let lower = trimmed.to_lowercase();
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
    let lower = trimmed.to_lowercase();
    if !lower.contains("open.spotify.com/") {
        return None;
    }

    let without_query = trimmed.split(['?', '#']).next().unwrap_or(trimmed);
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

pub fn is_soundcloud_link(url: &str) -> bool {
    let lower = url.trim().to_lowercase();
    lower.contains("soundcloud.com/")
        || lower.contains("on.soundcloud.com/")
        || lower.contains("m.soundcloud.com/")
}

pub fn detect_external_playlist_provider(url: &str) -> Option<&'static str> {
    let trimmed = url.trim();
    if trimmed.is_empty() {
        return None;
    }
    if extract_youtube_playlist_id(trimmed).is_some() {
        return Some("youtube");
    }
    if extract_spotify_target(trimmed).is_some() || is_spotify_short_link(trimmed) {
        return Some("spotify");
    }
    if is_soundcloud_link(trimmed) {
        return Some("soundcloud");
    }
    None
}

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
            if let Some(cont_cmd) = map.get("continuationCommand").and_then(|v| v.as_object()) {
                if let Some(token) = cont_cmd.get("token").and_then(|t| t.as_str()) {
                    if !token.is_empty() && !continuation_tokens.iter().any(|x| x == token) {
                        continuation_tokens.push(token.to_string());
                    }
                }
            }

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
                            .unwrap_or_else(|| format!("YouTube Track ({video_id})"));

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
                            thumbnail: Some(format!(
                                "https://i.ytimg.com/vi/{video_id}/hqdefault.jpg"
                            )),
                        });
                        return;
                    }
                }
            }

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
                            .unwrap_or_else(|| format!("YouTube Track ({video_id})"));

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
                            thumbnail: Some(format!(
                                "https://i.ytimg.com/vi/{video_id}/hqdefault.jpg"
                            )),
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
        "browseId": format!("VL{list_id}"),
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
    .map_err(|e| format!("Không tải được YouTube Playlist: {e}"))?;

    if !resp.status().is_success() {
        return Err(format!("YouTube trả về mã lỗi {}.", resp.status()));
    }

    let json_val: Value = resp
        .json()
        .await
        .map_err(|e| format!("Lỗi đọc dữ liệu YouTube Playlist: {e}"))?;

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

    let mut page_idx = 0usize;
    while page_idx < 2 && page_idx < continuation_tokens.len() {
        let token = continuation_tokens[page_idx].clone();
        page_idx += 1;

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
    let embed_url = format!("https://open.spotify.com/embed/{kind}/{id}");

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
    .map_err(|e| format!("Không tải được trang Spotify: {e}"))?;

    if !resp.status().is_success() {
        return Err(
            "Không đọc được danh sách từ link Spotify này. Hãy đảm bảo Playlist/Album đang ở chế độ Công khai (Public)."
                .to_string(),
        );
    }

    let html = resp
        .text()
        .await
        .map_err(|e| format!("Lỗi đọc nội dung Spotify: {e}"))?;

    let raw_json = extract_next_data_json(&html).ok_or_else(|| {
        "Không đọc được danh sách từ link Spotify này. Hãy đảm bảo Playlist/Album đang ở chế độ Công khai (Public)."
            .to_string()
    })?;

    let parsed: Value = serde_json::from_str(raw_json)
        .map_err(|e| format!("Lỗi phân tích dữ liệu Spotify: {e}"))?;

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
            format!("Imported from Spotify ({kind})")
        } else {
            subtitle_desc
        },
        cover_art,
        tracks,
    })
}

async fn fetch_soundcloud_playlist(
    client: &reqwest::Client,
    raw_url: &str,
) -> Result<ImportedPlaylistMetadata, String> {
    let resolved = crate::sources::soundcloud::resolve_soundcloud_url(raw_url).await?;
    if resolved.is_empty() {
        return Err("Không tìm thấy bài hát nào từ liên kết SoundCloud này.".to_string());
    }

    let mut oembed_title: Option<String> = None;
    let mut oembed_thumb: Option<String> = None;
    let mut oembed_desc: Option<String> = None;
    if let Ok(Ok(res)) = tokio::time::timeout(
        std::time::Duration::from_secs(4),
        client
            .get("https://soundcloud.com/oembed")
            .query(&[("format", "json"), ("url", raw_url.trim())])
            .send(),
    )
    .await
    {
        if res.status().is_success() {
            if let Ok(v) = res.json::<Value>().await {
                oembed_title = v
                    .get("title")
                    .and_then(|x| x.as_str())
                    .map(|s| s.trim().to_string())
                    .filter(|s| !s.is_empty());
                oembed_thumb = v
                    .get("thumbnail_url")
                    .and_then(|x| x.as_str())
                    .map(|s| s.trim().to_string())
                    .filter(|s| !s.is_empty());
                oembed_desc = v
                    .get("author_name")
                    .and_then(|x| x.as_str())
                    .map(|s| format!("SoundCloud • {}", s.trim()))
                    .filter(|s| !s.trim().is_empty());
            }
        }
    }

    let tracks: Vec<ImportedPlaylistTrack> = resolved
        .into_iter()
        .map(|sr| ImportedPlaylistTrack {
            title: sr.title,
            artist: sr.artist,
            duration_secs: sr.duration_secs,
            video_id: None,
            source_url: Some(sr.url_or_id),
            thumbnail: sr.thumbnail,
        })
        .collect();

    let fallback_title = if tracks.len() == 1 {
        tracks[0].title.clone()
    } else {
        "SoundCloud Set".to_string()
    };
    let cover_art = oembed_thumb.or_else(|| tracks.first().and_then(|t| t.thumbnail.clone()));

    Ok(ImportedPlaylistMetadata {
        provider: "soundcloud".to_string(),
        title: oembed_title.unwrap_or(fallback_title),
        description: oembed_desc.unwrap_or_else(|| {
            format!("Nhập từ SoundCloud ({} bài)", tracks.len())
        }),
        cover_art,
        tracks,
    })
}

pub async fn import_external_playlist(url: &str) -> Result<ImportedPlaylistMetadata, String> {
    let trimmed = url.trim();
    if trimmed.is_empty() {
        return Err(
            "Vui lòng dán đường link YouTube Playlist, Spotify hoặc SoundCloud.".to_string(),
        );
    }

    let client = reqwest::Client::builder()
        .redirect(reqwest::redirect::Policy::limited(6))
        .build()
        .map_err(|e| format!("Lỗi khởi tạo HTTP client: {e}"))?;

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
        .map_err(|e| format!("Không mở được link rút gọn Spotify: {e}"))?;

        let final_url = resp.url().to_string();
        if let Some((kind, id)) = extract_spotify_target(&final_url) {
            return fetch_spotify_embed(&client, &kind, &id).await;
        }
    }

    if is_soundcloud_link(trimmed) {
        return fetch_soundcloud_playlist(&client, trimmed).await;
    }

    Err(
        "Link chưa hợp lệ. Hãy dán link YouTube Playlist (?list=...), Spotify Playlist/Album hoặc SoundCloud Set."
            .to_string(),
    )
}

fn normalize_tokens(text: &str) -> Vec<String> {
    text.to_lowercase()
        .split(|c: char| !c.is_alphanumeric())
        .filter(|t| t.len() >= 2)
        .map(|s| s.to_string())
        .collect()
}

const UNWANTED_VARIANT_TOKENS: &[&str] = &[
    "karaoke",
    "nightcore",
    "8d",
    "slowed",
    "reverb",
    "cover",
    "reaction",
    "tutorial",
    "piano",
];

pub fn pick_best_youtube_match(
    target_title: &str,
    target_artist: &str,
    target_duration_secs: u64,
    candidates: &[SearchResult],
) -> Option<SearchResult> {
    if candidates.is_empty() {
        return None;
    }

    let target_title_lower = target_title.to_lowercase();
    let title_tokens = normalize_tokens(target_title);
    let artist_tokens = normalize_tokens(target_artist);

    let mut best: Option<&SearchResult> = None;
    let mut best_score = i64::MIN;

    for cand in candidates {
        if cand.source != TrackSource::YouTube || cand.url_or_id.trim().is_empty() {
            continue;
        }

        let cand_title_lower = cand.title.to_lowercase();
        let cand_artist_lower = cand.artist.to_lowercase();
        let cand_combined = format!("{cand_title_lower} {cand_artist_lower}");

        let mut score: i64 = 0;

        if !title_tokens.is_empty() {
            let matched = title_tokens
                .iter()
                .filter(|tok| cand_title_lower.contains(tok.as_str()))
                .count();
            score += ((matched as f64 / title_tokens.len() as f64) * 60.0).round() as i64;
        }

        for tok in &artist_tokens {
            if cand_combined.contains(tok.as_str()) {
                score += 15;
            }
        }

        if cand_title_lower.contains("official audio")
            || cand_title_lower.contains("official video")
            || cand_artist_lower.contains("topic")
            || cand_title_lower.contains("lyrics")
        {
            score += 10;
        }

        for bad in UNWANTED_VARIANT_TOKENS {
            if cand_title_lower.contains(bad) && !target_title_lower.contains(bad) {
                score -= 45;
            }
        }

        if target_duration_secs > 0 && cand.duration_secs > 0 {
            let diff = target_duration_secs.abs_diff(cand.duration_secs);
            if diff <= 12 {
                score += 25;
            } else if diff <= 25 {
                score += 12;
            } else if diff > 90 {
                score -= 35;
            }
        }

        if score > best_score {
            best_score = score;
            best = Some(cand);
        }
    }

    best.cloned().or_else(|| candidates.first().cloned())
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
    fn detects_soundcloud_urls() {
        assert_eq!(
            detect_external_playlist_provider("https://soundcloud.com/artist/sets/chill-mix"),
            Some("soundcloud")
        );
        assert_eq!(
            detect_external_playlist_provider("https://on.soundcloud.com/abc123XYZ"),
            Some("soundcloud")
        );
        assert_eq!(
            detect_external_playlist_provider("https://spotify.link/xyz"),
            Some("spotify")
        );
        assert_eq!(detect_external_playlist_provider("not a link"), None);
    }

    #[test]
    fn parses_duration_strings() {
        assert_eq!(parse_duration_text("3:10"), 190);
        assert_eq!(parse_duration_text("1:02:05"), 3725);
        assert_eq!(parse_duration_text("invalid"), 0);
    }

    #[test]
    fn picks_best_youtube_match_avoiding_karaoke_and_nightcore() {
        let candidates = vec![
            SearchResult {
                title: "Blinding Lights Karaoke Instrumental".to_string(),
                artist: "Karaoke Box".to_string(),
                album: "Karaoke".to_string(),
                thumbnail: None,
                duration_secs: 201,
                url_or_id: "kar_1".to_string(),
                source: TrackSource::YouTube,
            },
            SearchResult {
                title: "Blinding Lights Nightcore".to_string(),
                artist: "SpeedUp".to_string(),
                album: "Nightcore".to_string(),
                thumbnail: None,
                duration_secs: 170,
                url_or_id: "nc_2".to_string(),
                source: TrackSource::YouTube,
            },
            SearchResult {
                title: "Blinding Lights (Official Audio)".to_string(),
                artist: "The Weeknd".to_string(),
                album: "After Hours".to_string(),
                thumbnail: None,
                duration_secs: 200,
                url_or_id: "official_3".to_string(),
                source: TrackSource::YouTube,
            },
        ];

        let picked = pick_best_youtube_match("Blinding Lights", "The Weeknd", 200, &candidates)
            .expect("should match a candidate");
        assert_eq!(picked.url_or_id, "official_3");
    }
}
