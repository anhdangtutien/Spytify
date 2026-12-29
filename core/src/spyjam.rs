use crate::i18n::tr;
use crate::tr_format;
use crate::cloud_auth::{load_access_token, load_cloud_session_identity};
use crate::env_config::{api_origin, supabase_anon_key, supabase_url};
use crate::security::sign_client_attestation_with_secret;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

const ROOM_CACHE_TTL: Duration = Duration::from_millis(400);
const ROOM_CACHE_MAX_ENTRIES: usize = 16;

type RoomCacheEntry = (Instant, Vec<Value>, Vec<Value>);

fn room_messages_cache() -> &'static Mutex<HashMap<String, RoomCacheEntry>> {
    static CACHE: OnceLock<Mutex<HashMap<String, RoomCacheEntry>>> = OnceLock::new();
    CACHE.get_or_init(|| Mutex::new(HashMap::new()))
}

/// Tăng mỗi khi mình gửi, sửa, xóa hoặc ghim. Lượt tải bắt đầu trước đó mang dữ
/// liệu cũ nên không được ghi vào bộ nhớ đệm.
static ROOM_CACHE_VERSION: AtomicU64 = AtomicU64::new(0);

fn invalidate_room_messages_cache(room_id: &str) {
    if let Ok(mut guard) = room_messages_cache().lock() {
        ROOM_CACHE_VERSION.fetch_add(1, Ordering::SeqCst);
        guard.remove(room_id);
    }
}

fn cache_room_messages(room_id: &str, version: u64, comm: &[Value], leg: &[Value]) {
    let Ok(mut guard) = room_messages_cache().lock() else {
        return;
    };
    if ROOM_CACHE_VERSION.load(Ordering::SeqCst) != version {
        return;
    }
    if guard.len() >= ROOM_CACHE_MAX_ENTRIES {
        if let Some(oldest_key) = guard
            .iter()
            .min_by_key(|(_, (ts, _, _))| *ts)
            .map(|(k, _)| k.clone())
        {
            guard.remove(&oldest_key);
        }
    }
    guard.insert(
        room_id.to_string(),
        (Instant::now(), comm.to_vec(), leg.to_vec()),
    );
}

pub const MESSAGE_ENVELOPE_V2_PREFIX: &str = "\u{001f}spytify-msg-v2:";
pub const MAX_REACTION_EMOJIS: usize = 12;
pub const MAX_SHARED_ALBUM_TRACKS: usize = 50;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SpyJamServerDto {
    pub id: String,
    pub name: String,
    pub icon_text: String,
    pub icon_url: Option<String>,
    pub description: Option<String>,
    pub accent_color: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SpyJamChannelDto {
    pub id: String,
    pub server_id: String,
    pub name: String,
    pub kind: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SpyJamMessageDto {
    pub id: String,
    pub channel_id: String,
    pub sender_name: String,
    pub body: String,
    pub reply_to_id: Option<String>,
    pub reply_preview: Option<String>,
    pub reactions: Vec<String>,
    pub shared_album_title: Option<String>,
    pub shared_album_count: u32,
    pub image_url: Option<String>,
    /// Giờ gửi dạng ISO 8601; trống khi máy chủ không có.
    pub created_at: String,
    pub sender_id: Option<String>,
    /// Giờ ghim; trống khi tin chưa được ghim.
    pub pinned_at: Option<String>,
    /// Giờ sửa lần cuối; trống khi tin chưa sửa.
    pub edited_at: Option<String>,
}

pub fn encode_message_envelope_v2(
    body: &str,
    reply_to_id: Option<&str>,
    reply_preview: Option<&str>,
    reactions: &[String],
    shared_album_title: Option<&str>,
    shared_album_count: u32,
) -> String {
    let has_reply = reply_to_id.map(|s| !s.trim().is_empty()).unwrap_or(false);
    let clean_reactions: Vec<String> = reactions
        .iter()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty() && s.len() <= 16)
        .take(MAX_REACTION_EMOJIS)
        .collect();
    let has_album = shared_album_title
        .map(|s| !s.trim().is_empty())
        .unwrap_or(false);

    if !has_reply && clean_reactions.is_empty() && !has_album {
        return body.to_string();
    }

    let mut payload = json!({ "content": body });
    if let (Some(rid), Some(map)) = (reply_to_id.filter(|s| !s.trim().is_empty()), payload.as_object_mut()) {
        map.insert(
            "reply_to".to_string(),
            json!({
                "id": rid.trim(),
                "content_preview": reply_preview.unwrap_or("").chars().take(160).collect::<String>(),
            }),
        );
    }
    if !clean_reactions.is_empty() {
        let mut rmap = BTreeMap::new();
        for r in clean_reactions {
            rmap.insert(r, vec!["self".to_string()]);
        }
        if let Some(map) = payload.as_object_mut() {
            map.insert("reactions".to_string(), json!(rmap));
        }
    }
    if let (Some(title), Some(map)) = (
        shared_album_title.filter(|s| !s.trim().is_empty()),
        payload.as_object_mut(),
    ) {
        let count = (shared_album_count as usize).min(MAX_SHARED_ALBUM_TRACKS);
        map.insert(
            "album_embed".to_string(),
            json!({
                "name": title.trim(),
                "track_count": count,
            }),
        );
    }

    format!("{MESSAGE_ENVELOPE_V2_PREFIX}{payload}")
}

pub fn decode_message_envelope_v2(raw: &str) -> SpyJamMessageDto {
    let mut out = SpyJamMessageDto {
        id: String::new(),
        channel_id: String::new(),
        sender_name: String::new(),
        body: raw.to_string(),
        reply_to_id: None,
        reply_preview: None,
        reactions: Vec::new(),
        shared_album_title: None,
        shared_album_count: 0,
        image_url: None,
        created_at: String::new(),
        sender_id: None,
        pinned_at: None,
        edited_at: None,
    };

    let Some(json_str) = raw.strip_prefix(MESSAGE_ENVELOPE_V2_PREFIX) else {
        return out;
    };
    let Ok(val) = serde_json::from_str::<Value>(json_str) else {
        return out;
    };
    if let Some(content) = val.get("content").and_then(|v| v.as_str()) {
        out.body = content.to_string();
    }
    if let Some(reply) = val.get("reply_to").and_then(|v| v.as_object()) {
        out.reply_to_id = reply
            .get("id")
            .and_then(|v| v.as_str())
            .map(|s| s.to_string());
        out.reply_preview = reply
            .get("content_preview")
            .and_then(|v| v.as_str())
            .map(|s| s.to_string());
    }
    if let Some(reactions) = val.get("reactions").and_then(|v| v.as_object()) {
        out.reactions = reactions.keys().take(MAX_REACTION_EMOJIS).cloned().collect();
    }
    if let Some(album) = val.get("album_embed").and_then(|v| v.as_object()) {
        out.shared_album_title = album
            .get("name")
            .and_then(|v| v.as_str())
            .map(|s| s.to_string());
        out.shared_album_count = album
            .get("tracks")
            .and_then(|v| v.as_array())
            .map(|a| a.len() as u32)
            .or_else(|| album.get("track_count").and_then(|v| v.as_u64()).map(|n| n as u32))
            .unwrap_or(0)
            .min(MAX_SHARED_ALBUM_TRACKS as u32);
    }
    let text = |key: &str| val.get(key).and_then(|v| v.as_str()).map(str::to_string);
    if val.get("pinned").and_then(|v| v.as_bool()) == Some(true) {
        out.pinned_at = Some(text("pinned_at").unwrap_or_default());
    }
    out.edited_at = text("edited_at");
    out
}

/// Thay phần chữ của một tin đã lưu, giữ nguyên trả lời, cảm xúc, album và ghim.
fn replace_message_text(raw: &str, body: &str, edited_at: &str) -> String {
    let mut payload = raw
        .strip_prefix(MESSAGE_ENVELOPE_V2_PREFIX)
        .and_then(|text| serde_json::from_str::<serde_json::Map<String, Value>>(text).ok())
        .unwrap_or_default();
    payload.insert("content".to_string(), json!(body));
    payload.insert("edited_at".to_string(), json!(edited_at));
    format!("{MESSAGE_ENVELOPE_V2_PREFIX}{}", Value::Object(payload))
}

fn parse_server_data_value(row: &Value) -> Option<Value> {
    let raw = row.get("server_data")?;
    if raw.is_object() {
        Some(raw.clone())
    } else if let Some(s) = raw.as_str() {
        serde_json::from_str::<Value>(s).ok()
    } else {
        None
    }
}

fn value_contains_str(arr: Option<&Value>, needle: &str) -> bool {
    arr.and_then(|v| v.as_array())
        .map(|items| {
            items
                .iter()
                .any(|item| item.as_str().map(|s| s == needle).unwrap_or(false))
        })
        .unwrap_or(false)
}

const SERVERS_REGISTRY_ROOM_ID: &str = "__spytify_servers_registry__";
const OFFICIAL_SERVER_ID: &str = "srv_spytify_official";

fn encode_query_value(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    for b in raw.as_bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(*b as char);
            }
            _ => out.push_str(&format!("%{:02X}", b)),
        }
    }
    out
}

