//! Bảng xếp hạng cho mục "Đang thịnh hành".

use crate::models::{TrackItem, TrackSource};
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::sync::{Mutex, OnceLock};
use std::time::Duration;

/// Ít bài hơn mức này thì thử thêm bảng iTunes.
const ENOUGH_SONGS: usize = 10;
/// Bảng xếp hạng của Apple và iTunes không ghi độ dài bài.
const UNKNOWN_DURATION_SECS: u64 = 210;

enum Source {
    /// Đường dẫn trong API Deezer.
    Deezer(String),
    /// Mã quốc gia của bảng Apple Music.
    Country(&'static str),
}

fn source_for(mood: &str) -> Option<Source> {
    let chart = |genre: u32| Source::Deezer(format!("chart/{genre}/tracks?limit=25"));
    let playlist = |id: u64| Source::Deezer(format!("playlist/{id}/tracks?limit=50"));
    Some(match mood {
        "US-UK" => Source::Country("us"),
        "UK Top 40" => Source::Country("gb"),
        "V-Pop" => Source::Country("vn"),
        "Pop Hits" => chart(132),
        "Rap / Hip-Hop" => chart(116),
        "R&B / Soul" => chart(165),
        "EDM" => chart(113),
        "Rock / Indie" => chart(152),
        // Deezer không có bảng cho các loại này, hoặc bảng lẫn thể loại khác,
        // nên dùng danh sách do biên tập viên Deezer chọn.
        "K-Pop" => playlist(4096400722),
        "J-Pop" => playlist(6049895724),
        "Latin" => playlist(178699142),
        "Acoustic" => playlist(9346933942),
        "Lo-fi Chill" => playlist(3338949242),
        "Ballad" => playlist(8963847442),
        _ => return None,
    })
}

/// Có chữ chỉ tiếng Việt mới dùng. Bỏ qua á, ê, õ... vì tiếng Pháp, Bồ cũng có.
pub(crate) fn is_vietnamese(text: &str) -> bool {
    text.to_lowercase()
        .chars()
        .any(|c| "ăđĩũơư".contains(c) || ('\u{1ea0}'..='\u{1ef9}').contains(&c))
}

/// Bảng của Việt Nam lẫn cả K-Pop và nhạc Âu Mỹ. Giữ bài có tên hoặc ca sĩ viết
/// bằng tiếng Việt, và bài khác của chính những ca sĩ đó.
fn keep_vietnamese(tracks: Vec<TrackItem>) -> Vec<TrackItem> {
    let artists: HashSet<String> = tracks
        .iter()
        .filter(|t| is_vietnamese(&t.title) || is_vietnamese(&t.artist))
        .map(|t| t.artist.to_lowercase())
        .collect();
    tracks
        .into_iter()
        .filter(|t| artists.contains(&t.artist.to_lowercase()))
        .collect()
}

fn chart_track(id: String, title: &str, artist: &str, mood: &str) -> TrackItem {
    TrackItem {
        id,
        title: title.to_string(),
        artist: artist.to_string(),
        album: mood.to_string(),
        duration_secs: UNKNOWN_DURATION_SECS,
        path_or_url: format!("am_resolve:{title} {artist}"),
        cover_art: None,
        source: TrackSource::YouTube,
        file_size_bytes: None,
    }
}

fn parse_deezer(body: &Value, mood: &str) -> Vec<TrackItem> {
    let mut entries: Vec<&Value> = body["data"].as_array().into_iter().flatten().collect();
    if mood == "Ballad" {
        entries.sort_by_key(|entry| std::cmp::Reverse(entry["rank"].as_u64().unwrap_or(0)));
    }
    let mut seen = HashSet::new();
    entries
        .into_iter()
        .filter_map(|entry| {
            let title = entry["title"].as_str()?;
            let artist = entry["artist"]["name"].as_str()?;
            if !seen.insert(format!("{title} {artist}").to_lowercase()) {
                return None;
            }
            Some(TrackItem {
                duration_secs: entry["duration"].as_u64().unwrap_or(UNKNOWN_DURATION_SECS),
                cover_art: entry["album"]["cover_big"].as_str().map(str::to_string),
                ..chart_track(format!("dz_{}", entry["id"]), title, artist, mood)
            })
        })
        .collect()
}

/// Đổi ảnh bìa nhỏ như ".../100x100bb.jpg" sang cỡ lớn.
fn large_artwork(raw: &str) -> Option<String> {
    let raw = raw.trim();
    if !raw.starts_with("https://") && !raw.starts_with("http://") {
        return None;
    }
    let digits = |s: &str| !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit());
    let resized = raw.rsplit_once('/').and_then(|(base, file)| {
        let (size, ext) = file.rsplit_once('.')?;
        let (w, h) = size.strip_suffix("bb").unwrap_or(size).split_once('x')?;
        (digits(w) && digits(h) && ["jpg", "png", "webp"].contains(&ext))
            .then(|| format!("{base}/600x600bb.jpg"))
    });
    Some(resized.unwrap_or_else(|| raw.to_string()))
}

