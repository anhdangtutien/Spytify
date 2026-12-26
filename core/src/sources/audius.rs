use crate::i18n::tr;
use crate::models::{SearchResultItem, TrackSource};
use crate::sources::SourceList;
use serde_json::Value;

const AUDIUS_HOSTS: &[&str] = &[
    "https://api.audius.co",
    "https://discoveryprovider.audius.co",
    "https://discoveryprovider2.audius.co",
];

pub fn is_audius_url(input: &str) -> bool {
    input.trim().to_ascii_lowercase().contains("audius.co/")
}

pub async fn resolve_audius_url(raw_url: &str) -> Result<Vec<SearchResultItem>, String> {
    let client = reqwest::Client::builder()
        .user_agent("Spytify/1.0")
        .redirect(reqwest::redirect::Policy::limited(5))
        .timeout(std::time::Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;

    let mut clean_url = raw_url.trim().to_string();
    if !clean_url.starts_with("http://") && !clean_url.starts_with("https://") {
        clean_url = format!("https://{clean_url}");
    }

    let encoded = urlencoding_simple(&clean_url);
    let mut last_err = String::from("Could not resolve Audius URL");

    for host in AUDIUS_HOSTS {
        let url = format!("{host}/v1/resolve?url={encoded}&app_name=Spytify");
        if let Ok(res) = client.get(&url).header("Accept", "application/json").send().await {
            if res.status().is_success() {
                if let Ok(val) = res.json::<Value>().await {
                    let mut out = Vec::new();
                    if let Some(data) = val.get("data") {
                        if let Some(arr) = data.as_array() {
                            for entry in arr {
                                if let Some(tracks) =
                                    entry.get("tracks").and_then(|v| v.as_array())
                                {
                                    for t in tracks {
                                        if let Some(parsed) = parse_single_audius_track(t, host) {
                                            out.push(parsed);
                                        }
                                    }
                                } else if let Some(parsed) = parse_single_audius_track(entry, host)
                                {
                                    out.push(parsed);
                                }
                            }
                        } else if let Some(tracks) = data.get("tracks").and_then(|v| v.as_array())
                        {
                            for t in tracks {
                                if let Some(parsed) = parse_single_audius_track(t, host) {
                                    out.push(parsed);
                                }
                            }
                        } else if let Some(parsed) = parse_single_audius_track(data, host) {
                            out.push(parsed);
                        }
                    }
                    if !out.is_empty() {
                        return Ok(out);
                    }
                }
            } else {
                last_err = format!("Audius resolve host {host} status: {}", res.status());
            }
        }
    }

    Err(last_err)
}

/// Playlist hoặc album Audius kèm tên và ảnh bìa.
pub async fn resolve_audius_list(raw_url: &str) -> Result<SourceList, String> {
    let client = reqwest::Client::builder()
        .user_agent("Spytify/1.0")
        .redirect(reqwest::redirect::Policy::limited(5))
        .timeout(std::time::Duration::from_secs(10))
        .build()
        .map_err(|e| e.to_string())?;
    let mut url = raw_url.trim().to_string();
    if !url.contains("://") {
        url = format!("https://{url}");
    }
    let encoded = urlencoding_simple(&url);

    for host in AUDIUS_HOSTS {
        let resolve = format!("{host}/v1/resolve?url={encoded}&app_name=Spytify");
        let Some(val) = get_data(&client, &resolve).await else {
            continue;
        };
        let entry = match &val {
            Value::Array(rows) => rows.first().cloned().unwrap_or_default(),
            other => other.clone(),
        };
        let mut rows = entry.get("tracks").cloned().unwrap_or_default();
        // Danh sách dài thường không kèm bài, phải hỏi thêm một lượt.
        if rows.as_array().is_none_or(Vec::is_empty) && entry.get("playlist_name").is_some() {
            if let Some(id) = entry.get("id").and_then(Value::as_str) {
                let tracks = format!("{host}/v1/playlists/{id}/tracks?app_name=Spytify");
                rows = get_data(&client, &tracks).await.unwrap_or_default();
            }
        }
        let list = build_audius_list(&entry, &rows, host);
        if !list.items.is_empty() {
            return Ok(list);
        }
    }
    Err(tr(
        "Không đọc được link Audius này. Kiểm tra lại link và chắc rằng danh sách đang công khai.",
        "Couldn't read this Audius link. Check the link and make sure the list is public.",
    )
    .to_string())
}

async fn get_data(client: &reqwest::Client, url: &str) -> Option<Value> {
    let res = client
        .get(url)
        .header("Accept", "application/json")
        .send()
        .await
        .ok()?;
    if !res.status().is_success() {
        return None;
    }
    let mut val: Value = res.json().await.ok()?;
    Some(val.get_mut("data")?.take())
}

fn build_audius_list(entry: &Value, rows: &Value, host: &str) -> SourceList {
    let Some(name) = entry.get("playlist_name").and_then(Value::as_str) else {
        // Link một bài lẻ vẫn nhập được, thành album có đúng bài đó.
        let items: Vec<_> = parse_single_audius_track(entry, host).into_iter().collect();
        return SourceList {
            title: items.first().map_or(String::new(), |item| item.title.clone()),
            cover_art: None,
            total: items.len(),
            items,
        };
    };
    let rows = rows.as_array().map(Vec::as_slice).unwrap_or_default();
    SourceList {
        title: name.to_string(),
        cover_art: entry
            .pointer("/artwork/480x480")
            .and_then(Value::as_str)
            .map(str::to_string),
        total: entry
            .get("track_count")
            .and_then(Value::as_u64)
            .map_or(rows.len(), |count| count as usize),
        items: rows
            .iter()
            .filter_map(|row| parse_single_audius_track(row, host))
            .collect(),
    }
}

pub async fn search_audius(query: &str) -> Result<Vec<SearchResultItem>, String> {
    if is_audius_url(query) {
        return resolve_audius_url(query).await;
    }

    let client = reqwest::Client::builder()
        .user_agent("Spytify/1.0")
        .redirect(reqwest::redirect::Policy::limited(5))
        .timeout(std::time::Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;

    let encoded = urlencoding_simple(query);
    let mut last_err = String::from("No Audius hosts available");

    for host in AUDIUS_HOSTS {
        let url = format!("{host}/v1/tracks/search?query={encoded}&app_name=Spytify");
        if let Ok(res) = client.get(&url).header("Accept", "application/json").send().await {
            if res.status().is_success() {
                if let Ok(val) = res.json::<Value>().await {
                    let items = parse_audius_items(&val);
                    if !items.is_empty() {
                        return Ok(items);
                    }
                }
            } else {
                last_err = format!("Audius host {host} status: {}", res.status());
            }
        }
    }

    Err(last_err)
}

fn parse_single_audius_track(item: &Value, host: &str) -> Option<SearchResultItem> {
    let track_id = item.get("id").and_then(|v| v.as_str());
    let title = item.get("title").and_then(|v| v.as_str())?;
    let artist = item
        .pointer("/user/name")
        .and_then(|v| v.as_str())
        .unwrap_or("Audius Artist");
    let duration_secs = item.get("duration").and_then(|v| v.as_u64()).unwrap_or(180);

    let artwork = item
        .pointer("/artwork/480x480")
        .and_then(|v| v.as_str())
        .or_else(|| item.pointer("/artwork/150x150").and_then(|v| v.as_str()))
        .map(|s| s.to_string());

    // `/stream/url` là link ký tạm, lưu vào lịch sử hay album rồi mở lại sau sẽ hỏng.
    let stream_url = if let Some(tid) = track_id {
        format!("{host}/v1/tracks/{tid}/stream?app_name=Spytify")
    } else if let Some(d) = item.pointer("/stream/url").and_then(|v| v.as_str()) {
        d.to_string()
    } else {
        return None;
    };

    Some(SearchResultItem {
        title: title.to_string(),
        artist: artist.to_string(),
        album: "Audius Open Music".to_string(),
        duration_secs,
        source: TrackSource::Audius,
        url_or_id: stream_url,
        thumbnail: artwork,
    })
}

fn parse_audius_items(val: &Value) -> Vec<SearchResultItem> {
    let mut results = Vec::new();
    if let Some(items) = val.get("data").and_then(|v| v.as_array()) {
        for item in items {
            if let Some(parsed) = parse_single_audius_track(item, "https://api.audius.co") {
                results.push(parsed);
            }
        }
    }
    results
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

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn reads_playlists_and_single_tracks() {
        let track = json!({"id": "D7KyD", "title": "Night", "user": {"name": "Miaki"}, "duration": 200});
        let playlist = json!({"id": "P1", "playlist_name": "Đêm", "track_count": 2, "artwork": {"480x480": "cover"}});
        let list = build_audius_list(&playlist, &json!([track]), "https://api.audius.co");
        assert_eq!((list.title.as_str(), list.total, list.items.len()), ("Đêm", 2, 1));
        assert_eq!(list.cover_art.as_deref(), Some("cover"));
        let single = build_audius_list(&track, &Value::Null, "https://api.audius.co");
        assert_eq!((single.title.as_str(), single.items.len()), ("Night", 1));
    }
}