fn official_community_server_dto() -> SpyJamServerDto {
    SpyJamServerDto {
        id: OFFICIAL_SERVER_ID.to_string(),
        name: "Cộng đồng Spytify".to_string(),
        icon_text: "SP".to_string(),
        icon_url: None,
        description: Some("Máy chủ cộng đồng chính thức của Spytify".to_string()),
        accent_color: Some("#FF2A55".to_string()),
    }
}

fn official_default_channels() -> Vec<SpyJamChannelDto> {
    vec![
        SpyJamChannelDto {
            id: "ch_official_welcome".to_string(),
            server_id: OFFICIAL_SERVER_ID.to_string(),
            name: "chào-mừng".to_string(),
            kind: "text".to_string(),
        },
        SpyJamChannelDto {
            id: "ch_official_general".to_string(),
            server_id: OFFICIAL_SERVER_ID.to_string(),
            name: "chung".to_string(),
            kind: "text".to_string(),
        },
        SpyJamChannelDto {
            id: "ch_official_music".to_string(),
            server_id: OFFICIAL_SERVER_ID.to_string(),
            name: "chia-sẻ-nhạc".to_string(),
            kind: "text".to_string(),
        },
        SpyJamChannelDto {
            id: "ch_official_voice".to_string(),
            server_id: OFFICIAL_SERVER_ID.to_string(),
            name: "Phòng nghe nhạc".to_string(),
            kind: "voice".to_string(),
        },
    ]
}

async fn resolve_candidate_user_ids(
    client: &reqwest::Client,
    auth_uid: &str,
    email: &str,
) -> Vec<String> {
    let mut ids: Vec<String> = Vec::new();
    let uid = auth_uid.trim();
    if !uid.is_empty() {
        ids.push(uid.to_string());
    }
    let clean_email = email.trim();
    let mut filters: Vec<String> = Vec::new();
    if !uid.is_empty() {
        let enc_uid = encode_query_value(uid);
        filters.push(format!("id.eq.{enc_uid}"));
        filters.push(format!("google_id.eq.{enc_uid}"));
    }
    if !clean_email.is_empty() {
        let enc_email = encode_query_value(clean_email);
        filters.push(format!("email.ilike.{enc_email}"));
    }
    if filters.is_empty() {
        return ids;
    }
    let anon = supabase_anon_key();
    let url = format!(
        "{}/rest/v1/spytify_profiles?or=({})&select=id&limit=3",
        supabase_url(),
        filters.join(",")
    );
    if let Ok(resp) = client
        .get(&url)
        .header("apikey", &anon)
        .header("Authorization", format!("Bearer {anon}"))
        .send()
        .await
    {
        if resp.status().is_success() {
            if let Ok(rows) = resp.json::<Vec<Value>>().await {
                for row in rows {
                    if let Some(pid) = row
                        .get("id")
                        .and_then(|v| v.as_str())
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                    {
                        if !ids.iter().any(|existing| existing == pid) {
                            ids.push(pid.to_string());
                        }
                    }
                }
            }
        }
    }
    ids
}

fn server_data_cache() -> &'static Mutex<HashMap<String, Value>> {
    static CACHE: OnceLock<Mutex<HashMap<String, Value>>> = OnceLock::new();
    CACHE.get_or_init(|| Mutex::new(HashMap::new()))
}

