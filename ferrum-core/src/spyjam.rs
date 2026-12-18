use crate::cloud_auth::load_access_token;
use crate::env_config::{api_origin, supabase_anon_key, supabase_url};
use crate::security::sign_client_attestation_with_secret;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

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
    pub created_at: String,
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
    out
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

fn parse_server_row(row: &Value, current_user_id: Option<&str>) -> Option<SpyJamServerDto> {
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

    if let Some(uid) = current_user_id.filter(|s| !s.trim().is_empty()) {
        let is_kicked = value_contains_str(data.get("kicked_ids"), uid);
        if is_kicked && owner_id != uid {
            return None;
        }
        let is_owner = owner_id == uid;
        let is_member = value_contains_str(data.get("member_ids"), uid)
            || value_contains_str(data.get("members"), uid);
        let is_mod = value_contains_str(data.get("moderator_ids"), uid);
        if !is_official && !is_owner && !is_member && !is_mod {
            return None;
        }
    } else if !is_official {
        return None;
    }

    let name = data
        .get("name")
        .and_then(|v| v.as_str())
        .unwrap_or("SpyJam Server")
        .trim()
        .to_string();
    if name.is_empty() {
        return None;
    }

    let raw_icon_url = data
        .get("icon_url")
        .or_else(|| data.get("iconUrl"))
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| s.starts_with("http://") || s.starts_with("https://"))
        .map(str::to_string);
    let raw_icon = data
        .get("icon")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .unwrap_or("");
    let icon_url = raw_icon_url.or_else(|| {
        if raw_icon.starts_with("http://") || raw_icon.starts_with("https://") {
            Some(raw_icon.to_string())
        } else {
            None
        }
    });
    let fallback_initials = name.chars().take(2).collect::<String>().to_uppercase();
    let icon_text = if !raw_icon.is_empty()
        && !raw_icon.starts_with("http://")
        && !raw_icon.starts_with("https://")
    {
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
    let session = load_access_token();
    let current_uid = session.as_ref().map(|(_, uid, _)| uid.as_str());

    if let Some((token, _, _)) = session.as_ref() {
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
                    if let Some(rows) = val.get("communityRows").and_then(|v| v.as_array()) {
                        let parsed: Vec<SpyJamServerDto> = rows
                            .iter()
                            .filter_map(|r| parse_server_row(r, current_uid))
                            .collect();
                        return Ok(parsed);
                    }
                }
            }
        }
    }

    let url = format!(
        "{}/rest/v1/spytify_community_servers?select=id,owner_id,server_data,deleted,updated_at&deleted=eq.false&order=updated_at.asc&limit=50",
        supabase_url()
    );
    let anon = supabase_anon_key();
    let Ok(resp) = client
        .get(&url)
        .header("apikey", &anon)
        .header("Authorization", format!("Bearer {anon}"))
        .send()
        .await
    else {
        return Ok(Vec::new());
    };
    if !resp.status().is_success() {
        return Ok(Vec::new());
    }
    let rows: Vec<Value> = resp.json().await.unwrap_or_default();
    let parsed: Vec<SpyJamServerDto> = rows
        .iter()
        .filter_map(|r| parse_server_row(r, current_uid))
        .collect();
    Ok(parsed)
}

pub async fn fetch_spyjam_channels(server_id: &str) -> Result<Vec<SpyJamChannelDto>, String> {
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(9))
        .build()
        .map_err(|e| e.to_string())?;
    let anon = supabase_anon_key();
    let url = format!(
        "{}/rest/v1/spytify_community_servers?id=eq.{server_id}&select=server_data&limit=1",
        supabase_url()
    );
    let Ok(resp) = client
        .get(&url)
        .header("apikey", &anon)
        .header("Authorization", format!("Bearer {anon}"))
        .send()
        .await
    else {
        return Ok(Vec::new());
    };
    if !resp.status().is_success() {
        return Ok(Vec::new());
    }
    let rows: Vec<Value> = resp.json().await.unwrap_or_default();
    let Some(first) = rows.first() else {
        return Ok(Vec::new());
    };
    let Some(data) = parse_server_data_value(first) else {
        return Ok(Vec::new());
    };
    let channels = data
        .get("channels")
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
        .unwrap_or_default();
    Ok(channels)
}

