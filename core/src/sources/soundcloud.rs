use super::hls::{self, OnlineAudio};
use crate::i18n::tr;
use crate::models::{SearchResultItem, TrackSource};
use crate::sources::SourceList;
use serde::Deserialize;
use serde_json::Value;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Mutex;

const FALLBACK_CLIENT_IDS: &[&str] = &[
    "LvWUX1xVoJew8GCcu1uo6fljeb7Nu1rJ",
    "2t9loNfh0ekOfHG3RDuNuXJJdg1Oaika",
    "a3e059563d7fd3372b49b37f00a00bcf",
    "b46b25aa3721345d1ba73d6e4271809e",
    "iZIs9mchVcX5lhVR1EzGCddqq8gw2cgU",
    "fDoItMDbsbZz8dY16ZzARCZmzgHBPotA",
];

static ACTIVE_CLIENT_INDEX: AtomicUsize = AtomicUsize::new(0);
static CACHED_DYNAMIC_CLIENT_ID: Mutex<Option<String>> = Mutex::new(None);

pub fn is_soundcloud_url(input: &str) -> bool {
    input.trim().to_ascii_lowercase().contains("soundcloud.com/")
}

pub async fn resolve_soundcloud_url(raw_url: &str) -> Result<Vec<SearchResultItem>, String> {
    let client = reqwest::Client::builder()
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36")
        .redirect(reqwest::redirect::Policy::limited(5))
        .timeout(std::time::Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;

    let mut clean_url = raw_url.trim().to_string();
    if !clean_url.starts_with("http://") && !clean_url.starts_with("https://") {
        clean_url = format!("https://{clean_url}");
    }

    if clean_url.contains("on.soundcloud.com/") || clean_url.contains("m.soundcloud.com/") {
        if let Ok(res) = client.get(&clean_url).send().await {
            let final_url = res.url().as_str().to_string();
            if final_url.contains("soundcloud.com/") {
                clean_url = final_url;
            }
        }
    }
    clean_url = clean_url.split('?').next().unwrap_or(&clean_url).to_string();
    let encoded_url = urlencoding_simple(&clean_url);

    for cid in get_candidate_client_ids(&client).await {
        let resolve_api =
            format!("https://api-v2.soundcloud.com/resolve?url={encoded_url}&client_id={cid}");
        if let Ok(res) = client
            .get(&resolve_api)
            .header("Accept", "application/json")
            .header("Origin", "https://soundcloud.com")
            .header("Referer", "https://soundcloud.com/")
            .send()
            .await
        {
            if res.status().is_success() {
                if let Ok(val) = res.json::<Value>().await {
                    let kind = val.get("kind").and_then(|v| v.as_str()).unwrap_or("");
                    if kind == "playlist" {
                        if let Some(arr) = val.get("tracks").and_then(|v| v.as_array()) {
                            let parsed: Vec<SearchResultItem> =
                                arr.iter().filter_map(parse_sc_track).collect();
                            if !parsed.is_empty() {
                                return Ok(parsed);
                            }
                        }
                    } else if let Some(track) = parse_sc_track(&val) {
                        return Ok(vec![track]);
                    }
                }
            }
        }
    }

    let oembed_url = format!("https://soundcloud.com/oembed?format=json&url={encoded_url}");
    if let Ok(res) = client
        .get(&oembed_url)
        .header("Accept", "application/json")
        .send()
        .await
    {
        if res.status().is_success() {
            if let Ok(val) = res.json::<Value>().await {
                if let Some(title) = val.get("title").and_then(|v| v.as_str()) {
                    let artist = val
                        .get("author_name")
                        .and_then(|v| v.as_str())
                        .unwrap_or("SoundCloud Artist")
                        .to_string();
                    let thumbnail = val
                        .get("thumbnail_url")
                        .and_then(|v| v.as_str())
                        .map(|s| s.to_string());
                    return Ok(vec![SearchResultItem {
                        title: title.to_string(),
                        artist,
                        album: "SoundCloud Direct Link".to_string(),
                        duration_secs: 210,
                        source: TrackSource::SoundCloud,
                        url_or_id: clean_url,
                        thumbnail,
                    }]);
                }
            }
        }
    }

    Err("Could not resolve SoundCloud URL".to_string())
}

/// Playlist hoặc album SoundCloud, kể cả những bài mà trang chỉ trả về mã số.
pub async fn resolve_soundcloud_list(raw_url: &str, limit: usize) -> Result<SourceList, String> {
    let client = reqwest::Client::builder()
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36")
        .redirect(reqwest::redirect::Policy::limited(5))
        .timeout(std::time::Duration::from_secs(12))
        .build()
        .map_err(|e| e.to_string())?;

    let mut url = raw_url.trim().to_string();
    if !url.contains("://") {
        url = format!("https://{url}");
    }
    if url.contains("on.soundcloud.com/") || url.contains("m.soundcloud.com/") {
        if let Ok(res) = client.get(&url).send().await {
            if res.url().as_str().contains("soundcloud.com/") {
                url = res.url().to_string();
            }
        }
    }
    let url = url.split('?').next().unwrap_or(&url).to_string();
    let encoded = urlencoding_simple(&url);

    for cid in get_candidate_client_ids(&client).await {
        let resolve =
            format!("https://api-v2.soundcloud.com/resolve?url={encoded}&client_id={cid}");
        let Some(val) = get_json(&client, &resolve).await else {
            continue;
        };
        if val.get("kind").and_then(Value::as_str) != Some("playlist") {
            // Link một bài lẻ vẫn nhập được, thành album có đúng bài đó.
            let Some(track) = parse_sc_track(&val) else {
                break;
            };
            return Ok(SourceList {
                title: track.title.clone(),
                cover_art: track.thumbnail.clone(),
                items: vec![track],
                total: 1,
            });
        }
        // SoundCloud chỉ gửi đủ thông tin vài bài đầu, các bài sau chỉ có mã số.
        let missing = missing_sc_ids(&val, limit);
        let mut details = Vec::new();
        for ids in missing.chunks(50) {
            let tracks = format!(
                "https://api-v2.soundcloud.com/tracks?ids={}&client_id={cid}",
                ids.join(",")
            );
            if let Some(Value::Array(rows)) = get_json(&client, &tracks).await {
                details.extend(rows);
            }
        }
        let list = build_sc_list(&val, &details, limit);
        if !list.items.is_empty() {
            return Ok(list);
        }
    }
    Err(tr(
        "Không đọc được link SoundCloud này. Kiểm tra lại link và chắc rằng danh sách đang công khai.",
        "Couldn't read this SoundCloud link. Check the link and make sure the list is public.",
    )
    .to_string())
}

async fn get_json(client: &reqwest::Client, url: &str) -> Option<Value> {
    let res = client
        .get(url)
        .header("Accept", "application/json")
        .header("Origin", "https://soundcloud.com")
        .header("Referer", "https://soundcloud.com/")
        .send()
        .await
        .ok()?;
    if !res.status().is_success() {
        return None;
    }
    res.json().await.ok()
}

fn sc_playlist_rows(playlist: &Value, limit: usize) -> impl Iterator<Item = &Value> {
    playlist
        .get("tracks")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .take(limit)
}

fn missing_sc_ids(playlist: &Value, limit: usize) -> Vec<String> {
    sc_playlist_rows(playlist, limit)
        .filter(|row| row.get("title").is_none())
        .filter_map(|row| row.get("id").and_then(Value::as_u64))
        .map(|id| id.to_string())
        .collect()
}

/// Ghép thông tin tải thêm vào đúng vị trí trong danh sách gốc.
fn build_sc_list(playlist: &Value, details: &[Value], limit: usize) -> SourceList {
    let id_of = |row: &Value| row.get("id").and_then(Value::as_u64);
    let items = sc_playlist_rows(playlist, limit)
        .filter_map(|row| {
            parse_sc_track(row).or_else(|| {
                let id = id_of(row)?;
                parse_sc_track(details.iter().find(|full| id_of(full) == Some(id))?)
            })
        })
        .collect();
    let rows = playlist
        .get("tracks")
        .and_then(Value::as_array)
        .map_or(0, Vec::len);
    SourceList {
        title: playlist
            .get("title")
            .and_then(Value::as_str)
            .unwrap_or("SoundCloud")
            .to_string(),
        cover_art: playlist
            .get("artwork_url")
            .and_then(Value::as_str)
            .map(|url| url.replace("-large", "-t500x500")),
        items,
        total: playlist
            .get("track_count")
            .and_then(Value::as_u64)
            .map_or(rows, |count| count as usize),
    }
}

/// Các luồng nghe được trọn bài, tốt nhất đứng đầu: link API và có phải HLS không.
///
/// SoundCloud đã bỏ file MP3 cho hầu hết các bài, giờ chủ yếu là HLS. Bài của
/// hãng lớn chỉ còn luồng khóa bản quyền nên không có gì ở đây.
fn playable_streams(track: &Value) -> Vec<(&str, bool)> {
    let transcodings = track.pointer("/media/transcodings").and_then(Value::as_array);
    let mut streams: Vec<(u8, &str, bool)> = transcodings
        .into_iter()
        .flatten()
        // Bài trả phí chỉ cho nghe thử 30 giây.
        .filter(|t| !t["snipped"].as_bool().unwrap_or(false))
        .filter_map(|t| {
            let url = t["url"].as_str()?;
            let is_mp4 = t.pointer("/format/mime_type")?.as_str()?.starts_with("audio/mp4");
            let low_quality = u8::from(t["quality"].as_str() == Some("lq"));
            match t.pointer("/format/protocol")?.as_str()? {
                "progressive" => Some((0, url, false)),
                "hls" if is_mp4 => Some((1 + low_quality, url, true)),
                _ => None,
            }
        })
        .collect();
    streams.sort_by_key(|(rank, ..)| *rank);
    streams.into_iter().map(|(_, url, hls)| (url, hls)).collect()
}

pub async fn resolve_soundcloud_stream(track_url: &str) -> Result<OnlineAudio, String> {
    let client = reqwest::Client::builder()
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36")
        .redirect(reqwest::redirect::Policy::limited(5))
        .timeout(std::time::Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;

    let clean = track_url.split('?').next().unwrap_or(track_url).trim();
    if clean.contains("sndcdn.com/") {
        return Ok(OnlineAudio::File(track_url.to_string()));
    }

    let encoded = urlencoding_simple(clean);
    let mut last_error = None;
    for cid in get_candidate_client_ids(&client).await {
        let resolve_api =
            format!("https://api-v2.soundcloud.com/resolve?url={encoded}&client_id={cid}");
        let Some(track) = get_json(&client, &resolve_api).await else {
            continue;
        };
        if track.pointer("/media/transcodings").is_none() {
            continue;
        }
        let streams = playable_streams(&track);
        if streams.is_empty() {
            return Err(hls::locked());
        }
        for (api_url, is_hls) in streams {
            let sep = if api_url.contains('?') { '&' } else { '?' };
            let media_url = format!("{api_url}{sep}client_id={cid}");
            let media = get_json(&client, &media_url).await;
            let Some(stream) = media.as_ref().and_then(|m| m["url"].as_str()).filter(|u| !u.is_empty())
            else {
                continue;
            };
            if !is_hls {
                return Ok(OnlineAudio::File(stream.to_string()));
            }
            match hls::open_playlist(&client, stream).await {
                Ok(parts) => return Ok(OnlineAudio::Parts(parts)),
                Err(err) => last_error = Some(err),
            }
        }
    }
    // Mã truy cập có thể đã hết hạn, lần sau lấy mã mới.
    if let Ok(mut id) = CACHED_DYNAMIC_CLIENT_ID.lock() {
        *id = None;
    }
    Err(last_error.unwrap_or_else(|| {
        tr("SoundCloud chưa trả về luồng phát cho bài này", "SoundCloud has no playable stream for this song").to_string()
    }))
}

pub async fn search_soundcloud(query: &str) -> Result<Vec<SearchResultItem>, String> {
    if is_soundcloud_url(query) {
        return resolve_soundcloud_url(query).await;
    }

    let client = reqwest::Client::builder()
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36")
        .timeout(std::time::Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;

    if let Ok(results) = search_via_api_v2(&client, query).await {
        if !results.is_empty() {
            return Ok(results);
        }
    }

    if let Ok(results) = search_via_hydration(&client, query).await {
        if !results.is_empty() {
            return Ok(results);
        }
    }

    if let Ok(results) = search_via_duckduckgo(&client, query).await {
        if !results.is_empty() {
            return Ok(results);
        }
    }

    Err("No SoundCloud tracks found".to_string())
}

/// Mã truy cập nằm sẵn trong trang chủ, khỏi phải tải các file script.
fn page_client_id(html: &str) -> Option<String> {
    let (_, rest) = html.split_once(r#""hydratable":"apiClient","data":{"id":""#)?;
    let id = rest.split('"').next()?;
    (id.len() >= 20 && id.chars().all(|c| c.is_ascii_alphanumeric())).then(|| id.to_string())
}

async fn get_or_fetch_client_id(client: &reqwest::Client) -> Option<String> {
    if let Ok(guard) = CACHED_DYNAMIC_CLIENT_ID.lock() {
        if let Some(id) = guard.as_ref() {
            return Some(id.clone());
        }
    }

    if let Ok(res) = client.get("https://soundcloud.com").send().await {
        if let Ok(html) = res.text().await {
            if let Some(id) = page_client_id(&html) {
                if let Ok(mut guard) = CACHED_DYNAMIC_CLIENT_ID.lock() {
                    *guard = Some(id.clone());
                }
                return Some(id);
            }
            let mut script_urls = Vec::new();
            for part in html.split("<script crossorigin src=\"") {
                if let Some(end) = part.find(".js\"") {
                    let url = &part[..end + 3];
                    if url.starts_with("https://") && url.contains("sndcdn.com") {
                        script_urls.push(url.to_string());
                    }
                }
            }

            for script_url in script_urls.into_iter().rev().take(3) {
                if let Ok(s_res) = client.get(&script_url).send().await {
                    if let Ok(js_code) = s_res.text().await {
                        if let Some(idx) = js_code.find("client_id:\"") {
                            let sub = &js_code[idx + 11..];
                            if let Some(end_quote) = sub.find('"') {
                                let found_id = sub[..end_quote].to_string();
                                if found_id.len() >= 30 {
                                    if let Ok(mut guard) = CACHED_DYNAMIC_CLIENT_ID.lock() {
                                        *guard = Some(found_id.clone());
                                    }
                                    return Some(found_id);
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    None
}

async fn get_candidate_client_ids(client: &reqwest::Client) -> Vec<String> {
    let mut ids = Vec::new();
    if let Some(dyn_id) = get_or_fetch_client_id(client).await {
        ids.push(dyn_id);
    }
    for &cid in FALLBACK_CLIENT_IDS {
        if !ids.iter().any(|existing| existing == cid) {
            ids.push(cid.to_string());
        }
    }
    ids
}

async fn search_via_api_v2(
    client: &reqwest::Client,
    query: &str,
) -> Result<Vec<SearchResultItem>, String> {
    let encoded = urlencoding_simple(query);

    if let Some(dyn_id) = get_or_fetch_client_id(client).await {
        if let Ok(results) = query_api_endpoint(client, &encoded, &dyn_id).await {
            if !results.is_empty() {
                return Ok(results);
            }
        }
    }

    let start_idx = ACTIVE_CLIENT_INDEX.load(Ordering::Relaxed) % FALLBACK_CLIENT_IDS.len();
    for i in 0..FALLBACK_CLIENT_IDS.len() {
        let idx = (start_idx + i) % FALLBACK_CLIENT_IDS.len();
        let client_id = FALLBACK_CLIENT_IDS[idx];
        if let Ok(results) = query_api_endpoint(client, &encoded, client_id).await {
            if !results.is_empty() {
                ACTIVE_CLIENT_INDEX.store(idx, Ordering::Relaxed);
                return Ok(results);
            }
        }
    }

    Err("All SoundCloud API v2 attempts failed".to_string())
}

async fn query_api_endpoint(
    client: &reqwest::Client,
    encoded_query: &str,
    client_id: &str,
) -> Result<Vec<SearchResultItem>, String> {
    let url = format!(
        "https://api-v2.soundcloud.com/search/tracks?q={encoded_query}&client_id={client_id}&limit=25&offset=0&linked_partitioning=1&app_version=1719000000&app_locale=en"
    );

    let res = client
        .get(&url)
        .header("Accept", "application/json, text/javascript, */*; q=0.01")
        .header("Origin", "https://soundcloud.com")
        .header("Referer", "https://soundcloud.com/")
        .send()
        .await
        .map_err(|e| e.to_string())?;

    if res.status().is_success() {
        if let Ok(val) = res.json::<Value>().await {
            if let Some(collection) = val.get("collection").and_then(|v| v.as_array()) {
                let results: Vec<SearchResultItem> =
                    collection.iter().filter_map(parse_sc_track).collect();
                if !results.is_empty() {
                    return Ok(results);
                }
            }
        }
    }

    Err("Failed to parse SoundCloud API v2 response".to_string())
}

async fn search_via_duckduckgo(
    client: &reqwest::Client,
    query: &str,
) -> Result<Vec<SearchResultItem>, String> {
    let ddg_query = format!("site:soundcloud.com {query}");
    let url = format!(
        "https://html.duckduckgo.com/html/?q={}",
        urlencoding_simple(&ddg_query)
    );

    let res = client
        .get(&url)
        .header("Accept", "text/html,application/xhtml+xml")
        .header("Referer", "https://html.duckduckgo.com/")
        .send()
        .await
        .map_err(|e| e.to_string())?;

    let html = res.text().await.map_err(|e| e.to_string())?;
    let mut results = Vec::new();

    for part in html.split("class=\"result__body") {
        if let Some(href_pos) = part.find("class=\"result__url\" href=\"") {
            let after_href = &part[href_pos + 26..];
            if let Some(end_href) = after_href.find('"') {
                let raw_url = after_href[..end_href].trim();
                let target_url = if raw_url.contains("uddg=") {
                    let encoded = raw_url
                        .split("uddg=")
                        .nth(1)
                        .unwrap_or("")
                        .split('&')
                        .next()
                        .unwrap_or("");
                    urldecode_simple(encoded)
                } else if raw_url.starts_with("http") {
                    raw_url.to_string()
                } else {
                    format!("https://{}", raw_url.trim_start_matches("//"))
                };

                if target_url.contains("soundcloud.com/")
                    && !target_url.contains("/search")
                    && !target_url.contains("/tags")
                {
                    let title = if let Some(title_pos) = part.find("class=\"result__title\">") {
                        let after_t = &part[title_pos + 22..];
                        clean_html_text(after_t.split("</a>").next().unwrap_or("SoundCloud Track"))
                    } else {
                        "SoundCloud Track".to_string()
                    };

                    let artist = target_url
                        .split("soundcloud.com/")
                        .nth(1)
                        .and_then(|p| p.split('/').next())
                        .unwrap_or("SoundCloud Artist")
                        .replace('-', " ");

                    results.push(SearchResultItem {
                        title,
                        artist,
                        album: "SoundCloud".to_string(),
                        duration_secs: 180,
                        source: TrackSource::SoundCloud,
                        url_or_id: target_url,
                        thumbnail: None,
                    });
                }
            }
        }
        if results.len() >= 20 {
            break;
        }
    }

    if results.is_empty() {
        Err("DuckDuckGo returned no SoundCloud results".to_string())
    } else {
        Ok(results)
    }
}

async fn search_via_hydration(
    client: &reqwest::Client,
    query: &str,
) -> Result<Vec<SearchResultItem>, String> {
    let url = format!(
        "https://soundcloud.com/search/sounds?q={}",
        urlencoding_simple(query)
    );

    let res = client
        .get(&url)
        .header("Accept", "text/html,application/xhtml+xml")
        .send()
        .await
        .map_err(|e| e.to_string())?;

    let html = res.text().await.map_err(|e| e.to_string())?;
    let marker = "window.__sc_hydration = ";
    if let Some(start) = html.find(marker) {
        let after_marker = &html[start + marker.len()..];
        if after_marker.starts_with('[') {
            let json_slice = if let Some(end_script) = after_marker.find("</script>") {
                let s = after_marker[..end_script].trim();
                s.strip_suffix(';').unwrap_or(s)
            } else {
                after_marker
            };
            let mut de = serde_json::Deserializer::from_str(json_slice);
            if let Ok(val) = Value::deserialize(&mut de) {
                if let Some(arr) = val.as_array() {
                    for item in arr {
                        if item.get("hydratable").and_then(|v| v.as_str()) == Some("collection") {
                            if let Some(collection) = item.get("data").and_then(|v| v.as_array()) {
                                let results: Vec<SearchResultItem> = collection
                                    .iter()
                                    .filter_map(|it| parse_sc_track(it.get("track").unwrap_or(it)))
                                    .collect();
                                if !results.is_empty() {
                                    return Ok(results);
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Err("Failed to parse SoundCloud hydration JSON".to_string())
}

fn parse_sc_track(track: &Value) -> Option<SearchResultItem> {
    let title = track.get("title").and_then(|v| v.as_str())?;
    let permalink_url = track.get("permalink_url").and_then(|v| v.as_str())?;
    let duration_ms = track
        .get("duration")
        .and_then(|v| v.as_u64())
        .unwrap_or(180_000);

    let artist = track
        .pointer("/user/username")
        .and_then(|v| v.as_str())
        .unwrap_or("SoundCloud Artist")
        .to_string();

    let artwork = track
        .get("artwork_url")
        .and_then(|v| v.as_str())
        .map(|url| {
            url.replace("-large", "-t300x300")
                .replace("-t67x67", "-t300x300")
        })
        .or_else(|| {
            track
                .pointer("/user/avatar_url")
                .and_then(|v| v.as_str())
                .map(|s| s.to_string())
        });

    Some(SearchResultItem {
        title: title.to_string(),
        artist,
        album: "SoundCloud".to_string(),
        duration_secs: duration_ms / 1000,
        source: TrackSource::SoundCloud,
        url_or_id: permalink_url.to_string(),
        thumbnail: artwork,
    })
}

fn clean_html_text(raw: &str) -> String {
    let mut clean = String::new();
    let mut in_tag = false;
    for c in raw.chars() {
        if c == '<' {
            in_tag = true;
        } else if c == '>' {
            in_tag = false;
        } else if !in_tag {
            clean.push(c);
        }
    }
    clean
        .replace("&amp;", "&")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .trim()
        .to_string()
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

fn urldecode_simple(s: &str) -> String {
    let mut res = String::new();
    let mut chars = s.chars().peekable();
    while let Some(c) = chars.next() {
        if c == '%' {
            let hex: String = chars.by_ref().take(2).collect();
            if let Ok(byte) = u8::from_str_radix(&hex, 16) {
                res.push(byte as char);
            }
        } else if c == '+' {
            res.push(' ');
        } else {
            res.push(c);
        }
    }
    res
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn picks_full_unprotected_streams_best_first() {
        let stream = |protocol: &str, mime: &str, quality: &str, snipped: bool| {
            serde_json::json!({
                "url": format!("{protocol}/{quality}"), "snipped": snipped, "quality": quality,
                "format": {"protocol": protocol, "mime_type": mime},
            })
        };
        let aac = "audio/mp4; codecs=\"mp4a.40.2\"";
        let song = serde_json::json!({"media": {"transcodings": [
            stream("hls", aac, "lq", false),
            stream("hls", aac, "sq", false),
            stream("hls", "audio/mpegurl", "abr", false),
        ]}});
        assert_eq!(playable_streams(&song), [("hls/sq", true), ("hls/lq", true)]);

        let locked = serde_json::json!({"media": {"transcodings": [
            stream("progressive", "audio/mpeg", "sq", true),
            stream("cbc-encrypted-hls", aac, "sq", false),
        ]}});
        assert!(playable_streams(&locked).is_empty());
    }

    #[tokio::test]
    #[ignore = "cần mạng"]
    async fn live_soundcloud_songs_have_a_stream() {
        for query in ["DAVID Laid OUTSIDE", "Sơn Tùng M-TP"] {
            for song in search_soundcloud(query).await.unwrap().iter().take(3) {
                let stream = resolve_soundcloud_stream(&song.url_or_id).await;
                println!("{} | {:?}", song.title, stream.as_ref().map(|s| match s {
                    OnlineAudio::File(_) => 1,
                    OnlineAudio::Parts(parts) => parts.len(),
                }));
                assert!(stream.is_ok());
            }
        }
    }

    #[test]
    fn reads_the_client_id_from_the_page() {
        let html = r#"[{"hydratable":"apiClient","data":{"id":"QhVEWrrJKvW4uSU5u5EoI0FTXYUGzy5k","isExpiring":true}}]"#;
        assert_eq!(page_client_id(html).as_deref(), Some("QhVEWrrJKvW4uSU5u5EoI0FTXYUGzy5k"));
        assert_eq!(page_client_id("<html></html>"), None);
    }

    #[test]
    fn playlist_keeps_order_and_fills_in_partial_tracks() {
        let full = |id: u64| {
            json!({"id": id, "title": format!("Bài {id}"), "permalink_url": format!("https://soundcloud.com/a/{id}"), "duration": 200_000})
        };
        let playlist = json!({
            "kind": "playlist", "title": "Đêm", "track_count": 4,
            "artwork_url": "https://i1.sndcdn.com/x-large.jpg",
            "tracks": [full(1), {"id": 2}, {"id": 3}, {"id": 4}]
        });
        assert_eq!(missing_sc_ids(&playlist, 3), ["2", "3"]);
        let list = build_sc_list(&playlist, &[full(4), full(2)], 500);
        let titles: Vec<&str> = list.items.iter().map(|item| item.title.as_str()).collect();
        assert_eq!(titles, ["Bài 1", "Bài 2", "Bài 4"]);
        assert_eq!((list.title.as_str(), list.total), ("Đêm", 4));
    }
}