fn cache_server_data(server_id: &str, data: &Value) {
    if let Ok(mut guard) = server_data_cache().lock() {
        guard.insert(server_id.to_string(), data.clone());
    }
}

fn get_cached_server_data(server_id: &str) -> Option<Value> {
    server_data_cache()
        .lock()
        .ok()
        .and_then(|guard| guard.get(server_id).cloned())
}

fn parse_channels_from_server_data(data: &Value, server_id: &str) -> Vec<SpyJamChannelDto> {
    data.get("channels")
        .and_then(|v| v.as_array())
        .map(|arr| {
            arr.iter()
                .filter_map(|c| {
                    let id = c.get("id")?.as_str()?.trim().to_string();
                    let name = c.get("name")?.as_str()?.trim().to_string();
                    let kind = c
                        .get("type")
                        .or_else(|| c.get("kind"))
                        .and_then(|v| v.as_str())
                        .unwrap_or("text")
                        .trim()
                        .to_string();
                    if id.is_empty() || name.is_empty() {
                        return None;
                    }
                    Some(SpyJamChannelDto {
                        id,
                        server_id: server_id.to_string(),
                        name,
                        kind,
                    })
                })
                .collect::<Vec<_>>()
        })
        .unwrap_or_default()
}

fn parse_server_row(row: &Value, candidate_uids: &[String]) -> Option<SpyJamServerDto> {
    parse_server_row_inner(row, candidate_uids, false)
}

fn parse_server_row_inner(
    row: &Value,
    candidate_uids: &[String],
    trust_server_scope: bool,
) -> Option<SpyJamServerDto> {
    if row.get("deleted").and_then(|v| v.as_bool()).unwrap_or(false) {
        return None;
    }
    let data = parse_server_data_value(row)?;
    if data.get("deleted").and_then(|v| v.as_bool()).unwrap_or(false) {
        return None;
    }

    let id = data
        .get("id")
        .and_then(|v| v.as_str())
        .or_else(|| row.get("id").and_then(|v| v.as_str()))?
        .trim()
        .to_string();
    if id.is_empty() || id == "srv_none" {
        return None;
    }

    if !trust_server_scope {
        let is_official = data
            .get("is_official")
            .and_then(|v| v.as_bool())
            .unwrap_or(false);
        let owner_id = data
            .get("owner_id")
            .and_then(|v| v.as_str())
            .or_else(|| row.get("owner_id").and_then(|v| v.as_str()))
            .unwrap_or("")
            .trim();

        if !candidate_uids.is_empty() {
            let is_owner = candidate_uids.iter().any(|u| u == owner_id);
            let is_kicked = candidate_uids
                .iter()
                .any(|u| value_contains_str(data.get("kicked_ids"), u));
            if is_kicked && !is_owner {
                return None;
            }
            let is_member = candidate_uids.iter().any(|u| {
                value_contains_str(data.get("member_ids"), u)
                    || value_contains_str(data.get("members"), u)
            });
            let is_mod = candidate_uids
                .iter()
                .any(|u| value_contains_str(data.get("moderator_ids"), u));
            if !is_official && !is_owner && !is_member && !is_mod {
                return None;
            }
        } else if !is_official {
            return None;
        }
    }

    let name = data
        .get("name")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())?
        .to_string();
    let has_channels = data
        .get("channels")
        .and_then(|v| v.as_array())
        .map(|a| !a.is_empty())
        .unwrap_or(false);
    if name.eq_ignore_ascii_case("SpyJam Server") && !has_channels {
        return None;
    }

    cache_server_data(&id, &data);

    fn is_image_src(s: &str) -> bool {
        s.starts_with("http://") || s.starts_with("https://") || s.starts_with("data:image/")
    }

    let raw_icon_url = data
        .get("icon_url")
        .or_else(|| data.get("iconUrl"))
        .or_else(|| data.get("avatar"))
        .or_else(|| data.get("image"))
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| is_image_src(s))
        .map(str::to_string);
    let raw_icon = data
        .get("icon")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .unwrap_or("");
    let icon_url = raw_icon_url.or_else(|| {
        if is_image_src(raw_icon) {
            Some(raw_icon.to_string())
        } else {
            None
        }
    });
    let fallback_initials = name.chars().take(2).collect::<String>().to_uppercase();
    let icon_text = if !raw_icon.is_empty() && !is_image_src(raw_icon) {
        raw_icon.to_string()
    } else {
        fallback_initials
    };

    let description = data
        .get("description")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    let accent_color = data
        .get("accent_color")
        .or_else(|| data.get("accentColor"))
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);

    Some(SpyJamServerDto {
        id,
        name,
        icon_text,
        icon_url,
        description,
        accent_color,
    })
}

