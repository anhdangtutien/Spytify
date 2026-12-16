use crate::env_config::api_origin;
use crate::models::{TrackItem, TrackSource};
use serde::{Deserialize, Serialize};
use serde_json::Value;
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

    let albums_raw = data.get("albums")?.as_array()?;
    let tracks_raw = data.get("tracks")?.as_array()?;
    let artists_count = data
        .get("artists")
        .and_then(|v| v.as_array())
        .map(|a| a.len() as u32)
        .unwrap_or(0);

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
        let album = t
            .get("album_id")
            .or_else(|| t.get("album"))
            .and_then(|v| v.as_str())
            .unwrap_or("Spytify Catalog")
            .to_string();
        let duration_secs = t.get("duration_secs").and_then(|v| v.as_u64()).unwrap_or(180);
        let cover_art = t
            .get("cover_url")
            .and_then(|v| v.as_str())
            .map(|s| s.to_string());
        let path_or_url = t
            .get("stream_url")
            .or_else(|| t.get("storage_path"))
            .and_then(|v| v.as_str())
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

    if albums.is_empty() && tracks.is_empty() {
        return None;
    }

    Some(CatalogOverviewDto {
        artists_count: artists_count.max(1),
        albums,
        tracks,
    })
}

pub fn fallback_catalog_overview() -> CatalogOverviewDto {
    let albums = vec![
        CatalogAlbumDto {
            id: "cat_alb_mong_mo".to_string(),
            title: "Mộng Mơ".to_string(),
            artist: "Minh Anh".to_string(),
            release_year: Some(2026),
            cover_url: None,
            description: "Ballad & Indie".to_string(),
            track_count: 4,
        },
        CatalogAlbumDto {
            id: "cat_alb_sg2am".to_string(),
            title: "Sài Gòn 2AM".to_string(),
            artist: "Neon Lofi".to_string(),
            release_year: Some(2026),
            cover_url: None,
            description: "Lo-Fi & Chill".to_string(),
            track_count: 2,
        },
        CatalogAlbumDto {
            id: "cat_alb_may_troi".to_string(),
            title: "Mây Trôi".to_string(),
            artist: "Mây Lang Thang".to_string(),
            release_year: Some(2025),
            cover_url: None,
            description: "Acoustic & Chill".to_string(),
            track_count: 2,
        },
        CatalogAlbumDto {
            id: "cat_alb_tam_su".to_string(),
            title: "Tâm Sự Tuổi 20".to_string(),
            artist: "Bảo Trâm".to_string(),
            release_year: Some(2026),
            cover_url: None,
            description: "Indie Pop".to_string(),
            track_count: 2,
        },
    ];

    let tracks = vec![
        TrackItem {
            id: "cat_t1".to_string(),
            title: "Mộng Mơ".to_string(),
            artist: "Minh Anh".to_string(),
            album: "Mộng Mơ".to_string(),
            duration_secs: 214,
            path_or_url: "https://api.audius.co/v1/tracks/D7KyD/stream?app_name=Spytify".to_string(),
            cover_art: None,
            source: TrackSource::Catalog,
            file_size_bytes: None,
        },
        TrackItem {
            id: "cat_t2".to_string(),
            title: "Gió Mùa Về".to_string(),
            artist: "Minh Anh".to_string(),
            album: "Mộng Mơ".to_string(),
            duration_secs: 198,
            path_or_url: "https://api.audius.co/v1/tracks/D7KyD/stream?app_name=Spytify".to_string(),
            cover_art: None,
            source: TrackSource::Catalog,
            file_size_bytes: None,
        },
        TrackItem {
            id: "cat_t3".to_string(),
            title: "Mùa Hè Cũ".to_string(),
            artist: "Minh Anh".to_string(),
            album: "Mộng Mơ".to_string(),
            duration_secs: 205,
            path_or_url: "https://api.audius.co/v1/tracks/D7KyD/stream?app_name=Spytify".to_string(),
            cover_art: None,
            source: TrackSource::Catalog,
            file_size_bytes: None,
        },
        TrackItem {
            id: "cat_t4".to_string(),
            title: "Đêm Nay".to_string(),
            artist: "Minh Anh".to_string(),
            album: "Mộng Mơ".to_string(),
            duration_secs: 187,
            path_or_url: "https://api.audius.co/v1/tracks/D7KyD/stream?app_name=Spytify".to_string(),
            cover_art: None,
            source: TrackSource::Catalog,
            file_size_bytes: None,
        },
        TrackItem {
            id: "cat_t5".to_string(),
            title: "Sài Gòn 2AM".to_string(),
            artist: "Neon Lofi".to_string(),
            album: "Sài Gòn 2AM".to_string(),
            duration_secs: 210,
            path_or_url: "https://api.audius.co/v1/tracks/D7KyD/stream?app_name=Spytify".to_string(),
            cover_art: None,
            source: TrackSource::Catalog,
            file_size_bytes: None,
        },
        TrackItem {
            id: "cat_t6".to_string(),
            title: "Chuyến Xe Cuối".to_string(),
            artist: "Neon Lofi".to_string(),
            album: "Sài Gòn 2AM".to_string(),
            duration_secs: 193,
            path_or_url: "https://api.audius.co/v1/tracks/D7KyD/stream?app_name=Spytify".to_string(),
            cover_art: None,
            source: TrackSource::Catalog,
            file_size_bytes: None,
        },
        TrackItem {
            id: "cat_t7".to_string(),
            title: "Mây Trôi".to_string(),
            artist: "Mây Lang Thang".to_string(),
            album: "Mây Trôi".to_string(),
            duration_secs: 202,
            path_or_url: "https://api.audius.co/v1/tracks/D7KyD/stream?app_name=Spytify".to_string(),
            cover_art: None,
            source: TrackSource::Catalog,
            file_size_bytes: None,
        },
        TrackItem {
            id: "cat_t8".to_string(),
            title: "Nắng Sớm".to_string(),
            artist: "Mây Lang Thang".to_string(),
            album: "Mây Trôi".to_string(),
            duration_secs: 176,
            path_or_url: "https://api.audius.co/v1/tracks/D7KyD/stream?app_name=Spytify".to_string(),
            cover_art: None,
            source: TrackSource::Catalog,
            file_size_bytes: None,
        },
        TrackItem {
            id: "cat_t9".to_string(),
            title: "Tâm Sự Tuổi 20".to_string(),
            artist: "Bảo Trâm".to_string(),
            album: "Tâm Sự Tuổi 20".to_string(),
            duration_secs: 221,
            path_or_url: "https://api.audius.co/v1/tracks/D7KyD/stream?app_name=Spytify".to_string(),
            cover_art: None,
            source: TrackSource::Catalog,
            file_size_bytes: None,
        },
        TrackItem {
            id: "cat_t10".to_string(),
            title: "Thanh Xuân".to_string(),
            artist: "Bảo Trâm".to_string(),
            album: "Tâm Sự Tuổi 20".to_string(),
            duration_secs: 184,
            path_or_url: "https://api.audius.co/v1/tracks/D7KyD/stream?app_name=Spytify".to_string(),
            cover_art: None,
            source: TrackSource::Catalog,
            file_size_bytes: None,
        },
    ];

    CatalogOverviewDto {
        artists_count: 4,
        albums,
        tracks,
    }
}

