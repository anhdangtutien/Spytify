use super::{search_together, within};
use crate::artist_albums::folded_words;
use crate::i18n::tr;
use crate::models::{SearchResultItem, TrackSource};
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

#[derive(Debug, Clone)]
pub struct YoutubeAudioStream {
    pub stream_url: Option<String>,
    pub resolved_video_id: String,
    pub duration_secs: u64,
}

fn youtube_stream_cache() -> &'static Mutex<HashMap<String, (String, u64, Instant)>> {
    static CACHE: OnceLock<Mutex<HashMap<String, (String, u64, Instant)>>> = OnceLock::new();
    CACHE.get_or_init(|| Mutex::new(HashMap::new()))
}

fn cached_youtube_stream(video_id: &str) -> Option<YoutubeAudioStream> {
    let cache = youtube_stream_cache().lock().ok()?;
    let (url, duration, resolved_at) = cache.get(video_id)?;
    if resolved_at.elapsed() > Duration::from_secs(20 * 60) {
        return None;
    }
    Some(YoutubeAudioStream {
        stream_url: Some(url.clone()),
        resolved_video_id: video_id.to_string(),
        duration_secs: *duration,
    })
}

/// Link đã lưu bị lỗi giữa chừng thì lần mở sau phải xin link mới.
pub(crate) fn forget_youtube_stream(video: &str) {
    if let Ok(mut cache) = youtube_stream_cache().lock() {
        cache.remove(&extract_clean_video_id(video));
    }
}

fn remember_youtube_stream(video_id: &str, stream: &YoutubeAudioStream) {
    let Some(url) = stream.stream_url.as_ref() else {
        return;
    };
    if video_id.trim().is_empty() {
        return;
    }
    if let Ok(mut cache) = youtube_stream_cache().lock() {
        cache.insert(
            video_id.to_string(),
            (url.clone(), stream.duration_secs, Instant::now()),
        );
        if cache.len() > 96 {
            let oldest = cache
                .iter()
                .min_by_key(|(_, (_, _, at))| *at)
                .map(|(key, _)| key.clone());
            if let Some(key) = oldest {
                cache.remove(&key);
            }
        }
    }
}

fn current_calendar_year() -> i32 {
    let secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(1_767_225_600);
    let z = secs.div_euclid(86_400) + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365;
    let y = (yoe as i64) + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    (y + if m <= 2 { 1 } else { 0 }) as i32
}