pub async fn fetch_spyjam_servers() -> Result<Vec<SpyJamServerDto>, String> {
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(9))
        .build()
        .map_err(|e| e.to_string())?;
    let session = load_cloud_session_identity();
    let candidate_uids = if let Some((_, uid, email, _)) = session.as_ref() {
        resolve_candidate_user_ids(&client, uid, email).await
    } else {
        Vec::new()
    };

    let mut merged: BTreeMap<String, SpyJamServerDto> = BTreeMap::new();
    let mut deleted_ids: std::collections::BTreeSet<String> = std::collections::BTreeSet::new();

    if let Some((token, _, _, _)) = session.as_ref() {
        let now_secs = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_secs())
            .ok();
        let mut req = client
            .post(format!("{}/api/community", api_origin()))
            .header("Content-Type", "application/json")
            .bearer_auth(token)
            .json(&json!({ "action": "fetch_servers_audit" }));
        if let Some((ts, sig)) =
            sign_client_attestation_with_secret("POST", "/api/community", None, now_secs)
        {
            req = req
                .header("x-spytify-client-ts", ts)
                .header("x-spytify-client-sig", sig);
        }
        if let Ok(resp) = req.send().await {
            if resp.status().is_success() {
                if let Ok(val) = resp.json::<Value>().await {
                    let has_comm = val.get("communityRows").and_then(|v| v.as_array()).is_some();
                    let has_leg = val.get("legacyRows").and_then(|v| v.as_array()).is_some();
                    if has_comm || has_leg {
                        if let Some(rows) = val.get("communityRows").and_then(|v| v.as_array()) {
                            for r in rows {
                                let row_id = r
                                    .get("id")
                                    .and_then(|v| v.as_str())
                                    .map(str::trim)
                                    .unwrap_or("");
                                if r.get("deleted").and_then(|v| v.as_bool()).unwrap_or(false)
                                    || parse_server_data_value(r)
                                        .and_then(|d| d.get("deleted").and_then(|v| v.as_bool()))
                                        .unwrap_or(false)
                                {
                                    if !row_id.is_empty() {
                                        deleted_ids.insert(row_id.to_string());
                                        merged.remove(row_id);
                                    }
                                    continue;
                                }
                                if let Some(srv) = parse_server_row_inner(r, &candidate_uids, true)
                                {
                                    merged.insert(srv.id.clone(), srv);
                                }
                            }
                        }
                        if let Some(rows) = val.get("legacyRows").and_then(|v| v.as_array()) {
                            for r in rows {
                                let Some(content) = r.get("content").and_then(|v| v.as_str())
                                else {
                                    continue;
                                };
                                let Ok(parsed_val) = serde_json::from_str::<Value>(content) else {
                                    continue;
                                };
                                let id = parsed_val
                                    .get("id")
                                    .and_then(|v| v.as_str())
                                    .map(str::trim)
                                    .unwrap_or("");
                                if parsed_val
                                    .get("deleted")
                                    .and_then(|v| v.as_bool())
                                    .unwrap_or(false)
                                {
                                    if !id.is_empty() {
                                        deleted_ids.insert(id.to_string());
                                        merged.remove(id);
                                    }
                                    continue;
                                }
                                if !id.is_empty() && deleted_ids.contains(id) {
                                    continue;
                                }
                                let wrapped = json!({ "id": id, "server_data": parsed_val });
                                if let Some(srv) =
                                    parse_server_row_inner(&wrapped, &candidate_uids, true)
                                {
                                    merged.entry(srv.id.clone()).or_insert(srv);
                                }
                            }
                        }
                        if !merged.contains_key(OFFICIAL_SERVER_ID) {
                            merged.insert(
                                OFFICIAL_SERVER_ID.to_string(),
                                official_community_server_dto(),
                            );
                        }
                        return Ok(merged.into_values().collect());
                    }
                }
            }
        }
    }

    let anon = supabase_anon_key();
    let url = format!(
        "{}/rest/v1/spytify_community_servers?select=id,owner_id,server_data,deleted,updated_at&order=updated_at.asc&limit=100",
        supabase_url()
    );
    if let Ok(resp) = client
        .get(&url)
        .header("apikey", &anon)
        .header("Authorization", format!("Bearer {anon}"))
        .send()
        .await
    {
        if resp.status().is_success() {
            let rows: Vec<Value> = resp.json().await.unwrap_or_default();
            for r in &rows {
                let row_id = r
                    .get("id")
                    .and_then(|v| v.as_str())
                    .map(str::trim)
                    .unwrap_or("");
                if r.get("deleted").and_then(|v| v.as_bool()).unwrap_or(false)
                    || parse_server_data_value(r)
                        .and_then(|d| d.get("deleted").and_then(|v| v.as_bool()))
                        .unwrap_or(false)
                {
                    if !row_id.is_empty() {
                        deleted_ids.insert(row_id.to_string());
                    }
                    continue;
                }
                if let Some(srv) = parse_server_row(r, &candidate_uids) {
                    merged.insert(srv.id.clone(), srv);
                }
            }
        }
    }

    // Legacy registry stored inside spytify_direct_messages
    let legacy_url = format!(
        "{}/rest/v1/spytify_direct_messages?room_id=eq.{SERVERS_REGISTRY_ROOM_ID}&select=content,sent_at&order=sent_at.asc&limit=200",
        supabase_url()
    );
    if let Ok(resp) = client
        .get(&legacy_url)
        .header("apikey", &anon)
        .header("Authorization", format!("Bearer {anon}"))
        .send()
        .await
    {
        if resp.status().is_success() {
            let rows: Vec<Value> = resp.json().await.unwrap_or_default();
            for r in &rows {
                let Some(content) = r.get("content").and_then(|v| v.as_str()) else {
                    continue;
                };
                let Ok(val) = serde_json::from_str::<Value>(content) else {
                    continue;
                };
                let id = val
                    .get("id")
                    .and_then(|v| v.as_str())
                    .map(str::trim)
                    .unwrap_or("");
                if val.get("deleted").and_then(|v| v.as_bool()).unwrap_or(false) {
                    if !id.is_empty() {
                        deleted_ids.insert(id.to_string());
                        merged.remove(id);
                    }
                    continue;
                }
                if !id.is_empty() && deleted_ids.contains(id) {
                    continue;
                }
                let wrapped = json!({ "id": id, "server_data": val });
                if let Some(srv) = parse_server_row(&wrapped, &candidate_uids) {
                    merged.entry(srv.id.clone()).or_insert(srv);
                }
            }
        }
    }

    if !merged.contains_key(OFFICIAL_SERVER_ID) {
        merged.insert(
            OFFICIAL_SERVER_ID.to_string(),
            official_community_server_dto(),
        );
    }

    Ok(merged.into_values().collect())
}

pub async fn fetch_spyjam_channels(server_id: &str) -> Result<Vec<SpyJamChannelDto>, String> {
    if let Some(cached_data) = get_cached_server_data(server_id) {
        let cached_channels = parse_channels_from_server_data(&cached_data, server_id);
        if !cached_channels.is_empty() {
            return Ok(cached_channels);
        }
    }

    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(9))
        .build()
        .map_err(|e| e.to_string())?;
    let anon = supabase_anon_key();
    let url = format!(
        "{}/rest/v1/spytify_community_servers?id=eq.{server_id}&select=server_data&limit=1",
        supabase_url()
    );
    let parsed_channels = match client
        .get(&url)
        .header("apikey", &anon)
        .header("Authorization", format!("Bearer {anon}"))
        .send()
        .await
    {
        Ok(resp) if resp.status().is_success() => {
            let rows: Vec<Value> = resp.json().await.unwrap_or_default();
            rows.first()
                .and_then(parse_server_data_value)
                .map(|data| {
                    cache_server_data(server_id, &data);
                    parse_channels_from_server_data(&data, server_id)
                })
                .unwrap_or_default()
        }
        _ => Vec::new(),
    };
    if !parsed_channels.is_empty() {
        return Ok(parsed_channels);
    }
    if server_id == OFFICIAL_SERVER_ID {
        return Ok(official_default_channels());
    }
    Ok(Vec::new())
}

