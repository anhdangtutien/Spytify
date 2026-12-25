use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TrackSource {
    Local,
    YouTube,
    Audius,
    SoundCloud,
    Catalog,
}

impl TrackSource {
    pub fn as_str(&self) -> &'static str {
        match self {
            TrackSource::Local => "local",
            TrackSource::YouTube => "youtube",
            TrackSource::Audius => "audius",
            TrackSource::SoundCloud => "soundcloud",
            TrackSource::Catalog => "catalog",
        }
    }

    pub fn from_str_lossy(raw: &str) -> Self {
        match raw.trim().to_ascii_lowercase().as_str() {
            "local" => TrackSource::Local,
            "audius" => TrackSource::Audius,
            "soundcloud" => TrackSource::SoundCloud,
            "catalog" => TrackSource::Catalog,
            _ => TrackSource::YouTube,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TrackItem {
    pub id: String,
    pub title: String,
    pub artist: String,
    pub album: String,
    pub duration_secs: u64,
    pub path_or_url: String,
    pub cover_art: Option<String>,
    pub source: TrackSource,
    pub file_size_bytes: Option<u64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SearchResultItem {
    pub title: String,
    pub artist: String,
    pub album: String,
    pub duration_secs: u64,
    pub source: TrackSource,
    pub url_or_id: String,
    pub thumbnail: Option<String>,
}

impl SearchResultItem {
    pub fn to_track_item(&self) -> TrackItem {
        let prefix = match self.source {
            TrackSource::YouTube => "yt",
            TrackSource::Audius => "aud",
            TrackSource::SoundCloud => "sc",
            TrackSource::Local => "loc",
            TrackSource::Catalog => "cat",
        };
        TrackItem {
            id: format!("{prefix}_{}", self.url_or_id),
            title: self.title.clone(),
            artist: self.artist.clone(),
            album: self.album.clone(),
            duration_secs: self.duration_secs,
            path_or_url: self.url_or_id.clone(),
            cover_art: self.thumbnail.clone(),
            source: self.source,
            file_size_bytes: None,
        }
    }
}
