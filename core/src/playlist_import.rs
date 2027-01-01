use crate::i18n::tr;
use crate::tr_format;
use crate::models::{TrackItem, TrackSource};
use crate::sources::{audius, soundcloud, substitute, youtube, SourceList};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::HashSet;
use std::time::Duration;

/// Danh sách dài hơn thì chỉ lấy phần đầu.
const MAX_TRACKS: usize = 500;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ExternalPlaylistResult {
    pub provider: String,
    pub title: String,
    pub cover_art: Option<String>,
    pub tracks: Vec<TrackItem>,
    /// Số bài trong danh sách gốc, kể cả bài không lấy được.
    pub total: u32,
    /// Dịch vụ không cho phát ở đây: mỗi bài phải qua `match_external_track`.
    pub needs_match: bool,
}

fn is_valid_yt_video_id(id: &str) -> bool {
    id.len() == 11
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

fn is_valid_yt_playlist_id(id: &str) -> bool {
    id.len() >= 12
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

pub fn extract_youtube_playlist_id(url: &str) -> Option<String> {
    let trimmed = url.trim();
    let lower = trimmed.to_ascii_lowercase();
    if !lower.contains("youtube.com/") && !lower.contains("youtu.be/") {
        return None;
    }
    for marker in ["?list=", "&list="] {
        if let Some(pos) = trimmed.find(marker) {
            let candidate = trimmed[pos + marker.len()..]
                .split(['&', '#', '/', '?'])
                .next()
                .unwrap_or("")
                .trim();
            if is_valid_yt_playlist_id(candidate) {
                return Some(candidate.to_string());
            }
        }
    }
    None
}

/// Trang album của YouTube Music, ví dụ music.youtube.com/browse/MPREb_...
fn extract_youtube_album_id(url: &str) -> Option<String> {
    let (_, rest) = url.split_once("music.youtube.com/browse/")?;
    let id = rest.split(['?', '#', '/', '&']).next().unwrap_or("");
    (id.starts_with("MPREb_") && is_valid_yt_playlist_id(id)).then(|| id.to_string())
}

pub fn extract_spotify_target(url: &str) -> Option<(String, String)> {
    let trimmed = url.trim();
    if !trimmed.to_ascii_lowercase().contains("open.spotify.com/") {
        return None;
    }
    let without_query = trimmed.split(['?', '#']).next().unwrap_or(trimmed);
    let segments: Vec<&str> = without_query.split('/').filter(|s| !s.is_empty()).collect();
    for i in 0..segments.len() {
        let seg = segments[i].to_ascii_lowercase();
        if (seg == "playlist" || seg == "album") && i + 1 < segments.len() {
            let id = segments[i + 1].trim();
            if id.len() >= 10 && id.chars().all(|c| c.is_ascii_alphanumeric()) {
                return Some((seg, id.to_string()));
            }
        }
    }
    None
}

fn is_deezer_url(url: &str) -> bool {
    let lower = url.trim().to_ascii_lowercase();
    let rest = lower.split_once("://").map_or(lower.as_str(), |(_, rest)| rest);
    let host = rest.split(['/', '?', '#']).next().unwrap_or("");
    host == "deezer.com" || host.ends_with(".deezer.com") || host == "deezer.page.link"
}

pub fn extract_deezer_target(url: &str) -> Option<(String, String)> {
    if !is_deezer_url(url) {
        return None;
    }
    let path = url.trim().split(['?', '#']).next().unwrap_or("");
    let segments: Vec<&str> = path.split('/').collect();
    segments.windows(2).find_map(|pair| {
        let kind = pair[0].to_ascii_lowercase();
        let numeric = !pair[1].is_empty() && pair[1].chars().all(|c| c.is_ascii_digit());
        (numeric && (kind == "playlist" || kind == "album")).then(|| (kind, pair[1].to_string()))
    })
}

pub fn detect_external_playlist_provider(url: &str) -> Option<&'static str> {
    let trimmed = url.trim();
    let lower = trimmed.to_ascii_lowercase();
    if trimmed.is_empty() {
        return None;
    }
    if extract_youtube_playlist_id(trimmed).is_some() || extract_youtube_album_id(trimmed).is_some()
    {
        return Some("youtube");
    }
    if extract_spotify_target(trimmed).is_some()
        || lower.contains("spotify.link/")
        || lower.contains("spoti.fi/")
    {
        return Some("spotify");
    }
    if is_deezer_url(trimmed) {
        return Some("deezer");
    }
    if soundcloud::is_soundcloud_url(trimmed) {
        return Some("soundcloud");
    }
    if audius::is_audius_url(trimmed) {
        return Some("audius");
    }
    None
}

pub async fn import_external_playlist(url: &str) -> Result<ExternalPlaylistResult, String> {
    let provider = detect_external_playlist_provider(url).ok_or_else(|| {
        tr(
            "Chỉ hỗ trợ link playlist/album từ YouTube Music, SoundCloud, Spotify, Deezer hoặc Audius.",
            "Use a playlist or album link from YouTube Music, SoundCloud, Spotify, Deezer or Audius.",
        )
        .to_string()
    })?;

    match provider {
        "youtube" => {
            let browse_id = match extract_youtube_playlist_id(url) {
                Some(id) => format!("VL{id}"),
                None => extract_youtube_album_id(url).unwrap_or_default(),
            };
            import_youtube_playlist(&browse_id).await
        }
        "spotify" => import_spotify_playlist(url).await,
        "deezer" => import_deezer_playlist(url).await,
        "soundcloud" => Ok(from_source_list(
            provider,
            soundcloud::resolve_soundcloud_list(url, MAX_TRACKS).await?,
        )),
        _ => Ok(from_source_list(
            provider,
            audius::resolve_audius_list(url).await?,
        )),
    }
}

fn from_source_list(provider: &str, list: SourceList) -> ExternalPlaylistResult {
    let mut seen = HashSet::new();
    let mut tracks: Vec<TrackItem> = list.items.iter().map(|item| item.to_track_item()).collect();
    tracks.retain(|track| seen.insert(track.id.clone()));
    tracks.truncate(MAX_TRACKS);
    ExternalPlaylistResult {
        provider: provider.to_string(),
        title: list.title,
        cover_art: list
            .cover_art
            .or_else(|| tracks.first().and_then(|track| track.cover_art.clone())),
        total: list.total.max(tracks.len()) as u32,
        tracks,
        needs_match: false,
    }
}

/// Bài của dịch vụ khác, chưa có link phát.
fn unmatched_track(
    index: usize,
    title: &str,
    artist: &str,
    album: &str,
    duration_secs: u64,
    cover_art: Option<String>,
) -> TrackItem {
    TrackItem {
        id: format!("import_{index}"),
        title: title.trim().to_string(),
        artist: artist.replace('\u{a0}', " ").trim().to_string(),
        album: album.to_string(),
        duration_secs,
        path_or_url: String::new(),
        cover_art,
        source: TrackSource::Catalog,
        file_size_bytes: None,
    }
}

/// Bỏ phần ghi công như "(feat. Shakira)" hay "[From GTA VI]", vì nơi khác
/// thường ghi khác đi hoặc không ghi.
fn strip_credits(title: &str) -> String {
    const CREDITS: [&str; 7] = ["feat", "ft", "featuring", "featured", "with", "from", "avec"];
    let mut out = String::with_capacity(title.len());
    let mut rest = title;
    while let Some(start) = rest.find(['(', '[']) {
        let close = if rest[start..].starts_with('(') { ')' } else { ']' };
        let Some(len) = rest[start..].find(close) else {
            break;
        };
        let end = start + len + 1;
        let first_word = rest[start + 1..end - 1]
            .split(|c: char| !c.is_alphanumeric())
            .next()
            .unwrap_or("")
            .to_lowercase();
        out.push_str(&rest[..start]);
        if !CREDITS.contains(&first_word.as_str()) {
            out.push_str(&rest[start..end]);
        }
        rest = &rest[end..];
    }
    out.push_str(rest);
    let clean = out.split_whitespace().collect::<Vec<_>>().join(" ");
    if clean.is_empty() {
        title.to_string()
    } else {
        clean
    }
}

/// Tìm bản phát được của một bài từ Spotify hoặc Deezer. `None` khi không có bản nào đủ giống.
pub async fn match_external_track(track: &TrackItem) -> Option<TrackItem> {
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(8))
        .build()
        .ok()?;
    let wanted = TrackItem {
        title: strip_credits(&track.title),
        ..track.clone()
    };
    let query = format!("{} {}", wanted.title, wanted.artist);
    let songs = youtube::search_youtube_music(&client, &query)
        .await
        .unwrap_or_default();
    let found = match substitute::rank(&wanted, songs).into_iter().next() {
        Some(found) => found.track,
        None => substitute::find_substitutes(&wanted).await.into_iter().next()?.track,
    };
    let prefix = match found.source {
        TrackSource::YouTube => "yt",
        TrackSource::SoundCloud => "sc",
        TrackSource::Audius => "aud",
        _ => return None,
    };
    // Giữ tên bài, nghệ sĩ và ảnh bìa gốc, chỉ lấy link phát.
    Some(TrackItem {
        id: format!("{prefix}_{}", found.path_or_url),
        path_or_url: found.path_or_url,
        source: found.source,
        duration_secs: found.duration_secs,
        ..track.clone()
    })
}

