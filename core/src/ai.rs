//! Gợi ý nhạc từ máy chủ AI. Chỉ tài khoản được dùng thử mới gửi tên bài đi,
//! và chỗ gọi luôn có cách tìm cũ để dùng khi AI không trả lời.

use crate::album_sync::call_as;
use crate::cloud_auth::library_owner;
use crate::library_db::LibraryDb;
use crate::models::{SearchResultItem, TrackItem, TrackSource};
use crate::song_match::{is_single_song, words};
use crate::sources;
use serde_json::{json, Value};
use std::sync::{Mutex, PoisonError};
use std::time::{Duration, Instant};
use tokio::time::timeout;

const PATH: &str = "/api/ai";
/// Số bài vừa nghe gửi kèm để AI hiểu gu.
const RECENT: usize = 9;
/// Tìm dư vài bài, vì có bài không thấy bản phát phù hợp.
const LOOKED_UP: usize = 12;
const ASK_TIMEOUT: Duration = Duration::from_secs(6);
const SEARCH_TIMEOUT: Duration = Duration::from_secs(8);
/// Máy chủ lỗi thì nghỉ một lúc, để mỗi lần đổi bài khỏi phải chờ.
const PAUSE: Duration = Duration::from_secs(10 * 60);

struct Access {
    owner: String,
    allowed: bool,
    /// `None` là giữ câu trả lời tới khi tắt app hoặc đổi tài khoản.
    until: Option<Instant>,
}

static ACCESS: Mutex<Option<Access>> = Mutex::new(None);

fn remember(owner: &str, allowed: bool, until: Option<Instant>) {
    *ACCESS.lock().unwrap_or_else(PoisonError::into_inner) =
        Some(Access { owner: owner.to_string(), allowed, until });
}

/// Hỏi máy chủ một lần cho mỗi tài khoản. Câu hỏi này không kèm bài hát nào.
async fn allowed(owner: &str) -> bool {
    if let Some(access) = &*ACCESS.lock().unwrap_or_else(PoisonError::into_inner) {
        if access.owner == owner && access.until.is_none_or(|until| Instant::now() < until) {
            return access.allowed;
        }
    }
    match timeout(ASK_TIMEOUT, call_as(owner, PATH, &json!({ "action": "status" }))).await {
        Ok(Ok((200, body))) => {
            let allowed = body["enabled"] == true;
            remember(owner, allowed, None);
            allowed
        }
        _ => {
            remember(owner, false, Some(Instant::now() + PAUSE));
            false
        }
    }
}

/// Bài trong máy là riêng tư, còn SoundCloud không cho đưa nội dung của họ vào AI.
fn can_be_sent(track: &TrackItem) -> bool {
    matches!(track.source, TrackSource::YouTube | TrackSource::Audius | TrackSource::Catalog)
        // Chỗ gọi có thể không biết nguồn thật, nhưng mã bài luôn mang tên nguồn.
        && ["yt_", "aud_", "cat_"].iter().any(|prefix| track.id.starts_with(prefix))
}

fn names(tracks: &[TrackItem]) -> Vec<Value> {
    tracks
        .iter()
        .filter(|t| can_be_sent(t))
        .map(|t| json!({ "title": t.title, "artist": t.artist }))
        .collect()
}

/// Bản phát đúng bài và đúng nghệ sĩ, bỏ qua tuyển tập và bản dài hàng giờ.
fn best_upload(found: &[SearchResultItem], title: &str, artist: &str) -> Option<TrackItem> {
    let (title, artist) = (words(title), words(artist));
    found.iter().map(SearchResultItem::to_track_item).find(|track| {
        let in_title = words(&track.title);
        let in_artist = words(&track.artist).concat();
        is_single_song(track)
            && title.iter().all(|word| in_title.contains(word))
            // Tên kênh hay viết liền, như "WrenEvansOfficial".
            && (artist.iter().all(|word| in_title.contains(word))
                || in_artist.contains(&artist.concat()))
    })
}

/// Bài AI chọn cho `seed`, đã tìm được bản phát. Rỗng thì chỗ gọi dùng cách cũ.
pub async fn related_tracks(seed: &TrackItem, already: &[TrackItem]) -> Vec<TrackItem> {
    let owner = library_owner();
    if owner.is_empty() || !can_be_sent(seed) || !allowed(&owner).await {
        return Vec::new();
    }
    let recent = LibraryDb::open_default().and_then(|db| db.get_history(RECENT)).unwrap_or_default();
    let mut seeds = names(std::slice::from_ref(seed));
    seeds.extend(names(&recent).into_iter().filter(|song| *song != seeds[0]).collect::<Vec<_>>());
    let body = json!({ "action": "recommend", "seeds": seeds, "exclude": names(already), "limit": LOOKED_UP });
    let tracks = match timeout(ASK_TIMEOUT, call_as(&owner, PATH, &body)).await {
        Ok(Ok((200, answer))) => answer["tracks"].as_array().cloned().unwrap_or_default(),
        Ok(Ok((403, _))) => {
            remember(&owner, false, None);
            return Vec::new();
        }
        _ => {
            remember(&owner, false, Some(Instant::now() + PAUSE));
            return Vec::new();
        }
    };

    let mut searches = tokio::task::JoinSet::new();
    for (place, track) in tracks.into_iter().take(LOOKED_UP).enumerate() {
        searches.spawn(async move {
            let (title, artist) = (track["title"].as_str()?, track["artist"].as_str()?);
            let query = format!("{artist} {title}");
            let found = timeout(SEARCH_TIMEOUT, sources::search_all_sources(&query, "youtube")).await.ok()?.ok()?;
            Some((place, best_upload(&found, title, artist)?))
        });
    }
    let mut picked: Vec<(usize, TrackItem)> = searches.join_all().await.into_iter().flatten().collect();
    picked.sort_by_key(|(place, _)| *place);
    picked.into_iter().map(|(_, track)| track).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn result(title: &str, artist: &str, duration_secs: u64) -> SearchResultItem {
        SearchResultItem {
            title: title.into(),
            artist: artist.into(),
            album: String::new(),
            duration_secs,
            source: TrackSource::YouTube,
            url_or_id: title.into(),
            thumbnail: None,
        }
    }

    #[test]
    fn the_upload_must_be_the_same_song_by_the_same_artist() {
        let found = [
            result("Từng Quen (cover)", "Ai Đó", 200),
            result("Từng Quen 1 giờ", "Wren Evans", 3600),
            result("Khác Hẳn", "Wren Evans", 200),
            result("Từng Quen (Official MV)", "WrenEvansOfficial", 180),
        ];
        assert_eq!(best_upload(&found, "Từng Quen", "Wren Evans").unwrap().artist, "WrenEvansOfficial");
        assert!(best_upload(&found[..3], "Từng Quen", "Wren Evans").is_none());
        let by_label = [result("Wren Evans - Từng Quen", "Kênh Nhạc", 180)];
        assert!(best_upload(&by_label, "Từng Quen", "Wren Evans").is_some());
    }

    #[test]
    fn local_files_and_soundcloud_are_never_sent() {
        let track = |id: &str, source| TrackItem { id: id.into(), source, ..result("A", "B", 100).to_track_item() };
        let sent = names(&[
            track("loc_1", TrackSource::Local),
            track("sc_1", TrackSource::SoundCloud),
            // Giao diện đôi khi ghi nguồn YouTube cho mọi bài đang phát.
            track("sc_2", TrackSource::YouTube),
            track("loc_2", TrackSource::YouTube),
            track("yt_1", TrackSource::YouTube),
        ]);
        assert_eq!(sent.len(), 1);
    }
}