pub fn build_send_message_payload(
    msg_id: &str,
    room_id: &str,
    receiver_id: &str,
    display_name: &str,
    envelope: &str,
    image_url: Option<&str>,
    file_name: Option<&str>,
    file_url: Option<&str>,
) -> Value {
    let mut message = serde_json::Map::new();
    message.insert("id".to_string(), json!(msg_id));
    message.insert("room_id".to_string(), json!(room_id));
    message.insert("receiver_id".to_string(), json!(receiver_id));
    message.insert("sender_username".to_string(), json!(display_name));
    message.insert("sender_display_name".to_string(), json!(display_name));
    message.insert("content".to_string(), json!(envelope));
    if let Some(img) = image_url
        .map(str::trim)
        .filter(|s| s.starts_with("http://") || s.starts_with("https://"))
    {
        message.insert("image_url".to_string(), json!(img));
    }
    if let (Some(fname), Some(furl)) = (
        file_name.map(str::trim).filter(|s| !s.is_empty()),
        file_url
            .map(str::trim)
            .filter(|s| s.starts_with("http://") || s.starts_with("https://")),
    ) {
        message.insert(
            "file_attachment".to_string(),
            json!({ "name": fname, "url": furl }),
        );
    }
    json!({
        "action": "send_message",
        "message": Value::Object(message),
    })
}

/// Giờ gửi của một tin. `sent_at` luôn có, còn `created_at` có thể trống.
fn row_time(row: &Value) -> Option<String> {
    ["sent_at", "created_at"].iter().find_map(|key| {
        let value = row.get(*key)?;
        value
            .as_str()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_string)
            .or_else(|| value.as_i64().map(|n| n.to_string()))
    })
}

/// Người còn lại trong phòng nhắn riêng `dm_{id1}_{id2}`.
fn dm_peer<'a>(room_id: &'a str, user_id: &str) -> Option<&'a str> {
    let ids = room_id.strip_prefix("dm_")?;
    ids.strip_prefix(user_id)
        .and_then(|rest| rest.strip_prefix('_'))
        .or_else(|| {
            ids.strip_suffix(user_id)
                .and_then(|rest| rest.strip_suffix('_'))
        })
        .filter(|peer| !peer.is_empty())
}

/// Phòng lưu trên máy chủ và tên kênh trong phòng đó.
fn split_channel_id(channel_id: &str) -> (String, &str) {
    if let Some(dm_room) = channel_id.strip_prefix("dm::") {
        return (dm_room.to_string(), dm_room);
    }
    let (server_id, channel) = channel_id
        .split_once("::")
        .unwrap_or((OFFICIAL_SERVER_ID, channel_id));
    (format!("spytify_srv_chat_{server_id}"), channel)
}

async fn post_message_action(room_id: &str, payload: Value) -> Result<(), String> {
    let text = crate::backend_api::cloud_signed_post(
        "/api/community".to_string(),
        payload.to_string(),
    )
    .await?;
    invalidate_room_messages_cache(room_id);
    let res: Value = serde_json::from_str(&text).unwrap_or(Value::Null);
    if res.get("ok").and_then(|v| v.as_bool()) == Some(true) {
        return Ok(());
    }
    Err(res
        .get("error")
        .and_then(|v| v.as_str())
        .unwrap_or("Spy Jam")
        .to_string())
}

/// Sửa phần chữ của tin mình đã gửi. Máy chủ từ chối tin của người khác.
pub async fn edit_spyjam_message(
    channel_id: &str,
    message_id: &str,
    body: &str,
    edited_at: &str,
) -> Result<(), String> {
    let (room_id, _) = split_channel_id(channel_id);
    // Đọc bản mới nhất, để không ghi đè ghim hay cảm xúc vừa được thêm.
    invalidate_room_messages_cache(&room_id);
    let Some((comm_rows, leg_rows)) = load_room_rows(&room_id, false).await? else {
        return Err(tr("Cần đăng nhập để sửa tin nhắn.", "Sign in to edit messages.").to_string());
    };
    let raw = comm_rows
        .iter()
        .chain(&leg_rows)
        .find(|row| row.get("id").and_then(|v| v.as_str()) == Some(message_id))
        .and_then(|row| row.get("content"))
        .and_then(|v| v.as_str())
        .ok_or_else(|| tr("Tin nhắn này không còn nữa.", "This message is gone.").to_string())?;
    let content = replace_message_text(raw, body, edited_at);
    post_message_action(
        &room_id,
        json!({ "action": "edit_message", "messageId": message_id, "content": content }),
    )
    .await
}

pub async fn delete_spyjam_message(channel_id: &str, message_id: &str) -> Result<(), String> {
    let (room_id, _) = split_channel_id(channel_id);
    post_message_action(
        &room_id,
        json!({ "action": "delete_message", "messageId": message_id }),
    )
    .await?;
    if let Ok(db) = crate::library_db::LibraryDb::open_default() {
        let _ = db.spyjam_delete_message(channel_id, message_id);
    }
    Ok(())
}

pub async fn pin_spyjam_message(
    channel_id: &str,
    message_id: &str,
    pinned: bool,
) -> Result<(), String> {
    let (room_id, _) = split_channel_id(channel_id);
    post_message_action(
        &room_id,
        json!({ "action": "pin_message", "messageId": message_id, "pinned": pinned }),
    )
    .await
}

type RoomRows = (Vec<Value>, Vec<Value>);

