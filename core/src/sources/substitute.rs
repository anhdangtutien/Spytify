//! Tìm bản khác của cùng một bài khi nguồn gốc không phát được.

use crate::lyrics::{compare_key, lyric_queries};
use crate::models::{SearchResultItem, TrackItem, TrackSource};
use crate::sources::youtube::is_instrumental_title;

/// Lệch quá số giây này thì nhiều khả năng là bản dựng khác.
const MAX_GAP_SECS: u64 = 12;
/// Mỗi nguồn chỉ thử vài bản, để nguồn đang hỏng không chiếm hết lượt.
const PER_SOURCE: usize = 2;
const MAX_CANDIDATES: usize = 4;

/// Các kiểu bản dựng nghe khác hẳn bài gốc.
const ALTERED: [&str; 18] = [
    "live", "cover", "remix", "slowed", "sped", "nightcore", "karaoke", "instrumental", "reverb",
    "8d", "acoustic", "piano", "guitar", "mashup", "remake", "loop", "reaction", "tutorial",
];

fn words(text: &str) -> Vec<String> {
    text.to_lowercase()
        .split(|c: char| !c.is_alphanumeric())
        .filter(|word| !word.is_empty())
        .map(str::to_string)
        .collect()
}

/// Tách "A × B ft. C" thành từng nghệ sĩ.
fn artist_keys(artist: &str) -> Vec<String> {
    let mut text = format!(" {} ", artist.to_lowercase());
    for separator in ["×", ",", "&", ";", "/", " x ", " ft. ", " ft ", " feat. ", " feat ", " and "] {
        text = text.replace(separator, "\n");
    }
    text.lines()
        .map(compare_key)
        .filter(|key| key.chars().count() >= 2)
        .collect()
}

/// Điểm khớp, càng nhỏ càng tốt. `None` nếu là bài khác hoặc bản dựng khác.
fn score(track: &TrackItem, queries: &[(String, String)], item: &SearchResultItem) -> Option<u64> {
    if item.url_or_id == track.path_or_url {
        return None;
    }
    if is_instrumental_title(&track.title) && !is_instrumental_title(&item.title) {
        return None;
    }
    let original = words(&track.title);
    if words(&item.title)
        .iter()
        .any(|word| ALTERED.contains(&word.as_str()) && !original.contains(word))
    {
        return None;
    }
    let gap = if track.duration_secs > 0 && item.duration_secs > 0 {
        track.duration_secs.abs_diff(item.duration_secs)
    } else {
        MAX_GAP_SECS
    };
    if gap > MAX_GAP_SECS {
        return None;
    }
    let title = compare_key(&item.title);
    let credits = format!("{title}{}", compare_key(&item.artist));
    let same_song = queries.iter().any(|(name, artist)| {
        let name = compare_key(name);
        !name.is_empty()
            && title.contains(&name)
            && artist_keys(artist).iter().any(|key| credits.contains(key))
    });
    if !same_song {
        return None;
    }
    // Nguồn vừa lỗi thường lỗi tiếp, nên ưu tiên nguồn khác khi hai bản ngang nhau.
    let penalty = if item.source == track.source && !is_same_upload(track, item) {
        5
    } else {
        0
    };
    Some(gap + penalty)
}

/// Đúng bản đã chọn nhưng có link mới, ví dụ link Audius cũ đã hết hạn.
fn is_same_upload(track: &TrackItem, item: &SearchResultItem) -> bool {
    item.source == track.source
        && item.title == track.title
        && item.artist == track.artist
        && item.duration_secs.abs_diff(track.duration_secs) <= 1
}

pub(crate) fn rank(track: &TrackItem, found: Vec<SearchResultItem>) -> Vec<Substitute> {
    let queries = lyric_queries(&track.title, &track.artist);
    let mut scored: Vec<(u64, SearchResultItem)> = found
        .into_iter()
        .filter_map(|item| {
            if is_same_upload(track, &item) && item.url_or_id != track.path_or_url {
                return Some((0, item));
            }
            score(track, &queries, &item).map(|points| (points + 1, item))
        })
        .collect();
    scored.sort_by_key(|(points, _)| *points);

    let mut picked: Vec<Substitute> = Vec::new();
    for (_, item) in scored {
        let taken = picked.iter().filter(|sub| sub.track.source == item.source).count();
        let repeated = picked.iter().any(|sub| sub.track.path_or_url == item.url_or_id);
        if taken >= PER_SOURCE || repeated {
            continue;
        }
        picked.push(Substitute {
            same_upload: is_same_upload(track, &item),
            track: TrackItem {
                path_or_url: item.url_or_id,
                source: item.source,
                duration_secs: item.duration_secs,
                title: item.title,
                artist: item.artist,
                ..track.clone()
            },
        });
        if picked.len() == MAX_CANDIDATES {
            break;
        }
    }
    picked
}