pub(crate) async fn fetch_ytm_json(
    client: &reqwest::Client,
    endpoint: &str,
    fields: &[(&str, &str)],
) -> Result<Value, String> {
    fetch_ytm_json_in(client, "en", endpoint, fields).await
}

/// `language` đổi cả thứ tự kết quả: tìm "25" bằng tiếng Việt mới ra album của Adele.
pub(crate) async fn fetch_ytm_json_in(
    client: &reqwest::Client,
    language: &str,
    endpoint: &str,
    fields: &[(&str, &str)],
) -> Result<Value, String> {
    let mut payload = json!({
        "context": {
            "client": {
                "clientName": "WEB_REMIX",
                "clientVersion": "1.20260101.01.00",
                "hl": language,
                "gl": "VN"
            }
        }
    });
    for (k, v) in fields {
        payload[*k] = json!(v);
    }
    let url = format!("https://music.youtube.com/youtubei/v1/{endpoint}?prettyPrint=false");
    let resp = client
        .post(&url)
        .header("Origin", "https://music.youtube.com")
        .json(&payload)
        .send()
        .await
        .map_err(|e| format!("{e}"))?;
    if !resp.status().is_success() {
        return Err(format!("HTTP {}", resp.status().as_u16()));
    }
    resp.json().await.map_err(|e| format!("{e}"))
}