/// Các tin của một phòng. `None` khi chưa đăng nhập.
async fn load_room_rows(room_id: &str, is_dm: bool) -> Result<Option<RoomRows>, String> {
    let Some((mut token, _, _)) = load_access_token() else {
        return Ok(None);
    };

    let rows = {
        // Tin nhắn riêng được báo ngay khi có tin mới nên phải luôn tải lại.
        let cached = room_messages_cache().lock().ok().and_then(|guard| {
            let (ts, comm, leg) = guard.get(room_id)?;
            if !is_dm && ts.elapsed() < ROOM_CACHE_TTL {
                Some((comm.clone(), leg.clone()))
            } else {
                None
            }
        });

        if let Some(hit) = cached {
            hit
        } else {
            let version = ROOM_CACHE_VERSION.load(Ordering::SeqCst);
            let client = reqwest::Client::builder()
                .timeout(Duration::from_secs(10))
                .build()
                .map_err(|e| e.to_string())?;
            let mut val_opt: Option<Value> = None;
            let mut last_status: u16 = 0;
            for attempt in 0..2 {
                let now_secs = SystemTime::now()
                    .duration_since(UNIX_EPOCH)
                    .map(|d| d.as_secs())
                    .ok();
                let mut req = client
                    .post(format!("{}/api/community", api_origin()))
                    .header("Content-Type", "application/json")
                    .bearer_auth(&token)
                    .json(&json!({
                        "action": "fetch_messages",
                        "roomId": room_id,
                    }));
                if let Some((ts, sig)) =
                    sign_client_attestation_with_secret("POST", "/api/community", None, now_secs)
                {
                    req = req
                        .header("x-spytify-client-ts", ts)
                        .header("x-spytify-client-sig", sig);
                }

                let resp = req
                    .send()
                    .await
                    .map_err(|e| tr_format!("Lỗi tải tin nhắn SpyJam: {e}", "Couldn't load messages: {e}"))?;
                let status = resp.status();
                last_status = status.as_u16();
                if status.is_success() {
                    val_opt = Some(
                        resp.json::<Value>()
                            .await
                            .map_err(|e| tr_format!("Lỗi đọc dữ liệu tin nhắn: {e}", "Couldn't read messages: {e}"))?,
                    );
                    break;
                }
                if last_status == 401 && attempt == 0 {
                    if let Some(fresh) = crate::cloud_auth::refresh_access_token_if_possible().await
                    {
                        token = fresh;
                        continue;
                    }
                }
                break;
            }
            let Some(val) = val_opt else {
                return Err(tr_format!("Không tải được tin nhắn (HTTP {last_status})", "Couldn't load messages (HTTP {last_status})"));
            };
            let comm = val
                .get("communityRows")
                .and_then(|v| v.as_array())
                .cloned()
                .unwrap_or_default();
            let leg = val
                .get("legacyRows")
                .and_then(|v| v.as_array())
                .cloned()
                .unwrap_or_default();
            cache_room_messages(room_id, version, &comm, &leg);
            (comm, leg)
        }
    };
    Ok(Some(rows))
}

pub async fn fetch_spyjam_messages(channel_id: &str) -> Result<Vec<SpyJamMessageDto>, String> {
    let is_dm = channel_id.starts_with("dm::");
    let (room_id, clean_channel) = split_channel_id(channel_id);
    let rows_opt = match load_room_rows(&room_id, is_dm).await {
        Ok(rows) => rows,
        Err(err) => {
            // Mất mạng / lỗi máy chủ -> đọc lại lịch sử đã đồng bộ trong SQLite.
            if let Ok(db) = crate::library_db::LibraryDb::open_default() {
                if let Ok(cached) = db.spyjam_list_messages(channel_id, 200) {
                    if !cached.is_empty() {
                        return Ok(cached);
                    }
                }
            }
            return Err(err);
        }
    };
    let Some((comm_rows, leg_rows)) = rows_opt else {
        return Ok(Vec::new());
    };

    let allow_empty_channel = clean_channel == "ch_official_general"
        || clean_channel.ends_with("_general")
        || clean_channel.ends_with("_chung");

    let mut dedup: BTreeMap<String, (i64, String, Value)> = BTreeMap::new();
    let mut insert_rows = |rows: &[Value], is_community: bool| {
        for r in rows {
            let msg_id = r
                .get("id")
                .and_then(|v| v.as_str())
                .map(str::trim)
                .unwrap_or("")
                .to_string();
            if msg_id.is_empty() {
                continue;
            }
            let row_ch = if is_community {
                r.get("channel_id")
            } else {
                r.get("receiver_id").or_else(|| r.get("channel_id"))
            }
            .and_then(|v| v.as_str())
            .map(str::trim)
            .unwrap_or("");

            let matches = if is_dm {
                true
            } else if row_ch.is_empty() {
                allow_empty_channel
            } else {
                row_ch == clean_channel
            };
            if !matches {
                continue;
            }
            if !is_community && dedup.contains_key(&msg_id) {
                continue;
            }
            let sort_num = r
                .get("sent_at")
                .and_then(|v| {
                    v.as_i64()
                        .or_else(|| v.as_str().and_then(|s| s.parse::<i64>().ok()))
                })
                .unwrap_or(0);
            let sort_str = row_time(r).unwrap_or_default();
            dedup.insert(msg_id, (sort_num, sort_str, r.clone()));
        }
    };

    insert_rows(&comm_rows, true);
    insert_rows(&leg_rows, false);

    let mut items: Vec<(i64, String, Value)> = dedup.into_values().collect();
    items.sort_by(|a, b| a.0.cmp(&b.0).then_with(|| a.1.cmp(&b.1)));

    let messages: Vec<SpyJamMessageDto> = items
        .into_iter()
        .map(|(_, _, r)| {
            let raw_content = r.get("content").and_then(|v| v.as_str()).unwrap_or("");
            let mut decoded = decode_message_envelope_v2(raw_content);
            decoded.id = r.get("id").and_then(|v| v.as_str()).unwrap_or("").to_string();
            decoded.channel_id = clean_channel.to_string();
            decoded.sender_name = r
                .get("sender_display_name")
                .or_else(|| r.get("sender_username"))
                .or_else(|| r.get("sender_name"))
                .or_else(|| r.get("author_name"))
                .and_then(|v| v.as_str())
                .filter(|s| !s.trim().is_empty())
                .unwrap_or("Agent")
                .to_string();
            decoded.image_url = r
                .get("image_url")
                .and_then(|v| v.as_str())
                .map(str::trim)
                .filter(|s| s.starts_with("http://") || s.starts_with("https://"))
                .map(str::to_string);
            if let Some(att) = r.get("file_attachment").and_then(|v| v.as_object()) {
                let att_name = att
                    .get("name")
                    .and_then(|v| v.as_str())
                    .map(str::trim)
                    .unwrap_or("");
                let att_url = att
                    .get("url")
                    .and_then(|v| v.as_str())
                    .map(str::trim)
                    .unwrap_or("");
                if (att_url.starts_with("http://") || att_url.starts_with("https://"))
                    && !decoded.body.contains(att_url)
                {
                    let label = if att_name.is_empty() {
                        format!("📎 {att_url}")
                    } else {
                        format!("📎 {att_name} — {att_url}")
                    };
                    if decoded.body.trim().is_empty() {
                        decoded.body = label;
                    } else {
                        decoded.body = format!("{}\n{label}", decoded.body);
                    }
                }
            }
            decoded.created_at = row_time(&r).unwrap_or_default();
            decoded.sender_id = r
                .get("sender_id")
                .and_then(|v| v.as_str())
                .map(str::to_string);
            decoded
        })
        .collect();

    if let Ok(db) = crate::library_db::LibraryDb::open_default() {
        let _ = db.spyjam_sync_channel_messages(channel_id, &messages);
    }
    Ok(messages)
}