pub async fn fetch_spyjam_messages(channel_id: &str) -> Result<Vec<SpyJamMessageDto>, String> {
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(9))
        .build()
        .map_err(|e| e.to_string())?;
    let anon = supabase_anon_key();
    let url = format!(
        "{}/rest/v1/spytify_community_messages?channel_id=eq.{channel_id}&select=id,server_id,channel_id,sender_id,sender_username,sender_display_name,content,image_url,created_at,sent_at&order=sent_at.asc&limit=50",
        supabase_url()
    );
    let Ok(resp) = client
        .get(&url)
        .header("apikey", &anon)
        .header("Authorization", format!("Bearer {anon}"))
        .send()
        .await
    else {
        return Ok(Vec::new());
    };
    if !resp.status().is_success() {
        return Ok(Vec::new());
    }
    let rows: Vec<Value> = resp.json().await.unwrap_or_default();
    Ok(rows
        .into_iter()
        .map(|r| {
            let raw_content = r.get("content").and_then(|v| v.as_str()).unwrap_or("");
            let mut decoded = decode_message_envelope_v2(raw_content);
            decoded.id = r.get("id").and_then(|v| v.as_str()).unwrap_or("").to_string();
            decoded.channel_id = channel_id.to_string();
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
            decoded.created_at = r
                .get("sent_at")
                .or_else(|| r.get("created_at"))
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            decoded
        })
        .collect())
}

pub async fn send_spyjam_message(
    channel_id: &str,
    body: &str,
    reply_to_id: Option<&str>,
    reply_preview: Option<&str>,
    shared_album_title: Option<&str>,
    shared_album_count: u32,
) -> Result<SpyJamMessageDto, String> {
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
    local_msg.channel_id = channel_id.to_string();
    local_msg.sender_name = "Bạn".to_string();
    local_msg.created_at = "Vừa xong".to_string();

    let Some((_, user_id, display_name)) = load_access_token() else {
        return Ok(local_msg);
    };
    local_msg.sender_name = display_name.clone();

    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(9))
        .build()
        .map_err(|e| e.to_string())?;
    let anon = supabase_anon_key();
    let sent_at = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs().to_string())
        .unwrap_or_else(|_| "0".to_string());
    let resp = client
        .post(format!("{}/rest/v1/spytify_community_messages", supabase_url()))
        .header("apikey", &anon)
        .header("Authorization", format!("Bearer {anon}"))
        .header("Prefer", "return=minimal")
        .json(&json!({
            "id": local_msg.id,
            "server_id": "",
            "channel_id": channel_id,
            "sender_id": user_id,
            "sender_username": display_name,
            "sender_display_name": display_name,
            "content": envelope,
            "sent_at": sent_at,
        }))
        .send()
        .await
        .map_err(|e| format!("Lỗi gửi tin nhắn SpyJam: {e}"))?;

    if !resp.status().is_success() {
        return Err(format!("SpyJam server trả về HTTP {}", resp.status()));
    }
    Ok(local_msg)
}

#[cfg(test)]
mod tests {
    use super::*;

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
        let parsed = parse_server_row(&row, Some("usr_me_real")).expect("should parse official server");
        assert_eq!(parsed.id, "srv_spytify_official");
        assert_eq!(parsed.name, "Cộng đồng Spytify");
        assert_eq!(
            parsed.icon_url.as_deref(),
            Some("https://cdn.spytify.stream/servers/icon.png")
        );
        assert_eq!(parsed.accent_color.as_deref(), Some("#FF2A55"));
        assert_eq!(parsed.description.as_deref(), Some("Kênh cộng đồng chính thức"));
    }
}
