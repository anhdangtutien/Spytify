use crate::cloud_auth::load_access_token;
use crate::env_config::{supabase_anon_key, supabase_url};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::time::Duration;

pub const MESSAGE_ENVELOPE_V2_PREFIX: &str = "\u{001f}spytify-msg-v2:";
pub const MAX_REACTION_EMOJIS: usize = 12;
pub const MAX_SHARED_ALBUM_TRACKS: usize = 50;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SpyJamServerDto {
    pub id: String,
    pub name: String,
    pub icon_text: String,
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

pub async fn fetch_spyjam_servers() -> Result<Vec<SpyJamServerDto>, String> {
    let Some((token, _, _)) = load_access_token() else {
        return Ok(default_servers());
    };
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;
    let url = format!("{}/rest/v1/community_servers?select=id,name&limit=20", supabase_url());
    let Ok(resp) = client
        .get(&url)
        .header("apikey", supabase_anon_key())
        .header("Authorization", format!("Bearer {token}"))
        .send()
        .await
    else {
        return Ok(default_servers());
    };
    if !resp.status().is_success() {
        return Ok(default_servers());
    }
    let rows: Vec<Value> = resp.json().await.unwrap_or_default();
    let parsed: Vec<SpyJamServerDto> = rows
        .into_iter()
        .filter_map(|r| {
            let id = r.get("id")?.as_str()?.to_string();
            let name = r.get("name")?.as_str()?.to_string();
            let icon_text = name.chars().take(2).collect::<String>().to_uppercase();
            Some(SpyJamServerDto { id, name, icon_text })
        })
        .collect();
    if parsed.is_empty() {
        Ok(default_servers())
    } else {
        Ok(parsed)
    }
}

pub async fn fetch_spyjam_channels(server_id: &str) -> Result<Vec<SpyJamChannelDto>, String> {
    let Some((token, _, _)) = load_access_token() else {
        return Ok(default_channels(server_id));
    };
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;
    let url = format!(
        "{}/rest/v1/community_channels?server_id=eq.{server_id}&select=id,server_id,name,type&limit=30",
        supabase_url()
    );
    let Ok(resp) = client
        .get(&url)
        .header("apikey", supabase_anon_key())
        .header("Authorization", format!("Bearer {token}"))
        .send()
        .await
    else {
        return Ok(default_channels(server_id));
    };
    if !resp.status().is_success() {
        return Ok(default_channels(server_id));
    }
    let rows: Vec<Value> = resp.json().await.unwrap_or_default();
    let parsed: Vec<SpyJamChannelDto> = rows
        .into_iter()
        .filter_map(|r| {
            Some(SpyJamChannelDto {
                id: r.get("id")?.as_str()?.to_string(),
                server_id: r
                    .get("server_id")
                    .and_then(|v| v.as_str())
                    .unwrap_or(server_id)
                    .to_string(),
                name: r.get("name")?.as_str()?.to_string(),
                kind: r
                    .get("type")
                    .and_then(|v| v.as_str())
                    .unwrap_or("text")
                    .to_string(),
            })
        })
        .collect();
    if parsed.is_empty() {
        Ok(default_channels(server_id))
    } else {
        Ok(parsed)
    }
}

pub async fn fetch_spyjam_messages(channel_id: &str) -> Result<Vec<SpyJamMessageDto>, String> {
    let Some((token, _, _)) = load_access_token() else {
        return Ok(default_messages(channel_id));
    };
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;
    let url = format!(
        "{}/rest/v1/community_messages?channel_id=eq.{channel_id}&order=created_at.asc&limit=50",
        supabase_url()
    );
    let resp = client
        .get(&url)
        .header("apikey", supabase_anon_key())
        .header("Authorization", format!("Bearer {token}"))
        .send()
        .await
        .map_err(|e| e.to_string())?;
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
                .get("sender_name")
                .or_else(|| r.get("author_name"))
                .and_then(|v| v.as_str())
                .unwrap_or("Agent")
                .to_string();
            decoded.created_at = r
                .get("created_at")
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
    local_msg.id = format!(
        "msg_{}",
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_millis())
            .unwrap_or(0)
    );
    local_msg.channel_id = channel_id.to_string();
    local_msg.sender_name = "Bạn".to_string();
    local_msg.created_at = "Vừa xong".to_string();

    let Some((token, user_id, display_name)) = load_access_token() else {
        return Ok(local_msg);
    };
    local_msg.sender_name = display_name.clone();

    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;
    let resp = client
        .post(format!("{}/rest/v1/community_messages", supabase_url()))
        .header("apikey", supabase_anon_key())
        .header("Authorization", format!("Bearer {token}"))
        .json(&json!({
            "channel_id": channel_id,
            "user_id": user_id,
            "sender_name": display_name,
            "content": envelope,
        }))
        .send()
        .await
        .map_err(|e| format!("Lỗi gửi tin nhắn SpyJam: {e}"))?;

    if !resp.status().is_success() {
        return Err(format!("SpyJam server trả về HTTP {}", resp.status()));
    }
    Ok(local_msg)
}