fn apple_track(id: &str, title: &str, artist: &str, art: Option<&str>, mood: &str) -> TrackItem {
    let (title, artist) = (title.trim(), artist.trim());
    let id = if id.is_empty() {
        format!("am_{title}_{artist}")
    } else {
        format!("am_{id}")
    };
    TrackItem {
        cover_art: art.and_then(large_artwork),
        ..chart_track(id, title, artist, mood)
    }
}

/// Bảng nghe nhiều của Apple Music.
fn parse_apple_music(body: &Value, mood: &str) -> Vec<TrackItem> {
    body["feed"]["results"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|entry| {
            Some(apple_track(
                entry["id"].as_str().unwrap_or(""),
                entry["name"].as_str()?,
                entry["artistName"].as_str()?,
                entry["artworkUrl100"].as_str(),
                mood,
            ))
        })
        .collect()
}

/// Bảng bán chạy của iTunes, dùng khi không lấy được bảng Apple Music.
fn parse_itunes(body: &Value, mood: &str) -> Vec<TrackItem> {
    body["feed"]["entry"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|entry| {
            let art = entry["im:image"].as_array().and_then(|images| images.last());
            Some(apple_track(
                entry["id"]["attributes"]["im:id"].as_str().unwrap_or(""),
                entry["im:name"]["label"].as_str()?,
                entry["im:artist"]["label"].as_str()?,
                art.and_then(|image| image["label"].as_str()),
                mood,
            ))
        })
        .collect()
}

async fn get_json(client: &reqwest::Client, url: &str) -> Value {
    let response = async { client.get(url).send().await?.error_for_status()?.json().await };
    response.await.unwrap_or(Value::Null)
}

fn cache() -> &'static Mutex<HashMap<String, Vec<TrackItem>>> {
    static CACHE: OnceLock<Mutex<HashMap<String, Vec<TrackItem>>>> = OnceLock::new();
    CACHE.get_or_init(Mutex::default)
}