pub(crate) async fn fetch_ytm_page(
    client: &reqwest::Client,
    key: &str,
    value: &str,
) -> Result<Value, String> {
    fetch_ytm_json(client, "browse", &[(key, value)])
        .await
        .map_err(|e| {
            if e.starts_with("HTTP ") {
                tr(
                    "Playlist YouTube này không công khai hoặc không còn nữa.",
                    "This YouTube playlist isn't public or no longer exists.",
                )
                .to_string()
            } else {
                tr_format!(
                    "Không tải được YouTube Playlist: {e}",
                    "Couldn't load the YouTube playlist: {e}"
                )
            }
        })
}

/// YouTube Music đọc được cả playlist YouTube thường, và cho tên nghệ sĩ rõ hơn.
async fn import_youtube_playlist(browse_id: &str) -> Result<ExternalPlaylistResult, String> {
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(15))
        .build()
        .map_err(|e| e.to_string())?;

    let mut page = fetch_ytm_page(&client, "browseId", browse_id).await?;
    let mut list = parse_ytm_list(&page);
    let mut used = HashSet::new();
    while list.tracks.len() < MAX_TRACKS {
        let Some(token) = find_value(&page, "continuationCommand")
            .and_then(|v| v.get("token"))
            .and_then(Value::as_str)
            .map(str::to_string)
        else {
            break;
        };
        if !used.insert(token.clone()) {
            break;
        }
        // Mất một trang giữa chừng thì vẫn giữ những bài đã đọc được.
        let Ok(next) = fetch_ytm_page(&client, "continuation", &token).await else {
            break;
        };
        page = next;
        if collect_ytm_tracks(&page, &mut list) == 0 {
            break;
        }
    }

    let mut seen = HashSet::new();
    list.tracks.retain(|track| seen.insert(track.id.clone()));
    list.tracks.truncate(MAX_TRACKS);
    if list.tracks.is_empty() {
        return Err(tr(
            "Không tìm thấy bài hát công khai nào trong link YouTube này. Danh sách radio và mix tự động chưa nhập được.",
            "This YouTube link has no public songs. Radio and auto-generated mixes can't be imported.",
        )
        .to_string());
    }
    Ok(ExternalPlaylistResult {
        provider: "youtube".to_string(),
        title: list.title,
        cover_art: list
            .cover_art
            .or_else(|| list.tracks[0].cover_art.clone()),
        total: list.total.max(list.tracks.len()) as u32,
        tracks: list.tracks,
        needs_match: false,
    })
}

