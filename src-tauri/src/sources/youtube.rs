use crate::models::{SearchResult, TrackSource};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::HashSet;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct YoutubeAudioStream {
    pub stream_url: Option<String>,
    pub proxy_url: Option<String>,
    pub resolved_video_id: String,
    pub duration_secs: u64,
}

fn is_valid_yt_id(id: &str) -> bool {
    id.len() == 11 && id.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

/// Extracts an 11-character YouTube video ID from a pasted YouTube URL.
pub fn extract_youtube_url_id(input: &str) -> Option<String> {
    let trimmed = input.trim();
    let lower = trimmed.to_lowercase();
    if !lower.contains("youtube.com/") && !lower.contains("youtu.be/") {
        return None;
    }

    if let Some(pos) = trimmed.find("v=") {
        let candidate = trimmed[pos + 2..].split(&['&', '#', '?', '/'][..]).next().unwrap_or("");
        if is_valid_yt_id(candidate) {
            return Some(candidate.to_string());
        }
    }

    for marker in ["youtu.be/", "/shorts/", "/embed/", "/live/", "/v/"] {
        if let Some(pos) = trimmed.find(marker) {
            let candidate = trimmed[pos + marker.len()..].split(&['?', '&', '#', '/'][..]).next().unwrap_or("");
            if is_valid_yt_id(candidate) {
                return Some(candidate.to_string());
            }
        }
    }

    None
}

async fn resolve_youtube_url(client: &reqwest::Client, video_id: &str) -> Option<SearchResult> {
    let watch_url = format!("https://www.youtube.com/watch?v={}", video_id);
    let oembed_url = format!(
        "https://www.youtube.com/oembed?url={}&format=json",
        urlencoding_simple(&watch_url)
    );

    let (oembed_res, watch_res) = tokio::join!(
        async {
            match tokio::time::timeout(std::time::Duration::from_secs(5), client.get(&oembed_url).send()).await {
                Ok(Ok(r)) if r.status().is_success() => r.json::<Value>().await.ok(),
                _ => None,
            }
        },
        async {
            match tokio::time::timeout(std::time::Duration::from_secs(5), client.get(&watch_url).send()).await {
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

    let final_title = title.unwrap_or_else(|| format!("YouTube ({})", video_id));
    let final_artist = artist.take().unwrap_or_else(|| "YouTube Video".to_string());

    Some(SearchResult {
        title: final_title,
        artist: final_artist,
        album: "YouTube Video".to_string(),
        duration_secs,
        source: TrackSource::YouTube,
        url_or_id: video_id.to_string(),
        thumbnail: Some(format!("https://i.ytimg.com/vi/{}/hqdefault.jpg", video_id)),
    })
}

fn score_title_relevance(item: &SearchResult, q_lower: &str, q_tokens: &[String]) -> usize {
    if q_tokens.is_empty() {
        return 0;
    }
    let hay = format!("{} {}", item.title.to_lowercase(), item.artist.to_lowercase());
    let mut score = q_tokens.iter().filter(|tok| hay.contains(tok.as_str())).count();
    if item.title.to_lowercase().contains(q_lower) {
        score += 3;
    }
    score
}

pub async fn search_youtube(query: &str) -> Result<Vec<SearchResult>, String> {
    let client = reqwest::Client::builder()
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36")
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
    let is_live_query = q_lower.contains("live") || q_lower.contains("24/7") || q_lower.contains("radio");

    // Run YouTube Music API (WEB_REMIX) + YouTube Innertube Web API concurrently
    let (ytm_res, mut yt_res) = tokio::join!(
        search_youtube_music(&client, query),
        search_innertube(&client, query)
    );

    if yt_res.as_ref().map(|v| v.is_empty()).unwrap_or(true) {
        if let Ok(html_list) = search_html(&client, query).await {
            if !html_list.is_empty() {
                yt_res = Ok(html_list);
            }
        }
    }

    let mut combined = Vec::new();
    let mut seen_ids = HashSet::new();

    if is_live_query {
        // For live/radio queries, prioritize standard YouTube (which includes 24/7 live streams)
        if let Ok(yt_list) = yt_res {
            for item in yt_list {
                if seen_ids.insert(item.url_or_id.clone()) {
                    combined.push(item);
                }
            }
        }
        if let Ok(ytm_list) = ytm_res {
            for item in ytm_list {
                if seen_ids.insert(item.url_or_id.clone()) {
                    combined.push(item);
                }
            }
        }
    } else {
        let ytm_vec = ytm_res.unwrap_or_default();
        let yt_vec = yt_res.unwrap_or_default();

        // If the query looks like a specific YouTube video title (contains delimiters or >= 4 words or high title overlap),
        // place exact standard YouTube video matches right at the top so the searched video always appears!
        let q_tokens: Vec<String> = q_lower
            .split(|c: char| !c.is_alphanumeric())
            .filter(|w| w.chars().count() >= 2)
            .map(|w| w.to_string())
            .collect();
        let looks_like_video_title = q_lower.contains('|')
            || q_lower.contains('(')
            || q_lower.contains('[')
            || q_lower.contains("official")
            || q_lower.contains("lyrics")
            || q_lower.contains("remix")
            || q_lower.contains("cover")
            || q_lower.contains("ncs")
            || q_lower.contains("ost")
            || q_tokens.len() >= 4;

        let mut prioritized_yt: Vec<(usize, SearchResult)> = Vec::new();
        let mut remaining_yt: Vec<SearchResult> = Vec::new();
        let min_token_hits = if q_tokens.is_empty() {
            usize::MAX
        } else {
            ((q_tokens.len() as f32) * 0.65).ceil() as usize
        };

        for item in yt_vec {
            let score = score_title_relevance(&item, &q_lower, &q_tokens);
            let title_lower = item.title.to_lowercase();
            if title_lower.contains(&q_lower) || (looks_like_video_title && score >= min_token_hits) {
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

        // Interleave YouTube Music Official Audio tracks with remaining YouTube Video results
        let max_len = ytm_vec.len().max(remaining_yt.len());
        for i in 0..max_len {
            if let Some(yt_item) = remaining_yt.get(i) {
                if looks_like_video_title && seen_ids.insert(yt_item.url_or_id.clone()) {
                    combined.push(yt_item.clone());
                }
            }
            if let Some(ytm_item) = ytm_vec.get(i) {
                if seen_ids.insert(ytm_item.url_or_id.clone()) {
                    combined.push(ytm_item.clone());
                }
            }
            if let Some(yt_item) = remaining_yt.get(i) {
                if !looks_like_video_title && seen_ids.insert(yt_item.url_or_id.clone()) {
                    combined.push(yt_item.clone());
                }
            }
        }
    }

    if !combined.is_empty() {
        return Ok(combined);
    }

    // Strategy 2: YouTube HTML Scraping with video-only filter
    if let Ok(results) = search_html(&client, query).await {
        if !results.is_empty() {
            return Ok(results);
        }
    }

    // Strategy 3: Invidious Public API fallback
    if let Ok(results) = search_invidious(&client, query).await {
        if !results.is_empty() {
            return Ok(results);
        }
    }

    Ok(Vec::new())
}

/// Official YouTube Music Innertube Search (`WEB_REMIX` client)
pub async fn search_youtube_music(client: &reqwest::Client, query: &str) -> Result<Vec<SearchResult>, String> {
    let (_, results) = search_youtube_music_with_visitor(client, query).await?;
    Ok(results)
}

async fn search_youtube_music_with_visitor(
    client: &reqwest::Client,
    query: &str,
) -> Result<(Option<String>, Vec<SearchResult>), String> {
    let client_version = format!("1.{}0101.01.00", super::charts::current_calendar_year());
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
        // Filter specifically for official YouTube Music Songs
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
                            results.push(parsed);
                        }
                    }
                }
            }
        }
    }

    Ok((visitor_data, results))
}

