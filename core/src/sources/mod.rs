pub mod audius;
pub mod hls;
pub mod soundcloud;
pub mod substitute;
pub mod youtube;
pub mod youtube_captions;
pub mod youtube_video;

use crate::models::SearchResultItem;
use std::future::Future;
use std::pin::Pin;
use std::time::Duration;
use tokio::task::JoinSet;
use tokio::time::{timeout, timeout_at, Instant};

/// Playlist hoặc album đọc từ link của một nguồn nhạc.
pub struct SourceList {
    pub title: String,
    pub cover_art: Option<String>,
    pub items: Vec<SearchResultItem>,
    /// Số bài trong danh sách gốc, kể cả bài không lấy được.
    pub total: usize,
}

type Search = Pin<Box<dyn Future<Output = Vec<SearchResultItem>> + Send>>;

/// Hết giờ hoặc lỗi thì coi như không có bài nào.
pub(crate) fn within<F>(limit: Duration, search: F) -> Search
where
    F: Future<Output = Result<Vec<SearchResultItem>, String>> + Send + 'static,
{
    Box::pin(async move {
        match timeout(limit, search).await {
            Ok(Ok(items)) => items,
            _ => Vec::new(),
        }
    })
}

/// Chạy các lượt tìm cùng lúc. Khi một trong `leads` lượt đầu đã có bài, các
/// lượt còn lại chỉ được chờ thêm `grace`, để máy chủ chậm không giữ kết quả.
pub(crate) async fn search_together<const N: usize>(
    searches: [Search; N],
    leads: usize,
    grace: Duration,
) -> [Vec<SearchResultItem>; N] {
    let mut found = std::array::from_fn(|_| Vec::new());
    let mut running = JoinSet::new();
    for (at, search) in searches.into_iter().enumerate() {
        running.spawn(async move { (at, search.await) });
    }
    let mut deadline = None;
    loop {
        let next = match deadline {
            Some(at) => timeout_at(at, running.join_next()).await.unwrap_or(None),
            None => running.join_next().await,
        };
        match next {
            None => return found,
            Some(Err(_)) => continue,
            Some(Ok((at, items))) => {
                if deadline.is_none() && at < leads && !items.is_empty() {
                    deadline = Some(Instant::now() + grace);
                }
                found[at] = items;
            }
        }
    }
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
            let [q1, q2, q3] = std::array::from_fn(|_| trimmed.to_string());
            // YouTube là nguồn chính và còn đường dự phòng chạy sau, nên nguồn khác
            // xong trước cũng vẫn chờ nó.
            let [yt_vec, aud_vec, sc_vec] = search_together(
                [
                    within(Duration::from_secs(14), async move {
                        youtube::search_youtube(&q1).await
                    }),
                    within(Duration::from_secs(8), async move {
                        audius::search_audius(&q2).await
                    }),
                    within(Duration::from_secs(8), async move {
                        soundcloud::search_soundcloud(&q3).await
                    }),
                ],
                1,
                Duration::from_secs(3),
            )
            .await;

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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::TrackSource;

    fn after(ms: u64, title: &'static str) -> Search {
        within(Duration::from_secs(5), async move {
            tokio::time::sleep(Duration::from_millis(ms)).await;
            Ok(vec![SearchResultItem {
                title: title.to_string(),
                artist: String::new(),
                album: String::new(),
                duration_secs: 1,
                source: TrackSource::YouTube,
                url_or_id: title.to_string(),
                thumbnail: None,
            }])
        })
    }

    #[tokio::test]
    async fn a_slow_source_does_not_lose_the_others() {
        let started = Instant::now();
        let [quick, near, slow] = search_together(
            [after(0, "a"), after(40, "b"), after(4_000, "c")],
            1,
            Duration::from_millis(300),
        )
        .await;
        assert_eq!((quick.len(), near.len(), slow.len()), (1, 1, 0));
        assert!(started.elapsed() < Duration::from_secs(2));
    }

    #[tokio::test]
    async fn an_empty_source_does_not_start_the_countdown() {
        let empty = within(Duration::from_secs(1), async { Err(String::new()) });
        let [none, late] =
            search_together([empty, after(200, "b")], 2, Duration::from_millis(20)).await;
        assert_eq!((none.len(), late.len()), (0, 1));
    }

    #[tokio::test]
    async fn the_main_source_is_never_cut_short_by_a_quicker_one() {
        let [main, quick] = search_together(
            [after(200, "a"), after(0, "b")],
            1,
            Duration::from_millis(20),
        )
        .await;
        assert_eq!((main.len(), quick.len()), (1, 1));
    }
}