struct YtmList {
    title: String,
    artist: String,
    cover_art: Option<String>,
    total: usize,
    tracks: Vec<TrackItem>,
}

pub(crate) fn find_value<'a>(val: &'a Value, key: &str) -> Option<&'a Value> {
    match val {
        Value::Object(map) => map
            .get(key)
            .or_else(|| map.values().find_map(|v| find_value(v, key))),
        Value::Array(items) => items.iter().find_map(|v| find_value(v, key)),
        _ => None,
    }
}

pub(crate) fn runs_text(val: Option<&Value>) -> String {
    val.and_then(|v| v.get("runs"))
        .and_then(Value::as_array)
        .map(|runs| {
            runs.iter()
                .filter_map(|run| run.get("text").and_then(Value::as_str))
                .collect::<String>()
        })
        .unwrap_or_default()
        .trim()
        .to_string()
}

fn parse_ytm_list(page: &Value) -> YtmList {
    let header = find_value(page, "musicResponsiveHeaderRenderer");
    let mut list = YtmList {
        title: runs_text(header.and_then(|h| h.get("title"))),
        artist: runs_text(header.and_then(|h| h.get("straplineTextOne"))),
        cover_art: header
            .and_then(|h| find_value(h, "thumbnails"))
            .and_then(Value::as_array)
            .and_then(|sizes| sizes.last())
            .and_then(|size| size.get("url"))
            .and_then(Value::as_str)
            .map(str::to_string),
        total: 0,
        tracks: Vec::new(),
    };
    collect_ytm_tracks(page, &mut list);
    if list.title.is_empty() {
        // Link album dạng playlist?list=OLAK5uy_ không có phần đầu trang.
        let album = list.tracks.first().map(|track| track.album.clone());
        list.title = album
            .filter(|name| !name.is_empty() && list.tracks.iter().all(|track| &track.album == name))
            .unwrap_or_else(|| "YouTube Playlist".to_string());
    }
    list
}

/// Thêm bài của một trang vào `list`, trả về số dòng đọc được.
fn collect_ytm_tracks(page: &Value, list: &mut YtmList) -> usize {
    let shelf = ["musicPlaylistShelfRenderer", "musicShelfRenderer"]
        .iter()
        .find_map(|key| find_value(page, key))
        .and_then(|shelf| shelf.get("contents"))
        .or_else(|| find_value(page, "continuationItems"))
        .and_then(Value::as_array);
    let mut rows = 0;
    for item in shelf.into_iter().flatten() {
        let Some(row) = item.get("musicResponsiveListItemRenderer") else {
            continue;
        };
        rows += 1;
        let Some(id) = row
            .pointer("/playlistItemData/videoId")
            .and_then(Value::as_str)
            .filter(|id| is_valid_yt_video_id(id))
        else {
            continue;
        };
        let column = |at: usize| {
            runs_text(row.pointer(&format!(
                "/flexColumns/{at}/musicResponsiveListItemFlexColumnRenderer/text"
            )))
        };
        let artist = column(1);
        let duration = runs_text(
            row.pointer("/fixedColumns/0/musicResponsiveListItemFixedColumnRenderer/text"),
        );
        // Trang album ghi lượt nghe ở cột mà playlist dùng để ghi tên album.
        let on_album_page = !list.artist.is_empty();
        // Dòng trong trang album không có ảnh riêng, bài nào cũng dùng bìa album.
        let cover = match &list.cover_art {
            Some(cover) if on_album_page && row.get("thumbnail").is_none() => cover.clone(),
            _ => youtube::ytm_cover(row, id),
        };
        list.tracks.push(TrackItem {
            id: format!("yt_{id}"),
            title: column(0),
            artist: match artist.split(" • ").next().unwrap_or("") {
                "" if on_album_page => list.artist.clone(),
                "" => "YouTube".to_string(),
                name => name.to_string(),
            },
            album: if on_album_page {
                list.title.clone()
            } else {
                column(2)
            },
            duration_secs: youtube::parse_duration_string(&duration),
            path_or_url: id.to_string(),
            cover_art: Some(cover),
            source: TrackSource::YouTube,
            file_size_bytes: None,
        });
    }
    list.total += rows;
    rows
}