pub async fn send_spyjam_message(
    channel_id: &str,
    body: &str,
    reply_to_id: Option<&str>,
    reply_preview: Option<&str>,
    shared_album_title: Option<&str>,
    shared_album_count: u32,
    image_url: Option<&str>,
    file_name: Option<&str>,
    file_url: Option<&str>,
) -> Result<SpyJamMessageDto, String> {
    let is_dm = channel_id.starts_with("dm::");
    let (room_id, clean_channel) = split_channel_id(channel_id);
    let Some((mut token, user_id, display_name)) = load_access_token() else {
        return Err(tr("Cần đăng nhập tài khoản để gửi tin nhắn Spy Jam.", "Sign in to send Spy Jam messages.").to_string());
    };
    let receiver_id = if is_dm {
        dm_peer(&room_id, &user_id).unwrap_or("")
    } else {
        clean_channel
    };

    let clean_img = image_url
        .map(str::trim)
        .filter(|s| s.starts_with("http://") || s.starts_with("https://"));
    let clean_file_url = file_url
        .map(str::trim)
        .filter(|s| s.starts_with("http://") || s.starts_with("https://"));
    let clean_file_name = file_name.map(str::trim).filter(|s| !s.is_empty());
    let has_album = shared_album_title
        .map(|s| !s.trim().is_empty())
        .unwrap_or(false);
    if body.trim().is_empty() && clean_img.is_none() && clean_file_url.is_none() && !has_album {
        return Err(tr("Nội dung tin nhắn trống.", "The message is empty.").to_string());
    }

    let envelope = encode_message_envelope_v2(
        body,
        reply_to_id,
        reply_preview,
        &[],
        shared_album_title,
        shared_album_count,
    );
    let mut local_msg = decode_message_envelope_v2(&envelope);
    let now_ms = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0);
    local_msg.id = format!("msg_{now_ms}");
    local_msg.channel_id = clean_channel.to_string();
    local_msg.sender_name = display_name.clone();
    local_msg.image_url = clean_img.map(str::to_string);
    if let Some(furl) = clean_file_url {
        if !local_msg.body.contains(furl) {
            let label = match clean_file_name {
                Some(fname) => format!("📎 {fname} — {furl}"),
                None => format!("📎 {furl}"),
            };
            if local_msg.body.trim().is_empty() {
                local_msg.body = label;
            } else {
                local_msg.body = format!("{}\n{label}", local_msg.body);
            }
        }
    }
    local_msg.created_at = String::new();
    local_msg.sender_id = Some(user_id.clone());

    let payload = build_send_message_payload(
        &local_msg.id,
        &room_id,
        receiver_id,
        &display_name,
        &envelope,
        clean_img,
        clean_file_name,
        clean_file_url,
    );

    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(10))
        .build()
        .map_err(|e| e.to_string())?;
    for attempt in 0..2 {
        let now_secs = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_secs())
            .ok();
        let mut req = client
            .post(format!("{}/api/community", api_origin()))
            .header("Content-Type", "application/json")
            .bearer_auth(&token)
            .json(&payload);
        if let Some((ts, sig)) =
            sign_client_attestation_with_secret("POST", "/api/community", None, now_secs)
        {
            req = req
                .header("x-spytify-client-ts", ts)
                .header("x-spytify-client-sig", sig);
        }

        let resp = req
            .send()
            .await
            .map_err(|e| tr_format!("Lỗi gửi tin nhắn SpyJam: {e}", "Couldn't send the message: {e}"))?;

        let status = resp.status();
        if status.is_success() {
            invalidate_room_messages_cache(&room_id);
            if let Ok(db) = crate::library_db::LibraryDb::open_default() {
                let _ = db.spyjam_upsert_message(channel_id, &local_msg);
            }
            return Ok(local_msg);
        }
        if status.as_u16() == 401 && attempt == 0 {
            if let Some(fresh) = crate::cloud_auth::refresh_access_token_if_possible().await {
                token = fresh;
                continue;
            }
        }
        let txt = resp.text().await.unwrap_or_default();
        return Err(tr_format!("SpyJam server trả về HTTP {status}: {}", "Spy Jam returned HTTP {status}: {}", txt.trim()));
    }
    Err(tr("Không thể gửi tin nhắn SpyJam.", "Couldn't send the message.").to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn editing_keeps_the_rest_of_the_message() {
        let raw = format!(
            r#"{MESSAGE_ENVELOPE_V2_PREFIX}{{"content":"cũ","reply_to":{{"id":"m1","content_preview":"hi"}},"reactions":{{"👍":["usr_a"]}},"pinned":true,"pinned_by":"usr_a","pinned_at":"T1"}}"#
        );
        let edited = replace_message_text(&raw, "mới", "T2");
        assert!(edited.contains("usr_a"));
        let msg = decode_message_envelope_v2(&edited);
        assert_eq!(msg.body, "mới");
        assert_eq!(msg.reply_to_id.as_deref(), Some("m1"));
        assert_eq!(msg.pinned_at.as_deref(), Some("T1"));
        assert_eq!(msg.edited_at.as_deref(), Some("T2"));

        let plain = decode_message_envelope_v2(&replace_message_text("cũ", "mới", "T2"));
        assert_eq!(plain.body, "mới");
        assert_eq!(plain.pinned_at, None);
    }

    #[test]
    fn a_fetch_started_before_a_send_is_not_cached() {
        let room = "room_stale_fetch_test";
        let version = ROOM_CACHE_VERSION.load(Ordering::SeqCst);
        invalidate_room_messages_cache(room);
        cache_room_messages(room, version, &[], &[]);
        assert!(!room_messages_cache().lock().unwrap().contains_key(room));
    }

    #[test]
    fn roundtrips_v2_envelope_with_reply_reactions_and_album() {
        let reactions: Vec<String> = (0..15).map(|i| format!("e{i}")).collect();
        let encoded = encode_message_envelope_v2(
            "Nghe thử mix mới nhé",
            Some("msg_1"),
            Some("Gửi mình list tối nay"),
            &reactions,
            Some("Midnight Drive"),
            80,
        );
        assert!(encoded.starts_with(MESSAGE_ENVELOPE_V2_PREFIX));

        let decoded = decode_message_envelope_v2(&encoded);
        assert_eq!(decoded.body, "Nghe thử mix mới nhé");
        assert_eq!(decoded.reply_to_id.as_deref(), Some("msg_1"));
        assert_eq!(decoded.reply_preview.as_deref(), Some("Gửi mình list tối nay"));
        assert_eq!(decoded.reactions.len(), MAX_REACTION_EMOJIS);
        assert_eq!(decoded.shared_album_title.as_deref(), Some("Midnight Drive"));
        assert_eq!(decoded.shared_album_count, MAX_SHARED_ALBUM_TRACKS as u32);
    }

    #[test]
    fn dm_peer_is_the_other_person() {
        assert_eq!(dm_peer("dm_usr_a_usr_b", "usr_a"), Some("usr_b"));
        assert_eq!(dm_peer("dm_usr_a_usr_b", "usr_b"), Some("usr_a"));
        assert_eq!(dm_peer("dm_usr_a_usr_b", "usr_c"), None);
        assert_eq!(dm_peer("usr_a_usr_b", "usr_a"), None);
    }

    #[test]
    fn row_time_skips_blank_created_at() {
        let row = json!({ "created_at": "", "sent_at": "2026-12-25T18:00:00Z" });
        assert_eq!(row_time(&row).as_deref(), Some("2026-12-25T18:00:00Z"));
        assert_eq!(row_time(&json!({ "created_at": "" })), None);
    }

    #[test]
    fn falls_back_cleanly_on_plain_text() {
        let plain = decode_message_envelope_v2("Hello SpyJam");
        assert_eq!(plain.body, "Hello SpyJam");
        assert!(plain.reply_to_id.is_none());
        assert!(plain.reactions.is_empty());
    }

    #[test]
    fn parses_supabase_server_with_r2_icon_and_channels() {
        let row = json!({
            "id": "srv_spytify_official",
            "owner_id": "usr_admin",
            "deleted": false,
            "server_data": {
                "id": "srv_spytify_official",
                "name": "Cộng đồng Spytify",
                "description": "Kênh cộng đồng chính thức",
                "icon": "https://cdn.spytify.stream/servers/icon.png",
                "accent_color": "#FF2A55",
                "is_official": true,
                "owner_id": "usr_admin",
                "member_ids": ["usr_me_real"]
            }
        });
        let parsed = parse_server_row(&row, &["usr_me_real".to_string()])
            .expect("should parse official server");
        assert_eq!(parsed.id, "srv_spytify_official");
        assert_eq!(parsed.name, "Cộng đồng Spytify");
        assert_eq!(
            parsed.icon_url.as_deref(),
            Some("https://cdn.spytify.stream/servers/icon.png")
        );
        assert_eq!(parsed.accent_color.as_deref(), Some("#FF2A55"));
        assert_eq!(parsed.description.as_deref(), Some("Kênh cộng đồng chính thức"));
    }

    #[test]
    fn matches_private_server_across_oauth_and_profile_ids() {
        let row = json!({
            "id": "srv_private",
            "owner_id": "usr_owner_1",
            "deleted": false,
            "server_data": {
                "id": "srv_private",
                "name": "Phòng Nhạc Riêng",
                "is_official": false,
                "owner_id": "usr_owner_1",
                "member_ids": ["usr_legacy_profile"]
            }
        });
        assert!(parse_server_row(&row, &["oauth-uuid-123".to_string()]).is_none());
        let matched = parse_server_row(
            &row,
            &["oauth-uuid-123".to_string(), "usr_legacy_profile".to_string()],
        )
        .expect("should match via resolved profile id");
        assert_eq!(matched.id, "srv_private");
        assert_eq!(matched.name, "Phòng Nhạc Riêng");
    }

    #[test]
    fn builds_send_message_payload_with_room_id_and_attachments() {
        let payload = build_send_message_payload(
            "msg_42",
            "spytify_srv_chat_srv_spytify_official",
            "ch_official_general",
            "AnhDangTuTien",
            "Hello SpyJam",
            Some("https://cdn.spytify.stream/chat/pic.png"),
            Some("demo.mp3"),
            Some("https://cdn.spytify.stream/chat/demo.mp3"),
        );
        assert_eq!(payload["action"], "send_message");
        let msg = &payload["message"];
        assert_eq!(msg["id"], "msg_42");
        assert_eq!(msg["room_id"], "spytify_srv_chat_srv_spytify_official");
        assert_eq!(msg["receiver_id"], "ch_official_general");
        assert_eq!(msg["image_url"], "https://cdn.spytify.stream/chat/pic.png");
        assert_eq!(msg["file_attachment"]["name"], "demo.mp3");
        assert_eq!(
            msg["file_attachment"]["url"],
            "https://cdn.spytify.stream/chat/demo.mp3"
        );
    }
}