fn default_servers() -> Vec<SpyJamServerDto> {
    vec![
        SpyJamServerDto {
            id: "srv_lofi".to_string(),
            name: "Lofi Chill Hub".to_string(),
            icon_text: "☕".to_string(),
        },
        SpyJamServerDto {
            id: "srv_community".to_string(),
            name: "Cộng đồng Spytify".to_string(),
            icon_text: "🎧".to_string(),
        },
    ]
}

fn default_channels(server_id: &str) -> Vec<SpyJamChannelDto> {
    if server_id == "srv_community" {
        vec![
            SpyJamChannelDto {
                id: format!("{server_id}_chao_mung"),
                server_id: server_id.to_string(),
                name: "chào-mừng".to_string(),
                kind: "text".to_string(),
            },
            SpyJamChannelDto {
                id: format!("{server_id}_tro_chuyen_chung"),
                server_id: server_id.to_string(),
                name: "trò-chuyện-chung".to_string(),
                kind: "text".to_string(),
            },
            SpyJamChannelDto {
                id: format!("{server_id}_chia_se_nhac"),
                server_id: server_id.to_string(),
                name: "chia-sẻ-nhạc".to_string(),
                kind: "text".to_string(),
            },
            SpyJamChannelDto {
                id: format!("{server_id}_phong_nghe"),
                server_id: server_id.to_string(),
                name: "Phòng Nghe Nhạc & Giao Lưu".to_string(),
                kind: "voice".to_string(),
            },
        ]
    } else {
        vec![
            SpyJamChannelDto {
                id: format!("{server_id}_chill_chat"),
                server_id: server_id.to_string(),
                name: "chill-chat".to_string(),
                kind: "text".to_string(),
            },
            SpyJamChannelDto {
                id: format!("{server_id}_nhac_hay"),
                server_id: server_id.to_string(),
                name: "nhạc-hay".to_string(),
                kind: "text".to_string(),
            },
            SpyJamChannelDto {
                id: format!("{server_id}_study"),
                server_id: server_id.to_string(),
                name: "Phòng Học Tập & Chill".to_string(),
                kind: "voice".to_string(),
            },
            SpyJamChannelDto {
                id: format!("{server_id}_lounge"),
                server_id: server_id.to_string(),
                name: "Lounge".to_string(),
                kind: "voice".to_string(),
            },
        ]
    }
}

fn default_message(
    id: &str,
    channel_id: &str,
    sender: &str,
    body: &str,
    reply_preview: Option<&str>,
    reactions: &[&str],
    shared_album_title: Option<&str>,
    shared_album_count: u32,
    created_at: &str,
) -> SpyJamMessageDto {
    SpyJamMessageDto {
        id: id.to_string(),
        channel_id: channel_id.to_string(),
        sender_name: sender.to_string(),
        body: body.to_string(),
        reply_to_id: None,
        reply_preview: reply_preview.map(|s| s.to_string()),
        reactions: reactions.iter().map(|s| s.to_string()).collect(),
        shared_album_title: shared_album_title.map(|s| s.to_string()),
        shared_album_count,
        created_at: created_at.to_string(),
    }
}