/// Bài của một mục, rỗng khi không tải được. Bảng đã tải được giữ tới khi tắt app.
pub async fn fetch_chart(mood: &str) -> Vec<TrackItem> {
    if let Some(saved) = cache().lock().ok().and_then(|charts| charts.get(mood).cloned()) {
        return saved;
    }
    let Ok(client) = reqwest::Client::builder()
        .user_agent("Spytify")
        .connect_timeout(Duration::from_secs(8))
        .timeout(Duration::from_secs(12))
        .build()
    else {
        return Vec::new();
    };
    let tracks = match source_for(mood) {
        None => Vec::new(),
        Some(Source::Deezer(path)) => {
            parse_deezer(&get_json(&client, &format!("https://api.deezer.com/{path}")).await, mood)
        }
        Some(Source::Country(country)) => {
            let clean = |all| if mood == "V-Pop" { keep_vietnamese(all) } else { all };
            let url = format!(
                "https://rss.applemarketingtools.com/api/v2/{country}/music/most-played/100/songs.json"
            );
            let apple = clean(parse_apple_music(&get_json(&client, &url).await, mood));
            if apple.len() >= ENOUGH_SONGS {
                apple
            } else {
                let url = format!("https://itunes.apple.com/{country}/rss/topsongs/limit=100/json");
                let itunes = clean(parse_itunes(&get_json(&client, &url).await, mood));
                if itunes.len() > apple.len() { itunes } else { apple }
            }
        }
    };
    if !tracks.is_empty() {
        if let Ok(mut charts) = cache().lock() {
            charts.insert(mood.to_string(), tracks.clone());
        }
    }
    tracks
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn v_pop_keeps_only_vietnamese_songs() {
        let song = |title: &str, artist: &str| json!({"id": title, "name": title, "artistName": artist});
        let body = json!({"feed": {"results": [
            song("Nơi Này Có Anh", "Sơn Tùng M-TP"),
            song("Christmas Love", "Jimin"),
            song("Chăm Hoa", "MONO"),
            song("Waiting For You", "MONO"),
            song("Pelo Suelto É Você", "João"),
            song("Người Im Lặng Gặp Người Hay Nói", "HIEUTHUHAI"),
        ]}});
        let kept = keep_vietnamese(parse_apple_music(&body, "V-Pop"));
        let titles: Vec<_> = kept.iter().map(|t| t.title.as_str()).collect();
        assert_eq!(
            titles,
            ["Nơi Này Có Anh", "Chăm Hoa", "Waiting For You", "Người Im Lặng Gặp Người Hay Nói"]
        );
    }

    #[test]
    fn reads_the_itunes_chart() {
        let body = json!({"feed": {"entry": [
            {
                "im:name": {"label": "Golden"},
                "im:artist": {"label": "HUNTR/X"},
                "im:image": [{"label": "https://a/55x55bb.png"}, {"label": "https://a/170x170bb.png"}],
                "id": {"attributes": {"im:id": "7"}},
            },
            {"im:name": "hỏng"},
        ]}});
        let chart = parse_itunes(&body, "US-UK");
        assert_eq!(chart.len(), 1);
        assert_eq!((chart[0].id.as_str(), chart[0].title.as_str()), ("am_7", "Golden"));
        assert_eq!(chart[0].cover_art.as_deref(), Some("https://a/600x600bb.jpg"));
        assert!(parse_itunes(&Value::Null, "US-UK").is_empty());
    }

    #[test]
    fn reads_deezer_charts_and_drops_repeated_songs() {
        let song = |id: u64, rank: u64| {
            json!({
                "id": id, "title": format!("Bài {}", id % 2), "rank": rank, "duration": 200,
                "artist": {"name": "Ca sĩ"}, "album": {"cover_big": "https://img"},
            })
        };
        let body = json!({"data": [song(1, 5), song(2, 9), song(3, 7)]});
        let ids = |mood: &str| -> Vec<String> {
            parse_deezer(&body, mood).into_iter().map(|t| t.id).collect()
        };
        assert_eq!(ids("EDM"), ["dz_1", "dz_2"]);
        assert_eq!(ids("Ballad"), ["dz_2", "dz_3"]);
        assert!(parse_deezer(&json!({"error": 1}), "EDM").is_empty());
    }

    #[tokio::test]
    #[ignore = "cần mạng"]
    async fn live_charts_return_songs() {
        for mood in ["V-Pop", "US-UK", "K-Pop", "EDM", "Ballad"] {
            let chart = fetch_chart(mood).await;
            println!("{mood}: {} {:?}", chart.len(), chart.first().map(|t| (&t.title, &t.artist)));
            assert!(chart.len() >= 5, "{mood}");
        }
    }
}
