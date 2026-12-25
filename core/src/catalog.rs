use crate::i18n::tr;
use crate::tr_format;
use crate::cloud_auth::load_access_token;
use crate::env_config::api_origin;
use crate::models::{TrackItem, TrackSource};
use crate::security::sign_client_attestation_with_secret;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::HashMap;
use std::time::Duration;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CatalogAlbumDto {
    pub id: String,
    pub title: String,
    pub artist: String,
    pub release_year: Option<u32>,
    pub cover_url: Option<String>,
    pub description: String,
    pub track_count: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CatalogOverviewDto {
    pub artists_count: u32,
    pub albums: Vec<CatalogAlbumDto>,
    pub tracks: Vec<TrackItem>,
}

pub fn parse_catalog_json(raw: &str) -> Option<CatalogOverviewDto> {
    let val: Value = serde_json::from_str(raw).ok()?;
    let data = val.get("data").unwrap_or(&val);

    let albums_raw = data.get("albums").and_then(|v| v.as_array())?;
    let tracks_raw = data.get("tracks").and_then(|v| v.as_array())?;
    let artists_count = data
        .get("artists")
        .and_then(|v| v.as_array())
        .map(|a| a.len() as u32)
        .unwrap_or(0);

    let mut album_covers: HashMap<String, String> = HashMap::new();
    for a in albums_raw {
        if let (Some(id), Some(cover)) = (
            a.get("id").and_then(|v| v.as_str()),
            a.get("cover_url")
                .and_then(|v| v.as_str())
                .map(str::trim)
                .filter(|s| !s.is_empty()),
        ) {
            album_covers.insert(id.to_string(), cover.to_string());
        }
    }

    let mut tracks = Vec::new();
    for t in tracks_raw {
        let Some(id) = t.get("id").and_then(|v| v.as_str()) else {
            continue;
        };
        let title = t
            .get("title")
            .and_then(|v| v.as_str())
            .unwrap_or("Unknown")
            .to_string();
        let artist = t
            .get("artist")
            .and_then(|v| v.as_str())
            .unwrap_or("Spytify Artist")
            .to_string();
        let album_id_opt = t
            .get("album_id")
            .and_then(|v| v.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty());
        let album = album_id_opt
            .or_else(|| t.get("album").and_then(|v| v.as_str()))
            .unwrap_or("Spytify Catalog")
            .to_string();
        let duration_secs = t.get("duration_secs").and_then(|v| v.as_u64()).unwrap_or(180);
        let cover_art = t
            .get("cover_url")
            .and_then(|v| v.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(|s| s.to_string())
            .or_else(|| album_id_opt.and_then(|aid| album_covers.get(aid).cloned()));
        let path_or_url = t
            .get("stream_url")
            .or_else(|| t.get("storage_path"))
            .and_then(|v| v.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or(id)
            .to_string();

        tracks.push(TrackItem {
            id: format!("cat_{id}"),
            title,
            artist,
            album,
            duration_secs,
            path_or_url,
            cover_art,
            source: TrackSource::Catalog,
            file_size_bytes: None,
        });
    }

    let albums: Vec<CatalogAlbumDto> = albums_raw
        .iter()
        .filter_map(|a| {
            let id = a.get("id")?.as_str()?.to_string();
            let title = a.get("title")?.as_str()?.to_string();
            let artist = a
                .get("artist")
                .and_then(|v| v.as_str())
                .unwrap_or("Spytify Artist")
                .to_string();
            let release_year = a
                .get("release_year")
                .and_then(|v| v.as_u64())
                .map(|y| y as u32);
            let cover_url = a
                .get("cover_url")
                .and_then(|v| v.as_str())
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(|s| s.to_string());
            let description = a
                .get("description")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let track_count = tracks
                .iter()
                .filter(|t| t.album == id || t.album == title)
                .count() as u32;
            Some(CatalogAlbumDto {
                id,
                title,
                artist,
                release_year,
                cover_url,
                description,
                track_count,
            })
        })
        .collect();

    if albums.is_empty() && tracks.is_empty() && artists_count == 0 {
        return None;
    }

    Some(CatalogOverviewDto {
        artists_count: artists_count.max(if !albums.is_empty() || !tracks.is_empty() {
            1
        } else {
            0
        }),
        albums,
        tracks,
    })
}

pub fn fallback_catalog_overview() -> CatalogOverviewDto {
    CatalogOverviewDto {
        artists_count: 0,
        albums: Vec::new(),
        tracks: Vec::new(),
    }
}

pub async fn fetch_catalog_overview() -> CatalogOverviewDto {
    let Ok(client) = reqwest::Client::builder()
        .user_agent("Spytify-Ferrum/1.5.6")
        .timeout(Duration::from_secs(10))
        .build()
    else {
        return fallback_catalog_overview();
    };

    let endpoint = format!("{}/api/catalog", api_origin().trim_end_matches('/'));
    let mut req = client
        .post(&endpoint)
        .header("Content-Type", "application/json")
        .json(&json!({ "action": "list_catalog" }));

    if let Some((token, _, _)) = load_access_token() {
        req = req.bearer_auth(token);
    }
    if let Some((ts, sig)) = sign_client_attestation_with_secret("POST", "/api/catalog", None, None)
    {
        req = req
            .header("x-spytify-client-ts", ts)
            .header("x-spytify-client-sig", sig);
    }

    let Ok(resp) = req.send().await else {
        return fallback_catalog_overview();
    };
    if !resp.status().is_success() {
        return fallback_catalog_overview();
    }
    let Ok(body) = resp.text().await else {
        return fallback_catalog_overview();
    };
    parse_catalog_json(&body).unwrap_or_else(fallback_catalog_overview)
}

pub async fn resolve_catalog_stream_url(
    track_id: &str,
    path_or_url: &str,
) -> Result<String, String> {
    let trimmed = path_or_url.trim();
    if trimmed.starts_with("http://") || trimmed.starts_with("https://") {
        return Ok(trimmed.to_string());
    }
    let raw_id = track_id
        .trim()
        .strip_prefix("cat_")
        .unwrap_or_else(|| track_id.trim());
    if raw_id.is_empty() {
        return Err(tr("Thiếu mã bài hát Spytify Catalog.", "This Spytify song has no ID.").to_string());
    }
    let (token, _, _) = load_access_token()
        .ok_or_else(|| tr("Vui lòng đăng nhập để phát nhạc Spytify Artist.", "Sign in to play songs from Spytify artists.").to_string())?;
    let client = reqwest::Client::builder()
        .user_agent("Spytify-Ferrum/1.5.6")
        .timeout(Duration::from_secs(10))
        .build()
        .map_err(|e| e.to_string())?;

    let endpoint = format!("{}/api/catalog", api_origin().trim_end_matches('/'));
    let mut req = client
        .post(&endpoint)
        .header("Content-Type", "application/json")
        .bearer_auth(token)
        .json(&json!({
            "action": "get_stream_url",
            "trackId": raw_id,
        }));
    if let Some((ts, sig)) = sign_client_attestation_with_secret("POST", "/api/catalog", None, None)
    {
        req = req
            .header("x-spytify-client-ts", ts)
            .header("x-spytify-client-sig", sig);
    }
    let resp = req
        .send()
        .await
        .map_err(|e| tr_format!("Lỗi lấy URL phát Spytify Artist: {e}", "Couldn't get this Spytify artist's song: {e}"))?;
    if !resp.status().is_success() {
        return Err(tr_format!(
            "Máy chủ catalog trả về HTTP {}", "The Spytify catalog returned HTTP {}",
            resp.status().as_u16()
        ));
    }
    let val: Value = resp
        .json()
        .await
        .map_err(|e| tr_format!("Phản hồi catalog không hợp lệ: {e}", "The Spytify catalog sent an invalid response: {e}"))?;
    val.get("url")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| s.starts_with("http://") || s.starts_with("https://"))
        .map(str::to_string)
        .ok_or_else(|| tr("Không nhận được signed stream URL từ Spytify Catalog.", "The Spytify catalog didn't send a playback link.").to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_catalog_json_payload() {
        let sample = r#"{
            "artists": [{"id": "ar1", "stage_name": "Kuro"}],
            "albums": [{"id": "al1", "title": "Nightfall", "artist": "Kuro", "release_year": 2026, "cover_url": "https://cdn.spytify.stream/cover.jpg"}],
            "tracks": [{"id": "tr1", "album_id": "al1", "title": "Pulse", "artist": "Kuro", "duration_secs": 210, "storage_path": "tracks/tr1.m4a"}]
        }"#;
        let parsed = parse_catalog_json(sample).expect("catalog should parse");
        assert_eq!(parsed.artists_count, 1);
        assert_eq!(parsed.albums.len(), 1);
        assert_eq!(parsed.albums[0].track_count, 1);
        assert_eq!(parsed.tracks[0].source, TrackSource::Catalog);
        assert_eq!(
            parsed.tracks[0].cover_art.as_deref(),
            Some("https://cdn.spytify.stream/cover.jpg")
        );
        assert_eq!(parsed.tracks[0].path_or_url, "tracks/tr1.m4a");
    }

    #[test]
    fn fallback_matches_reference_catalog() {
        let overview = fallback_catalog_overview();
        assert_eq!(overview.artists_count, 0);
        assert!(overview.albums.is_empty());
        assert!(overview.tracks.is_empty());
    }
}