pub struct Substitute {
    pub track: TrackItem,
    /// Chỉ là link mới của đúng bản đã chọn, không phải bản khác.
    pub same_upload: bool,
}

/// Các bản nên thử thay cho `track`, khớp nhất đứng đầu. Rỗng khi không có bản nào đủ giống.
pub async fn find_substitutes(track: &TrackItem) -> Vec<Substitute> {
    let Some((title, artist)) = lyric_queries(&track.title, &track.artist).into_iter().next()
    else {
        return Vec::new();
    };
    let query = format!("{artist} {title}");
    let mut found = super::search_all_sources(query.trim(), "all")
        .await
        .unwrap_or_default();
    if track.source == TrackSource::Audius {
        // Tìm thêm theo tên nguyên văn để lấy lại link mới của đúng bản này.
        found.extend(
            super::audius::search_audius(&track.title)
                .await
                .unwrap_or_default(),
        );
    }
    rank(track, found)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn track(title: &str, artist: &str, duration_secs: u64, source: TrackSource) -> TrackItem {
        TrackItem {
            id: "t".to_string(),
            title: title.to_string(),
            artist: artist.to_string(),
            album: String::new(),
            duration_secs,
            path_or_url: "old".to_string(),
            cover_art: None,
            source,
            file_size_bytes: None,
        }
    }

    fn found(title: &str, artist: &str, secs: u64, source: TrackSource, url: &str) -> SearchResultItem {
        SearchResultItem {
            title: title.to_string(),
            artist: artist.to_string(),
            album: String::new(),
            duration_secs: secs,
            source,
            url_or_id: url.to_string(),
            thumbnail: None,
        }
    }

    fn urls(subs: &[Substitute]) -> Vec<&str> {
        subs.iter().map(|sub| sub.track.path_or_url.as_str()).collect()
    }

    #[test]
    fn picks_the_same_song_and_skips_other_versions() {
        let broken = track(
            "DAOKO × Kenshi Yonezu - Fireworks",
            "Miaki",
            293,
            TrackSource::Audius,
        );
        let picked = rank(
            &broken,
            vec![
                found("Fireworks (Piano Cover)", "Kenshi Yonezu", 290, TrackSource::YouTube, "piano"),
                found("Katy Perry - Firework", "KatyPerryVEVO", 293, TrackSource::YouTube, "katy"),
                found("DAOKO x Kenshi Yonezu - Fireworks", "Music", 480, TrackSource::YouTube, "long"),
                found("Fireworks", "DAOKO", 290, TrackSource::YouTube, "good"),
            ],
        );
        assert_eq!(urls(&picked), ["good"]);
        assert!(!picked[0].same_upload);
        assert_eq!(picked[0].track.id, "t");
    }

    #[test]
    fn a_fresh_link_of_the_same_upload_comes_first() {
        let broken = track("Night Drive", "Miaki", 200, TrackSource::Audius);
        let picked = rank(
            &broken,
            vec![
                found("Night Drive", "Miaki", 200, TrackSource::YouTube, "yt"),
                found("Night Drive", "Miaki", 200, TrackSource::Audius, "new-link"),
            ],
        );
        assert_eq!(urls(&picked), ["new-link", "yt"]);
        assert!(picked[0].same_upload && !picked[1].same_upload);
    }

    #[test]
    fn keeps_a_live_version_only_when_the_original_is_live() {
        let live = track("Do I Wanna Know? (Live)", "Arctic Monkeys", 263, TrackSource::YouTube);
        let studio = track("Do I Wanna Know?", "Arctic Monkeys", 263, TrackSource::YouTube);
        let result = || {
            vec![found(
                "Arctic Monkeys - Do I Wanna Know? (Live)",
                "x",
                265,
                TrackSource::SoundCloud,
                "sc",
            )]
        };
        assert_eq!(rank(&live, result()).len(), 1);
        assert!(rank(&studio, result()).is_empty());
    }

    #[test]
    fn an_instrumental_is_never_replaced_by_the_version_with_vocals() {
        let beat = track("Chăm Hoa (Instrumental)", "MONO", 200, TrackSource::YouTube);
        let picked = rank(
            &beat,
            vec![
                found("Chăm Hoa", "MONO", 200, TrackSource::YouTube, "vocals"),
                found("Chăm Hoa Instrumental", "MONO", 201, TrackSource::YouTube, "beat"),
            ],
        );
        assert!(!urls(&picked).contains(&"vocals"));
    }
}
