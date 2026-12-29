//! Tìm bài liên quan, mix nghệ sĩ và bản không lời.

use crate::models::{SearchResultItem, TrackItem};
use crate::song_match::{
    artist_and_label, clean_artist, is_single_song, merge_unique, pick_instrumental, words, Suggestions,
};
use crate::{local_store, sources};
use std::cmp::Reverse;
use std::collections::HashMap;
use std::sync::{Arc, Mutex, MutexGuard, OnceLock};

const MIX_SIZE: usize = 15;
/// Mix đã lưu có từng này bài thì khỏi tìm lại.
const MIX_IS_FULL: usize = 8;
/// Số bài liên quan tối đa: 5 cùng nghệ sĩ, 5 tương tự, 4 cùng kênh.
const RELATED: usize = 14;
const ENOUGH_FROM_AI: usize = 5;
const TOP_ARTISTS: usize = 18;
const MIX_DOCUMENT: &str = "artist_mixes";

async fn search(query: String) -> Vec<TrackItem> {
    sources::search_all_sources(&query, "youtube")
        .await
        .unwrap_or_default()
        .iter()
        .map(SearchResultItem::to_track_item)
        .collect()
}

/// Hàng chờ ban đầu khi phát một bài từ kết quả tìm kiếm.
pub fn queue_from_search(track: &TrackItem, results: Vec<TrackItem>) -> Vec<TrackItem> {
    let mut queue = vec![track.clone()];
    queue.extend(Suggestions::new(track, &[]).pick(results, 3));
    queue
}

/// Bài hợp với `seed`, không lặp bài trong `already`. AI chọn nếu tài khoản được dùng thử,
/// thiếu thì bù bằng bài cùng nghệ sĩ và nghệ sĩ tương tự.
pub async fn related_tracks(seed: &TrackItem, already: &[TrackItem]) -> Vec<TrackItem> {
    let mut suggestions = Suggestions::new(seed, already);
    let mut out = suggestions.pick(crate::ai::related_tracks(seed, already).await, RELATED);
    if out.len() < ENOUGH_FROM_AI {
        out.extend(searched_tracks(seed, &mut suggestions).await);
        out.truncate(RELATED);
    }
    out
}

async fn searched_tracks(seed: &TrackItem, suggestions: &mut Suggestions) -> Vec<TrackItem> {
    let (artist, label) = artist_and_label(seed);
    if artist.is_empty() {
        return Vec::new();
    }
    let from_label = async {
        match label {
            Some(label) => search(format!("{label} official audio")).await,
            None => Vec::new(),
        }
    };
    let (own, similar, from_label) = tokio::join!(
        search(format!("{artist} top songs official audio")),
        search(format!("{artist} similar artists songs")),
        from_label,
    );
    let mut out = suggestions.pick(own, 5);
    out.extend(suggestions.pick(similar, 5));
    out.extend(suggestions.pick(from_label, 4));
    out
}

pub async fn find_instrumental(
    title: &str,
    artist: &str,
    duration_secs: u64,
) -> Result<Option<SearchResultItem>, String> {
    let found = sources::search_all_sources(&format!("{title} {artist}"), "instrumental").await?;
    Ok(pick_instrumental(&found, title, artist, duration_secs))
}

type Mixes = HashMap<String, Vec<TrackItem>>;

fn mixes() -> MutexGuard<'static, Mixes> {
    static MIXES: OnceLock<Mutex<Mixes>> = OnceLock::new();
    MIXES
        .get_or_init(|| {
            let saved = local_store::load(MIX_DOCUMENT).ok().flatten();
            Mutex::new(saved.and_then(|json| serde_json::from_str(&json).ok()).unwrap_or_default())
        })
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// Mix đã lưu của một nghệ sĩ, ghép sau các bài `seeds`.
pub fn cached_artist_mix(artist: &str, seeds: Vec<TrackItem>) -> Vec<TrackItem> {
    let saved = mixes().get(&clean_artist(artist).to_lowercase()).cloned();
    match saved {
        Some(saved) => merge_unique(seeds.into_iter().chain(saved), MIX_SIZE),
        None => merge_unique(seeds, MIX_SIZE),
    }
}

fn has_full_mix(key: &str) -> bool {
    mixes().get(key).is_some_and(|mix| mix.len() >= MIX_IS_FULL)
}

/// Mỗi nghệ sĩ chỉ tìm một lượt tại một thời điểm.
fn artist_lock(key: &str) -> Arc<tokio::sync::Mutex<()>> {
    static LOCKS: OnceLock<Mutex<HashMap<String, Arc<tokio::sync::Mutex<()>>>>> = OnceLock::new();
    let mut locks = LOCKS
        .get_or_init(Mutex::default)
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    Arc::clone(locks.entry(key.to_string()).or_default())
}