fn parse_ytm_item(m: &Value) -> Option<SearchResult> {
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
            // Join artists cleanly, e.g. ["Lady Gaga", "và", "Bruno Mars"] -> "Lady Gaga & Bruno Mars"
            let joined = artist_parts.join(" ");
            let clean_artist = joined
                .replace(" và ", " & ")
                .replace(" and ", " & ");
            artist = clean_artist.trim().to_string();
        }

        for &part in &meta_parts {
            if part.contains(':') && part.chars().all(|c| c.is_ascii_digit() || c == ':') {
                duration_secs = parse_duration_string(part);
            } else if album == "YouTube Music Hi-Fi" {
                let lower = part.to_lowercase();
                if lower != "và" && lower != "&" && lower != "and" && !lower.contains("views") && !lower.contains("lượt xem") {
                    album = format!("{} • YT Music", part);
                }
            }
        }
    }

    // Always use standard i.ytimg.com CDN thumbnail for YouTube Music videoId
    // (avoids 403 Forbidden from yt3/lh3.googleusercontent.com cross-origin Referer checks)
    let thumbnail = format!("https://i.ytimg.com/vi/{}/hqdefault.jpg", video_id);

    Some(SearchResult {
        title: title.to_string(),
        artist,
        album,
        duration_secs,
        source: TrackSource::YouTube,
        url_or_id: video_id.to_string(),
        thumbnail: Some(thumbnail),
    })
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

