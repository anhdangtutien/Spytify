use crate::i18n::tr;
use crate::tr_format;
use crate::cloud_auth::load_access_token;
use crate::env_config::{api_origin, supabase_anon_key, supabase_url};
use crate::library_db::{album_key, LibraryDb};
use crate::livekit_auth::create_livekit_token;
use crate::models::{TrackItem, TrackSource};
use crate::security::sign_client_attestation_with_secret;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::HashSet;
use std::sync::OnceLock;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

fn shared_http_client() -> &'static reqwest::Client {
    static CLIENT: OnceLock<reqwest::Client> = OnceLock::new();
    CLIENT.get_or_init(|| {
        reqwest::Client::builder()
            .connect_timeout(Duration::from_secs(6))
            .timeout(Duration::from_secs(10))
            .pool_max_idle_per_host(8)
            .build()
            .unwrap_or_else(|_| reqwest::Client::new())
    })
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct LiveKitJoinInfoDto {
    pub token: String,
    pub server_url: String,
    pub identity: String,
    pub pool_count: u32,
    pub source: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct CloudLibrarySyncDto {
    pub pushed_favorites: u32,
    pub pushed_albums: u32,
    pub pushed_history: u32,
    pub pulled_favorites: u32,
    pub pulled_albums: u32,
}

pub fn sanitize_livekit_room_name(raw: &str) -> String {
    let cleaned: String = raw
        .trim()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '_' || c == '-' {
                c
            } else {
                '_'
            }
        })
        .collect();
    let trimmed = cleaned.trim_matches('_');
    let body = if trimmed.len() >= 3 { trimmed } else { "room" };
    if body.starts_with("spytify_srv_") || body.starts_with("spytify_dm_") {
        body.chars().take(120).collect()
    } else {
        format!("spytify_srv_custom_{body}")
            .chars()
            .take(120)
            .collect()
    }
}

fn attach_auth_and_attestation(
    mut req: reqwest::RequestBuilder,
    method: &str,
    path: &str,
) -> reqwest::RequestBuilder {
    if let Some((token, _, _)) = load_access_token() {
        req = req.bearer_auth(token);
    }
    let now_secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .ok();
    if let Some((ts, sig)) = sign_client_attestation_with_secret(method, path, None, now_secs) {
        req = req
            .header("x-spytify-client-ts", ts)
            .header("x-spytify-client-sig", sig);
    }
    req
}

pub fn parse_livekit_token_response(status: u16, body: &str) -> Result<LiveKitJoinInfoDto, String> {
    let val: Value = serde_json::from_str(body).unwrap_or(Value::Null);
    if !(200..300).contains(&status) {
        let err_msg = val
            .get("error")
            .and_then(|v| v.as_str())
            .filter(|s| !s.is_empty())
            .unwrap_or(tr("Không lấy được token LiveKit", "Couldn't get access to the voice room"));
        return Err(format!("LiveKit HTTP {status}: {err_msg}"));
    }
    let token = val
        .get("token")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .ok_or_else(|| tr("Phản hồi LiveKit thiếu token", "The voice server didn't send an access token").to_string())?
        .to_string();
    let server_url = val
        .get("serverUrl")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| s.starts_with("wss://"))
        .ok_or_else(|| tr("Phản hồi LiveKit thiếu serverUrl wss://", "The voice server didn't send its address").to_string())?
        .to_string();
    let identity = val
        .get("identity")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();
    let pool_count = val.get("poolCount").and_then(|v| v.as_u64()).unwrap_or(1) as u32;
    Ok(LiveKitJoinInfoDto {
        token,
        server_url,
        identity,
        pool_count,
        source: "backend".to_string(),
    })
}