fn is_valid_yt_id(id: &str) -> bool {
    id.len() == 11
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

/// Extracts an 11-character YouTube video ID from a pasted YouTube URL.
pub fn extract_youtube_url_id(input: &str) -> Option<String> {
    let trimmed = input.trim();
    let lower = trimmed.to_ascii_lowercase();
    if !lower.contains("youtube.com/") && !lower.contains("youtu.be/") {
        return None;
    }

    if let Some(pos) = trimmed.find("v=") {
        let candidate = trimmed[pos + 2..]
            .split(&['&', '#', '?', '/'][..])
            .next()
            .unwrap_or("");
        if is_valid_yt_id(candidate) {
            return Some(candidate.to_string());
        }
    }

    for marker in ["youtu.be/", "/shorts/", "/embed/", "/live/", "/v/"] {
        if let Some(pos) = trimmed.find(marker) {
            let candidate = trimmed[pos + marker.len()..]
                .split(&['?', '&', '#', '/'][..])
                .next()
                .unwrap_or("");
            if is_valid_yt_id(candidate) {
                return Some(candidate.to_string());
            }
        }
    }

    None
}

async fn resolve_youtube_url(client: &reqwest::Client, video_id: &str) -> Option<SearchResultItem> {
    let watch_url = format!("https://www.youtube.com/watch?v={video_id}");
    let oembed_url = format!(
        "https://www.youtube.com/oembed?url={}&format=json",
        urlencoding_simple(&watch_url)
    );

    let (oembed_res, watch_res) = tokio::join!(
        async {
            match tokio::time::timeout(
                std::time::Duration::from_secs(5),
                client.get(&oembed_url).send(),
            )
            .await
            {
                Ok(Ok(r)) if r.status().is_success() => r.json::<Value>().await.ok(),
                _ => None,
            }
        },
        async {
            match tokio::time::timeout(
                std::time::Duration::from_secs(5),
                client.get(&watch_url).send(),
            )
            .await
            {
                Ok(Ok(r)) if r.status().is_success() => r.text().await.ok(),
                _ => None,
            }
        }
    );

    let mut title = oembed_res
        .as_ref()
        .and_then(|v| v.get("title").and_then(|s| s.as_str()))
        .map(|s| s.to_string());
    let mut artist = oembed_res
        .as_ref()
        .and_then(|v| v.get("author_name").and_then(|s| s.as_str()))
        .map(|s| s.to_string());
    let mut duration_secs = 210u64;

    if let Some(html) = watch_res {
        if title.is_none() {
            if let Some(start) = html.find("<title>") {
                let after = &html[start + 7..];
                if let Some(end) = after.find("</title>") {
                    let raw_title = after[..end].trim().trim_end_matches(" - YouTube").trim();
                    if !raw_title.is_empty() {
                        title = Some(raw_title.to_string());
                    }
                }
            }
        }
        if html.contains("\"isLiveContent\":true") {
            duration_secs = 0;
        } else if let Some(pos) = html.find("\"lengthSeconds\":\"") {
            let after = &html[pos + 17..];
            if let Some(end) = after.find('"') {
                if let Ok(parsed) = after[..end].parse::<u64>() {
                    if parsed > 0 {
                        duration_secs = parsed;
                    }
                }
            }
        }
    }

    Some(SearchResultItem {
        title: title.unwrap_or_else(|| format!("YouTube ({video_id})")),
        artist: artist.take().unwrap_or_else(|| "YouTube Video".to_string()),
        album: "YouTube Video".to_string(),
        duration_secs,
        source: TrackSource::YouTube,
        url_or_id: video_id.to_string(),
        thumbnail: Some(format!("https://i.ytimg.com/vi/{video_id}/hqdefault.jpg")),
    })
}

/// Ghi ở `album` của video thường, không phải từ kênh nghệ sĩ chính thức.
pub(crate) const PLAIN_VIDEO: &str = "YouTube Audio";

/// Nhạc Ấn Độ hay lẫn vào kết quả của câu tìm chung chung.
fn looks_indian(text: &str) -> bool {
    const WORDS: [&str; 14] = [
        "hindi", "punjabi", "bhojpuri", "bollywood", "tollywood", "telugu", "tamil", "bhangra", "haryanvi", "marathi",
        "malayalam", "kannada", "desi", "indian",
    ];
    text.chars().any(|c| ('\u{900}'..='\u{d7f}').contains(&c))
        || crate::song_match::words(text).iter().any(|word| WORDS.contains(&word.as_str()))
}

/// Bài của nghệ sĩ trước, video kênh khác sau. Bỏ nhạc Ấn Độ khi không tìm nó.
fn songs_first(songs: Vec<SearchResultItem>, videos: Vec<SearchResultItem>, query: &str) -> Vec<SearchResultItem> {
    let (plain, official): (Vec<_>, Vec<_>) = videos.into_iter().partition(|item| item.album == PLAIN_VIDEO);
    let mut mixed = Vec::new();
    let (mut songs, mut official) = (songs.into_iter(), official.into_iter());
    loop {
        let next = [songs.next(), songs.next(), official.next()];
        if next.iter().all(Option::is_none) {
            break;
        }
        mixed.extend(next.into_iter().flatten());
    }
    mixed.extend(plain);
    let wants_indian = looks_indian(query);
    let mut seen = HashSet::new();
    mixed.retain(|item| {
        (wants_indian || !looks_indian(&format!("{} {} {}", item.title, item.artist, item.album)))
            && seen.insert(item.url_or_id.clone())
    });
    mixed
}

/// Chỉ bài hát trên YouTube Music, không lẫn video thường. Dùng cho mix và gợi ý.
pub async fn search_songs(query: &str) -> Result<Vec<SearchResultItem>, String> {
    search_popular(&music_client()?, query).await
}

/// "1,6 Tr lượt phát", "2.8B plays", "305 N lượt phát" thành số lượt nghe.
pub(crate) fn parse_plays(text: &str) -> Option<u64> {
    let text = text.replace('\u{a0}', " ");
    let at = text.find(|c: char| !(c.is_ascii_digit() || c == '.' || c == ','))?;
    let (number, rest) = text.split_at(at);
    let unit = match rest.split_whitespace().next()? {
        "N" | "K" => 1e3,
        "Tr" | "M" => 1e6,
        "T" | "B" => 1e9,
        _ => return number.replace(['.', ','], "").parse().ok(),
    };
    Some((number.replace(',', ".").parse::<f64>().ok()? * unit) as u64)
}

/// Tên bỏ phần trong ngoặc, tách chữ và bỏ dấu, để "LOVE. (feat. Zacari)" khớp "love".
fn title_words(title: &str) -> Vec<String> {
    folded_words(title.split(['(', '[']).next().filter(|t| !t.trim().is_empty()).unwrap_or(title))
}

/// 0 là đúng tên bài hoặc album, 1 là có đủ chữ đã gõ, 2 là còn lại.
fn match_tier(item: &SearchResultItem, query: &[String]) -> u8 {
    let (title, artist) = (title_words(&item.title), folded_words(&item.artist));
    let covers = query.iter().all(|word| title.contains(word) || artist.contains(word));
    let whole_title = !title.is_empty() && title.iter().all(|word| query.contains(word));
    if (covers && whole_title) || in_album_named(item, query) {
        0
    } else if covers {
        1
    } else {
        2
    }
}

fn in_album_named(item: &SearchResultItem, query: &[String]) -> bool {
    title_words(item.album.trim_end_matches("• YT Music")) == query
}

/// Trong các bài khớp ngang nhau thì bài nhiều lượt nghe hơn đứng trước.
fn popular_first(mut found: Vec<(SearchResultItem, u64)>, query: &str) -> Vec<SearchResultItem> {
    const NOISE: [&str; 5] = ["official", "audio", "mv", "top", "songs"];
    let mut words = folded_words(query);
    if words.iter().any(|word| !NOISE.contains(&word.as_str())) {
        words.retain(|word| !NOISE.contains(&word.as_str()));
    }
    found.sort_by_cached_key(|(item, plays)| {
        // Bài chỉ trùng tên album thì nhường bài trùng đúng tên, trừ khi nổi hơn hẳn.
        let plays = if title_words(&item.title) != words && in_album_named(item, &words) { plays / 10 } else { *plays };
        (match_tier(item, &words), std::cmp::Reverse(plays))
    });
    found.into_iter().map(|(item, _)| item).collect()
}

async fn search_popular(client: &reqwest::Client, query: &str) -> Result<Vec<SearchResultItem>, String> {
    let (_, found) = search_youtube_music_with_visitor(client, query).await?;
    Ok(popular_first(found, query))
}

/// Lượt nghe của bài nổi nhất mang đúng tên `query`, 0 khi không có bài nào, `None` khi không hỏi được.
pub(crate) async fn best_song_plays(query: &str) -> Option<u64> {
    let words = folded_words(query);
    let client = music_client().ok()?;
    let (_, found) = search_youtube_music_with_visitor(&client, query).await.ok()?;
    // Bài chỉ nằm trong album trùng tên thì tính cho album, còn bài chủ đề vẫn là bài hát.
    let only_album = |item| in_album_named(item, &words) && title_words(&item.title) != words;
    let exact = found.iter().filter(|(item, _)| match_tier(item, &words) == 0 && !only_album(item));
    Some(exact.map(|(_, plays)| *plays).max().unwrap_or(0))
}

fn music_client() -> Result<reqwest::Client, String> {
    reqwest::Client::builder()
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36")
        .timeout(Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())
}

/// Đài của một bài trên YouTube Music: bài cùng gu, kể cả của nghệ sĩ khác.
pub async fn song_radio(video_id: &str) -> Result<Vec<SearchResultItem>, String> {
    let payload = serde_json::json!({
        "context": { "client": {
            "clientName": "WEB_REMIX",
            "clientVersion": format!("1.{}0101.01.00", current_calendar_year()),
            "hl": "vi",
            "gl": "VN"
        } },
        "videoId": video_id,
        "playlistId": format!("RDAMVM{video_id}"),
        "isAudioOnly": true
    });
    let body: Value = music_client()?
        .post("https://music.youtube.com/youtubei/v1/next?prettyPrint=false")
        .header("Origin", "https://music.youtube.com")
        .json(&payload)
        .send()
        .await
        .map_err(|e| e.to_string())?
        .json()
        .await
        .map_err(|e| e.to_string())?;
    Ok(parse_radio(&body))
}

fn parse_radio(body: &Value) -> Vec<SearchResultItem> {
    const ROWS: &str = "/contents/singleColumnMusicWatchNextResultsRenderer/tabbedRenderer/watchNextTabbedResultsRenderer/tabs/0/tabRenderer/content/musicQueueRenderer/content/playlistPanelRenderer/contents";
    let rows = body.pointer(ROWS).and_then(Value::as_array).into_iter().flatten();
    rows.filter_map(|row| {
        let row = &row["playlistPanelVideoRenderer"];
        // ATV là bản thu, OMV là MV chính thức. Loại khác là video do người dùng đăng.
        let kind = row
            .pointer("/navigationEndpoint/watchEndpoint/watchEndpointMusicSupportedConfigs/watchEndpointMusicConfig/musicVideoType")?
            .as_str()?;
        if !["MUSIC_VIDEO_TYPE_ATV", "MUSIC_VIDEO_TYPE_OMV"].contains(&kind) {
            return None;
        }
        let id = row["videoId"].as_str()?;
        let byline: String = row["shortBylineText"]["runs"].as_array()?.iter().filter_map(|run| run["text"].as_str()).collect();
        Some(SearchResultItem {
            title: row.pointer("/title/runs/0/text")?.as_str()?.to_string(),
            artist: byline.replace(" và ", " & "),
            album: "YT Music".to_string(),
            duration_secs: row.pointer("/lengthText/runs/0/text").and_then(Value::as_str).map_or(210, parse_duration_string),
            source: TrackSource::YouTube,
            url_or_id: id.to_string(),
            thumbnail: Some(ytm_cover(row, id)),
        })
    })
    .filter(|item| !looks_indian(&format!("{} {}", item.title, item.artist)))
    .collect()
}

fn score_title_relevance(item: &SearchResultItem, q_lower: &str, q_tokens: &[String]) -> usize {
    if q_tokens.is_empty() {
        return 0;
    }
    let hay = format!("{} {}", item.title.to_lowercase(), item.artist.to_lowercase());
    let mut score = q_tokens
        .iter()
        .filter(|tok| hay.contains(tok.as_str()))
        .count();
    if item.title.to_lowercase().contains(q_lower) {
        score += 3;
    }
    score
}

pub async fn search_youtube(query: &str) -> Result<Vec<SearchResultItem>, String> {
    let client = reqwest::Client::builder()
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36")
        .timeout(std::time::Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;

    if let Some(url_vid) = extract_youtube_url_id(query) {
        let mut out = Vec::new();
        let mut seen = HashSet::new();
        if let Some(exact) = resolve_youtube_url(&client, &url_vid).await {
            seen.insert(exact.url_or_id.clone());
            out.push(exact);
        }
        if let Ok(rel) = search_innertube(&client, &url_vid).await {
            for item in rel {
                if seen.insert(item.url_or_id.clone()) {
                    out.push(item);
                }
            }
        }
        if !out.is_empty() {
            return Ok(out);
        }
    }

    let q_lower = query.trim().to_lowercase();
    let is_live_query =
        q_lower.contains("live") || q_lower.contains("24/7") || q_lower.contains("radio");

    let (ytm_client, ytm_query) = (client.clone(), query.to_string());
    let (yt_client, yt_query) = (client.clone(), query.to_string());
    let [ytm_vec, mut yt_vec] = search_together(
        [
            within(Duration::from_secs(8), async move {
                search_popular(&ytm_client, &ytm_query).await
            }),
            within(Duration::from_secs(8), async move {
                search_innertube(&yt_client, &yt_query).await
            }),
        ],
        2,
        Duration::from_millis(2500),
    )
    .await;

    // Chỉ thử trang web khi cả hai đường nhanh đều không có bài.
    if ytm_vec.is_empty() && yt_vec.is_empty() {
        yt_vec = search_html(&client, query).await.unwrap_or_default();
    }

    let mut combined = Vec::new();
    let mut seen_ids = HashSet::new();

    if is_live_query {
        for item in yt_vec.into_iter().chain(ytm_vec) {
            if seen_ids.insert(item.url_or_id.clone()) {
                combined.push(item);
            }
        }
    } else {
        let q_tokens: Vec<String> = q_lower
            .split(|c: char| !c.is_alphanumeric())
            .filter(|w| w.chars().count() >= 2)
            .map(|w| w.to_string())
            .collect();
        let looks_like_video_title = q_lower.contains('|')
            || q_lower.contains('[')
            || q_lower.contains("lyrics")
            || q_lower.contains("remix")
            || q_lower.contains("cover");

        if !looks_like_video_title {
            let found = songs_first(ytm_vec, yt_vec, query);
            return Ok(filter_and_rank_music_results(found, &q_lower));
        }
        let mut prioritized_yt: Vec<(usize, SearchResultItem)> = Vec::new();
        let mut remaining_yt: Vec<SearchResultItem> = Vec::new();
        let min_token_hits = if q_tokens.is_empty() {
            usize::MAX
        } else {
            ((q_tokens.len() as f32) * 0.65).ceil() as usize
        };

        for item in yt_vec {
            let score = score_title_relevance(&item, &q_lower, &q_tokens);
            if item.title.to_lowercase().contains(&q_lower)
                || score >= min_token_hits
            {
                prioritized_yt.push((score, item));
            } else {
                remaining_yt.push(item);
            }
        }
        prioritized_yt.sort_by(|a, b| b.0.cmp(&a.0));

        for (_, item) in prioritized_yt {
            if seen_ids.insert(item.url_or_id.clone()) {
                combined.push(item);
            }
        }

        let max_len = ytm_vec.len().max(remaining_yt.len());
        for i in 0..max_len {
            if looks_like_video_title {
                if let Some(yt_item) = remaining_yt.get(i) {
                    if seen_ids.insert(yt_item.url_or_id.clone()) {
                        combined.push(yt_item.clone());
                    }
                }
            }
            if let Some(ytm_item) = ytm_vec.get(i) {
                if seen_ids.insert(ytm_item.url_or_id.clone()) {
                    combined.push(ytm_item.clone());
                }
            }
            if !looks_like_video_title {
                if let Some(yt_item) = remaining_yt.get(i) {
                    if seen_ids.insert(yt_item.url_or_id.clone()) {
                        combined.push(yt_item.clone());
                    }
                }
            }
        }
    }

    if !combined.is_empty() {
        return Ok(filter_and_rank_music_results(combined, &q_lower));
    }

    if let Ok(results) = search_invidious(&client, query).await {
        if !results.is_empty() {
            return Ok(filter_and_rank_music_results(results, &q_lower));
        }
    }

    Ok(Vec::new())
}

pub async fn search_youtube_music(
    client: &reqwest::Client,
    query: &str,
) -> Result<Vec<SearchResultItem>, String> {
    let (_, results) = search_youtube_music_with_visitor(client, query).await?;
    Ok(results.into_iter().map(|(item, _)| item).collect())
}

async fn search_youtube_music_with_visitor(
    client: &reqwest::Client,
    query: &str,
) -> Result<(Option<String>, Vec<(SearchResultItem, u64)>), String> {
    let client_version = format!("1.{}0101.01.00", current_calendar_year());
    let payload = serde_json::json!({
        "context": {
            "client": {
                "clientName": "WEB_REMIX",
                "clientVersion": client_version,
                "hl": "vi",
                "gl": "VN"
            }
        },
        "query": query,
        "params": "EgWKAQIIAWoKEAkQBRAKEAMQBA=="
    });

    let res = client
        .post("https://music.youtube.com/youtubei/v1/search?prettyPrint=false")
        .header("Content-Type", "application/json")
        .header("Origin", "https://music.youtube.com")
        .header("Referer", "https://music.youtube.com/")
        .json(&payload)
        .send()
        .await
        .map_err(|e| e.to_string())?;

    let val = res.json::<Value>().await.map_err(|e| e.to_string())?;
    let visitor_data = val
        .pointer("/responseContext/visitorData")
        .and_then(|v| v.as_str())
        .map(|s| s.to_string());

    let mut results = Vec::new();
    if let Some(sections) = val
        .pointer("/contents/tabbedSearchResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents")
        .and_then(|v| v.as_array())
    {
        for section in sections {
            if let Some(items) = section
                .pointer("/musicShelfRenderer/contents")
                .and_then(|v| v.as_array())
            {
                for item in items {
                    if let Some(m) = item.get("musicResponsiveListItemRenderer") {
                        if let Some(parsed) = parse_ytm_item(m) {
                            let plays = m
                                .pointer("/flexColumns/2/musicResponsiveListItemFlexColumnRenderer/text/runs/0/text")
                                .and_then(Value::as_str)
                                .and_then(parse_plays);
                            results.push((parsed, plays.unwrap_or(0)));
                        }
                    }
                }
            }
        }
    }

    Ok((visitor_data, results))
}

fn parse_ytm_item(m: &Value) -> Option<SearchResultItem> {
    let video_id = m
        .pointer("/playlistItemData/videoId")
        .or_else(|| m.pointer("/overlay/musicItemThumbnailOverlayRenderer/content/musicPlayButtonRenderer/playNavigationEndpoint/watchEndpoint/videoId"))
        .and_then(|v| v.as_str())?;

    if video_id.is_empty() {
        return None;
    }

    let title = m
        .pointer("/flexColumns/0/musicResponsiveListItemFlexColumnRenderer/text/runs/0/text")
        .and_then(|v| v.as_str())
        .unwrap_or("YouTube Music Track");

    let mut artist = String::from("YouTube Music Artist");
    let mut album = String::from("YouTube Music Hi-Fi");
    let mut duration_secs = 210u64;

    if let Some(runs) = m
        .pointer("/flexColumns/1/musicResponsiveListItemFlexColumnRenderer/text/runs")
        .and_then(|v| v.as_array())
    {
        let mut artist_parts: Vec<&str> = Vec::new();
        let mut meta_parts: Vec<&str> = Vec::new();
        let mut passed_bullet = false;

        for r in runs {
            if let Some(t) = r.get("text").and_then(|v| v.as_str()) {
                let trimmed = t.trim();
                if trimmed == "•" {
                    passed_bullet = true;
                    continue;
                }
                if trimmed.is_empty() {
                    continue;
                }
                if !passed_bullet {
                    artist_parts.push(trimmed);
                } else {
                    meta_parts.push(trimmed);
                }
            }
        }

        if !artist_parts.is_empty() {
            artist = artist_parts
                .join(" ")
                .replace(" và ", " & ")
                .replace(" and ", " & ")
                .trim()
                .to_string();
        }

        for &part in &meta_parts {
            if part.contains(':') && part.chars().all(|c| c.is_ascii_digit() || c == ':') {
                duration_secs = parse_duration_string(part);
            } else if album == "YouTube Music Hi-Fi" {
                let lower = part.to_lowercase();
                if lower != "và"
                    && lower != "&"
                    && lower != "and"
                    && !lower.contains("views")
                    && !lower.contains("lượt xem")
                {
                    album = format!("{part} • YT Music");
                }
            }
        }
    }

    Some(SearchResultItem {
        title: title.to_string(),
        artist,
        album,
        duration_secs,
        source: TrackSource::YouTube,
        url_or_id: video_id.to_string(),
        thumbnail: Some(ytm_cover(m, video_id)),
    })
}

/// Bìa vuông của YouTube Music. `hqdefault.jpg` là khung hình video 4:3 có dải
/// đen, nên bìa nằm nhỏ ở giữa; chỉ dùng khi bài không có ảnh vuông.
pub(crate) fn ytm_cover(row: &Value, video_id: &str) -> String {
    row.pointer("/thumbnail/musicThumbnailRenderer/thumbnail/thumbnails")
        .and_then(square_cover)
        .unwrap_or_else(|| format!("https://i.ytimg.com/vi/{video_id}/hqdefault.jpg"))
}

/// Lấy ảnh vuông lớn nhất trong `sizes` rồi xin bản 544 px, cỡ mà trình phát của
/// YouTube Music dùng.
pub(crate) fn square_cover(sizes: &Value) -> Option<String> {
    let cover = sizes.as_array()?.last()?;
    if cover.get("width")?.as_u64()? != cover.get("height")?.as_u64()? {
        return None;
    }
    let url = cover.get("url")?.as_str()?;
    let host = url.strip_prefix("https://")?.split('/').next()?;
    if !host.ends_with(".googleusercontent.com") && !host.ends_with(".ggpht.com") {
        return None;
    }
    let base = url.rsplit_once('=').map_or(url, |(base, _)| base);
    Some(format!("{base}=w544-h544-l90-rj"))
}

fn tokenize_alnum(input: &str) -> Vec<String> {
    let mut tokens = Vec::new();
    let mut current = String::new();
    for ch in input.chars() {
        if ch.is_alphanumeric() {
            for lc in ch.to_lowercase() {
                current.push(lc);
            }
        } else if !current.is_empty() {
            tokens.push(std::mem::take(&mut current));
        }
    }
    if !current.is_empty() {
        tokens.push(current);
    }
    tokens
}

fn is_cjk_char(ch: char) -> bool {
    let code = ch as u32;
    (0x3040..=0x30FF).contains(&code)
        || (0x3400..=0x9FFF).contains(&code)
        || (0xAC00..=0xD7AF).contains(&code)
}

fn has_cjk_token(token: &str) -> bool {
    token.chars().any(is_cjk_char)
}

/// Bản không lời hỏng thì không được thay bằng bản có lời.
pub(crate) fn is_instrumental_title(title: &str) -> bool {
    let title = title.to_lowercase();
    ["instrumental", "karaoke", "không lời", "off vocal"]
        .iter()
        .any(|mark| title.contains(mark))
}

fn is_strict_track_match(
    candidate_title: &str,
    candidate_artist: &str,
    target_title: &str,
    target_artist: &str,
) -> bool {
    if is_instrumental_title(target_title) && !is_instrumental_title(candidate_title) {
        return false;
    }
    let target_title_tokens: Vec<String> = tokenize_alnum(target_title)
        .into_iter()
        .filter(|w| w.chars().count() >= 2 || has_cjk_token(w))
        .collect();
    if target_title_tokens.is_empty() {
        return false;
    }

    let cand_title_lower = candidate_title.to_lowercase();
    let cand_artist_lower = candidate_artist.to_lowercase();
    let cand_title_tokens = tokenize_alnum(candidate_title);
    let cand_artist_tokens = tokenize_alnum(candidate_artist);

    let title_matched = target_title_tokens
        .iter()
        .filter(|w| {
            if has_cjk_token(w) {
                cand_title_lower.contains(w.as_str())
            } else {
                cand_title_tokens.iter().any(|ct| ct == *w)
            }
        })
        .count();

    let required_title = if target_title_tokens.len() <= 2 {
        target_title_tokens.len()
    } else {
        (target_title_tokens.len() * 2 + 2) / 3
    };
    if title_matched < required_title {
        return false;
    }

    let ignored_artists = ["youtube", "unknown", "various", "artists", "topic"];
    let target_artist_tokens: Vec<String> = tokenize_alnum(target_artist)
        .into_iter()
        .filter(|w| {
            (w.chars().count() >= 2 || has_cjk_token(w)) && !ignored_artists.contains(&w.as_str())
        })
        .collect();

    if !target_artist_tokens.is_empty() {
        let artist_matched = target_artist_tokens.iter().any(|w| {
            if has_cjk_token(w) {
                cand_artist_lower.contains(w.as_str()) || cand_title_lower.contains(w.as_str())
            } else {
                cand_artist_tokens.iter().any(|ca| ca == w)
                    || cand_title_tokens.iter().any(|ct| ct == w)
            }
        });
        if !artist_matched {
            return false;
        }
    }

    true
}

pub async fn resolve_youtube_music_stream(
    video_id: &str,
    title: &str,
    artist: &str,
) -> Result<YoutubeAudioStream, String> {
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;

    let clean_vid = extract_clean_video_id(video_id);

    if !clean_vid.is_empty() {
        if let Some(cached) = cached_youtube_stream(&clean_vid) {
            return Ok(cached);
        }
    }

    if !clean_vid.is_empty() {
        if let Ok(Some((stream_url, dur))) =
            fetch_visionos_audio_stream(&client, &clean_vid, "").await
        {
            let stream = YoutubeAudioStream {
                stream_url: Some(stream_url),
                resolved_video_id: clean_vid,
                duration_secs: dur,
            };
            remember_youtube_stream(&stream.resolved_video_id, &stream);
            return Ok(stream);
        }
    }

    let search_query = format!("{title} {artist}").trim().to_string();
    let (visitor_opt, ytm_tracks) = if !search_query.is_empty() {
        search_youtube_music_with_visitor(&client, &search_query)
            .await
            .unwrap_or((None, Vec::new()))
    } else {
        (None, Vec::new())
    };

    let ytm_tracks: Vec<_> = ytm_tracks.into_iter().map(|(track, _)| track).collect();
    let visitor_data = visitor_opt.unwrap_or_default();
    let mut candidate_ids: Vec<String> = Vec::new();
    if !clean_vid.is_empty() && !visitor_data.is_empty() {
        candidate_ids.push(clean_vid.clone());
    }
    let matching_ytm: Vec<_> = ytm_tracks
        .iter()
        .filter(|t| is_strict_track_match(&t.title, &t.artist, title, artist))
        .take(4)
        .collect();
    for t in &matching_ytm {
        if !candidate_ids.contains(&t.url_or_id) {
            candidate_ids.push(t.url_or_id.clone());
        }
    }
    if candidate_ids.is_empty() && clean_vid.is_empty() {
        candidate_ids.extend(ytm_tracks.first().map(|t| t.url_or_id.clone()));
    }

    for cid in &candidate_ids {
        if let Ok(Some((stream_url, dur))) =
            fetch_visionos_audio_stream(&client, cid, &visitor_data).await
        {
            let stream = YoutubeAudioStream {
                stream_url: Some(stream_url),
                resolved_video_id: cid.clone(),
                duration_secs: dur,
            };
            remember_youtube_stream(cid, &stream);
            if !clean_vid.is_empty() {
                remember_youtube_stream(&clean_vid, &stream);
            }
            return Ok(stream);
        }
    }

    Err(tr("Không thể trích xuất luồng âm thanh YouTube Music cho bài hát này.", "Couldn't get an audio stream for this song from YouTube Music.").to_string())
}

/// Thông tin phát của một video. `None` khi YouTube không cho phát.
pub(super) async fn fetch_visionos_player(
    client: &reqwest::Client,
    video_id: &str,
    visitor_data: &str,
) -> Result<Option<Value>, String> {
    let mut client_obj = serde_json::json!({
        "clientName": "VISIONOS",
        "clientVersion": "1.02",
        "deviceMake": "Apple",
        "deviceModel": "RealityDevice17,1",
        "userAgent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
        "osName": "visionOS",
        "osVersion": "26.5.23O471",
        "hl": "en",
        "timeZone": "UTC",
        "utcOffsetMinutes": 0
    });

    if !visitor_data.is_empty() {
        if let Some(map) = client_obj.as_object_mut() {
            map.insert(
                "visitorData".to_string(),
                Value::String(visitor_data.to_string()),
            );
        }
    }

    let payload = serde_json::json!({
        "context": { "client": client_obj },
        "videoId": video_id,
        "contentCheckOk": true,
        "racyCheckOk": true
    });

    let mut req = client
        .post("https://www.youtube.com/youtubei/v1/player?prettyPrint=false")
        .header("Content-Type", "application/json")
        .header(
            "User-Agent",
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
        )
        .header("X-Youtube-Client-Name", "101")
        .header("X-Youtube-Client-Version", "1.02")
        .header("Origin", "https://www.youtube.com");

    if !visitor_data.is_empty() {
        req = req.header("X-Goog-Visitor-Id", visitor_data);
    }

    let res = req.json(&payload).send().await.map_err(|e| e.to_string())?;
    let val = res.json::<Value>().await.map_err(|e| e.to_string())?;

    let status = val
        .pointer("/playabilityStatus/status")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    Ok((status == "OK").then_some(val))
}

async fn fetch_visionos_audio_stream(
    client: &reqwest::Client,
    video_id: &str,
    visitor_data: &str,
) -> Result<Option<(String, u64)>, String> {
    let Some(val) = fetch_visionos_player(client, video_id, visitor_data).await? else {
        return Ok(None);
    };

    let duration_secs = val
        .pointer("/videoDetails/lengthSeconds")
        .and_then(|v| v.as_str())
        .and_then(|s| s.parse::<u64>().ok())
        .unwrap_or(0);

    if let Some(formats) = val
        .pointer("/streamingData/adaptiveFormats")
        .and_then(|v| v.as_array())
    {
        for fmt in formats {
            if fmt.get("itag").and_then(|v| v.as_i64()).unwrap_or(0) == 140 {
                if let Some(url) = fmt.get("url").and_then(|v| v.as_str()) {
                    if !url.is_empty() {
                        return Ok(Some((url.to_string(), duration_secs)));
                    }
                }
            }
        }
        for fmt in formats {
            let mime = fmt.get("mimeType").and_then(|v| v.as_str()).unwrap_or("");
            if mime.starts_with("audio/mp4") {
                if let Some(url) = fmt.get("url").and_then(|v| v.as_str()) {
                    if !url.is_empty() {
                        return Ok(Some((url.to_string(), duration_secs)));
                    }
                }
            }
        }
    }

    if let Some(formats) = val
        .pointer("/streamingData/formats")
        .and_then(|v| v.as_array())
    {
        for fmt in formats {
            let mime = fmt.get("mimeType").and_then(|v| v.as_str()).unwrap_or("");
            if mime.contains("mp4") {
                if let Some(url) = fmt.get("url").and_then(|v| v.as_str()) {
                    if !url.is_empty() {
                        return Ok(Some((url.to_string(), duration_secs)));
                    }
                }
            }
        }
    }

    if let Some(formats) = val
        .pointer("/streamingData/adaptiveFormats")
        .and_then(|v| v.as_array())
    {
        for fmt in formats {
            let mime = fmt.get("mimeType").and_then(|v| v.as_str()).unwrap_or("");
            if mime.starts_with("audio/") && !mime.contains("opus") {
                if let Some(url) = fmt.get("url").and_then(|v| v.as_str()) {
                    if !url.is_empty() {
                        return Ok(Some((url.to_string(), duration_secs)));
                    }
                }
            }
        }
    }

    if let Some(formats) = val
        .pointer("/streamingData/formats")
        .and_then(|v| v.as_array())
    {
        for fmt in formats {
            if let Some(url) = fmt.get("url").and_then(|v| v.as_str()) {
                if !url.is_empty() {
                    return Ok(Some((url.to_string(), duration_secs)));
                }
            }
        }
    }

    Ok(None)
}

fn extract_clean_video_id(raw: &str) -> String {
    let trimmed = raw.trim();
    // Bài lấy từ bảng xếp hạng chưa có video, phải tìm theo tên bài.
    if trimmed.starts_with("am_resolve:") {
        return String::new();
    }
    if trimmed.contains("v=") {
        trimmed
            .split("v=")
            .nth(1)
            .unwrap_or(trimmed)
            .split('&')
            .next()
            .unwrap_or(trimmed)
            .to_string()
    } else if let Some(stripped) = trimmed.strip_prefix("yt_") {
        stripped.to_string()
    } else {
        trimmed.to_string()
    }
}

/// Tìm bản karaoke và bản không lời. Tìm nhạc thường lọc bỏ các bản này.
pub async fn search_instrumentals(query: &str) -> Result<Vec<SearchResultItem>, String> {
    let client = reqwest::Client::builder()
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36")
        .timeout(std::time::Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;
    let (instrumental, karaoke) = (format!("{query} instrumental"), format!("{query} karaoke"));
    let (first, second) = tokio::join!(
        search_innertube(&client, &instrumental),
        search_innertube(&client, &karaoke),
    );
    if let (Err(err), Err(_)) = (&first, &second) {
        return Err(err.clone());
    }
    let mut seen = HashSet::new();
    Ok(first
        .unwrap_or_default()
        .into_iter()
        .chain(second.unwrap_or_default())
        .filter(|item| seen.insert(item.url_or_id.clone()))
        .collect())
}

async fn search_innertube(
    client: &reqwest::Client,
    query: &str,
) -> Result<Vec<SearchResultItem>, String> {
    let payload = serde_json::json!({
        "context": {
            "client": {
                "clientName": "WEB",
                "clientVersion": "2.20260101.00.00",
                "hl": "vi",
                "gl": "VN"
            }
        },
        "query": query
    });

    let res = client
        .post("https://www.youtube.com/youtubei/v1/search?prettyPrint=false")
        .header("Content-Type", "application/json")
        .json(&payload)
        .send()
        .await
        .map_err(|e| e.to_string())?;

    let val = res.json::<Value>().await.map_err(|e| e.to_string())?;
    let mut results = Vec::new();
    if let Some(contents) = val
        .pointer("/contents/twoColumnSearchResultsRenderer/primaryContents/sectionListRenderer/contents")
        .and_then(|v| v.as_array())
    {
        for section in contents {
            if let Some(items) = section
                .pointer("/itemSectionRenderer/contents")
                .and_then(|v| v.as_array())
            {
                for item in items {
                    if let Some(video) = item.get("videoRenderer") {
                        if let Some(parsed) = parse_video_renderer(video) {
                            results.push(parsed);
                        }
                    }
                }
            }
        }
    }

    Ok(results)
}

async fn search_html(
    client: &reqwest::Client,
    query: &str,
) -> Result<Vec<SearchResultItem>, String> {
    let url = format!(
        "https://www.youtube.com/results?search_query={}&sp=EgIQAQ%253D%253D",
        urlencoding_simple(query)
    );
    let res = client.get(&url).send().await.map_err(|e| e.to_string())?;
    let html = res.text().await.map_err(|e| e.to_string())?;

    let mut results = Vec::new();
    if let Some(start) = html.find("var ytInitialData = ") {
        let json_part = &html[start + 20..];
        if let Some(end) = json_part.find(";</script>") {
            if let Ok(val) = serde_json::from_str::<Value>(&json_part[..end]) {
                if let Some(contents) = val
                    .pointer("/contents/twoColumnSearchResultsRenderer/primaryContents/sectionListRenderer/contents")
                    .and_then(|v| v.as_array())
                {
                    for section in contents {
                        if let Some(items) = section
                            .pointer("/itemSectionRenderer/contents")
                            .and_then(|v| v.as_array())
                        {
                            for item in items {
                                if let Some(video) = item.get("videoRenderer") {
                                    if let Some(parsed) = parse_video_renderer(video) {
                                        results.push(parsed);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    Ok(results)
}

async fn search_invidious(
    client: &reqwest::Client,
    query: &str,
) -> Result<Vec<SearchResultItem>, String> {
    let url = format!(
        "https://inv.tux.pizza/api/v1/search?q={}&type=video",
        urlencoding_simple(query)
    );
    let res = client.get(&url).send().await.map_err(|e| e.to_string())?;
    let items = res.json::<Vec<Value>>().await.map_err(|e| e.to_string())?;

    let mut results = Vec::new();
    for item in items.into_iter().take(15) {
        let video_id = item.get("videoId").and_then(|v| v.as_str()).unwrap_or("");
        if video_id.is_empty() {
            continue;
        }
        let title = item
            .get("title")
            .and_then(|v| v.as_str())
            .unwrap_or("Unknown Title");
        let artist = item
            .get("author")
            .and_then(|v| v.as_str())
            .unwrap_or("YouTube Artist");
        let is_live = item
            .get("liveNow")
            .and_then(|v| v.as_bool())
            .unwrap_or(false);
        let duration = if is_live {
            0
        } else {
            item.get("lengthSeconds")
                .and_then(|v| v.as_u64())
                .unwrap_or(210)
        };

        results.push(SearchResultItem {
            title: title.to_string(),
            artist: artist.to_string(),
            album: "YouTube Music".to_string(),
            duration_secs: duration,
            source: TrackSource::YouTube,
            url_or_id: video_id.to_string(),
            thumbnail: Some(format!("https://i.ytimg.com/vi/{video_id}/hqdefault.jpg")),
        });
    }

    Ok(results)
}

fn parse_video_renderer(video: &Value) -> Option<SearchResultItem> {
    let video_id = video.get("videoId").and_then(|v| v.as_str())?;
    let title = video
        .pointer("/title/runs/0/text")
        .or_else(|| video.pointer("/title/simpleText"))
        .and_then(|v| v.as_str())
        .unwrap_or("YouTube Track");
    let artist = video
        .pointer("/ownerText/runs/0/text")
        .or_else(|| video.pointer("/shortBylineText/runs/0/text"))
        .and_then(|v| v.as_str())
        .unwrap_or("YouTube Artist");

    let official = video
        .get("ownerBadges")
        .is_some_and(|badges| badges.to_string().contains("VERIFIED_ARTIST"));
    let is_live_video = video
        .pointer("/badges")
        .map(|b| b.to_string().to_lowercase().contains("live"))
        .unwrap_or(false)
        || video
            .pointer("/thumbnailOverlays")
            .map(|o| o.to_string().to_lowercase().contains("\"live\""))
            .unwrap_or(false)
        || (video.pointer("/lengthText").is_none()
            && video.pointer("/viewCountText/runs").is_some());
    let duration_secs = if is_live_video {
        0
    } else {
        video
            .pointer("/lengthText/simpleText")
            .and_then(|v| v.as_str())
            .map(parse_duration_string)
            .unwrap_or(210)
    };

    let thumbnail = video
        .pointer("/thumbnail/thumbnails")
        .and_then(|v| v.as_array())
        .and_then(|arr| arr.last())
        .and_then(|t| t.get("url"))
        .and_then(|v| v.as_str())
        .map(|s| s.to_string())
        .unwrap_or_else(|| format!("https://i.ytimg.com/vi/{video_id}/hqdefault.jpg"));

    Some(SearchResultItem {
        title: title.to_string(),
        artist: artist.to_string(),
        album: if official { "YouTube Official" } else { PLAIN_VIDEO }.to_string(),
        duration_secs,
        source: TrackSource::YouTube,
        url_or_id: video_id.to_string(),
        thumbnail: Some(thumbnail),
    })
}

pub(crate) fn parse_duration_string(s: &str) -> u64 {
    let parts: Vec<&str> = s.split(':').collect();
    match parts.len() {
        2 => parts[0].parse::<u64>().unwrap_or(0) * 60 + parts[1].parse::<u64>().unwrap_or(0),
        3 => {
            parts[0].parse::<u64>().unwrap_or(0) * 3600
                + parts[1].parse::<u64>().unwrap_or(0) * 60
                + parts[2].parse::<u64>().unwrap_or(0)
        }
        _ => 210,
    }
}

fn urlencoding_simple(s: &str) -> String {
    let mut encoded = String::new();
    for b in s.bytes() {
        match b {
            b'a'..=b'z' | b'A'..=b'Z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                encoded.push(b as char);
            }
            b' ' => encoded.push('+'),
            _ => encoded.push_str(&format!("%{b:02X}")),
        }
    }
    encoded
}

fn query_wants_long_or_remix(q_lower: &str) -> bool {
    const ALLOW_HINTS: &[&str] = &[
        "remix",
        "mix",
        "nonstop",
        "mashup",
        "megamix",
        "hour",
        "giờ",
        "full album",
        "playlist",
        "live",
        "24/7",
        "radio",
        "podcast",
        "slowed",
        "sped up",
        "8d",
        "liên khúc",
        "tuyển tập",
        "dj set",
    ];
    ALLOW_HINTS.iter().any(|h| q_lower.contains(h))
}

fn is_long_compilation_or_nonstop(item: &SearchResultItem) -> bool {
    if item.duration_secs > 600 {
        return true;
    }
    let title = item.title.to_lowercase();
    const LONG_HINTS: &[&str] = &[
        "nonstop",
        "1 hour",
        "2 hour",
        "3 hour",
        "1 giờ",
        "megamix",
        "full album",
        "best of",
        "top 100",
        "top 50",
        "compilation",
        "tuyển tập",
        "liên khúc",
        "playlist",
        "nhạc remix cực mạnh",
    ];
    LONG_HINTS.iter().any(|h| title.contains(h))
}

fn is_remix_or_edit_title(title_lower: &str) -> bool {
    const EDIT_HINTS: &[&str] = &[
        "remix",
        "mashup",
        "slowed",
        "sped up",
        "nightcore",
        "8d audio",
        "karaoke",
        "instrumental",
        "vinahouse",
    ];
    EDIT_HINTS.iter().any(|h| title_lower.contains(h))
}

pub(crate) fn filter_and_rank_music_results(
    items: Vec<SearchResultItem>,
    q_lower: &str,
) -> Vec<SearchResultItem> {
    if items.is_empty() || query_wants_long_or_remix(q_lower) {
        return items;
    }

    let filtered: Vec<SearchResultItem> = items
        .iter()
        .filter(|it| !is_long_compilation_or_nonstop(it))
        .cloned()
        .collect();
    let mut working = if filtered.is_empty() { items } else { filtered };

    working.sort_by_key(|it| {
        let title_l = it.title.to_lowercase();
        let is_edit = is_remix_or_edit_title(&title_l);
        let normal_len = it.duration_secs >= 60 && it.duration_secs <= 480;
        match (is_edit, normal_len) {
            (false, true) => 0u8,
            (false, false) => 1u8,
            (true, true) => 2u8,
            (true, false) => 3u8,
        }
    });
    working
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn extracts_youtube_id_from_all_url_shapes() {
        assert_eq!(
            extract_youtube_url_id("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=12s"),
            Some("dQw4w9WgXcQ".to_string())
        );
        assert_eq!(
            extract_youtube_url_id("https://youtu.be/dQw4w9WgXcQ?si=abc"),
            Some("dQw4w9WgXcQ".to_string())
        );
        assert_eq!(
            extract_youtube_url_id("https://music.youtube.com/watch?v=MV_12345678"),
            Some("MV_12345678".to_string())
        );
        assert_eq!(extract_youtube_url_id("https://example.com/watch?v=dQw4w9WgXcQ"), None);
    }

    #[test]
    fn parses_duration_strings() {
        assert_eq!(parse_duration_string("3:45"), 225);
        assert_eq!(parse_duration_string("1:02:03"), 3723);
    }

    #[test]
    fn filters_long_remixes_and_ranks_real_songs_first() {
        let items = vec![
            SearchResultItem {
                title: "Do I Wanna Know 1 Hour Nonstop Remix".to_string(),
                artist: "DJ Mix".to_string(),
                album: "YouTube".to_string(),
                duration_secs: 3600,
                url_or_id: "long_1".to_string(),
                thumbnail: None,
                source: TrackSource::YouTube,
            },
            SearchResultItem {
                title: "Do I Wanna Know (Slowed + Remix)".to_string(),
                artist: "Edits".to_string(),
                album: "YouTube".to_string(),
                duration_secs: 260,
                url_or_id: "remix_1".to_string(),
                thumbnail: None,
                source: TrackSource::YouTube,
            },
            SearchResultItem {
                title: "Arctic Monkeys - Do I Wanna Know? (Official Video)".to_string(),
                artist: "Official Arctic Monkeys".to_string(),
                album: "AM".to_string(),
                duration_secs: 266,
                url_or_id: "real_1".to_string(),
                thumbnail: None,
                source: TrackSource::YouTube,
            },
        ];
        let ranked = filter_and_rank_music_results(items, "do i wanna know");
        assert_eq!(ranked.len(), 2);
        assert_eq!(ranked[0].url_or_id, "real_1");
        assert_eq!(ranked[1].url_or_id, "remix_1");
    }

    #[test]
    fn play_counts_are_read_in_both_languages() {
        for (text, plays) in [
            ("1,6\u{a0}Tr lượt phát", 1_600_000), ("2,8 T lượt phát", 2_800_000_000), ("305 N lượt phát", 305_000),
            ("2.8B plays", 2_800_000_000), ("409K plays", 409_000), ("1 play", 1), ("201 lượt phát", 201),
        ] {
            assert_eq!(parse_plays(text), Some(plays), "{text}");
        }
        assert_eq!(parse_plays("Album"), None);
    }

    #[test]
    fn the_famous_song_comes_first_among_equal_matches() {
        let song = |title: &str, artist: &str, album: &str, plays: u64| {
            let item = SearchResultItem {
                title: title.into(),
                artist: artist.into(),
                album: format!("{album} • YT Music"),
                duration_secs: 200,
                source: TrackSource::YouTube,
                url_or_id: title.into(),
                thumbnail: None,
            };
            (item, plays)
        };
        let order = |found: Vec<_>, query: &str| popular_first(found, query).into_iter().map(|i| i.artist).collect::<Vec<_>>();
        let am = vec![
            song("AM", "T-Chenxi", "挽回不了的成就", 1_600_000),
            song("All I Am", "bunnycat", "All I Am", 9_000_000),
            song("I Wanna Be Yours", "Arctic Monkeys", "AM", 1_600_000_000),
        ];
        assert_eq!(order(am, "am"), ["Arctic Monkeys", "T-Chenxi", "bunnycat"]);
        let lover = vec![
            song("Cruel Summer", "Taylor", "Lover", 3_000_000_000),
            song("Lover (Remix)", "Khác", "Lover (Remix)", 10),
            song("Lover", "Swift", "Lover", 900_000_000),
        ];
        assert_eq!(order(lover, "lover"), ["Swift", "Taylor", "Khác"]);
        let hello = vec![song("Hello", "Lionel Richie", "", 900), song("Hello", "Adele", "25", 800)];
        assert_eq!(order(hello, "Hello Adele official audio")[0], "Adele");
    }
}
