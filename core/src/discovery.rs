//! Tìm bài liên quan, mix nghệ sĩ và bản không lời.

use crate::models::{SearchResultItem, TrackItem};
use crate::song_match::{
    artist_and_label, artist_keys, clean_artist, is_single_song, merge_unique, pick_instrumental, Suggestions,
};
use crate::sources::youtube::{self, PLAIN_VIDEO};
use crate::{local_store, sources};
use serde::{Deserialize, Serialize};
use std::cmp::Reverse;
use std::collections::HashMap;
use std::sync::{Arc, Mutex, MutexGuard, OnceLock};
use std::time::{SystemTime, UNIX_EPOCH};

const MIX_SIZE: usize = 35;
/// Mix đã lưu có từng này bài thì khỏi tìm lại.
const MIX_IS_FULL: usize = 20;
const MIX_RECHECK_SECS: u64 = 7 * 24 * 3600;
const TOP_ARTISTS: usize = 18;
const MIX_DOCUMENT: &str = "artist_mixes_v3";

fn to_tracks(found: Result<Vec<SearchResultItem>, String>) -> Vec<TrackItem> {
    found.unwrap_or_default().iter().map(SearchResultItem::to_track_item).collect()
}

/// Chỉ lấy bài hát, vì câu tìm video thường kéo theo kênh không phải nghệ sĩ.
async fn search(query: &str) -> Vec<TrackItem> {
    to_tracks(youtube::search_songs(query).await)
}

async fn radio(song: &TrackItem) -> Vec<TrackItem> {
    match song.id.strip_prefix("yt_") {
        Some(id) => to_tracks(youtube::song_radio(id).await),
        None => Vec::new(),
    }
}

/// `track` có tên `artist` trong phần nghệ sĩ. So cả tên, nên "Vũ." không khớp "Vũ Duy Khánh".
fn is_by(track: &TrackItem, artist: &str) -> bool {
    let wanted = artist_keys(artist);
    artist_keys(&track.artist).iter().any(|key| wanted.contains(key))
}

/// Hàng chờ ban đầu khi phát một bài từ kết quả tìm kiếm.
pub fn queue_from_search(track: &TrackItem, results: Vec<TrackItem>) -> Vec<TrackItem> {
    let mut queue = vec![track.clone()];
    queue.extend(Suggestions::new(track, &[]).pick(results, 3));
    queue
}

/// Bài cùng gu với `seed`, không lặp bài trong `already`.
pub async fn related_tracks(seed: &TrackItem, already: &[TrackItem]) -> Vec<TrackItem> {
    let (artist, _) = artist_and_label(seed);
    if artist.is_empty() {
        return Vec::new();
    }
    // Tìm bản thu gốc trước: đài của video do kênh khác đăng hay lẫn video thường.
    let songs = search(&format!("{} {artist}", seed.title)).await;
    let original = songs.iter().find(|song| is_by(song, &artist)).unwrap_or(seed);
    Suggestions::new(seed, already).pick(radio(original).await, 14)
}

pub async fn find_instrumental(
    title: &str,
    artist: &str,
    duration_secs: u64,
) -> Result<Option<SearchResultItem>, String> {
    let found = sources::search_all_sources(&format!("{title} {artist}"), "instrumental").await?;
    Ok(pick_instrumental(&found, title, artist, duration_secs))
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
struct SavedMix {
    tracks: Vec<TrackItem>,
    #[serde(default)]
    checked_at: u64,
}

type Mixes = HashMap<String, SavedMix>;

fn now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn is_mix_fresh(saved: &SavedMix, now: u64) -> bool {
    saved.tracks.len() >= MIX_IS_FULL
        || (saved.checked_at > 0 && now.saturating_sub(saved.checked_at) < MIX_RECHECK_SECS)
}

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
    let saved = mixes()
        .get(&clean_artist(artist).to_lowercase())
        .map(|m| m.tracks.clone());
    match saved {
        Some(saved) => merge_unique(seeds.into_iter().chain(saved), MIX_SIZE),
        None => merge_unique(seeds, MIX_SIZE),
    }
}

fn has_full_mix(key: &str) -> bool {
    let now = now_secs();
    mixes()
        .get(key)
        .is_some_and(|saved| is_mix_fresh(saved, now))
}