pub async fn fetch_catalog_overview() -> CatalogOverviewDto {
    let Ok(client) = reqwest::Client::builder()
        .user_agent("Spytify-Ferrum/1.5.6")
        .timeout(Duration::from_secs(6))
        .build()
    else {
        return fallback_catalog_overview();
    };

    let endpoint = format!("{}/api/catalog", api_origin());
    let Ok(resp) = client.get(&endpoint).send().await else {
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_catalog_json_payload() {
        let sample = r#"{
            "artists": [{"id": "ar1", "stage_name": "Kuro"}],
            "albums": [{"id": "al1", "title": "Nightfall", "artist": "Kuro", "release_year": 2026}],
            "tracks": [{"id": "tr1", "album_id": "al1", "title": "Pulse", "artist": "Kuro", "duration_secs": 210}]
        }"#;
        let parsed = parse_catalog_json(sample).expect("catalog should parse");
        assert_eq!(parsed.artists_count, 1);
        assert_eq!(parsed.albums.len(), 1);
        assert_eq!(parsed.albums[0].track_count, 1);
        assert_eq!(parsed.tracks[0].source, TrackSource::Catalog);
    }

    #[test]
    fn fallback_matches_reference_catalog() {
        let overview = fallback_catalog_overview();
        assert_eq!(overview.artists_count, 4);
        assert_eq!(overview.albums.len(), 4);
        assert_eq!(overview.tracks.len(), 10);
        assert_eq!(overview.albums[0].title, "Mộng Mơ");
        assert_eq!(overview.albums[0].artist, "Minh Anh");
        assert_eq!(overview.albums[3].title, "Tâm Sự Tuổi 20");
        assert_eq!(overview.albums[3].artist, "Bảo Trâm");
        assert!(overview.tracks.iter().all(|t| t.source == TrackSource::Catalog));
    }
}