pub async fn fetch_livekit_room_token(
    room_name: &str,
    server_id: Option<&str>,
    participant_name: &str,
) -> Result<LiveKitJoinInfoDto, String> {
    let clean_room = sanitize_livekit_room_name(room_name);
    let endpoint = format!("{}/api/livekit-token", api_origin());
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(10))
        .build()
        .map_err(|e| e.to_string())?;

    let mut payload = json!({
        "roomName": clean_room,
        "participantName": if participant_name.trim().is_empty() { "Spytify Listener" } else { participant_name.trim() },
    });
    if let Some(sid) = server_id.filter(|s| !s.trim().is_empty()) {
        payload["serverId"] = Value::String(sid.trim().to_string());
    }

    let req = attach_auth_and_attestation(client.post(&endpoint).json(&payload), "POST", "/api/livekit-token");
    let server_res = req.send().await;
    if let Ok(resp) = server_res {
        let status = resp.status().as_u16();
        let text = resp.text().await.unwrap_or_default();
        if let Ok(parsed) = parse_livekit_token_response(status, &text) {
            return Ok(parsed);
        }
        if status != 503 {
            // Fall through to env fallback only if local LiveKit credentials are configured
            if let Some(fallback) = try_local_livekit_env_fallback(&clean_room, participant_name) {
                return Ok(fallback);
            }
            return parse_livekit_token_response(status, &text);
        }
    }

    if let Some(fallback) = try_local_livekit_env_fallback(&clean_room, participant_name) {
        return Ok(fallback);
    }
    Err(tr("Không kết nối được /api/livekit-token và chưa có LIVEKIT_URL/KEY/SECRET dự phòng.", "Couldn't reach the voice server. Check your connection and try again.").to_string())
}

fn try_local_livekit_env_fallback(room: &str, participant_name: &str) -> Option<LiveKitJoinInfoDto> {
    let url = std::env::var("LIVEKIT_URL").ok().map(|s| s.trim().to_string()).filter(|s| s.starts_with("wss://"))?;
    let key = std::env::var("LIVEKIT_API_KEY").ok().map(|s| s.trim().to_string()).filter(|s| !s.is_empty())?;
    let secret = std::env::var("LIVEKIT_API_SECRET").ok().map(|s| s.trim().to_string()).filter(|s| !s.is_empty())?;
    let identity = load_access_token()
        .map(|(_, uid, _)| uid)
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "ferrum_guest".to_string());
    let token = create_livekit_token(&key, &secret, room, &identity, participant_name, 7200).ok()?;
    Some(LiveKitJoinInfoDto {
        token,
        server_url: url,
        identity,
        pool_count: 1,
        source: "env_fallback".to_string(),
    })
}

fn track_to_library_json(t: &TrackItem) -> Value {
    json!({
        "id": t.id,
        "title": t.title,
        "artist": t.artist,
        "album": t.album,
        "duration_secs": t.duration_secs,
        "source": t.source.as_str(),
        "path_or_url": t.path_or_url,
        "cover_art": t.cover_art,
    })
}

async fn post_library(client: &reqwest::Client, endpoint: &str, body: &Value) -> bool {
    let request = attach_auth_and_attestation(
        client.post(endpoint).json(body),
        "POST",
        "/api/library",
    );
    matches!(request.send().await, Ok(res) if res.status().is_success())
}