fn default_messages(channel_id: &str) -> Vec<SpyJamMessageDto> {
    if channel_id.ends_with("_chao_mung") {
        vec![default_message(
            "comm_welcome",
            channel_id,
            "Spytify Administration",
            "Chào mừng bạn đến với Cộng đồng Spytify!\n\nCảm ơn bạn thật nhiều vì đã tải xuống, tin tưởng và sử dụng Spytify để nghe nhạc mỗi ngày ❤️\nMỗi lượt cài đặt, góp ý sửa lỗi hay chia sẻ một bài hát từ bạn đều là động lực rất lớn giúp mình tiếp tục cải thiện ứng dụng tốt hơn từng bản cập nhật.\n\nTại đây bạn có thể:\n• Ghé #trò-chuyện-chung để giao lưu, báo lỗi hoặc đề xuất tính năng mới\n• Ghé #chia-sẻ-nhạc để giới thiệu bài hát/album tâm đắc hoặc mở nhạc cùng nhau qua /p\n• Vào Phòng Nghe Nhạc & Giao Lưu nếu muốn nghe nhạc chung theo thời gian thực\n\n💡 Lưu ý nhỏ: Đây hoàn toàn là một máy chủ Spy Jam bình thường dành cho cộng đồng — nếu bạn thích không gian riêng tư hơn, bạn có thể bấm \"Rời máy chủ\" bất kỳ lúc nào và app sẽ không tự động thêm lại đâu nhé.\n\n— Thank you so much for using Spytify! Enjoy your music — you can freely leave this server anytime if you prefer. —",
            None,
            &["❤️ 2"],
            None,
            0,
            "12:46 PM",
        )]
    } else if channel_id.ends_with("_tro_chuyen_chung") {
        vec![default_message(
            "comm_chat_1",
            channel_id,
            "Mai Linh",
            "Chào mọi người! Hôm nay mọi người đang nghe album gì vậy?",
            None,
            &[],
            None,
            0,
            "12:50 PM",
        )]
    } else if channel_id.ends_with("_chia_se_nhac") {
        vec![default_message(
            "comm_share_1",
            channel_id,
            "Spytify Administration",
            "Chia sẻ album tâm đắc của bạn cho cộng đồng nhé 🎧",
            None,
            &[],
            Some("Mộng Mơ"),
            4,
            "12:55 PM",
        )]
    } else if channel_id.ends_with("_chill_chat") {
        vec![
            default_message(
                "m1",
                channel_id,
                "Minh Anh",
                "Chào cả nhà, hôm nay mọi người đang nghe gì vậy?",
                None,
                &["❤️ 2"],
                None,
                0,
                "10:00 AM",
            ),
            default_message(
                "m2",
                channel_id,
                "Mai Linh",
                "Mình đang cày lại album mới, chill lắm luôn ☕",
                None,
                &[],
                None,
                0,
                "10:03 AM",
            ),
            default_message(
                "m3",
                channel_id,
                "Tuấn",
                "Cho mình xin vài playlist lofi để code buổi tối với!",
                Some("Mai Linh: Mình đang cày lại album mới, chill lắm luôn ☕"),
                &["🔥 2"],
                None,
                0,
                "10:06 AM",
            ),
            default_message(
                "m4",
                channel_id,
                "Linh",
                "Mình vừa tạo phòng Học Tập & Chill, vào nghe chung không?",
                None,
                &["🔥 2"],
                None,
                0,
                "10:12 AM",
            ),
            default_message(
                "m5",
                channel_id,
                "Minh Anh",
                "Nghe hay quá! Mình vào phòng ngay đây 🎧",
                None,
                &[],
                None,
                0,
                "10:37 AM",
            ),
            default_message(
                "m6",
                channel_id,
                "Tuấn",
                "Đã vào phòng thoại ✅",
                None,
                &[],
                None,
                0,
                "10:53 AM",
            ),
        ]
    } else if channel_id.ends_with("_nhac_hay") {
        vec![default_message(
            "lofi_share_1",
            channel_id,
            "Minh Anh",
            "Nghe thử album Mộng Mơ nhé, rất hợp để chill buổi tối 🌙",
            None,
            &["❤️ 2"],
            Some("Mộng Mơ"),
            4,
            "10:15 AM",
        )]
    } else {
        Vec::new()
    }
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
    fn defaults_match_reference_servers_channels_and_messages() {
        let servers = default_servers();
        assert_eq!(servers.len(), 2);
        assert_eq!(servers[0].name, "Lofi Chill Hub");
        assert_eq!(servers[0].icon_text, "☕");
        assert_eq!(servers[1].name, "Cộng đồng Spytify");
        assert_eq!(servers[1].icon_text, "🎧");

        let community = default_channels("srv_community");
        assert_eq!(community.len(), 4);
        assert_eq!(community[0].name, "chào-mừng");
        assert_eq!(community[0].kind, "text");
        let welcome = default_messages(&community[0].id);
        assert_eq!(welcome.len(), 1);
        assert_eq!(welcome[0].sender_name, "Spytify Administration");
        assert!(welcome[0].body.contains("Chào mừng bạn đến với Cộng đồng Spytify!"),
            "unexpected welcome body: {}", welcome[0].body);

        let lofi = default_channels("srv_lofi");
        assert_eq!(lofi[0].name, "chill-chat");
        assert_eq!(default_messages(&lofi[0].id).len(), 6);
    }
}