async fn deezer_get(client: &reqwest::Client, path: &str) -> Result<Value, String> {
    let val: Value = client
        .get(format!("https://api.deezer.com/{path}"))
        .send()
        .await
        .map_err(|e| tr_format!("Không tải được danh sách Deezer: {e}", "Couldn't load the Deezer list: {e}"))?
        .json()
        .await
        .map_err(|e| tr_format!("Không đọc được danh sách Deezer: {e}", "Couldn't read the Deezer list: {e}"))?;
    // Deezer báo lỗi trong nội dung, mã HTTP vẫn là 200.
    match val.pointer("/error/code").and_then(Value::as_u64) {
        None if val.get("error").is_none() => Ok(val),
        Some(4) => Err(tr(
            "Deezer đang giới hạn lượt truy cập. Thử lại sau ít giây.",
            "Deezer is limiting requests. Try again in a few seconds.",
        )
        .to_string()),
        _ => Err(tr(
            "Playlist/Album Deezer này không công khai hoặc không còn nữa.",
            "This Deezer playlist or album isn't public or no longer exists.",
        )
        .to_string()),
    }
}

async fn import_deezer_playlist(raw_url: &str) -> Result<ExternalPlaylistResult, String> {
    let client = reqwest::Client::builder()
        .redirect(reqwest::redirect::Policy::limited(5))
        .timeout(Duration::from_secs(12))
        .build()
        .map_err(|e| e.to_string())?;

    let target = match extract_deezer_target(raw_url) {
        Some(target) => Some(target),
        None => {
            let trimmed = raw_url.trim();
            let link = if trimmed.contains("://") {
                trimmed.to_string()
            } else {
                format!("https://{trimmed}")
            };
            let res = client.get(link).send().await.map_err(|e| {
                tr_format!("Không mở được link rút gọn Deezer: {e}", "Couldn't open the short Deezer link: {e}")
            })?;
            extract_deezer_target(res.url().as_str())
        }
    };
    let (kind, id) = target.ok_or_else(|| {
        tr(
            "Link Deezer này không phải Playlist hoặc Album.",
            "This isn't a Deezer playlist or album link.",
        )
        .to_string()
    })?;

    let info = deezer_get(&client, &format!("{kind}/{id}")).await?;
    let text = |key: &str| info.get(key).and_then(Value::as_str).unwrap_or("");
    let cover = ["cover_big", "picture_big"]
        .iter()
        .map(|key| text(key))
        .find(|url| !url.is_empty())
        .map(str::to_string);
    let title = match text("title").trim() {
        "" => "Deezer".to_string(),
        name => name.to_string(),
    };
    let album = if kind == "album" { title.as_str() } else { "" };

    let mut tracks: Vec<TrackItem> = Vec::new();
    let mut total = 0;
    loop {
        let index = tracks.len();
        let page = deezer_get(
            &client,
            &format!("{kind}/{id}/tracks?limit=100&index={index}"),
        )
        .await?;
        total = page
            .get("total")
            .and_then(Value::as_u64)
            .unwrap_or(total);
        let rows = page.get("data").and_then(Value::as_array);
        for row in rows.into_iter().flatten() {
            tracks.push(parse_deezer_track(tracks.len(), row, album, cover.as_deref()));
        }
        if tracks.len() == index || tracks.len() >= MAX_TRACKS || tracks.len() as u64 >= total {
            break;
        }
    }
    tracks.truncate(MAX_TRACKS);
    if tracks.is_empty() {
        return Err(tr(
            "Danh sách Deezer này chưa có bài nào.",
            "This Deezer list has no songs.",
        )
        .to_string());
    }
    Ok(ExternalPlaylistResult {
        provider: "deezer".to_string(),
        title,
        cover_art: cover,
        total: (total as usize).max(tracks.len()) as u32,
        tracks,
        needs_match: true,
    })
}

fn parse_deezer_track(index: usize, row: &Value, album: &str, cover: Option<&str>) -> TrackItem {
    let text = |path: &str| row.pointer(path).and_then(Value::as_str);
    unmatched_track(
        index,
        text("/title").unwrap_or(""),
        text("/artist/name").unwrap_or(""),
        text("/album/title").unwrap_or(album),
        row.get("duration").and_then(Value::as_u64).unwrap_or(0),
        text("/album/cover_big").or(cover).map(str::to_string),
    )
}