pub async fn sync_library_with_cloud() -> Result<CloudLibrarySyncDto, String> {
    let (_, _, _) =
        load_access_token().ok_or_else(|| tr("Cần đăng nhập tài khoản để đồng bộ Cloud.", "Sign in to sync with the Cloud.").to_string())?;
    let endpoint = format!("{}/api/library", api_origin());
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(15))
        .build()
        .map_err(|e| e.to_string())?;

    let (favorites, album_payload, history) = {
        let db = LibraryDb::open_default()?;
        let favorites = db.get_favorites()?;
        let albums = db.album_list()?;
        let history = db.get_history(30)?;

        let mut album_payload = Vec::new();
        for alb in &albums {
            let tracks = db.album_get_tracks(&alb.id).unwrap_or_default();
            album_payload.push(json!({
                "id": alb.id,
                "title": alb.name,
                "description": "",
                "tracks": tracks.iter().map(track_to_library_json).collect::<Vec<Value>>(),
            }));
        }
        (favorites, album_payload, history)
    };

    let fav_payload: Vec<Value> = favorites.iter().map(track_to_library_json).collect();
    let hist_payload: Vec<Value> = history
        .iter()
        .map(|h| {
            json!({
                "track_id": h.id,
                "track_title": h.title,
                "artist": h.artist,
                "source": h.source.as_str(),
                "duration_secs": h.duration_secs,
                "path_or_url": h.path_or_url,
                "cover_art": h.cover_art,
                "track_json": track_to_library_json(h),
            })
        })
        .collect();

    if !fav_payload.is_empty() {
        let res = attach_auth_and_attestation(
            client.post(&endpoint).json(&json!({ "action": "sync_favorites", "favorites": fav_payload })),
            "POST",
            "/api/library",
        )
        .send()
        .await
        .map_err(|e| tr_format!("Lỗi sync favorites: {e}", "Couldn't sync liked songs: {e}"))?;
        if !res.status().is_success() {
            return Err(tr_format!("Library sync_favorites trả về HTTP {}", "Couldn't sync liked songs (HTTP {})", res.status().as_u16()));
        }
    }

    if !album_payload.is_empty() {
        let res = attach_auth_and_attestation(
            client.post(&endpoint).json(&json!({ "action": "sync_albums", "albums": album_payload })),
            "POST",
            "/api/library",
        )
        .send()
        .await
        .map_err(|e| tr_format!("Lỗi sync albums: {e}", "Couldn't sync albums: {e}"))?;
        if !res.status().is_success() {
            return Err(tr_format!("Library sync_albums trả về HTTP {}", "Couldn't sync albums (HTTP {})", res.status().as_u16()));
        }
    }

    if !hist_payload.is_empty() {
        let _ = attach_auth_and_attestation(
            client.post(&endpoint).json(&json!({ "action": "sync_history", "history": hist_payload })),
            "POST",
            "/api/library",
        )
        .send()
        .await;
    }

    let pull_res = attach_auth_and_attestation(
        client.post(&endpoint).json(&json!({ "action": "pull_library" })),
        "POST",
        "/api/library",
    )
    .send()
    .await
    .map_err(|e| tr_format!("Lỗi tải dữ liệu từ Cloud: {e}", "Couldn't load your data from the Cloud: {e}"))?;
    let pull_status = pull_res.status().as_u16();
    let pull_val: Value = pull_res.json().await.unwrap_or(Value::Null);
    if !(200..300).contains(&pull_status) {
        let msg = pull_val.get("error").and_then(|v| v.as_str()).unwrap_or(tr("pull_library lỗi", "Couldn't load your library"));
        return Err(format!("Library HTTP {pull_status}: {msg}"));
    }

    let existing_fav_ids: HashSet<String> = favorites.into_iter().map(|t| t.id).collect();
    let mut unsent_favorites = Vec::<String>::new();
    // (tên để so khớp, id trên đám mây)
    let mut unsent_albums = Vec::<(String, String)>::new();
    let mut pulled_favorites = 0u32;
    if let Some(arr) = pull_val.get("favorites").and_then(|v| v.as_array()) {
        let db = LibraryDb::open_default()?;
        let removed = db.removed_items("favorite")?;
        for row in arr {
            let raw_track = row.get("track_json").unwrap_or(row);
            let Some(id) = raw_track.get("id").and_then(|v| v.as_str()).filter(|s| !s.is_empty()) else {
                continue;
            };
            if existing_fav_ids.contains(id) {
                continue;
            }
            // Người dùng đã bỏ thích bài này trên máy, không kéo về lại.
            if let Some(sent) = removed.get(id) {
                if !sent {
                    unsent_favorites.push(id.to_string());
                }
                continue;
            }
            let item = TrackItem {
                id: id.to_string(),
                title: raw_track.get("title").and_then(|v| v.as_str()).unwrap_or("Unknown").to_string(),
                artist: raw_track.get("artist").and_then(|v| v.as_str()).unwrap_or("Unknown").to_string(),
                album: raw_track.get("album").and_then(|v| v.as_str()).unwrap_or("").to_string(),
                duration_secs: raw_track.get("duration_secs").and_then(|v| v.as_u64()).unwrap_or(0),
                path_or_url: raw_track.get("path_or_url").and_then(|v| v.as_str()).unwrap_or(id).to_string(),
                cover_art: raw_track.get("cover_art").and_then(|v| v.as_str()).map(ToString::to_string),
                source: TrackSource::from_str_lossy(
                    raw_track.get("source").and_then(|v| v.as_str()).unwrap_or("youtube"),
                ),
                file_size_bytes: None,
            };
            if db.toggle_favorite(&item).is_ok() {
                pulled_favorites += 1;
            }
        }
    }

    let mut pulled_albums = 0u32;
    if let Some(arr) = pull_val.get("albums").and_then(|v| v.as_array()) {
        let db = LibraryDb::open_default()?;
        let mut local_albums = db.album_list()?;
        let removed = db.removed_items("album")?;
        for alb_row in arr {
            let title = alb_row
                .get("title")
                .or_else(|| alb_row.get("name"))
                .and_then(|v| v.as_str())
                .map(str::trim)
                .unwrap_or("");
            if title.is_empty() {
                continue;
            }
            let cloud_id = alb_row
                .get("id")
                .and_then(|v| v.as_str())
                .map(str::trim)
                .unwrap_or("");
            let title_lower = album_key(title);
            if let Some(sent) = removed.get(&title_lower) {
                if !sent && !cloud_id.is_empty() {
                    unsent_albums.push((title_lower, cloud_id.to_string()));
                }
                continue;
            }
            let target_id = if let Some(existing) = local_albums.iter().find(|a| {
                (!cloud_id.is_empty() && a.id == cloud_id)
                    || a.name.trim().to_lowercase() == title_lower
            }) {
                existing.id.clone()
            } else {
                match db.album_create(title) {
                    Ok(created) => {
                        let new_id = created.id.clone();
                        local_albums.push(created);
                        new_id
                    }
                    Err(_) => continue,
                }
            };
            if let Some(cover) = alb_row
                .get("cover_art")
                .or_else(|| alb_row.get("cover_url"))
                .and_then(|v| v.as_str())
                .map(str::trim)
                .filter(|s| !s.is_empty())
            {
                let _ = db.album_set_cover(&target_id, Some(cover.to_string()));
            }
            if let Some(tracks) = alb_row.get("tracks").and_then(|v| v.as_array()) {
                for raw_track in tracks {
                    let t_obj = raw_track.get("track_json").unwrap_or(raw_track);
                    let Some(tid) = t_obj
                        .get("id")
                        .and_then(|v| v.as_str())
                        .filter(|s| !s.is_empty())
                    else {
                        continue;
                    };
                    let item = TrackItem {
                        id: tid.to_string(),
                        title: t_obj
                            .get("title")
                            .and_then(|v| v.as_str())
                            .unwrap_or("Unknown")
                            .to_string(),
                        artist: t_obj
                            .get("artist")
                            .and_then(|v| v.as_str())
                            .unwrap_or("Unknown")
                            .to_string(),
                        album: t_obj
                            .get("album")
                            .and_then(|v| v.as_str())
                            .unwrap_or(title)
                            .to_string(),
                        duration_secs: t_obj
                            .get("duration_secs")
                            .and_then(|v| v.as_u64())
                            .unwrap_or(0),
                        path_or_url: t_obj
                            .get("path_or_url")
                            .and_then(|v| v.as_str())
                            .unwrap_or(tid)
                            .to_string(),
                        cover_art: t_obj
                            .get("cover_art")
                            .and_then(|v| v.as_str())
                            .map(ToString::to_string),
                        source: TrackSource::from_str_lossy(
                            t_obj
                                .get("source")
                                .and_then(|v| v.as_str())
                                .unwrap_or("youtube"),
                        ),
                        file_size_bytes: None,
                    };
                    let _ = db.album_add_track(&target_id, &item);
                }
            }
            pulled_albums += 1;
        }
    }

    // Lỗi ở bước này không làm hỏng lần đồng bộ: mục đã xóa vẫn được nhớ và
    // lần sau gửi lại.
    if !unsent_favorites.is_empty() {
        let body = json!({ "action": "delete_favorites", "trackIds": unsent_favorites });
        if post_library(&client, &endpoint, &body).await {
            let db = LibraryDb::open_default()?;
            for id in &unsent_favorites {
                db.mark_removed_sent("favorite", id)?;
            }
        }
    }
    if !unsent_albums.is_empty() {
        let ids: Vec<&str> = unsent_albums.iter().map(|(_, id)| id.as_str()).collect();
        let body = json!({ "action": "delete_albums", "albumIds": ids });
        if post_library(&client, &endpoint, &body).await {
            let db = LibraryDb::open_default()?;
            for (key, _) in &unsent_albums {
                db.mark_removed_sent("album", key)?;
            }
        }
    }

    Ok(CloudLibrarySyncDto {
        pushed_favorites: fav_payload.len() as u32,
        pushed_albums: album_payload.len() as u32,
        pushed_history: hist_payload.len() as u32,
        pulled_favorites,
        pulled_albums,
    })
}