fn is_strict_track_match(
    candidate_title: &str,
    candidate_artist: &str,
    target_title: &str,
    target_artist: &str,
) -> bool {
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
            (w.chars().count() >= 2 || has_cjk_token(w))
                && !ignored_artists.contains(&w.as_str())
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

/// Fast Innertube WEB playability check to detect embed-blocked videos (101/150) without mounting an iframe (works minimized/background).
pub async fn check_youtube_embeddable(video_id: &str) -> Result<bool, String> {
    let clean_vid = extract_clean_video_id(video_id);
    if clean_vid.is_empty() {
        return Ok(false);
    }
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(5))
        .build()
        .map_err(|e| e.to_string())?;
    let payload = serde_json::json!({
        "videoId": clean_vid,
        "context": {
            "client": {
                "clientName": "WEB",
                "clientVersion": "2.20260101.00.00",
                "hl": "vi",
                "gl": "VN"
            }
        }
    });
    let res = client
        .post("https://www.youtube.com/youtubei/v1/player?prettyPrint=false")
        .header("Content-Type", "application/json")
        .json(&payload)
        .send()
        .await
        .map_err(|e| e.to_string())?;
    let val = res.json::<Value>().await.map_err(|e| e.to_string())?;
    let status = val
        .pointer("/playabilityStatus/status")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    let embeddable = val
        .pointer("/playabilityStatus/playableInEmbed")
        .and_then(|v| v.as_bool())
        .unwrap_or(false);
    Ok(status == "OK" && embeddable)
}

/// Resolves a direct playable audio stream URL (`audio/mp4` / `audio/webm`) using YouTube Music (`WEB_REMIX`) + Innertube (`VISIONOS`)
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

    // 1. Ưu tiên tuyệt đối phát đúng videoId người dùng đã chọn trước khi tìm bản thay thế
    if !clean_vid.is_empty() {
        if let Ok(Some((stream_url, dur))) = fetch_visionos_audio_stream(&client, &clean_vid, "").await {
            let proxy_url = Some(crate::proxy::get_cors_proxy_url(&stream_url));
            return Ok(YoutubeAudioStream {
                stream_url: Some(stream_url),
                proxy_url,
                resolved_video_id: clean_vid,
                duration_secs: dur,
            });
        }
    }

    let search_query = format!("{} {}", title, artist).trim().to_string();

    // 2. Query YouTube Music WEB_REMIX to obtain visitorData and strictly matching official Song candidates
    let (visitor_opt, ytm_tracks) = if !search_query.is_empty() {
        search_youtube_music_with_visitor(&client, &search_query)
            .await
            .unwrap_or((None, Vec::new()))
    } else {
        (None, Vec::new())
    };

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

    // 3. Try extracting direct audio stream via VISIONOS Innertube player endpoint
    for cid in &candidate_ids {
        if let Ok(Some((stream_url, dur))) = fetch_visionos_audio_stream(&client, cid, &visitor_data).await {
            let proxy_url = Some(crate::proxy::get_cors_proxy_url(&stream_url));
            return Ok(YoutubeAudioStream {
                stream_url: Some(stream_url),
                proxy_url,
                resolved_video_id: cid.clone(),
                duration_secs: dur,
            });
        }
    }

    // 4. Only return an alternate YouTube Music videoId if it strictly matched the requested track
    if let Some(first_ytm) = matching_ytm.first() {
        return Ok(YoutubeAudioStream {
            stream_url: None,
            proxy_url: None,
            resolved_video_id: first_ytm.url_or_id.clone(),
            duration_secs: first_ytm.duration_secs,
        });
    }

    Err("Không thể trích xuất luồng âm thanh YouTube Music cho bài hát này.".to_string())
}