async fn import_spotify_playlist(raw_url: &str) -> Result<ExternalPlaylistResult, String> {
    let client = reqwest::Client::builder()
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")
        .redirect(reqwest::redirect::Policy::limited(5))
        .timeout(Duration::from_secs(12))
        .build()
        .map_err(|e| e.to_string())?;

    let (kind, id) = match extract_spotify_target(raw_url) {
        Some(target) => target,
        None => {
            let res = client
                .get(raw_url.trim())
                .send()
                .await
                .map_err(|e| tr_format!("Không giải được link rút gọn Spotify: {e}", "Couldn't open the short Spotify link: {e}"))?;
            extract_spotify_target(res.url().as_str())
                .ok_or_else(|| tr("Link Spotify không hợp lệ hoặc không phải Playlist/Album.", "This isn't a Spotify playlist or album link.").to_string())?
        }
    };

    let embed_url = format!("https://open.spotify.com/embed/{kind}/{id}");
    let resp = client
        .get(&embed_url)
        .send()
        .await
        .map_err(|e| tr_format!("Không tải được trang Spotify: {e}", "Couldn't load the Spotify page: {e}"))?;

    if !resp.status().is_success() {
        return Err(tr("Playlist/Album Spotify không công khai hoặc không truy cập được.", "This Spotify playlist or album isn't public or can't be reached.").to_string());
    }

    let html = resp.text().await.map_err(|e| e.to_string())?;
    let marker = html
        .find("__NEXT_DATA__")
        .ok_or_else(|| tr("Không tìm thấy dữ liệu nhúng trên trang Spotify.", "The Spotify page has no song data.").to_string())?;
    let after = &html[marker..];
    let gt = after
        .find('>')
        .ok_or_else(|| tr("Cấu trúc trang Spotify không hợp lệ.", "Couldn't read the Spotify page.").to_string())?;
    let json_part = &after[gt + 1..];
    let end = json_part
        .find("</script>")
        .ok_or_else(|| tr("Cấu trúc script Spotify bị cắt.", "The Spotify page is incomplete.").to_string())?;
    let val: Value =
        serde_json::from_str(json_part[..end].trim()).map_err(|e| e.to_string())?;

    let entity = val
        .pointer("/props/pageProps/state/data/entity")
        .ok_or_else(|| tr("Không đọc được danh sách bài hát Spotify (có thể bị riêng tư).", "Couldn't read the Spotify songs. The playlist may be private.").to_string())?;

    parse_spotify_entity(entity)
}

/// "Hey Jude - Remastered 2015" thành "Hey Jude (Remastered 2015)", để phần
/// phiên bản không bị hiểu nhầm là tên nghệ sĩ.
fn spotify_track_title(title: &str) -> String {
    match title.split_once(" - ") {
        Some((name, version)) => format!("{name} ({version})"),
        None => title.to_string(),
    }
}

