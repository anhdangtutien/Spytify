use crate::i18n::tr;
use crate::tr_format;
use crate::album_sync::call_library;
use crate::cloud_auth::{library_owner, load_access_token};
use crate::env_config::{api_origin, supabase_anon_key, supabase_url};
use crate::library_db::{removed_favorite_kind, LibraryDb};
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
    req: reqwest::RequestBuilder,
    method: &str,
    path: &str,
) -> reqwest::RequestBuilder {
    let token = load_access_token().map(|(token, _, _)| token);
    attach_token_and_attestation(req, token.as_deref(), method, path)
}

pub(crate) fn attach_token_and_attestation(
    mut req: reqwest::RequestBuilder,
    token: Option<&str>,
    method: &str,
    path: &str,
) -> reqwest::RequestBuilder {
    if let Some(token) = token {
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

pub(crate) fn track_to_library_json(t: &TrackItem) -> Value {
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

pub(crate) fn track_from_library_json(raw: &Value) -> Option<TrackItem> {
    let text = |key: &str| raw[key].as_str();
    let id = text("id").filter(|s| !s.is_empty())?;
    Some(TrackItem {
        id: id.to_string(),
        title: text("title").unwrap_or("Unknown").to_string(),
        artist: text("artist").unwrap_or("Unknown").to_string(),
        album: text("album").unwrap_or("").to_string(),
        duration_secs: raw["duration_secs"].as_u64().unwrap_or(0),
        path_or_url: text("path_or_url").unwrap_or(id).to_string(),
        cover_art: text("cover_art").map(ToString::to_string),
        source: TrackSource::from_str_lossy(text("source").unwrap_or("youtube")),
        file_size_bytes: None,
    })
}

/// Số bài yêu thích mỗi lần gửi. Máy chủ bỏ phần vượt quá 500 bài hoặc 1 MiB.
const FAVORITES_PER_PUSH: usize = 200;

fn synced_favorites_doc(owner: &str) -> String {
    format!("favorites_synced_{owner}")
}

fn load_last_synced_favorites(owner: &str) -> Option<HashSet<String>> {
    let raw = crate::local_store::load(&synced_favorites_doc(owner)).ok().flatten()?;
    serde_json::from_str::<Vec<String>>(&raw).ok().map(|v| v.into_iter().collect())
}

fn save_last_synced_favorites(owner: &str, ids: &HashSet<String>) {
    let list: Vec<&String> = ids.iter().collect();
    if let Ok(json) = serde_json::to_string(&list) {
        let _ = crate::local_store::save(&synced_favorites_doc(owner), &json);
    }
}

/// Đưa bài yêu thích của đám mây về máy. Trả về số bài mới và những bài đã bỏ
/// thích trên máy mà đám mây còn giữ.
fn merge_cloud_favorites(
    db: &LibraryDb,
    owner: &str,
    rows: &[Value],
) -> Result<(u32, Vec<String>), String> {
    let had: HashSet<String> = db.get_favorites(owner)?.into_iter().map(|t| t.id).collect();
    let removed = db.removed_items(&removed_favorite_kind(owner))?;
    let mut unsent = Vec::new();
    let mut pulled = 0;
    for row in rows {
        let Some(track) = track_from_library_json(row.get("track_json").unwrap_or(row)) else {
            continue;
        };
        if had.contains(&track.id) {
            continue;
        }
        match removed.get(&track.id) {
            // Người dùng đã bỏ thích bài này trên máy, không kéo về lại.
            Some(sent) => unsent.extend((!sent).then_some(track.id)),
            None => {
                db.add_favorite(owner, &track)?;
                pulled += 1;
            }
        }
    }
    Ok((pulled, unsent))
}

/// Xóa ở máy những bài đã từng đồng bộ với đám mây nhưng hiện không còn trên đám mây
/// (tức người dùng đã bỏ yêu thích trên thiết bị khác), trả về danh sách bài mới ở máy cần đẩy lên.
fn reconcile_local_favorites_with_cloud(
    db: &LibraryDb,
    owner: &str,
    cloud_rows: &[Value],
    last_synced: Option<&HashSet<String>>,
) -> Result<Vec<TrackItem>, String> {
    let cloud_ids: HashSet<String> = cloud_rows
        .iter()
        .filter_map(|row| track_from_library_json(row.get("track_json").unwrap_or(row)))
        .map(|t| t.id)
        .collect();
    let local = db.get_favorites(owner)?;
    let mut to_push = Vec::new();
    for track in local {
        if cloud_ids.contains(&track.id) {
            continue;
        }
        if let Some(prev) = last_synced {
            if prev.contains(&track.id) {
                // Bài này đã từng đồng bộ nhưng bị gỡ ở thiết bị khác -> gỡ luôn trên máy này.
                db.remove_favorite_synced(owner, &track.id)?;
                continue;
            }
        }
        to_push.push(track);
    }
    Ok(to_push)
}

pub async fn sync_library_with_cloud() -> Result<CloudLibrarySyncDto, String> {
    let owner = library_owner();
    // Album không phụ thuộc phần yêu thích, nên lỗi bên này không chặn bên kia.
    let albums = crate::album_sync::sync_albums().await;

    // 1. Gửi trước các bài đã bỏ thích trên máy lên đám mây để không bị thiết bị khác kéo lại.
    let pending_removals: Vec<String> = {
        let db = LibraryDb::open_default()?;
        db.removed_items(&removed_favorite_kind(&owner))?
            .into_iter()
            .filter_map(|(id, sent)| (!sent).then_some(id))
            .collect()
    };
    if !pending_removals.is_empty() {
        let body = json!({ "action": "delete_favorites", "trackIds": pending_removals });
        if matches!(call_library(&owner, &body).await, Ok((200, _))) {
            let db = LibraryDb::open_default()?;
            for id in &pending_removals {
                db.mark_removed_sent(&removed_favorite_kind(&owner), id)?;
            }
        }
    }

    // 2. Kéo danh sách yêu thích hiện tại từ đám mây về trước khi đẩy, tránh hồi sinh bài đã bỏ thích ở máy khác.
    let (status, pulled) = call_library(&owner, &json!({ "action": "pull_library" })).await?;
    if status != 200 {
        let msg = pulled["error"].as_str().unwrap_or(tr("pull_library lỗi", "Couldn't load your library"));
        return Err(format!("Library HTTP {status}: {msg}"));
    }
    let rows = pulled["favorites"].as_array().map(Vec::as_slice).unwrap_or_default();
    let last_synced = load_last_synced_favorites(&owner);

    let to_push_tracks = {
        let db = LibraryDb::open_default()?;
        reconcile_local_favorites_with_cloud(&db, &owner, rows, last_synced.as_ref())?
    };

    // 3. Chỉ đẩy những bài mới thêm ở máy (tiết kiệm băng thông và không hồi sinh bài đã xóa).
    let favorites_to_push: Vec<Value> = to_push_tracks.iter().map(track_to_library_json).collect();
    for chunk in favorites_to_push.chunks(FAVORITES_PER_PUSH) {
        let body = json!({ "action": "sync_favorites", "favorites": chunk });
        let (status, _) = call_library(&owner, &body).await?;
        if status != 200 {
            return Err(tr_format!("Library sync_favorites trả về HTTP {status}", "Couldn't sync liked songs (HTTP {status})"));
        }
    }
    LibraryDb::open_default()?.claim_favorites(&owner)?;

    // 4. Hợp nhất các bài mới từ đám mây về máy.
    let (pulled_favorites, unsent) =
        merge_cloud_favorites(&LibraryDb::open_default()?, &owner, rows)?;

    if !unsent.is_empty() {
        let body = json!({ "action": "delete_favorites", "trackIds": unsent });
        if matches!(call_library(&owner, &body).await, Ok((200, _))) {
            let db = LibraryDb::open_default()?;
            for id in &unsent {
                db.mark_removed_sent(&removed_favorite_kind(&owner), id)?;
            }
        }
    }

    // Lưu mốc đã đồng bộ để các lần sau nhận diện chính xác bài bị bỏ yêu thích trên thiết bị khác.
    if let Ok(db) = LibraryDb::open_default() {
        if let Ok(final_favs) = db.get_favorites(&owner) {
            let final_ids: HashSet<String> = final_favs.into_iter().map(|t| t.id).collect();
            save_last_synced_favorites(&owner, &final_ids);
        }
    }

    let history = {
        let db = LibraryDb::open_default()?;
        db.get_history(30)?
    };
    let history: Vec<Value> = history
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
    if !history.is_empty() {
        let _ = call_library(&owner, &json!({ "action": "sync_history", "history": history })).await;
    }

    let albums = albums?;

    Ok(CloudLibrarySyncDto {
        pushed_favorites: favorites_to_push.len() as u32,
        pushed_albums: albums.pushed,
        pushed_history: history.len() as u32,
        pulled_favorites,
        pulled_albums: albums.pulled,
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

fn cloud_post_timeout(clean_path: &str) -> Duration {
    if clean_path == "/api/ai" {
        // Máy chủ AI cho mô hình ngôn ngữ tối đa 30s khi trò chuyện.
        Duration::from_secs(35)
    } else {
        Duration::from_secs(10)
    }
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
    let timeout = cloud_post_timeout(clean_path);
    let mut res = {
        let req = shared_http_client()
            .post(&endpoint)
            .timeout(timeout)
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
            .timeout(timeout)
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
    fn cloud_favorites_stay_with_their_account() {
        let db = LibraryDb::open_in_memory().unwrap();
        let track = |id: &str| track_from_library_json(&json!({ "id": id })).unwrap();
        db.toggle_favorite("b", &track("1")).unwrap();
        db.toggle_favorite("a", &track("2")).unwrap();
        db.toggle_favorite("a", &track("2")).unwrap();
        let rows = [
            json!({ "track_json": { "id": "1" } }),
            json!({ "track_json": { "id": "2" } }),
            json!({ "track_json": {} }),
        ];
        let merged = merge_cloud_favorites(&db, "a", &rows).unwrap();
        assert_eq!(merged, (1, vec!["2".to_string()]));
        assert_eq!(db.get_favorites("a").unwrap()[0].id, "1");
        assert_eq!(merge_cloud_favorites(&db, "a", &rows).unwrap().0, 0);
        assert_eq!(db.get_favorites("b").unwrap().len(), 1);
    }

    #[test]
    fn unfavoriting_on_another_device_removes_locally_instead_of_resurrecting() {
        let db = LibraryDb::open_in_memory().unwrap();
        let track = |id: &str| track_from_library_json(&json!({ "id": id })).unwrap();
        db.add_favorite("u1", &track("kept")).unwrap();
        db.add_favorite("u1", &track("unliked_on_phone")).unwrap();
        db.add_favorite("u1", &track("new_on_pc")).unwrap();
        let last_synced: HashSet<String> =
            ["kept".to_string(), "unliked_on_phone".to_string()].into_iter().collect();
        // Trên đám mây chỉ còn "kept" vì điện thoại đã bỏ yêu thích "unliked_on_phone".
        let cloud_rows = [json!({ "track_json": { "id": "kept" } })];

        let to_push =
            reconcile_local_favorites_with_cloud(&db, "u1", &cloud_rows, Some(&last_synced))
                .unwrap();
        let push_ids: Vec<_> = to_push.iter().map(|t| t.id.as_str()).collect();
        assert_eq!(push_ids, ["new_on_pc"]);

        let remaining: HashSet<String> =
            db.get_favorites("u1").unwrap().into_iter().map(|t| t.id).collect();
        assert!(remaining.contains("kept"));
        assert!(remaining.contains("new_on_pc"));
        assert!(!remaining.contains("unliked_on_phone"));
    }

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