async fn fetch_visionos_audio_stream(
    client: &reqwest::Client,
    video_id: &str,
    visitor_data: &str,
) -> Result<Option<(String, u64)>, String> {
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
            map.insert("visitorData".to_string(), Value::String(visitor_data.to_string()));
        }
    }

    let payload = serde_json::json!({
        "context": {
            "client": client_obj
        },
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

    if status != "OK" {
        return Ok(None);
    }

    let duration_secs = val
        .pointer("/videoDetails/lengthSeconds")
        .and_then(|v| v.as_str())
        .and_then(|s| s.parse::<u64>().ok())
        .unwrap_or(0);

    if let Some(formats) = val
        .pointer("/streamingData/adaptiveFormats")
        .and_then(|v| v.as_array())
    {
        // Priority 1: itag 140 (audio/mp4 AAC ~128kbps - universal support in WebView2 HTML5 Audio & M4A downloader)
        for fmt in formats {
            let itag = fmt.get("itag").and_then(|v| v.as_i64()).unwrap_or(0);
            if itag == 140 {
                if let Some(url) = fmt.get("url").and_then(|v| v.as_str()) {
                    if !url.is_empty() {
                        return Ok(Some((url.to_string(), duration_secs)));
                    }
                }
            }
        }

        // Priority 2: any audio/mp4 or audio/webm with direct URL
        for fmt in formats {
            let mime = fmt.get("mimeType").and_then(|v| v.as_str()).unwrap_or("");
            if mime.starts_with("audio/mp4") || mime.starts_with("audio/webm") || mime.starts_with("audio/") {
                if let Some(url) = fmt.get("url").and_then(|v| v.as_str()) {
                    if !url.is_empty() {
                        return Ok(Some((url.to_string(), duration_secs)));
                    }
                }
            }
        }
    }

    // Fallback: check standard muxed formats if adaptiveFormats didn't have a direct URL
    if let Some(formats) = val.pointer("/streamingData/formats").and_then(|v| v.as_array()) {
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

async fn search_innertube(client: &reqwest::Client, query: &str) -> Result<Vec<SearchResult>, String> {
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

    if let Some(contents) = val.pointer("/contents/twoColumnSearchResultsRenderer/primaryContents/sectionListRenderer/contents")
        .and_then(|v| v.as_array())
    {
        for section in contents {
            if let Some(items) = section.pointer("/itemSectionRenderer/contents").and_then(|v| v.as_array()) {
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

async fn search_html(client: &reqwest::Client, query: &str) -> Result<Vec<SearchResult>, String> {
    let encoded = urlencoding_simple(query);
    // sp=EgIQAQ%253D%253D filters by Video
    let url = format!("https://www.youtube.com/results?search_query={}&sp=EgIQAQ%253D%253D", encoded);

    let res = client.get(&url).send().await.map_err(|e| e.to_string())?;
    let html = res.text().await.map_err(|e| e.to_string())?;

    let mut results = Vec::new();

    if let Some(start) = html.find("var ytInitialData = ") {
        let json_part = &html[start + 20..];
        if let Some(end) = json_part.find(";</script>") {
            let json_str = &json_part[..end];
            if let Ok(val) = serde_json::from_str::<Value>(json_str) {
                if let Some(contents) = val.pointer("/contents/twoColumnSearchResultsRenderer/primaryContents/sectionListRenderer/contents")
                    .and_then(|v| v.as_array())
                {
                    for section in contents {
                        if let Some(items) = section.pointer("/itemSectionRenderer/contents").and_then(|v| v.as_array()) {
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

async fn search_invidious(client: &reqwest::Client, query: &str) -> Result<Vec<SearchResult>, String> {
    let encoded = urlencoding_simple(query);
    let url = format!("https://inv.tux.pizza/api/v1/search?q={}&type=video", encoded);

    let res = client.get(&url).send().await.map_err(|e| e.to_string())?;
    let items = res.json::<Vec<Value>>().await.map_err(|e| e.to_string())?;

    let mut results = Vec::new();
    for item in items.into_iter().take(15) {
        let video_id = item.get("videoId").and_then(|v| v.as_str()).unwrap_or("");
        let title = item.get("title").and_then(|v| v.as_str()).unwrap_or("Unknown Title");
        let artist = item.get("author").and_then(|v| v.as_str()).unwrap_or("YouTube Artist");
        let is_live_item = item.get("liveNow").and_then(|v| v.as_bool()).unwrap_or(false);
        let duration = if is_live_item {
            0
        } else {
            item.get("lengthSeconds").and_then(|v| v.as_u64()).unwrap_or(210)
        };

        if !video_id.is_empty() {
            results.push(SearchResult {
                title: title.to_string(),
                artist: artist.to_string(),
                album: "YouTube Music".to_string(),
                duration_secs: duration,
                source: TrackSource::YouTube,
                url_or_id: video_id.to_string(),
                thumbnail: Some(format!("https://i.ytimg.com/vi/{}/hqdefault.jpg", video_id)),
            });
        }
    }

    Ok(results)
}

fn parse_video_renderer(video: &Value) -> Option<SearchResult> {
    let video_id = video.get("videoId").and_then(|v| v.as_str())?;
    
    let title = video.pointer("/title/runs/0/text")
        .or_else(|| video.pointer("/title/simpleText"))
        .and_then(|v| v.as_str())
        .unwrap_or("YouTube Track");

    let artist = video.pointer("/ownerText/runs/0/text")
        .or_else(|| video.pointer("/shortBylineText/runs/0/text"))
        .and_then(|v| v.as_str())
        .unwrap_or("YouTube Artist");

    let is_live_video = video.pointer("/badges").map(|b| b.to_string().to_lowercase().contains("live")).unwrap_or(false)
        || video.pointer("/thumbnailOverlays").map(|o| o.to_string().to_lowercase().contains("\"live\"")).unwrap_or(false)
        || (video.pointer("/lengthText").is_none() && video.pointer("/viewCountText/runs").is_some());
    let duration_secs = if is_live_video {
        0
    } else {
        video.pointer("/lengthText/simpleText")
            .and_then(|v| v.as_str())
            .map(parse_duration_string)
            .unwrap_or(210)
    };

    let thumbnail = video.pointer("/thumbnail/thumbnails")
        .and_then(|v| v.as_array())
        .and_then(|arr| arr.last())
        .and_then(|t| t.get("url"))
        .and_then(|v| v.as_str())
        .map(|s| s.to_string())
        .unwrap_or_else(|| format!("https://i.ytimg.com/vi/{}/hqdefault.jpg", video_id));

    Some(SearchResult {
        title: title.to_string(),
        artist: artist.to_string(),
        album: "YouTube Audio".to_string(),
        duration_secs,
        source: TrackSource::YouTube,
        url_or_id: video_id.to_string(),
        thumbnail: Some(thumbnail),
    })
}

fn parse_duration_string(s: &str) -> u64 {
    let parts: Vec<&str> = s.split(':').collect();
    match parts.len() {
        2 => {
            let mins = parts[0].parse::<u64>().unwrap_or(0);
            let secs = parts[1].parse::<u64>().unwrap_or(0);
            mins * 60 + secs
        }
        3 => {
            let hours = parts[0].parse::<u64>().unwrap_or(0);
            let mins = parts[1].parse::<u64>().unwrap_or(0);
            let secs = parts[2].parse::<u64>().unwrap_or(0);
            hours * 3600 + mins * 60 + secs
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
            _ => encoded.push_str(&format!("%{:02X}", b)),
        }
    }
    encoded
}