fn parse_spotify_entity(entity: &Value) -> Result<ExternalPlaylistResult, String> {
    let title = entity
        .get("name")
        .or_else(|| entity.get("title"))
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|name| !name.is_empty())
        .unwrap_or("Spotify")
        .to_string();
    let cover_art = entity
        .pointer("/visualIdentity/image")
        .or_else(|| entity.pointer("/coverArt/sources"))
        .and_then(Value::as_array)
        .and_then(|sizes| {
            sizes.iter().max_by_key(|size| {
                size.get("maxWidth")
                    .or_else(|| size.get("width"))
                    .and_then(Value::as_u64)
                    .unwrap_or(0)
            })
        })
        .and_then(|size| size.get("url"))
        .and_then(Value::as_str)
        .map(str::to_string);
    let album = if entity.get("type").and_then(Value::as_str) == Some("album") {
        title.as_str()
    } else {
        ""
    };

    let rows = entity
        .get("trackList")
        .and_then(Value::as_array)
        .map(Vec::as_slice)
        .unwrap_or_default();
    let tracks: Vec<TrackItem> = rows
        .iter()
        .take(MAX_TRACKS)
        .enumerate()
        .filter_map(|(index, row)| {
            let name = row.get("title").and_then(Value::as_str)?;
            Some(unmatched_track(
                index,
                &spotify_track_title(name),
                row.get("subtitle").and_then(Value::as_str).unwrap_or(""),
                album,
                row.get("duration").and_then(Value::as_u64).unwrap_or(0) / 1000,
                cover_art.clone(),
            ))
        })
        .collect();
    if tracks.is_empty() {
        return Err(tr("Playlist Spotify trống.", "This Spotify playlist is empty.").to_string());
    }
    Ok(ExternalPlaylistResult {
        provider: "spotify".to_string(),
        title,
        cover_art,
        total: rows.len() as u32,
        tracks,
        needs_match: true,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_supported_playlist_providers() {
        assert_eq!(
            detect_external_playlist_provider("https://www.youtube.com/playlist?list=PL1234567890abcdef"),
            Some("youtube")
        );
        assert_eq!(
            detect_external_playlist_provider("https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M"),
            Some("spotify")
        );
        assert_eq!(
            detect_external_playlist_provider("https://soundcloud.com/kavinsky/sets/outrun"),
            Some("soundcloud")
        );
        assert_eq!(
            detect_external_playlist_provider("https://audius.co/artist/playlist/night"),
            Some("audius")
        );
        assert_eq!(detect_external_playlist_provider("https://example.com"), None);
    }

    #[test]
    fn extracts_youtube_and_spotify_ids() {
        assert_eq!(
            extract_youtube_playlist_id("https://music.youtube.com/playlist?list=OLAK5uy_k9XYZ123456"),
            Some("OLAK5uy_k9XYZ123456".to_string())
        );
        assert_eq!(
            extract_spotify_target("https://open.spotify.com/album/4aawyAB9vmqN3uQ7FjRGTy?si=abc"),
            Some(("album".to_string(), "4aawyAB9vmqN3uQ7FjRGTy".to_string()))
        );
    }

    #[test]
    fn reads_deezer_links() {
        let target = |url: &str| extract_deezer_target(url).map(|(kind, id)| format!("{kind} {id}"));
        assert_eq!(target("https://www.deezer.com/fr/playlist/908622995?x=1").as_deref(), Some("playlist 908622995"));
        assert_eq!(target("deezer.com/album/302127").as_deref(), Some("album 302127"));
        assert_eq!(target("https://www.deezer.com/track/3135553"), None);
        assert_eq!(detect_external_playlist_provider("https://link.deezer.com/s/30abc"), Some("deezer"));
        assert_eq!(detect_external_playlist_provider("https://notdeezer.com/album/1"), None);
        assert_eq!(
            detect_external_playlist_provider("https://music.youtube.com/browse/MPREb_yde4zc2mIz2"),
            Some("youtube")
        );
    }

    #[test]
    fn reads_a_youtube_music_page() {
        let text = |value: &str| json!({"runs": [{"text": value}]});
        let row = |id: Option<&str>, cols: [&str; 3]| {
            let mut row = json!({
                "flexColumns": cols.map(|c| json!({"musicResponsiveListItemFlexColumnRenderer": {"text": text(c)}})),
                "fixedColumns": [{"musicResponsiveListItemFixedColumnRenderer": {"text": text("3:23")}}]
            });
            if let Some(id) = id {
                row["playlistItemData"] = json!({"videoId": id});
            }
            json!({"musicResponsiveListItemRenderer": row})
        };
        let page = json!({"contents": [{"musicPlaylistShelfRenderer": {"contents": [
            row(Some("4y6d74DOg2k"), ["Hello", "Oasis", "Morning Glory"]),
            row(None, ["Đã gỡ", "Oasis", "Morning Glory"]),
        ]}}]});
        let mut list = parse_ytm_list(&page);
        assert_eq!((list.title.as_str(), list.total, list.tracks.len()), ("Morning Glory", 2, 1));
        assert_eq!((list.tracks[0].artist.as_str(), list.tracks[0].duration_secs), ("Oasis", 203));

        let next = json!({"continuationItems": [row(Some("_SlDfuNu2uQ"), ["Roll with It", "Oasis", ""])]});
        assert_eq!(collect_ytm_tracks(&next, &mut list), 1);
        assert_eq!(list.tracks.len(), 2);

        let album = json!({
            "h": {"musicResponsiveHeaderRenderer": {"title": text("Discovery"), "straplineTextOne": text("Daft Punk")}},
            "s": {"musicShelfRenderer": {"contents": [row(Some("4y6d74DOg2k"), ["One More Time", "", "9M plays"])]}}
        });
        let track = &parse_ytm_list(&album).tracks[0];
        assert_eq!((track.artist.as_str(), track.album.as_str()), ("Daft Punk", "Discovery"));
    }

    #[test]
    fn imported_songs_get_the_square_cover() {
        let row = |url: &str, width: u32, height: u32| {
            json!({"musicResponsiveListItemRenderer": {
                "playlistItemData": {"videoId": "4y6d74DOg2k"},
                "thumbnail": {"musicThumbnailRenderer": {"thumbnail": {"thumbnails": [
                    {"url": url, "width": width, "height": height}
                ]}}}
            }})
        };
        let cover = |row: Value| {
            let page = json!({"musicPlaylistShelfRenderer": {"contents": [row]}});
            parse_ytm_list(&page).tracks[0].cover_art.clone().unwrap()
        };
        assert_eq!(
            cover(row("https://yt3.googleusercontent.com/abc=w120-h120-l90-rj", 120, 120)),
            "https://yt3.googleusercontent.com/abc=w544-h544-l90-rj"
        );
        // Video thường chỉ có khung hình ngang.
        assert_eq!(
            cover(row("https://i.ytimg.com/vi/4y6d74DOg2k/sddefault.jpg", 400, 225)),
            "https://i.ytimg.com/vi/4y6d74DOg2k/hqdefault.jpg"
        );

        let album = json!({
            "h": {"musicResponsiveHeaderRenderer": {
                "straplineTextOne": {"runs": [{"text": "Daft Punk"}]},
                "thumbnail": {"thumbnails": [{"url": "https://yt3.googleusercontent.com/album=w544-h544-l90-rj"}]}
            }},
            "s": {"musicShelfRenderer": {"contents": [{"musicResponsiveListItemRenderer": {
                "playlistItemData": {"videoId": "4y6d74DOg2k"}
            }}]}}
        });
        assert_eq!(
            parse_ytm_list(&album).tracks[0].cover_art.as_deref(),
            Some("https://yt3.googleusercontent.com/album=w544-h544-l90-rj")
        );
    }

    #[test]
    fn strips_credits_but_keeps_the_version() {
        assert_eq!(strip_credits("Raindance (feat. Tems)"), "Raindance");
        assert_eq!(strip_credits("Rain (with A) (Live) [From GTA VI]"), "Rain (Live)");
        assert_eq!(strip_credits("(I Can't Get No) Satisfaction"), "(I Can't Get No) Satisfaction");
        assert_eq!(strip_credits("Fireworks (Without You)"), "Fireworks (Without You)");
    }

    #[test]
    fn reads_a_spotify_page() {
        let result = parse_spotify_entity(&json!({
            "type": "playlist",
            "name": "Mix",
            "visualIdentity": {"image": [{"url": "small", "maxWidth": 64}, {"url": "big", "maxWidth": 640}]},
            "trackList": [{"title": "Hey Jude - Remastered 2015", "subtitle": "The Beatles,\u{a0}Someone", "duration": 429000}]
        }))
        .unwrap();
        let track = &result.tracks[0];
        assert!(result.needs_match);
        assert_eq!(result.cover_art.as_deref(), Some("big"));
        assert_eq!(track.title, "Hey Jude (Remastered 2015)");
        assert_eq!((track.artist.as_str(), track.duration_secs), ("The Beatles, Someone", 429));
    }

    /// Gọi dịch vụ thật: `IMPORT_URL=... cargo test live_import -- --ignored --nocapture`
    #[tokio::test]
    #[ignore]
    async fn live_import() {
        let url = std::env::var("IMPORT_URL").unwrap();
        let list = import_external_playlist(&url).await.unwrap();
        println!("{} | {} | {}/{} | {:?}", list.provider, list.title, list.tracks.len(), list.total, list.cover_art);
        for track in list.tracks.iter().take(40) {
            let found = if list.needs_match {
                match_external_track(track).await
            } else {
                Some(track.clone())
            };
            println!("{} | {} | {}s => {:?}", track.title, track.artist, track.duration_secs, found.map(|f| (f.id, f.duration_secs)));
        }
    }
}