/// Xếp bài của chính nghệ sĩ lên trước, rồi thêm vài bài hát chung hoặc tương tự.
fn build_mix(
    artist: &str,
    seeds: Vec<TrackItem>,
    mut own: Vec<TrackItem>,
    mut related: Vec<TrackItem>,
) -> Vec<TrackItem> {
    let artist = artist.to_lowercase();
    let by_artist = |t: &TrackItem| t.artist.to_lowercase().contains(&artist);
    own.retain(is_single_song);
    own.sort_by_key(|t| !(by_artist(t) || t.title.to_lowercase().contains(&artist)));
    related.retain(is_single_song);
    related.sort_by_key(|t| {
        let together = words(&t.title)
            .iter()
            .any(|word| ["feat", "ft", "with", "x"].contains(&word.as_str()));
        Reverse(if together { 2 } else { 0 } + u8::from(!by_artist(t)))
    });
    merge_unique(
        seeds.into_iter().chain(own.into_iter().take(8)).chain(related.into_iter().take(3)),
        MIX_SIZE,
    )
}

pub async fn artist_mix(artist: &str, seeds: Vec<TrackItem>) -> Vec<TrackItem> {
    let artist = clean_artist(artist);
    if artist.is_empty() {
        return seeds;
    }
    let key = artist.to_lowercase();
    let lock = artist_lock(&key);
    let _only_one = lock.lock().await;
    if has_full_mix(&key) {
        return cached_artist_mix(&artist, seeds);
    }
    let (own, related) = tokio::join!(
        search(format!("{artist} official audio mv")),
        search(format!("{artist} feat similar artists")),
    );
    // Mất mạng thì đừng ghi đè mix đã lưu.
    if own.is_empty() && related.is_empty() {
        return cached_artist_mix(&artist, seeds);
    }
    let mix = build_mix(&artist, seeds, own, related);
    let json = {
        let mut mixes = mixes();
        mixes.insert(key, mix.clone());
        serde_json::to_string(&*mixes)
    };
    if let Ok(json) = json {
        let _ = local_store::save(MIX_DOCUMENT, &json);
    }
    mix
}

/// Tìm sẵn mix cho các nghệ sĩ xuất hiện nhiều nhất trong `library`.
pub async fn prepare_artist_mixes(library: Vec<TrackItem>) {
    let mut artists: Vec<(String, Vec<TrackItem>)> = Vec::new();
    for track in library {
        let name = clean_artist(&track.artist);
        if name.is_empty() {
            continue;
        }
        let key = name.to_lowercase();
        match artists.iter_mut().find(|(known, _)| known.to_lowercase() == key) {
            Some((_, tracks)) => tracks.push(track),
            None => artists.push((name, vec![track])),
        }
    }
    artists.sort_by_key(|(_, tracks)| Reverse(tracks.len()));
    artists.truncate(TOP_ARTISTS);
    artists.retain(|(name, _)| !has_full_mix(&name.to_lowercase()));
    // Bốn nghệ sĩ một lượt để không dồn quá nhiều yêu cầu cùng lúc.
    for batch in artists.chunks(4) {
        let mut searches = tokio::task::JoinSet::new();
        for (name, tracks) in batch.iter().cloned() {
            searches.spawn(async move { artist_mix(&name, tracks).await });
        }
        while searches.join_next().await.is_some() {}
    }
}

pub fn clear_artist_mixes() {
    mixes().clear();
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::TrackSource;

    fn track(title: &str, artist: &str, duration_secs: u64) -> TrackItem {
        TrackItem {
            id: format!("yt_{title}"),
            title: title.to_string(),
            artist: artist.to_string(),
            album: String::new(),
            duration_secs,
            path_or_url: title.to_string(),
            cover_art: None,
            source: TrackSource::YouTube,
            file_size_bytes: None,
        }
    }

    #[test]
    fn a_mix_starts_with_seeds_then_the_artist_then_collaborations() {
        let mix = build_mix(
            "MONO",
            vec![track("Em Là", "MONO", 200)],
            vec![
                track("Bài Lạ", "Ai Đó", 200),
                track("Em Là (Official MV)", "MONO", 200),
                track("Waiting For You", "MONO", 260),
                track("MONO Full Album", "MONO", 500),
                track("Liên Khúc", "MONO", 3600),
            ],
            vec![track("Quên Anh Đi", "MONO", 200), track("Open Your Eyes ft. Onionn", "Khác", 200)],
        );
        let titles: Vec<_> = mix.iter().map(|t| t.title.as_str()).collect();
        assert_eq!(
            titles,
            ["Em Là", "Waiting For You", "Bài Lạ", "Open Your Eyes ft. Onionn", "Quên Anh Đi"]
        );
    }

    #[test]
    fn a_search_queue_holds_the_song_and_three_others() {
        let song = track("Golden", "HUNTR/X", 194);
        let pool = ["Golden (Lyrics)", "Takedown", "Soda Pop", "Golden Remix", "Free", "Your Idol"]
            .map(|title| track(title, "HUNTR/X", 180))
            .to_vec();
        let queue = queue_from_search(&song, pool);
        let titles: Vec<_> = queue.iter().map(|t| t.title.as_str()).collect();
        assert_eq!(titles, ["Golden", "Takedown", "Soda Pop", "Free"]);
    }
}
