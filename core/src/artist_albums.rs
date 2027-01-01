//! Tìm kiếm album và đĩa đơn/EP của nghệ sĩ qua YouTube Music.

use crate::i18n::tr;
use crate::playlist_import::{fetch_ytm_json, find_value, runs_text};
use crate::sources::youtube::square_cover;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};
use unicode_normalization::{char::is_combining_mark, UnicodeNormalization};

const SEARCH_ALBUMS_PARAMS: &str = "EgWKAQIYAWoKEAkQChAFEAMQBA==";
const SEARCH_ARTISTS_PARAMS: &str = "EgWKAQIgAWoKEAkQChAFEAMQBA==";
const REQUEST_TIMEOUT: Duration = Duration::from_secs(8);
const CACHE_TTL: Duration = Duration::from_secs(30 * 60);
const CACHE_MAX_ARTISTS: usize = 50;
const MAX_SEARCH_ALBUMS: usize = 20;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum AlbumKind {
    Album,
    Ep,
    Single,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AlbumHitDto {
    /// Mã trang album trên YouTube Music, bắt đầu bằng "MPREb_".
    pub id: String,
    pub title: String,
    pub artist: String,
    pub year: Option<u32>,
    pub cover_art: Option<String>,
    pub kind: AlbumKind,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AlbumArtistDto {
    /// Mã kênh nghệ sĩ, bắt đầu bằng "UC".
    pub id: String,
    pub name: String,
    pub picture: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AlbumSearchDto {
    /// Chỉ có khi từ khóa nhắc tới nghệ sĩ này.
    pub artist: Option<AlbumArtistDto>,
    pub albums: Vec<AlbumHitDto>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ArtistAlbumsDto {
    pub artist: AlbumArtistDto,
    pub albums: Vec<AlbumHitDto>,
    pub singles: Vec<AlbumHitDto>,
}

struct CachedArtist {
    fetched_at: Instant,
    data: ArtistAlbumsDto,
}

fn artist_cache() -> &'static Mutex<HashMap<String, CachedArtist>> {
    static CACHE: OnceLock<Mutex<HashMap<String, CachedArtist>>> = OnceLock::new();
    CACHE.get_or_init(|| Mutex::new(HashMap::new()))
}

fn cache_get(artist_id: &str) -> Option<ArtistAlbumsDto> {
    let mut guard = artist_cache().lock().ok()?;
    let now = Instant::now();
    guard.retain(|_, v| now.duration_since(v.fetched_at) < CACHE_TTL);
    guard.get(artist_id).map(|v| v.data.clone())
}

fn cache_put(artist_id: String, data: ArtistAlbumsDto) {
    let Ok(mut guard) = artist_cache().lock() else {
        return;
    };
    let now = Instant::now();
    guard.retain(|_, v| now.duration_since(v.fetched_at) < CACHE_TTL);
    if guard.len() >= CACHE_MAX_ARTISTS && !guard.contains_key(&artist_id) {
        if let Some(oldest) = guard
            .iter()
            .min_by_key(|(_, v)| v.fetched_at)
            .map(|(k, _)| k.clone())
        {
            guard.remove(&oldest);
        }
    }
    guard.insert(artist_id, CachedArtist { fetched_at: now, data });
}

fn load_error() -> String {
    tr("Không tải được album.", "Couldn't load albums.").to_string()
}

fn ytm_client() -> Result<reqwest::Client, String> {
    reqwest::Client::builder()
        .timeout(REQUEST_TIMEOUT)
        .build()
        .map_err(|_| load_error())
}

/// "Đen Vâu" thành ["den", "vau"], để gõ không dấu vẫn khớp.
fn folded_words(text: &str) -> Vec<String> {
    let plain: String = text
        .to_lowercase()
        .replace('đ', "d")
        .nfd()
        .filter(|c| !is_combining_mark(*c))
        .collect();
    plain
        .split(|c: char| !c.is_alphanumeric())
        .filter(|word| !word.is_empty())
        .map(str::to_string)
        .collect()
}

/// Từ khóa có nhắc tới nghệ sĩ này: chứa trọn tên, hoặc là phần đầu của tên.
fn names_artist(query: &str, artist: &str) -> bool {
    let (query, artist) = (folded_words(query), folded_words(artist));
    if query.is_empty() || artist.is_empty() {
        return false;
    }
    artist.starts_with(&query) || query.windows(artist.len()).any(|part| part == artist)
}

/// Từ khóa nằm trong tên album, hoặc tên album cộng tên nghệ sĩ phủ hết từ khóa.
fn names_album(query: &str, title: &str, artist: &str) -> bool {
    let query = folded_words(query);
    let title = folded_words(title);
    if query.is_empty() || title.is_empty() {
        return false;
    }
    let artist = folded_words(artist);
    title.windows(query.len()).any(|part| part == query)
        || (query
            .iter()
            .any(|word| title.contains(word) && !artist.contains(word))
            && query
                .iter()
                .all(|word| title.contains(word) || artist.contains(word)))
}

fn is_valid_artist_id(id: &str) -> bool {
    id.starts_with("UC")
        && id.len() > 2
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

fn parse_year_segment(seg: &str) -> Option<u32> {
    let trimmed = seg.trim();
    if trimmed.len() == 4 && trimmed.bytes().all(|b| b.is_ascii_digit()) {
        trimmed.parse::<u32>().ok()
    } else {
        None
    }
}

fn parse_kind_segment(seg: &str) -> Option<AlbumKind> {
    match seg.trim().to_ascii_lowercase().as_str() {
        "album" => Some(AlbumKind::Album),
        "ep" => Some(AlbumKind::Ep),
        "single" => Some(AlbumKind::Single),
        _ => None,
    }
}

fn split_subtitle(subtitle: &str) -> Vec<&str> {
    subtitle
        .split('•')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .collect()
}

fn collect_renderers<'a>(val: &'a Value, key: &str, out: &mut Vec<&'a Value>) {
    match val {
        Value::Object(map) => {
            if let Some(node) = map.get(key) {
                out.push(node);
            }
            for v in map.values() {
                collect_renderers(v, key, out);
            }
        }
        Value::Array(items) => {
            for v in items {
                collect_renderers(v, key, out);
            }
        }
        _ => {}
    }
}

fn parse_search_album_item(item: &Value) -> Option<AlbumHitDto> {
    let id = item
        .pointer("/navigationEndpoint/browseEndpoint/browseId")
        .and_then(Value::as_str)?
        .trim();
    if !id.starts_with("MPREb_") {
        return None;
    }
    let title = runs_text(item.pointer("/flexColumns/0/musicResponsiveListItemFlexColumnRenderer/text"));
    if title.is_empty() {
        return None;
    }
    let subtitle = runs_text(item.pointer("/flexColumns/1/musicResponsiveListItemFlexColumnRenderer/text"));
    let parts = split_subtitle(&subtitle);

    let kind = parts
        .first()
        .and_then(|s| parse_kind_segment(s))
        .unwrap_or(AlbumKind::Album);
    let year = parts.last().and_then(|s| parse_year_segment(s));

    let artist_start = if parts.first().and_then(|s| parse_kind_segment(s)).is_some() {
        1
    } else {
        0
    };
    let artist_end = if year.is_some() && parts.len() > artist_start {
        parts.len() - 1
    } else {
        parts.len()
    };
    let artist = if artist_start < artist_end {
        parts[artist_start..artist_end].join(" • ")
    } else {
        String::new()
    };

    let cover_art = item
        .pointer("/thumbnail/musicThumbnailRenderer/thumbnail/thumbnails")
        .and_then(square_cover);

    Some(AlbumHitDto {
        id: id.to_string(),
        title,
        artist,
        year,
        cover_art,
        kind,
    })
}

fn parse_search_artist_item(item: &Value) -> Option<AlbumArtistDto> {
    let id = item
        .pointer("/navigationEndpoint/browseEndpoint/browseId")
        .and_then(Value::as_str)?
        .trim();
    if !is_valid_artist_id(id) {
        return None;
    }
    let name = runs_text(item.pointer("/flexColumns/0/musicResponsiveListItemFlexColumnRenderer/text"));
    if name.is_empty() {
        return None;
    }
    let picture = item
        .pointer("/thumbnail/musicThumbnailRenderer/thumbnail/thumbnails")
        .and_then(square_cover);
    Some(AlbumArtistDto {
        id: id.to_string(),
        name,
        picture,
    })
}

fn parse_search_albums_page(page: &Value) -> Vec<AlbumHitDto> {
    let mut nodes = Vec::new();
    collect_renderers(page, "musicResponsiveListItemRenderer", &mut nodes);
    nodes.into_iter().filter_map(parse_search_album_item).collect()
}

fn parse_top_artist_page(page: &Value) -> Option<AlbumArtistDto> {
    let mut nodes = Vec::new();
    collect_renderers(page, "musicResponsiveListItemRenderer", &mut nodes);
    nodes.into_iter().find_map(parse_search_artist_item)
}

fn parse_two_row_album(
    item: &Value,
    default_artist: &str,
    default_kind: AlbumKind,
) -> Option<AlbumHitDto> {
    let id = item
        .pointer("/navigationEndpoint/browseEndpoint/browseId")
        .and_then(Value::as_str)?
        .trim();
    if !id.starts_with("MPREb_") {
        return None;
    }
    let title = runs_text(item.get("title"));
    if title.is_empty() {
        return None;
    }
    let subtitle = runs_text(item.get("subtitle"));
    let parts = split_subtitle(&subtitle);

    let kind = parts
        .first()
        .and_then(|s| parse_kind_segment(s))
        .unwrap_or(default_kind);
    let year = parts.last().and_then(|s| parse_year_segment(s));
    let cover_art = item
        .pointer("/thumbnailRenderer/musicThumbnailRenderer/thumbnail/thumbnails")
        .and_then(square_cover);

    Some(AlbumHitDto {
        id: id.to_string(),
        title,
        artist: default_artist.to_string(),
        year,
        cover_art,
        kind,
    })
}

#[derive(Debug, Clone)]
struct MoreEndpoint {
    browse_id: String,
    params: Option<String>,
}

struct ParsedArtistPage {
    artist: AlbumArtistDto,
    albums: Vec<AlbumHitDto>,
    albums_more: Option<MoreEndpoint>,
    singles: Vec<AlbumHitDto>,
    singles_more: Option<MoreEndpoint>,
}

fn extract_more_endpoint(shelf: &Value) -> Option<MoreEndpoint> {
    let ep = shelf.pointer(
        "/header/musicCarouselShelfBasicHeaderRenderer/moreContentButton/buttonRenderer/navigationEndpoint/browseEndpoint",
    )?;
    let browse_id = ep.get("browseId").and_then(Value::as_str)?.trim();
    if browse_id.is_empty() {
        return None;
    }
    let params = ep
        .get("params")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    Some(MoreEndpoint {
        browse_id: browse_id.to_string(),
        params,
    })
}

fn parse_artist_page(artist_id: &str, page: &Value) -> ParsedArtistPage {
    let header = find_value(page, "musicImmersiveHeaderRenderer");
    let name = runs_text(header.and_then(|h| h.get("title")));
    let picture = header
        .and_then(|h| h.pointer("/thumbnail/musicThumbnailRenderer/thumbnail/thumbnails"))
        .and_then(square_cover);

    let mut shelves = Vec::new();
    collect_renderers(page, "musicCarouselShelfRenderer", &mut shelves);

    let mut albums = Vec::new();
    let mut albums_more = None;
    let mut singles = Vec::new();
    let mut singles_more = None;

    for shelf in shelves {
        let heading = runs_text(shelf.pointer("/header/musicCarouselShelfBasicHeaderRenderer/title"));
        let lower = heading.to_ascii_lowercase();
        let is_albums = lower == "albums";
        let is_singles = lower == "singles & eps" || lower == "singles";
        if !is_albums && !is_singles {
            continue;
        }
        let default_kind = if is_albums {
            AlbumKind::Album
        } else {
            AlbumKind::Single
        };
        let mut items = Vec::new();
        if let Some(contents) = shelf.get("contents").and_then(Value::as_array) {
            for entry in contents {
                if let Some(two_row) = entry.get("musicTwoRowItemRenderer") {
                    if let Some(hit) = parse_two_row_album(two_row, &name, default_kind) {
                        items.push(hit);
                    }
                }
            }
        }
        let more = extract_more_endpoint(shelf);
        if is_albums {
            albums = items;
            albums_more = more;
        } else {
            singles = items;
            singles_more = more;
        }
    }

    ParsedArtistPage {
        artist: AlbumArtistDto {
            id: artist_id.to_string(),
            name,
            picture,
        },
        albums,
        albums_more,
        singles,
        singles_more,
    }
}

fn parse_more_grid_page(page: &Value, artist_name: &str, default_kind: AlbumKind) -> Vec<AlbumHitDto> {
    let mut rows = Vec::new();
    collect_renderers(page, "musicTwoRowItemRenderer", &mut rows);
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for row in rows {
        if let Some(hit) = parse_two_row_album(row, artist_name, default_kind) {
            if seen.insert(hit.id.clone()) {
                out.push(hit);
            }
        }
    }
    out
}

async fn fetch_more_section(
    client: &reqwest::Client,
    more: &MoreEndpoint,
    artist_name: &str,
    default_kind: AlbumKind,
) -> Option<Vec<AlbumHitDto>> {
    let mut fields: Vec<(&str, &str)> = vec![("browseId", more.browse_id.as_str())];
    if let Some(ref p) = more.params {
        fields.push(("params", p.as_str()));
    }
    let page = fetch_ytm_json(client, "browse", &fields).await.ok()?;
    let items = parse_more_grid_page(&page, artist_name, default_kind);
    if items.is_empty() {
        None
    } else {
        Some(items)
    }
}

fn should_cache_artist_albums(
    dto: &ArtistAlbumsDto,
    albums_more_ok: bool,
    singles_more_ok: bool,
) -> bool {
    albums_more_ok && singles_more_ok && (!dto.albums.is_empty() || !dto.singles.is_empty())
}

pub async fn artist_albums(artist_id: &str) -> Result<ArtistAlbumsDto, String> {
    let id = artist_id.trim();
    if !is_valid_artist_id(id) {
        return Err(load_error());
    }
    if let Some(cached) = cache_get(id) {
        return Ok(cached);
    }

    let client = ytm_client()?;
    let page = fetch_ytm_json(&client, "browse", &[("browseId", id)])
        .await
        .map_err(|_| load_error())?;

    let mut parsed = parse_artist_page(id, &page);
    let artist_name = parsed.artist.name.clone();

    let (more_albums, more_singles) = tokio::join!(
        async {
            match parsed.albums_more.as_ref() {
                Some(ep) => fetch_more_section(&client, ep, &artist_name, AlbumKind::Album).await,
                None => None,
            }
        },
        async {
            match parsed.singles_more.as_ref() {
                Some(ep) => fetch_more_section(&client, ep, &artist_name, AlbumKind::Single).await,
                None => None,
            }
        }
    );

    let albums_more_ok = parsed.albums_more.is_none() || more_albums.is_some();
    let singles_more_ok = parsed.singles_more.is_none() || more_singles.is_some();

    if let Some(full) = more_albums {
        parsed.albums = full;
    }
    if let Some(full) = more_singles {
        parsed.singles = full;
    }

    let dto = ArtistAlbumsDto {
        artist: parsed.artist,
        albums: parsed.albums,
        singles: parsed.singles,
    };
    if should_cache_artist_albums(&dto, albums_more_ok, singles_more_ok) {
        cache_put(id.to_string(), dto.clone());
    }
    Ok(dto)
}

pub async fn search_albums(query: &str) -> Result<AlbumSearchDto, String> {
    let q = query.trim();
    if q.is_empty()
        || q.starts_with("http://")
        || q.starts_with("https://")
    {
        return Ok(AlbumSearchDto {
            artist: None,
            albums: Vec::new(),
        });
    }

    let client = ytm_client()?;
    let album_fields = [("query", q), ("params", SEARCH_ALBUMS_PARAMS)];
    let artist_fields = [("query", q), ("params", SEARCH_ARTISTS_PARAMS)];
    let (albums_res, artists_res) = tokio::join!(
        fetch_ytm_json(&client, "search", &album_fields),
        fetch_ytm_json(&client, "search", &artist_fields),
    );

    if albums_res.is_err() && artists_res.is_err() {
        return Err(load_error());
    }

    let matched_artist = artists_res
        .ok()
        .and_then(|page| parse_top_artist_page(&page))
        .filter(|a| names_artist(q, &a.name));

    let mut artist_album_list = Vec::new();
    let mut final_artist = matched_artist.clone();
    if let Some(ref artist) = matched_artist {
        if let Ok(full) = artist_albums(&artist.id).await {
            if final_artist.as_ref().and_then(|a| a.picture.as_ref()).is_none()
                && full.artist.picture.is_some()
            {
                final_artist = Some(AlbumArtistDto {
                    id: artist.id.clone(),
                    name: if full.artist.name.is_empty() {
                        artist.name.clone()
                    } else {
                        full.artist.name.clone()
                    },
                    picture: full.artist.picture.clone(),
                });
            }
            artist_album_list = full.albums;
        }
    }

    // Sắp xếp album của nghệ sĩ từ mới đến cũ.
    artist_album_list.sort_by(|a, b| b.year.unwrap_or(0).cmp(&a.year.unwrap_or(0)));

    let search_hits: Vec<AlbumHitDto> = albums_res
        .ok()
        .map(|page| parse_search_albums_page(&page))
        .unwrap_or_default()
        .into_iter()
        .filter(|hit| {
            matches!(hit.kind, AlbumKind::Album | AlbumKind::Ep)
                && names_album(q, &hit.title, &hit.artist)
        })
        .collect();

    let mut seen = HashSet::new();
    let mut combined = Vec::new();
    for hit in search_hits.into_iter().chain(artist_album_list.into_iter()) {
        if seen.insert(hit.id.clone()) {
            combined.push(hit);
            if combined.len() >= MAX_SEARCH_ALBUMS {
                break;
            }
        }
    }

    Ok(AlbumSearchDto {
        artist: final_artist,
        albums: combined,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn names_artist_matches_expected_cases() {
        assert!(names_artist("den vau", "Đen"));
        assert!(names_artist("son tung", "Sơn Tùng M-TP"));
        assert!(names_artist("hoang thuy linh", "Hoàng Thùy Linh"));
        assert!(names_artist("Houdini Dua Lipa", "Dua Lipa"));

        assert!(!names_artist("đen đá không đường", "AMEE"));
        assert!(!names_artist("Chạy ngay đi", "Sơn Tùng M-TP"));
    }

    #[test]
    fn names_album_matches_expected_cases() {
        assert!(names_album(
            "sky tour",
            "Sky Tour (Original Motion Picture Soundtrack)",
            "Sơn Tùng M-TP"
        ));
        assert!(names_album(
            "ai cung phai bat dau tu dau do",
            "Ai Cũng Phải Bắt Đầu Từ Đâu Đó",
            "HIEUTHUHAI"
        ));
        assert!(names_album(
            "1989 taylor swift",
            "1989 (Taylor's Version)",
            "Taylor Swift"
        ));

        assert!(!names_album(
            "1989 taylor swift",
            "Fearless (Taylor's Version)",
            "Taylor Swift"
        ));
        assert!(!names_album(
            "Houdini Dua Lipa",
            "Radical Optimism",
            "Dua Lipa"
        ));
    }

    #[test]
    fn parses_artist_page_albums_singles_and_skips_videos() {
        let page = json!({
            "header": {
                "musicImmersiveHeaderRenderer": {
                    "title": { "runs": [{ "text": "HIEUTHUHAI" }] },
                    "thumbnail": {
                        "musicThumbnailRenderer": {
                            "thumbnail": {
                                "thumbnails": [{
                                    "url": "https://lh3.googleusercontent.com/abc=w200-h200",
                                    "width": 200,
                                    "height": 200
                                }]
                            }
                        }
                    }
                }
            },
            "contents": {
                "singleColumnBrowseResultsRenderer": {
                    "tabs": [{
                        "tabRenderer": {
                            "content": {
                                "sectionListRenderer": {
                                    "contents": [
                                        {
                                            "musicCarouselShelfRenderer": {
                                                "header": {
                                                    "musicCarouselShelfBasicHeaderRenderer": {
                                                        "title": { "runs": [{ "text": "Albums" }] }
                                                    }
                                                },
                                                "contents": [
                                                    {
                                                        "musicTwoRowItemRenderer": {
                                                            "title": { "runs": [{ "text": "Ai Cũng Phải Bắt Đầu Từ Đâu Đó" }] },
                                                            "subtitle": { "runs": [{ "text": "2023" }] },
                                                            "navigationEndpoint": {
                                                                "browseEndpoint": { "browseId": "MPREb_album1" }
                                                            }
                                                        }
                                                    },
                                                    {
                                                        "musicTwoRowItemRenderer": {
                                                            "title": { "runs": [{ "text": "Playlist không hợp lệ" }] },
                                                            "subtitle": { "runs": [{ "text": "2024" }] },
                                                            "navigationEndpoint": {
                                                                "browseEndpoint": { "browseId": "VLPL12345" }
                                                            }
                                                        }
                                                    },
                                                    {
                                                        "musicTwoRowItemRenderer": {
                                                            "title": { "runs": [{ "text": "Thiếu mã" }] },
                                                            "subtitle": { "runs": [{ "text": "2025" }] }
                                                        }
                                                    }
                                                ]
                                            }
                                        },
                                        {
                                            "musicCarouselShelfRenderer": {
                                                "header": {
                                                    "musicCarouselShelfBasicHeaderRenderer": {
                                                        "title": { "runs": [{ "text": "Singles & EPs" }] },
                                                        "moreContentButton": {
                                                            "buttonRenderer": {
                                                                "navigationEndpoint": {
                                                                    "browseEndpoint": {
                                                                        "browseId": "MPADUC123",
                                                                        "params": "ggMI"
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                },
                                                "contents": [
                                                    {
                                                        "musicTwoRowItemRenderer": {
                                                            "title": { "runs": [{ "text": "Ngủ Một Mình" }] },
                                                            "subtitle": { "runs": [{ "text": "Single • 2022" }] },
                                                            "navigationEndpoint": {
                                                                "browseEndpoint": { "browseId": "MPREb_single1" }
                                                            }
                                                        }
                                                    },
                                                    {
                                                        "musicTwoRowItemRenderer": {
                                                            "title": { "runs": [{ "text": "EP Không Năm" }] },
                                                            "subtitle": { "runs": [{ "text": "EP" }] },
                                                            "navigationEndpoint": {
                                                                "browseEndpoint": { "browseId": "MPREb_ep1" }
                                                            }
                                                        }
                                                    }
                                                ]
                                            }
                                        },
                                        {
                                            "musicCarouselShelfRenderer": {
                                                "header": {
                                                    "musicCarouselShelfBasicHeaderRenderer": {
                                                        "title": { "runs": [{ "text": "Videos" }] }
                                                    }
                                                },
                                                "contents": [
                                                    {
                                                        "musicTwoRowItemRenderer": {
                                                            "title": { "runs": [{ "text": "Video MV" }] },
                                                            "subtitle": { "runs": [{ "text": "2024" }] },
                                                            "navigationEndpoint": {
                                                                "browseEndpoint": { "browseId": "MPREb_video_ignored" }
                                                            }
                                                        }
                                                    }
                                                ]
                                            }
                                        }
                                    ]
                                }
                            }
                        }
                    }]
                }
            }
        });

        let parsed = parse_artist_page("UCtest123", &page);
        assert_eq!(parsed.artist.name, "HIEUTHUHAI");
        assert!(parsed.artist.picture.is_some());
        assert!(parsed.albums_more.is_none());
        assert!(parsed.singles_more.is_some());

        assert_eq!(parsed.albums.len(), 1);
        assert_eq!(parsed.albums[0].id, "MPREb_album1");
        assert_eq!(parsed.albums[0].kind, AlbumKind::Album);
        assert_eq!(parsed.albums[0].year, Some(2023));

        assert_eq!(parsed.singles.len(), 2);
        assert_eq!(parsed.singles[0].kind, AlbumKind::Single);
        assert_eq!(parsed.singles[0].year, Some(2022));
        assert_eq!(parsed.singles[1].kind, AlbumKind::Ep);
        assert_eq!(parsed.singles[1].year, None);
    }

    #[test]
    fn handles_malformed_search_items_without_panicking() {
        let page = json!({
            "contents": [{
                "musicResponsiveListItemRenderer": {
                    "navigationEndpoint": { "browseEndpoint": { "browseId": "NOT_MPREB" } },
                    "flexColumns": []
                }
            }, {
                "musicResponsiveListItemRenderer": {
                    "navigationEndpoint": { "browseEndpoint": { "browseId": "MPREb_ok" } },
                    "flexColumns": [
                        { "musicResponsiveListItemFlexColumnRenderer": { "text": { "runs": [{ "text": "Sky Tour" }] } } },
                        { "musicResponsiveListItemFlexColumnRenderer": { "text": { "runs": [{ "text": "Album • Sơn Tùng M-TP • 2020" }] } } }
                    ]
                }
            }]
        });
        let items = parse_search_albums_page(&page);
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].id, "MPREb_ok");
        assert_eq!(items[0].title, "Sky Tour");
        assert_eq!(items[0].artist, "Sơn Tùng M-TP");
        assert_eq!(items[0].year, Some(2020));
        assert_eq!(items[0].kind, AlbumKind::Album);
    }

    #[test]
    fn skips_caching_incomplete_or_empty_artist_albums() {
        let artist = AlbumArtistDto {
            id: "UCtest123".into(),
            name: "Tester".into(),
            picture: None,
        };
        let hit = AlbumHitDto {
            id: "MPREb_1".into(),
            title: "Album 1".into(),
            artist: "Tester".into(),
            year: Some(2024),
            cover_art: None,
            kind: AlbumKind::Album,
        };
        let empty = ArtistAlbumsDto {
            artist: artist.clone(),
            albums: Vec::new(),
            singles: Vec::new(),
        };
        let full = ArtistAlbumsDto {
            artist,
            albums: vec![hit],
            singles: Vec::new(),
        };
        assert!(!should_cache_artist_albums(&empty, true, true));
        assert!(!should_cache_artist_albums(&full, false, true));
        assert!(!should_cache_artist_albums(&full, true, false));
        assert!(should_cache_artist_albums(&full, true, true));
    }

    #[test]
    #[ignore = "cần mạng; đặt SPYTIFY_TEST_ALBUM_QUERY để thử từ khóa khác"]
    fn live_search_albums() {
        let q = std::env::var("SPYTIFY_TEST_ALBUM_QUERY").unwrap_or_else(|_| "hieuthuhai".into());
        let rt = tokio::runtime::Runtime::new().unwrap();
        let res = rt.block_on(search_albums(&q)).unwrap();
        println!("artist: {:?}", res.artist);
        for a in &res.albums {
            println!("  [{:?}] {} — {} ({:?}) [{}]", a.kind, a.title, a.artist, a.year, a.id);
        }
    }
}
