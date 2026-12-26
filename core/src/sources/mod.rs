pub mod audius;
pub mod hls;
pub mod soundcloud;
pub mod substitute;
pub mod youtube;
pub mod youtube_captions;
pub mod youtube_video;

use crate::models::SearchResultItem;
use std::time::Duration;
use tokio::time::timeout;

/// Playlist hoặc album đọc từ link của một nguồn nhạc.
pub struct SourceList {
    pub title: String,
    pub cover_art: Option<String>,
    pub items: Vec<SearchResultItem>,
    /// Số bài trong danh sách gốc, kể cả bài không lấy được.
    pub total: usize,
}

pub async fn search_all_sources(
    query: &str,
    source_filter: &str,
) -> Result<Vec<SearchResultItem>, String> {
    let trimmed = query.trim();
    if trimmed.is_empty() {
        return Ok(Vec::new());
    }

    if youtube::extract_youtube_url_id(trimmed).is_some() {
        return youtube::search_youtube(trimmed).await;
    }
    if soundcloud::is_soundcloud_url(trimmed) {
        return soundcloud::resolve_soundcloud_url(trimmed).await;
    }
    if audius::is_audius_url(trimmed) {
        return audius::resolve_audius_url(trimmed).await;
    }

    let filter = source_filter.trim().to_ascii_lowercase();
    match filter.as_str() {
        "youtube" => youtube::search_youtube(trimmed).await,
        "instrumental" => youtube::search_instrumentals(trimmed).await,
        "audius" => audius::search_audius(trimmed).await,
        "soundcloud" => soundcloud::search_soundcloud(trimmed).await,
        _ => {
            let (yt_res, aud_res, sc_res) = tokio::join!(
                timeout(Duration::from_secs(8), youtube::search_youtube(trimmed)),
                timeout(Duration::from_secs(8), audius::search_audius(trimmed)),
                timeout(Duration::from_secs(8), soundcloud::search_soundcloud(trimmed)),
            );

            let yt_vec = yt_res.ok().and_then(Result::ok).unwrap_or_default();
            let aud_vec = aud_res.ok().and_then(Result::ok).unwrap_or_default();
            let sc_vec = sc_res.ok().and_then(Result::ok).unwrap_or_default();

            let mut combined = Vec::new();
            let mut yt_iter = yt_vec.into_iter().take(12);
            let mut aud_iter = aud_vec.into_iter().take(6);
            let mut sc_iter = sc_vec.into_iter().take(8);

            // Interleave primary YouTube hits with Audius 320K and SoundCloud results.
            loop {
                let mut pushed = false;
                for _ in 0..2 {
                    if let Some(item) = yt_iter.next() {
                        combined.push(item);
                        pushed = true;
                    }
                }
                if let Some(item) = aud_iter.next() {
                    combined.push(item);
                    pushed = true;
                }
                if let Some(item) = sc_iter.next() {
                    combined.push(item);
                    pushed = true;
                }
                if !pushed {
                    break;
                }
            }

            Ok(combined)
        }
    }
}