/// Giữ `seeds` ở đầu, rồi lấy lần lượt mỗi nghệ sĩ một bài từ mix đã lưu. Không gọi mạng.
pub fn cached_group_mix(artists: &[String], seeds: Vec<TrackItem>) -> Vec<TrackItem> {
    let mut keys: Vec<String> = Vec::new();
    for artist in artists {
        let key = clean_artist(artist).to_lowercase();
        if !key.is_empty() && !keys.contains(&key) {
            keys.push(key);
        }
    }
    let lists: Vec<Vec<TrackItem>> = {
        let guard = mixes();
        keys.iter()
            .filter_map(|k| guard.get(k).map(|m| m.tracks.clone()))
            .filter(|tracks| !tracks.is_empty())
            .collect()
    };
    let mut interleaved = Vec::new();
    let max_len = lists.iter().map(Vec::len).max().unwrap_or(0);
    for idx in 0..max_len {
        for list in &lists {
            if let Some(track) = list.get(idx) {
                interleaved.push(track.clone());
            }
        }
    }
    merge_unique(seeds.into_iter().chain(interleaved), MIX_SIZE)
}

/// Như trên, nhưng tìm trước mix còn thiếu của tối đa ba nghệ sĩ đầu.
pub async fn group_mix(artists: &[String], seeds: Vec<TrackItem>) -> Vec<TrackItem> {
    let mut targets: Vec<String> = Vec::new();
    for artist in artists {
        let cleaned = clean_artist(artist);
        if cleaned.is_empty() {
            continue;
        }
        let key = cleaned.to_lowercase();
        if !targets.iter().any(|t| t.to_lowercase() == key) {
            targets.push(cleaned);
        }
        if targets.len() >= 3 {
            break;
        }
    }
    let missing: Vec<String> = targets
        .into_iter()
        .filter(|name| !has_full_mix(&name.to_lowercase()))
        .collect();
    if !missing.is_empty() {
        let mut searches = tokio::task::JoinSet::new();
        for name in missing {
            searches.spawn(async move {
                let _ = artist_mix(&name, Vec::new()).await;
            });
        }
        while searches.join_next().await.is_some() {}
    }
    cached_group_mix(artists, seeds)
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
    let by_artist = |t: &TrackItem| is_by(t, artist);
    own.retain(|t| is_single_song(t) && by_artist(t));
    related.retain(is_single_song);
    // `sort_by_key` giữ thứ tự cũ, nên bài hợp nhất của đài vẫn đứng trước.
    related.sort_by_key(by_artist);
    merge_unique(
        seeds
            .into_iter()
            .chain(own.into_iter().take(22))
            .chain(related.into_iter().take(12)),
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
    let top_query = format!("{artist} top songs official audio");
    let (mut own, top_own) = tokio::join!(search(&artist), search(&top_query));
    own.extend(top_own);
    own.retain(|t| is_by(t, &artist));
    // Không có bài nào của chính nghệ sĩ nghĩa là mạng hỏng giữa chừng, đừng ghi đè mix đã lưu.
    if own.is_empty() {
        return cached_artist_mix(&artist, seeds);
    }
    let related = radio(&own[0]).await;
    // Lưu mix không kèm `seeds`, để bài của người khác trong Daily Mix không lọt vào mix nghệ sĩ.
    let saved_tracks = build_mix(&artist, Vec::new(), own, related);
    let json = {
        let mut mixes = mixes();
        mixes.insert(
            key,
            SavedMix {
                tracks: saved_tracks.clone(),
                checked_at: now_secs(),
            },
        );
        serde_json::to_string(&*mixes)
    };
    if let Ok(json) = json {
        let _ = local_store::save(MIX_DOCUMENT, &json);
    }
    merge_unique(seeds.into_iter().chain(saved_tracks), MIX_SIZE)
}

/// Tìm sẵn mix cho các nghệ sĩ xuất hiện nhiều nhất trong `library`.
pub async fn prepare_artist_mixes(library: Vec<TrackItem>) {
    let mut artists: Vec<(String, Vec<TrackItem>)> = Vec::new();
    for track in library {
        let name = clean_artist(&track.artist);
        // Kênh đăng lại nhạc không phải nghệ sĩ, trừ khi tên kênh có trong tên bài.
        let channel = track.album == PLAIN_VIDEO && !track.title.to_lowercase().contains(&name.to_lowercase());
        if name.is_empty() || channel {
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
            ["Em Là", "Waiting For You", "Open Your Eyes ft. Onionn", "Quên Anh Đi"]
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

    #[test]
    fn thirty_found_songs_yield_at_least_twenty_in_mix() {
        let own: Vec<TrackItem> = (0..30)
            .map(|i| track(&format!("Bài {i}"), "Vũ.", 210))
            .collect();
        let mix = build_mix("Vũ.", Vec::new(), own, Vec::new());
        assert!(mix.len() >= MIX_IS_FULL, "len={}", mix.len());
        assert!(mix.len() <= MIX_SIZE);
    }

    #[test]
    fn saved_mix_freshness_respects_seven_day_window() {
        let now = 1_800_000_000;
        let nine = (0..9)
            .map(|i| track(&format!("Song {i}"), "Indie", 200))
            .collect::<Vec<_>>();
        assert!(is_mix_fresh(&SavedMix { tracks: nine.clone(), checked_at: now - 60 }, now));
        assert!(!is_mix_fresh(
            &SavedMix { tracks: nine.clone(), checked_at: now - MIX_RECHECK_SECS - 1 },
            now,
        ));
        assert!(!is_mix_fresh(&SavedMix { tracks: nine, checked_at: 0 }, now));
        let twenty = (0..20)
            .map(|i| track(&format!("Song {i}"), "Full", 200))
            .collect::<Vec<_>>();
        assert!(is_mix_fresh(&SavedMix { tracks: twenty, checked_at: 0 }, now));
    }

    #[test]
    fn cached_group_mix_interleaves_artists_without_duplicates_and_keeps_seeds() {
        {
            let mut guard = mixes();
            guard.insert(
                "alpha".to_string(),
                SavedMix {
                    tracks: vec![
                        track("A1", "Alpha", 200),
                        track("Shared", "Alpha", 200),
                        track("A2", "Alpha", 200),
                    ],
                    checked_at: now_secs(),
                },
            );
            guard.insert(
                "beta".to_string(),
                SavedMix {
                    tracks: vec![
                        track("B1", "Beta", 200),
                        track("Shared", "Alpha", 200),
                        track("B2", "Beta", 200),
                    ],
                    checked_at: now_secs(),
                },
            );
        }
        let seed = track("SeedSong", "Gamma", 200);
        let result = cached_group_mix(
            &["Alpha".to_string(), "Beta".to_string()],
            vec![seed.clone()],
        );
        let titles: Vec<_> = result.iter().map(|t| t.title.as_str()).collect();
        assert_eq!(titles, ["SeedSong", "A1", "B1", "Shared", "A2", "B2"]);
        // Saved mixes themselves never contain the seed from another artist.
        let guard = mixes();
        assert!(!guard["alpha"].tracks.iter().any(|t| t.title == "SeedSong"));
    }

    #[test]
    fn a_similar_name_is_not_the_same_artist() {
        assert!(is_by(&track("Bước Qua Nhau", "Vũ", 200), "Vũ."));
        assert!(is_by(&track("Come My Way", "Sơn Tùng M-TP & Tyga", 200), "Sơn Tùng M-TP"));
        assert!(!is_by(&track("Buồn", "Vũ Duy Khánh", 200), "Vũ."));
    }

    #[tokio::test]
    #[ignore = "gọi YouTube thật"]
    async fn live_look() {
        for name in ["Sơn Tùng M-TP", "Vũ.", "Taylor Swift", "Chà Là Chill"] {
            let mix = artist_mix(name, Vec::new()).await;
            println!("\nMIX {name}: {}", mix.len());
            mix.iter().for_each(|t| println!("   {} | {}", t.title, t.artist));
        }
        let mut seed = track("Nơi Này Có Anh", "Sơn Tùng M-TP", 260);
        seed.id = "am_1".into();
        println!("\nRELATED");
        related_tracks(&seed, &[]).await.iter().for_each(|t| println!("   {} | {}", t.title, t.artist));
        for query in ["sơn tùng", "love", "nhạc ấn độ hindi", "noi nay co anh", "see tình cover"] {
            println!("\nALL {query}");
            for t in sources::search_all_sources(query, "all").await.unwrap().iter().take(16) {
                println!("   {:?} {} | {} | {}", t.source, t.title, t.artist, t.album);
            }
        }
    }
}