pub fn parse_ticket_response(status: u16, body: &str) -> Result<String, String> {
    let val: Value = serde_json::from_str(body).unwrap_or(Value::Null);
    if !(200..300).contains(&status) {
        let msg = val
            .get("error")
            .and_then(|v| v.as_str())
            .filter(|s| !s.is_empty())
            .unwrap_or(tr("Gửi ticket hỗ trợ thất bại", "Couldn't send the support request"));
        return Err(format!("Ticket HTTP {status}: {msg}"));
    }
    Ok(val
        .get("ticketId")
        .and_then(|v| v.as_str())
        .unwrap_or("OK")
        .to_string())
}

pub async fn submit_support_ticket(
    email: &str,
    category: &str,
    title: &str,
    description: &str,
    app_version: &str,
) -> Result<String, String> {
    let clean_email = email.trim().to_ascii_lowercase();
    if !clean_email.contains('@') {
        return Err(tr("Email người gửi ticket không hợp lệ.", "Enter a valid email address.").to_string());
    }
    let clean_title = title.trim();
    if clean_title.chars().count() < 4 {
        return Err(tr("Tiêu đề ticket cần tối thiểu 4 ký tự.", "The subject needs at least 4 characters.").to_string());
    }
    let clean_desc = description.trim();
    if clean_desc.chars().count() < 10 {
        return Err(tr("Nội dung ticket cần tối thiểu 10 ký tự.", "The message needs at least 10 characters.").to_string());
    }

    let endpoint = format!("{}/api/support-ticket", api_origin());
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(12))
        .build()
        .map_err(|e| e.to_string())?;
    let payload = json!({
        "email": clean_email,
        "category": category.trim(),
        "title": clean_title,
        "description": clean_desc,
        "appVersion": app_version,
        "platform": "Windows",
    });

    let res = attach_auth_and_attestation(client.post(&endpoint).json(&payload), "POST", "/api/support-ticket")
        .send()
        .await
        .map_err(|e| tr_format!("Lỗi gửi ticket: {e}", "Couldn't send the support request: {e}"))?;
    let status = res.status().as_u16();
    let text = res.text().await.unwrap_or_default();
    parse_ticket_response(status, &text)
}

pub async fn fetch_admin_config_json() -> Result<String, String> {
    let endpoint = format!("{}/api/admin-config", api_origin());
    let res = attach_auth_and_attestation(shared_http_client().get(&endpoint), "GET", "/api/admin-config")
        .send()
        .await
        .map_err(|e| tr_format!("Lỗi tải admin-config: {e}", "Couldn't load the app configuration: {e}"))?;
    let status = res.status().as_u16();
    let text = res.text().await.unwrap_or_default();
    if !(200..300).contains(&status) {
        return Err(format!("admin-config HTTP {status}"));
    }
    Ok(text)
}

/// Sends an authenticated, HMAC-attested POST request to the Spytify Cloud API
/// without exposing the DPAPI-protected `access_token` to the Dart VM.
pub async fn cloud_signed_post(path: String, payload_json: String) -> Result<String, String> {
    let clean_path = path.trim();
    if !clean_path.starts_with("/api/")
        || clean_path.contains("..")
        || clean_path.chars().any(|c| c.is_whitespace())
    {
        return Err(tr("Đường dẫn API không hợp lệ", "Invalid API path").to_string());
    }
    if load_access_token().is_none() {
        return Err(tr("Chưa đăng nhập phiên Cloud", "You're not signed in to the Cloud").to_string());
    }
    let endpoint = format!("{}{}", api_origin(), clean_path);
    let mut res = {
        let req = shared_http_client()
            .post(&endpoint)
            .header("Content-Type", "application/json")
            .body(payload_json.clone());
        attach_auth_and_attestation(req, "POST", clean_path)
            .send()
            .await
            .map_err(|e| tr_format!("Lỗi kết nối Cloud API: {e}", "Couldn't reach the Cloud: {e}"))?
    };
    if res.status().as_u16() == 401
        && crate::cloud_auth::refresh_access_token_if_possible()
            .await
            .is_some()
    {
        let retry_req = shared_http_client()
            .post(&endpoint)
            .header("Content-Type", "application/json")
            .body(payload_json);
        res = attach_auth_and_attestation(retry_req, "POST", clean_path)
            .send()
            .await
            .map_err(|e| tr_format!("Lỗi kết nối Cloud API: {e}", "Couldn't reach the Cloud: {e}"))?;
    }
    let status = res.status().as_u16();
    let text = res.text().await.unwrap_or_default();
    if (200..300).contains(&status) {
        return Ok(if clean_path == "/api/account" {
            keep_session_token_in_core(text)?
        } else {
            text
        });
    }
    let err_msg = serde_json::from_str::<Value>(&text)
        .ok()
        .and_then(|v| {
            v.get("error")
                .or_else(|| v.get("message"))
                .and_then(|x| x.as_str())
                .map(|s| s.to_string())
        });
    Ok(json!({
        "_httpError": true,
        "status": status,
        "error": err_msg,
    })
    .to_string())
}

/// Phiên mới máy chủ cấp được lưu ngay trong lõi, không đưa ra giao diện.
fn keep_session_token_in_core(text: String) -> Result<String, String> {
    let Ok(Value::Object(mut body)) = serde_json::from_str::<Value>(&text) else {
        return Ok(text);
    };
    let Some(token) = body.remove("token") else {
        return Ok(text);
    };
    if let Some(token) = token.as_str() {
        crate::cloud_auth::adopt_session_token(token)?;
    }
    Ok(Value::Object(body).to_string())
}

/// Fetches public `spytify_profiles` rows via the pooled Rust TLS client.
pub async fn supabase_get_profiles(query: String) -> Result<String, String> {
    let clean_query = query.trim();
    if clean_query.chars().any(|c| c.is_whitespace()) {
        return Err(tr("Tham số truy vấn không hợp lệ", "Invalid query").to_string());
    }
    let anon = supabase_anon_key();
    let endpoint = format!("{}/rest/v1/spytify_profiles?{}", supabase_url(), clean_query);
    let res = shared_http_client()
        .get(&endpoint)
        .header("apikey", &anon)
        .bearer_auth(&anon)
        .send()
        .await
        .map_err(|e| tr_format!("Lỗi tải hồ sơ từ Supabase: {e}", "Couldn't load profiles: {e}"))?;
    let status = res.status().as_u16();
    let text = res.text().await.unwrap_or_default();
    if !(200..300).contains(&status) {
        return Err(format!("Supabase profiles HTTP {status}"));
    }
    Ok(text)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sanitizes_livekit_room_names_matching_backend_rules() {
        assert_eq!(sanitize_livekit_room_name("spytify_srv_abc_1"), "spytify_srv_abc_1");
        assert_eq!(sanitize_livekit_room_name("Phòng thoại Jam!"), "spytify_srv_custom_Ph_ng_tho_i_Jam");
        assert_eq!(sanitize_livekit_room_name("a"), "spytify_srv_custom_room");
    }

    #[test]
    fn parses_livekit_and_ticket_responses() {
        let lk_json = r#"{"ok":true,"token":"jwt_123","serverUrl":"wss://demo.livekit.cloud","identity":"usr_1","poolCount":2}"#;
        let lk = parse_livekit_token_response(200, lk_json).expect("valid livekit json");
        assert_eq!(lk.token, "jwt_123");
        assert_eq!(lk.server_url, "wss://demo.livekit.cloud");
        assert_eq!(lk.pool_count, 2);

        let tk = parse_ticket_response(200, r#"{"ok":true,"ticketId":"TKT-ABC123"}"#).expect("valid ticket");
        assert_eq!(tk, "TKT-ABC123");
    }
}
