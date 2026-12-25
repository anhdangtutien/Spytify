use crate::env_config::FerrumCloudConfig;
use futures_util::{SinkExt, StreamExt};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tokio::sync::mpsc;
use tokio_tungstenite::tungstenite::Message as WsMessage;
use uuid::Uuid;

pub fn now_millis() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct SpyJamChannel {
    pub id: String,
    pub name: String,
    #[serde(default = "default_channel_kind", alias = "type")]
    pub kind: String,
}

fn default_channel_kind() -> String {
    "text".to_string()
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SpyJamServer {
    pub id: String,
    pub name: String,
    pub owner_id: String,
    #[serde(default)]
    pub channels: Vec<SpyJamChannel>,
    #[serde(default)]
    pub member_ids: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SpyJamMessage {
    pub id: String,
    pub server_id: String,
    pub channel_id: String,
    pub sender_id: String,
    #[serde(default)]
    pub sender_username: String,
    #[serde(default)]
    pub sender_display_name: String,
    pub content: String,
    #[serde(default)]
    pub image_url: Option<String>,
    #[serde(default)]
    pub created_at: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ListeningInfo {
    pub label: String,
    pub track: Option<Value>,
    pub progress_secs: f64,
    pub updated_ms: u64,
}

pub const OFFICIAL_COMMUNITY_SERVER_ID: &str = "srv_spytify_official";
pub const OFFICIAL_COMMUNITY_OWNER_ID: &str = "spytify_official_team";
pub const OFFICIAL_COMMUNITY_WELCOME_CHANNEL_ID: &str = "ch_official_welcome";
pub const OFFICIAL_COMMUNITY_GENERAL_CHANNEL_ID: &str = "ch_official_general";
pub const OFFICIAL_COMMUNITY_MUSIC_CHANNEL_ID: &str = "ch_official_music";
pub const OFFICIAL_COMMUNITY_VOICE_CHANNEL_ID: &str = "ch_official_voice";
pub const OFFICIAL_COMMUNITY_WELCOME_MESSAGE_ID: &str = "msg_spytify_official_welcome_v1";

pub fn create_official_community_server(user_id: &str, username: &str) -> SpyJamServer {
    let clean_uid = user_id.trim();
    let is_creator = username.trim().eq_ignore_ascii_case("anhdangtutien");
    let owner_id = if is_creator && !clean_uid.is_empty() && clean_uid != "guest" {
        clean_uid.to_string()
    } else {
        OFFICIAL_COMMUNITY_OWNER_ID.to_string()
    };
    let mut member_ids = Vec::new();
    if !clean_uid.is_empty() && clean_uid != "guest" {
        member_ids.push(clean_uid.to_string());
    }
    member_ids.push("usr_music_bot".to_string());

    SpyJamServer {
        id: OFFICIAL_COMMUNITY_SERVER_ID.to_string(),
        name: "Cộng đồng Spytify".to_string(),
        owner_id,
        channels: vec![
            SpyJamChannel {
                id: OFFICIAL_COMMUNITY_WELCOME_CHANNEL_ID.to_string(),
                name: "chào-mừng".to_string(),
                kind: "text".to_string(),
            },
            SpyJamChannel {
                id: OFFICIAL_COMMUNITY_GENERAL_CHANNEL_ID.to_string(),
                name: "trò-chuyện-chung".to_string(),
                kind: "text".to_string(),
            },
            SpyJamChannel {
                id: OFFICIAL_COMMUNITY_MUSIC_CHANNEL_ID.to_string(),
                name: "chia-sẻ-nhạc".to_string(),
                kind: "text".to_string(),
            },
            SpyJamChannel {
                id: OFFICIAL_COMMUNITY_VOICE_CHANNEL_ID.to_string(),
                name: "Phòng Nghe Nhạc & Giao Lưu".to_string(),
                kind: "voice".to_string(),
            },
        ],
        member_ids,
    }
}

pub fn build_official_welcome_message() -> SpyJamMessage {
    let content = [
        "🎧 Chào mừng bạn đến với Cộng đồng Spytify!",
        "",
        "Cảm ơn bạn thật nhiều vì đã tải xuống và sử dụng Spytify để nghe nhạc mỗi ngày ❤️",
        "📌 Tại đây bạn có thể:",
        "• Ghé #trò-chuyện-chung để giao lưu, báo lỗi hoặc đề xuất tính năng mới",
        "• Ghé #chia-sẻ-nhạc để gửi bài hát/album hoặc gọi Bot nhạc bằng /play",
        "• Vào Phòng Nghe Nhạc & Giao Lưu để nghe nhạc chung theo thời gian thực",
    ]
    .join("\n");

    SpyJamMessage {
        id: OFFICIAL_COMMUNITY_WELCOME_MESSAGE_ID.to_string(),
        server_id: OFFICIAL_COMMUNITY_SERVER_ID.to_string(),
        channel_id: OFFICIAL_COMMUNITY_WELCOME_CHANNEL_ID.to_string(),
        sender_id: OFFICIAL_COMMUNITY_OWNER_ID.to_string(),
        sender_username: "spytify_official".to_string(),
        sender_display_name: "Spytify Official Team".to_string(),
        content,
        image_url: None,
        created_at: String::new(),
    }
}

pub fn ensure_official_server_in_list(
    servers: &mut Vec<SpyJamServer>,
    user_id: &str,
    username: &str,
    opted_out: bool,
) {
    if opted_out {
        servers.retain(|s| s.id != OFFICIAL_COMMUNITY_SERVER_ID);
        return;
    }
    let clean_uid = user_id.trim();
    if let Some(pos) = servers.iter().position(|s| s.id == OFFICIAL_COMMUNITY_SERVER_ID) {
        let mut srv = servers.remove(pos);
        if !clean_uid.is_empty() && clean_uid != "guest" && !srv.member_ids.iter().any(|m| m == clean_uid) {
            srv.member_ids.push(clean_uid.to_string());
        }
        servers.insert(0, srv);
    } else {
        servers.insert(0, create_official_community_server(user_id, username));
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SlashCommandItem {
    pub name: &'static str,
    pub alias: Option<&'static str>,
    pub syntax: &'static str,
    pub description: &'static str,
    pub category: &'static str,
    pub insert_text: &'static str,
}

pub const BOT_SLASH_COMMANDS: &[SlashCommandItem] = &[
    SlashCommandItem {
        name: "/play",
        alias: Some("/p"),
        syntax: "/play <tên bài hoặc link YouTube>",
        description: "Tìm & phát nhạc ngay bằng Bot âm nhạc trong phòng",
        category: "Âm nhạc",
        insert_text: "/play ",
    },
    SlashCommandItem {
        name: "/p",
        alias: Some("/play"),
        syntax: "/p <tên bài hoặc link YouTube>",
        description: "Lệnh tắt của /play để phát nhạc nhanh",
        category: "Âm nhạc",
        insert_text: "/p ",
    },
    SlashCommandItem {
        name: "/skip",
        alias: Some("/sk"),
        syntax: "/skip",
        description: "Bỏ qua bài hiện tại, phát bài kế tiếp trong hàng đợi",
        category: "Điều khiển",
        insert_text: "/skip",
    },
    SlashCommandItem {
        name: "/sk",
        alias: Some("/skip"),
        syntax: "/sk",
        description: "Lệnh tắt: Bỏ qua bài hát hiện tại",
        category: "Điều khiển",
        insert_text: "/sk",
    },
    SlashCommandItem {
        name: "/stop",
        alias: Some("/st"),
        syntax: "/stop",
        description: "Dừng phát nhạc và dọn sạch hàng đợi",
        category: "Điều khiển",
        insert_text: "/stop",
    },
    SlashCommandItem {
        name: "/st",
        alias: Some("/stop"),
        syntax: "/st",
        description: "Lệnh tắt: Dừng phát nhạc và dọn hàng đợi",
        category: "Điều khiển",
        insert_text: "/st",
    },
    SlashCommandItem {
        name: "/queue",
        alias: Some("/q"),
        syntax: "/queue",
        description: "Xem danh sách bài hát đang chờ trong hàng đợi",
        category: "Thông tin",
        insert_text: "/queue",
    },
    SlashCommandItem {
        name: "/q",
        alias: Some("/queue"),
        syntax: "/q",
        description: "Lệnh tắt: Xem danh sách hàng đợi",
        category: "Thông tin",
        insert_text: "/q",
    },
    SlashCommandItem {
        name: "/pause",
        alias: None,
        syntax: "/pause",
        description: "Tạm dừng phát nhạc hiện tại",
        category: "Điều khiển",
        insert_text: "/pause",
    },
    SlashCommandItem {
        name: "/resume",
        alias: None,
        syntax: "/resume",
        description: "Tiếp tục phát nhạc đang tạm dừng",
        category: "Điều khiển",
        insert_text: "/resume",
    },
    SlashCommandItem {
        name: "/loop",
        alias: Some("/l"),
        syntax: "/loop",
        description: "Bật hoặc tắt chế độ lặp lại 1 bài (Repeat-One)",
        category: "Điều khiển",
        insert_text: "/loop",
    },
    SlashCommandItem {
        name: "/l",
        alias: Some("/loop"),
        syntax: "/l",
        description: "Lệnh tắt: Bật/tắt lặp lại 1 bài",
        category: "Điều khiển",
        insert_text: "/l",
    },
    SlashCommandItem {
        name: "/help",
        alias: None,
        syntax: "/help",
        description: "Xem hướng dẫn sử dụng bot và danh sách câu lệnh",
        category: "Thông tin",
        insert_text: "/help",
    },
];

pub fn filter_slash_commands(input: &str) -> Vec<&'static SlashCommandItem> {
    if !input.starts_with('/') || input.contains(' ') {
        return Vec::new();
    }
    let filter = input.trim().to_ascii_lowercase();
    if filter.is_empty() {
        return Vec::new();
    }
    BOT_SLASH_COMMANDS
        .iter()
        .filter(|c| {
            c.name.to_ascii_lowercase().starts_with(&filter)
                || c.alias
                    .map(|a| a.to_ascii_lowercase().starts_with(&filter))
                    .unwrap_or(false)
        })
        .collect()
}

pub fn extract_watch_party_video_id(raw: &str) -> Option<String> {
    let input = raw.trim();
    if input.is_empty() {
        return None;
    }
    let valid_11 = |s: &str| {
        s.len() == 11
            && s.chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
    };
    if valid_11(input) {
        return Some(input.to_string());
    }
    for key in ["?v=", "&v="] {
        if let Some(pos) = input.find(key) {
            let rest = &input[pos + key.len()..];
            let cand: String = rest
                .chars()
                .take_while(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-')
                .collect();
            if valid_11(&cand) {
                return Some(cand);
            }
        }
    }
    for prefix in [
        "youtu.be/",
        "/shorts/",
        "/live/",
        "/embed/",
        "/v/",
    ] {
        if let Some(pos) = input.find(prefix) {
            let rest = &input[pos + prefix.len()..];
            let cand: String = rest
                .chars()
                .take_while(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-')
                .collect();
            if valid_11(&cand) {
                return Some(cand);
            }
        }
    }
    None
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct CallInvite {
    #[serde(default)]
    pub call_id: String,
    #[serde(default)]
    pub is_dm_call: bool,
    #[serde(default)]
    pub room_id: String,
    #[serde(default)]
    pub from_user_id: String,
    #[serde(default)]
    pub from_user_name: String,
    #[serde(default)]
    pub target_user_id: String,
    #[serde(default)]
    pub server_id: String,
    #[serde(default)]
    pub server_name: String,
    #[serde(default)]
    pub channel_id: String,
    #[serde(default)]
    pub channel_name: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct WatchPartyState {
    #[serde(default)]
    pub room_id: String,
    #[serde(default)]
    pub video_id: String,
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub host_name: String,
    #[serde(default)]
    pub is_playing: bool,
    #[serde(default)]
    pub position_secs: f64,
    #[serde(default)]
    pub updated_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct CloudFollowEdge {
    pub follower_id: String,
    pub target_id: String,
    pub follower_username: String,
    pub follower_display_name: String,
    pub created_at: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct CloudServerInvite {
    #[serde(default)]
    pub id: String,
    #[serde(default)]
    pub server_id: String,
    #[serde(default)]
    pub server_name: String,
    #[serde(default)]
    pub inviter_id: String,
    #[serde(default)]
    pub inviter_username: String,
    #[serde(default)]
    pub inviter_display_name: String,
    #[serde(default)]
    pub target_user_id: String,
    #[serde(default)]
    pub created_at: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OnlinePeer {
    pub id: String,
    pub username: String,
    pub display_name: String,
    pub status: String,
    pub listening: Option<String>,
    pub listening_track: Option<Value>,
    pub listening_progress_secs: Option<f64>,
    pub listening_updated_ms: Option<u64>,
    pub last_seen_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VoicePeer {
    pub id: String,
    pub display_name: String,
    pub channel_id: String,
    pub muted: bool,
    pub last_seen_ms: u64,
}

#[derive(Debug, Clone)]
pub enum RtCommand {
    SetActiveServer(String),
    SendChatBroadcast(SpyJamMessage),
    SetListening(Option<ListeningInfo>),
    SetVoiceState {
        server_id: String,
        channel_id: String,
        muted: bool,
    },
    LeaveVoice {
        server_id: String,
    },
    SendDmNotify {
        room_id: String,
        receiver_id: String,
        msg: SpyJamDmMessage,
    },
    SendCallInvite(CallInvite),
    SendCallAccepted {
        from_user_id: String,
        channel_id: String,
        is_dm_call: bool,
    },
    SendCallDeclined {
        from_user_id: String,
        channel_id: String,
        is_dm_call: bool,
        declined_by_name: String,
    },
    SendCallCancel {
        target_user_id: String,
        channel_id: String,
        from_user_name: String,
    },
    SendServerInviteUpdate {
        action: String,
        invite: CloudServerInvite,
    },
    SendWatchPartySync {
        server_id: String,
        state: WatchPartyState,
    },
    UpdateIdentity {
        user_id: String,
        username: String,
        display_name: String,
    },
    SetRemoteHost {
        enabled: bool,
        device_name: String,
    },
    BroadcastRemoteState(Value),
    Shutdown,
}

#[derive(Debug, Clone, PartialEq)]
pub enum RemoteCommand {
    Play,
    Pause,
    TogglePlay,
    Next,
    Prev,
    Seek(f64),
    SetVolume(f64),
    PlayTrack(Value),
    RequestState,
}

#[derive(Debug, Clone)]
pub enum RtEvent {
    #[allow(dead_code)]
    ConnectionState(bool, String),
    PeerPresence(OnlinePeer),
    IncomingMessage(SpyJamMessage),
    IncomingDm(SpyJamDmMessage),
    MemberLeft {
        server_id: String,
        member_id: String,
    },
    VoicePeerUpdate(VoicePeer),
    VoicePeerLeft {
        user_id: String,
    },
    IncomingCallInvite(CallInvite),
    CallAccepted {
        from_user_id: String,
        channel_id: String,
        is_dm_call: bool,
    },
    CallDeclined {
        from_user_id: String,
        channel_id: String,
        is_dm_call: bool,
        declined_by_name: String,
    },
    CallCancelled {
        target_user_id: String,
        channel_id: String,
        from_user_name: String,
    },
    ServerInviteUpdate(CloudServerInvite),
    WatchPartySync(WatchPartyState),
    RemoteCmd(RemoteCommand),
}

pub fn build_phoenix_join(topic: &str, ref_id: u64) -> String {
    json!({
        "topic": topic,
        "event": "phx_join",
        "payload": {
            "config": {
                "broadcast": { "ack": false, "self": false }
            }
        },
        "ref": ref_id.to_string(),
    })
    .to_string()
}

pub fn build_phoenix_heartbeat(ref_id: u64) -> String {
    json!({
        "topic": "phoenix",
        "event": "heartbeat",
        "payload": {},
        "ref": ref_id.to_string(),
    })
    .to_string()
}

pub fn build_phoenix_broadcast(topic: &str, event: &str, payload: Value, ref_id: u64) -> String {
    json!({
        "topic": topic,
        "event": "broadcast",
        "payload": {
            "type": "broadcast",
            "event": event,
            "payload": payload,
        },
        "ref": ref_id.to_string(),
    })
    .to_string()
}

pub fn parse_phoenix_frame(raw: &str) -> Option<RtEvent> {
    let val: Value = serde_json::from_str(raw).ok()?;
    let event_kind = val.get("event")?.as_str()?;
    if event_kind != "broadcast" {
        return None;
    }
    let outer = val.get("payload")?;
    let broadcast_event = outer.get("event")?.as_str()?;
    let payload = outer.get("payload")?;
    let now = now_millis();

    match broadcast_event {
        "user_presence" => {
            let id = payload.get("id")?.as_str()?.to_string();
            let username = payload
                .get("username")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let display_name = payload
                .get("display_name")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| if username.is_empty() { "Operative" } else { &username })
                .to_string();
            let status = payload
                .get("status")
                .and_then(|v| v.as_str())
                .unwrap_or("online")
                .to_string();
            let listening = payload
                .get("listening")
                .and_then(|v| v.as_str())
                .map(|s| s.to_string())
                .filter(|s| !s.trim().is_empty());

            let listening_track = payload
                .get("listeningTrack")
                .or_else(|| payload.get("listening_track"))
                .filter(|v| !v.is_null())
                .cloned();
            let listening_progress_secs = payload
                .get("listeningProgress")
                .or_else(|| payload.get("listening_progress_secs"))
                .and_then(|v| v.as_f64());
            let listening_updated_ms = payload
                .get("listeningUpdatedAt")
                .or_else(|| payload.get("listening_updated_ms"))
                .and_then(|v| v.as_u64());

            Some(RtEvent::PeerPresence(OnlinePeer {
                id,
                username,
                display_name,
                status,
                listening,
                listening_track,
                listening_progress_secs,
                listening_updated_ms,
                last_seen_ms: now,
            }))
        }
        "new_message" => {
            let msg: SpyJamMessage = serde_json::from_value(payload.clone()).ok()?;
            Some(RtEvent::IncomingMessage(msg))
        }
        "dm_message_notify" => {
            let inner = payload.get("message").unwrap_or(payload);
            let sender_id = payload
                .get("senderId")
                .or_else(|| inner.get("sender_id"))
                .or_else(|| inner.get("user_id"))
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let receiver_id = payload
                .get("receiverId")
                .or_else(|| inner.get("receiver_id"))
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let room_id = payload
                .get("roomId")
                .or_else(|| inner.get("room_id"))
                .or_else(|| inner.get("channel_id"))
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let id = inner
                .get("id")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let content = inner
                .get("content")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let image_url = inner
                .get("image_url")
                .and_then(|v| v.as_str())
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty());
            if sender_id.is_empty() || (content.is_empty() && image_url.is_none()) {
                return None;
            }
            let sender_username = inner
                .get("sender_username")
                .or_else(|| inner.get("username"))
                .and_then(|v| v.as_str())
                .unwrap_or("operative")
                .to_string();
            let sender_display_name = inner
                .get("sender_display_name")
                .or_else(|| inner.get("display_name"))
                .and_then(|v| v.as_str())
                .unwrap_or(&sender_username)
                .to_string();
            let created_at = inner
                .get("created_at")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            Some(RtEvent::IncomingDm(SpyJamDmMessage {
                id: if id.is_empty() {
                    format!("dm_{}", &Uuid::new_v4().simple().to_string()[..10])
                } else {
                    id
                },
                room_id,
                sender_id,
                receiver_id,
                sender_username,
                sender_display_name,
                content,
                image_url,
                created_at,
            }))
        }
        "voice_call_invite" => {
            let inv: CallInvite = serde_json::from_value(payload.clone()).ok()?;
            if inv.target_user_id.is_empty() || inv.from_user_id.is_empty() {
                None
            } else {
                Some(RtEvent::IncomingCallInvite(inv))
            }
        }
        "voice_call_accepted" => {
            let from_user_id = payload
                .get("fromUserId")
                .or_else(|| payload.get("from_user_id"))
                .and_then(|v| v.as_str())?
                .to_string();
            let channel_id = payload
                .get("channelId")
                .or_else(|| payload.get("channel_id"))
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let is_dm_call = payload
                .get("isDmCall")
                .or_else(|| payload.get("is_dm_call"))
                .and_then(|v| v.as_bool())
                .unwrap_or(true);
            Some(RtEvent::CallAccepted {
                from_user_id,
                channel_id,
                is_dm_call,
            })
        }
        "voice_call_declined" => {
            let from_user_id = payload
                .get("fromUserId")
                .or_else(|| payload.get("from_user_id"))
                .and_then(|v| v.as_str())?
                .to_string();
            let channel_id = payload
                .get("channelId")
                .or_else(|| payload.get("channel_id"))
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let is_dm_call = payload
                .get("isDmCall")
                .or_else(|| payload.get("is_dm_call"))
                .and_then(|v| v.as_bool())
                .unwrap_or(true);
            let declined_by_name = payload
                .get("declinedByName")
                .or_else(|| payload.get("declined_by_name"))
                .and_then(|v| v.as_str())
                .unwrap_or("Người dùng")
                .to_string();
            Some(RtEvent::CallDeclined {
                from_user_id,
                channel_id,
                is_dm_call,
                declined_by_name,
            })
        }
        "voice_call_cancel" => {
            let target_user_id = payload
                .get("targetUserId")
                .or_else(|| payload.get("target_user_id"))
                .and_then(|v| v.as_str())?
                .to_string();
            let channel_id = payload
                .get("channelId")
                .or_else(|| payload.get("channel_id"))
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let from_user_name = payload
                .get("fromUserName")
                .or_else(|| payload.get("from_user_name"))
                .and_then(|v| v.as_str())
                .unwrap_or("Người gọi")
                .to_string();
            Some(RtEvent::CallCancelled {
                target_user_id,
                channel_id,
                from_user_name,
            })
        }
        "server_invite_update" => {
            let inv_val = payload.get("invite").unwrap_or(payload);
            let inv: CloudServerInvite = serde_json::from_value(inv_val.clone()).ok()?;
            if inv.server_id.is_empty() || inv.target_user_id.is_empty() {
                None
            } else {
                Some(RtEvent::ServerInviteUpdate(inv))
            }
        }
        "watch_party_sync" => {
            if let Ok(mut wp) = serde_json::from_value::<WatchPartyState>(payload.clone()) {
                if !wp.video_id.is_empty() {
                    return Some(RtEvent::WatchPartySync(wp));
                }
                if let Some(cv) = payload.get("currentVideo") {
                    if let Some(vid) = cv.get("videoId").and_then(|v| v.as_str()) {
                        wp.video_id = vid.to_string();
                        wp.title = cv
                            .get("title")
                            .and_then(|v| v.as_str())
                            .unwrap_or("Watch Party")
                            .to_string();
                        wp.position_secs = payload
                            .get("playbackTime")
                            .and_then(|v| v.as_f64())
                            .unwrap_or(0.0);
                        wp.updated_ms = payload
                            .get("updatedAt")
                            .and_then(|v| v.as_u64())
                            .unwrap_or(now);
                        return Some(RtEvent::WatchPartySync(wp));
                    }
                }
            }
            None
        }
        "remote_cmd" => {
            let kind = payload.get("type").and_then(|v| v.as_str()).unwrap_or("");
            match kind {
                "PLAY" => Some(RtEvent::RemoteCmd(RemoteCommand::Play)),
                "PAUSE" => Some(RtEvent::RemoteCmd(RemoteCommand::Pause)),
                "TOGGLE_PLAY" => Some(RtEvent::RemoteCmd(RemoteCommand::TogglePlay)),
                "NEXT" => Some(RtEvent::RemoteCmd(RemoteCommand::Next)),
                "PREV" => Some(RtEvent::RemoteCmd(RemoteCommand::Prev)),
                "SEEK" => payload
                    .get("time")
                    .and_then(|v| v.as_f64())
                    .map(|t| RtEvent::RemoteCmd(RemoteCommand::Seek(t))),
                "SET_VOLUME" => payload
                    .get("volume")
                    .and_then(|v| v.as_f64())
                    .map(|vol| RtEvent::RemoteCmd(RemoteCommand::SetVolume(vol))),
                "PLAY_TRACK" => payload
                    .get("track")
                    .cloned()
                    .map(|tr| RtEvent::RemoteCmd(RemoteCommand::PlayTrack(tr))),
                "REQUEST_STATE" => Some(RtEvent::RemoteCmd(RemoteCommand::RequestState)),
                _ => None,
            }
        }
        "member_left" => {
            let server_id = payload
                .get("serverId")
                .or_else(|| payload.get("server_id"))
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let member_id = payload
                .get("memberId")
                .or_else(|| payload.get("member_id"))
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            if server_id.is_empty() || member_id.is_empty() {
                None
            } else {
                Some(RtEvent::MemberLeft {
                    server_id,
                    member_id,
                })
            }
        }
        "voice_presence" => {
            let action = payload
                .get("action")
                .and_then(|v| v.as_str())
                .unwrap_or("join");
            let user_id = payload
                .get("userId")
                .or_else(|| payload.get("user_id"))
                .and_then(|v| v.as_str())?
                .to_string();
            if action == "leave" {
                return Some(RtEvent::VoicePeerLeft { user_id });
            }
            let display_name = payload
                .get("displayName")
                .or_else(|| payload.get("display_name"))
                .and_then(|v| v.as_str())
                .unwrap_or("Operative")
                .to_string();
            let channel_id = payload
                .get("channelId")
                .or_else(|| payload.get("channel_id"))
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let muted = payload
                .get("muted")
                .and_then(|v| v.as_bool())
                .unwrap_or(false);
            Some(RtEvent::VoicePeerUpdate(VoicePeer {
                id: user_id,
                display_name,
                channel_id,
                muted,
                last_seen_ms: now,
            }))
        }
        _ => None,
    }
}

pub fn prune_stale_peers(peers: &mut HashMap<String, OnlinePeer>, now_ms: u64, ttl_ms: u64) -> usize {
    let before = peers.len();
    peers.retain(|_, p| p.status != "offline" && now_ms.saturating_sub(p.last_seen_ms) <= ttl_ms);
    before.saturating_sub(peers.len())
}

pub fn prune_stale_voice_peers(
    peers: &mut HashMap<String, VoicePeer>,
    now_ms: u64,
    ttl_ms: u64,
) -> usize {
    let before = peers.len();
    peers.retain(|_, p| now_ms.saturating_sub(p.last_seen_ms) <= ttl_ms);
    before.saturating_sub(peers.len())
}

#[derive(Debug, Deserialize)]
struct CloudServerRow {
    id: String,
    owner_id: String,
    server_data: Value,
}

fn ensure_default_channels(mut srv: SpyJamServer) -> SpyJamServer {
    if srv.channels.is_empty() {
        srv.channels = vec![
            SpyJamChannel {
                id: format!("ch_text_{}", srv.id),
                name: "general".to_string(),
                kind: "text".to_string(),
            },
            SpyJamChannel {
                id: format!("ch_voice_{}", srv.id),
                name: "Voice Lounge".to_string(),
                kind: "voice".to_string(),
            },
        ];
    }
    srv
}

fn build_supabase_client() -> Result<reqwest::Client, String> {
    reqwest::Client::builder()
        .timeout(Duration::from_secs(10))
        .build()
        .map_err(|e| format!("HTTP client: {e}"))
}

pub async fn fetch_cloud_servers(cfg: FerrumCloudConfig) -> Result<Vec<SpyJamServer>, String> {
    if !cfg.is_supabase_ready() {
        return Err("Chưa cấu hình Supabase trong .env".to_string());
    }
    let client = build_supabase_client()?;
    let url = format!(
        "{}/rest/v1/spytify_community_servers?deleted=eq.false&order=updated_at.desc&limit=30",
        cfg.supabase_url
    );
    let resp = client
        .get(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .send()
        .await
        .map_err(|e| format!("Lỗi tải danh sách server: {e}"))?;

    if !resp.status().is_success() {
        let code = resp.status().as_u16();
        let body = resp.text().await.unwrap_or_default();
        return Err(format!("Supabase REST ({code}): {body}"));
    }

    let rows: Vec<CloudServerRow> = resp
        .json()
        .await
        .map_err(|e| format!("Giải mã server JSON: {e}"))?;

    let mut out = Vec::with_capacity(rows.len());
    for row in rows {
        if let Ok(mut srv) = serde_json::from_value::<SpyJamServer>(row.server_data.clone()) {
            if srv.id.is_empty() {
                srv.id = row.id;
            }
            if srv.owner_id.is_empty() {
                srv.owner_id = row.owner_id;
            }
            out.push(ensure_default_channels(srv));
        } else {
            let name = row
                .server_data
                .get("name")
                .and_then(|v| v.as_str())
                .unwrap_or("Spy Jam Server")
                .to_string();
            out.push(ensure_default_channels(SpyJamServer {
                id: row.id,
                name,
                owner_id: row.owner_id,
                channels: Vec::new(),
                member_ids: Vec::new(),
            }));
        }
    }
    Ok(out)
}

pub async fn create_cloud_server(
    cfg: FerrumCloudConfig,
    owner_id: String,
    server_name: String,
) -> Result<SpyJamServer, String> {
    if !cfg.is_supabase_ready() {
        return Err("Chưa cấu hình Supabase trong .env".to_string());
    }
    let clean_name = server_name.trim();
    if clean_name.is_empty() {
        return Err("Tên server không được để trống".to_string());
    }

    let suffix = &Uuid::new_v4().simple().to_string()[..10];
    let server_id = format!("srv_{suffix}");
    let srv = SpyJamServer {
        id: server_id.clone(),
        name: clean_name.to_string(),
        owner_id: owner_id.clone(),
        channels: vec![
            SpyJamChannel {
                id: format!("ch_general_{suffix}"),
                name: "general".to_string(),
                kind: "text".to_string(),
            },
            SpyJamChannel {
                id: format!("ch_voice_{suffix}"),
                name: "Voice Lounge".to_string(),
                kind: "voice".to_string(),
            },
        ],
        member_ids: vec![owner_id.clone()],
    };

    let client = build_supabase_client()?;
    let url = format!("{}/rest/v1/spytify_community_servers", cfg.supabase_url);
    let body = json!({
        "id": srv.id,
        "owner_id": owner_id,
        "server_data": srv,
        "deleted": false,
    });

    let resp = client
        .post(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .header("Prefer", "return=minimal")
        .json(&body)
        .send()
        .await
        .map_err(|e| format!("Lỗi tạo server: {e}"))?;

    if !resp.status().is_success() {
        let code = resp.status().as_u16();
        let text = resp.text().await.unwrap_or_default();
        return Err(format!("Tạo server thất bại ({code}): {text}"));
    }

    Ok(srv)
}

pub async fn fetch_channel_messages(
    cfg: FerrumCloudConfig,
    server_id: String,
    channel_id: String,
    limit: usize,
) -> Result<(String, String, Vec<SpyJamMessage>), String> {
    if !cfg.is_supabase_ready() {
        return Err("Chưa cấu hình Supabase".to_string());
    }
    let client = build_supabase_client()?;
    let url = format!(
        "{}/rest/v1/spytify_community_messages?server_id=eq.{server_id}&channel_id=eq.{channel_id}&order=sent_at.desc&limit={}",
        cfg.supabase_url,
        limit.clamp(1, 100)
    );
    let resp = client
        .get(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .send()
        .await
        .map_err(|e| format!("Lỗi tải tin nhắn: {e}"))?;

    if !resp.status().is_success() {
        let code = resp.status().as_u16();
        let text = resp.text().await.unwrap_or_default();
        return Err(format!("Tải tin nhắn ({code}): {text}"));
    }

    let mut msgs: Vec<SpyJamMessage> = resp
        .json()
        .await
        .map_err(|e| format!("Giải mã tin nhắn JSON: {e}"))?;
    msgs.reverse();
    Ok((server_id, channel_id, msgs))
}

pub async fn post_channel_message(
    cfg: FerrumCloudConfig,
    msg: SpyJamMessage,
) -> Result<SpyJamMessage, String> {
    if !cfg.is_supabase_ready() {
        return Err("Chưa cấu hình Supabase".to_string());
    }
    let client = build_supabase_client()?;
    let url = format!("{}/rest/v1/spytify_community_messages", cfg.supabase_url);
    let mut body = json!({
        "id": msg.id,
        "server_id": msg.server_id,
        "channel_id": msg.channel_id,
        "sender_id": msg.sender_id,
        "sender_username": msg.sender_username,
        "sender_display_name": msg.sender_display_name,
        "content": msg.content,
    });
    if let Some(ref img) = msg.image_url {
        body["image_url"] = json!(img);
    }
    let mut resp = client
        .post(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .header("Prefer", "return=minimal")
        .json(&body)
        .send()
        .await
        .map_err(|e| format!("Gửi tin nhắn thất bại: {e}"))?;

    if !resp.status().is_success() && msg.image_url.is_some() {
        let fallback_body = json!({
            "id": msg.id,
            "server_id": msg.server_id,
            "channel_id": msg.channel_id,
            "sender_id": msg.sender_id,
            "sender_username": msg.sender_username,
            "sender_display_name": msg.sender_display_name,
            "content": msg.content,
        });
        if let Ok(r2) = client
            .post(&url)
            .header("apikey", &cfg.supabase_anon_key)
            .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
            .header("Prefer", "return=minimal")
            .json(&fallback_body)
            .send()
            .await
        {
            resp = r2;
        }
    }

    if !resp.status().is_success() {
        let code = resp.status().as_u16();
        let text = resp.text().await.unwrap_or_default();
        return Err(format!("Gửi tin nhắn ({code}): {text}"));
    }
    Ok(msg)
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct SpyJamProfile {
    pub id: String,
    #[serde(default)]
    pub username: String,
    #[serde(default)]
    pub display_name: String,
    #[serde(default)]
    pub avatar: Option<String>,
    #[serde(default)]
    pub bio: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SpyJamDmMessage {
    pub id: String,
    #[serde(default)]
    pub room_id: String,
    #[serde(default)]
    pub sender_id: String,
    #[serde(default)]
    pub receiver_id: String,
    #[serde(default)]
    pub sender_username: String,
    #[serde(default)]
    pub sender_display_name: String,
    #[serde(default)]
    pub content: String,
    #[serde(default)]
    pub image_url: Option<String>,
    #[serde(default)]
    pub created_at: String,
}

pub fn dm_room_id(uid1: &str, uid2: &str) -> String {
    if uid1 <= uid2 {
        format!("dm_{uid1}_{uid2}")
    } else {
        format!("dm_{uid2}_{uid1}")
    }
}

pub async fn fetch_cloud_profiles(cfg: FerrumCloudConfig) -> Result<Vec<SpyJamProfile>, String> {
    if !cfg.is_supabase_ready() {
        return Err("Chưa cấu hình Supabase".to_string());
    }
    let client = build_supabase_client()?;
    let url = format!(
        "{}/rest/v1/spytify_profiles?select=id,username,display_name,avatar,bio&limit=60",
        cfg.supabase_url
    );
    let resp = client
        .get(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .send()
        .await
        .map_err(|e| format!("Lỗi tải hồ sơ Spy Jam: {e}"))?;

    if !resp.status().is_success() {
        let code = resp.status().as_u16();
        let text = resp.text().await.unwrap_or_default();
        return Err(format!("Tải hồ sơ ({code}): {text}"));
    }

    resp.json::<Vec<SpyJamProfile>>()
        .await
        .map_err(|e| format!("Giải mã hồ sơ JSON: {e}"))
}

pub async fn fetch_dm_messages(
    cfg: FerrumCloudConfig,
    room_id: String,
    limit: usize,
) -> Result<Vec<SpyJamDmMessage>, String> {
    if !cfg.is_supabase_ready() {
        return Err("Chưa cấu hình Supabase".to_string());
    }
    let client = build_supabase_client()?;
    let url = format!(
        "{}/rest/v1/spytify_direct_messages?select=id,room_id,sender_id,receiver_id,sender_username,sender_display_name,content,image_url,created_at&room_id=eq.{room_id}&order=sent_at.desc&limit={}",
        cfg.supabase_url,
        limit.clamp(1, 100)
    );
    let mut resp = client
        .get(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .send()
        .await
        .map_err(|e| format!("Lỗi tải DM: {e}"))?;

    if !resp.status().is_success() {
        let legacy_url = format!(
            "{}/rest/v1/spytify_direct_messages?select=id,room_id,sender_id,receiver_id,sender_username,sender_display_name,content,created_at&room_id=eq.{room_id}&order=sent_at.desc&limit={}",
            cfg.supabase_url,
            limit.clamp(1, 100)
        );
        if let Ok(r2) = client
            .get(&legacy_url)
            .header("apikey", &cfg.supabase_anon_key)
            .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
            .send()
            .await
        {
            resp = r2;
        }
    }

    if !resp.status().is_success() {
        let code = resp.status().as_u16();
        let text = resp.text().await.unwrap_or_default();
        return Err(format!("Tải DM ({code}): {text}"));
    }

    let mut rows = resp
        .json::<Vec<SpyJamDmMessage>>()
        .await
        .map_err(|e| format!("Giải mã DM JSON: {e}"))?;
    rows.reverse();
    Ok(rows)
}

pub fn extract_server_invite_from_dm(content: &str) -> Option<(String, String)> {
    let idx = content.find("spytify://station/join/")?;
    let rest = &content[idx + "spytify://station/join/".len()..];
    let server_id: String = rest
        .chars()
        .take_while(|c| !c.is_whitespace() && *c != '"' && *c != '\'' && *c != ')')
        .collect();
    if server_id.is_empty() {
        return None;
    }
    let server_name = if let (Some(q1), Some(q2)) = (content.find('"'), content[..idx].rfind('"')) {
        if q2 > q1 {
            content[q1 + 1..q2].trim().to_string()
        } else {
            "Spy Jam Server".to_string()
        }
    } else {
        "Spy Jam Server".to_string()
    };
    Some((
        server_id,
        if server_name.is_empty() {
            "Spy Jam Server".to_string()
        } else {
            server_name
        },
    ))
}

pub async fn update_cloud_server(cfg: FerrumCloudConfig, srv: &SpyJamServer) -> Result<(), String> {
    if !cfg.is_supabase_ready() {
        return Err("Chưa cấu hình Supabase".to_string());
    }
    let client = build_supabase_client()?;
    let url = format!(
        "{}/rest/v1/spytify_community_servers?id=eq.{}",
        cfg.supabase_url, srv.id
    );
    let body = json!({
        "server_data": srv,
    });
    let resp = client
        .patch(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .header("Prefer", "return=minimal")
        .json(&body)
        .send()
        .await
        .map_err(|e| format!("Cập nhật server thất bại: {e}"))?;

    if !resp.status().is_success() {
        let code = resp.status().as_u16();
        let text = resp.text().await.unwrap_or_default();
        return Err(format!("Cập nhật server ({code}): {text}"));
    }
    Ok(())
}

pub async fn fetch_cloud_follow_graph(
    cfg: FerrumCloudConfig,
    user_id: String,
) -> Result<(Vec<String>, Vec<CloudFollowEdge>), String> {
    if !cfg.is_supabase_ready() || user_id.is_empty() {
        return Ok((Vec::new(), Vec::new()));
    }
    let client = build_supabase_client()?;
    let url = format!(
        "{}/rest/v1/spytify_direct_messages?select=sender_id,receiver_id,sender_username,sender_display_name,created_at&room_id=eq.spytify_follow_graph&or=(sender_id.eq.{user_id},receiver_id.eq.{user_id})",
        cfg.supabase_url
    );
    let resp = client
        .get(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .send()
        .await
        .map_err(|e| format!("Lỗi tải danh sách theo dõi: {e}"))?;

    if !resp.status().is_success() {
        return Ok((Vec::new(), Vec::new()));
    }
    let rows: Vec<Value> = resp.json().await.unwrap_or_default();
    let mut my_following = Vec::new();
    let mut followers_of_me = Vec::new();
    for r in rows {
        let sid = r.get("sender_id").and_then(|v| v.as_str()).unwrap_or("");
        let rid = r.get("receiver_id").and_then(|v| v.as_str()).unwrap_or("");
        if sid == user_id && !rid.is_empty() {
            my_following.push(rid.to_string());
        } else if rid == user_id && !sid.is_empty() {
            let uname = r
                .get("sender_username")
                .and_then(|v| v.as_str())
                .unwrap_or("operative")
                .to_string();
            let dname = r
                .get("sender_display_name")
                .and_then(|v| v.as_str())
                .unwrap_or(&uname)
                .to_string();
            let cat = r
                .get("created_at")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            followers_of_me.push(CloudFollowEdge {
                follower_id: sid.to_string(),
                target_id: rid.to_string(),
                follower_username: uname,
                follower_display_name: dname,
                created_at: cat,
            });
        }
    }
    Ok((my_following, followers_of_me))
}

pub async fn push_cloud_follow(
    cfg: FerrumCloudConfig,
    follower_id: String,
    follower_username: String,
    follower_display_name: String,
    target_id: String,
) -> Result<(), String> {
    if !cfg.is_supabase_ready() || follower_id.is_empty() || target_id.is_empty() {
        return Ok(());
    }
    let client = build_supabase_client()?;
    let url = format!("{}/rest/v1/spytify_direct_messages", cfg.supabase_url);
    let body = json!({
        "id": format!("follow_{follower_id}_{target_id}"),
        "room_id": "spytify_follow_graph",
        "sender_id": follower_id,
        "receiver_id": target_id,
        "sender_username": follower_username,
        "sender_display_name": follower_display_name,
        "content": "FOLLOW",
        "created_at": "",
        "sent_at": now_millis() as i64,
    });
    let _ = client
        .post(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .header("Prefer", "resolution=merge-duplicates,return=minimal")
        .json(&body)
        .send()
        .await;
    Ok(())
}

pub async fn remove_cloud_follow(
    cfg: FerrumCloudConfig,
    follower_id: String,
    target_id: String,
) -> Result<(), String> {
    if !cfg.is_supabase_ready() || follower_id.is_empty() || target_id.is_empty() {
        return Ok(());
    }
    let client = build_supabase_client()?;
    let url = format!(
        "{}/rest/v1/spytify_direct_messages?id=eq.follow_{follower_id}_{target_id}",
        cfg.supabase_url
    );
    let _ = client
        .delete(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .send()
        .await;
    Ok(())
}

pub async fn push_cloud_server_invite(
    cfg: FerrumCloudConfig,
    invite: &CloudServerInvite,
) -> Result<(), String> {
    if !cfg.is_supabase_ready() || invite.server_id.is_empty() || invite.target_user_id.is_empty() {
        return Ok(());
    }
    let client = build_supabase_client()?;
    let row_id = format!("srv_inv_{}_{}", invite.server_id, invite.target_user_id);
    let mut inv_with_id = invite.clone();
    inv_with_id.id = row_id.clone();
    let url = format!("{}/rest/v1/spytify_community_invites", cfg.supabase_url);
    let body = json!({
        "id": row_id,
        "server_id": invite.server_id,
        "sender_id": invite.inviter_id,
        "receiver_id": invite.target_user_id,
        "invite_data": inv_with_id,
        "created_at": invite.created_at,
    });
    let _ = client
        .post(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .header("Prefer", "resolution=merge-duplicates,return=minimal")
        .json(&body)
        .send()
        .await;
    Ok(())
}

pub async fn fetch_cloud_server_invites(
    cfg: FerrumCloudConfig,
    user_id: String,
) -> Result<Vec<CloudServerInvite>, String> {
    if !cfg.is_supabase_ready() || user_id.is_empty() {
        return Ok(Vec::new());
    }
    let client = build_supabase_client()?;
    let url = format!(
        "{}/rest/v1/spytify_community_invites?select=id,sender_id,receiver_id,invite_data&receiver_id=eq.{user_id}",
        cfg.supabase_url
    );
    let resp = client
        .get(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .send()
        .await
        .map_err(|e| format!("Lỗi tải lời mời server: {e}"))?;

    if !resp.status().is_success() {
        return Ok(Vec::new());
    }
    let rows: Vec<Value> = resp.json().await.unwrap_or_default();
    let mut out = Vec::new();
    for r in rows {
        if let Some(data) = r.get("invite_data") {
            if let Ok(mut inv) = serde_json::from_value::<CloudServerInvite>(data.clone()) {
                if inv.id.is_empty() {
                    inv.id = r
                        .get("id")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();
                }
                if !inv.server_id.is_empty() {
                    out.push(inv);
                }
            }
        }
    }
    Ok(out)
}

pub async fn remove_cloud_server_invite(
    cfg: FerrumCloudConfig,
    server_id: String,
    target_user_id: String,
) -> Result<(), String> {
    if !cfg.is_supabase_ready() || server_id.is_empty() || target_user_id.is_empty() {
        return Ok(());
    }
    let client = build_supabase_client()?;
    let url = format!(
        "{}/rest/v1/spytify_community_invites?id=eq.srv_inv_{server_id}_{target_user_id}",
        cfg.supabase_url
    );
    let _ = client
        .delete(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .send()
        .await;
    Ok(())
}

pub async fn post_dm_message(
    cfg: FerrumCloudConfig,
    msg: &SpyJamDmMessage,
) -> Result<(), String> {
    if !cfg.is_supabase_ready() {
        return Err("Chưa cấu hình Supabase".to_string());
    }
    let client = build_supabase_client()?;
    let url = format!("{}/rest/v1/spytify_direct_messages", cfg.supabase_url);
    let mut body = json!({
        "id": msg.id,
        "room_id": msg.room_id,
        "sender_id": msg.sender_id,
        "receiver_id": msg.receiver_id,
        "sender_username": msg.sender_username,
        "sender_display_name": msg.sender_display_name,
        "content": msg.content,
        "created_at": msg.created_at,
        "sent_at": now_millis() as i64,
    });
    if let Some(ref img) = msg.image_url {
        body["image_url"] = json!(img);
    }
    let mut resp = client
        .post(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .header("Prefer", "return=minimal")
        .json(&body)
        .send()
        .await
        .map_err(|e| format!("Gửi DM thất bại: {e}"))?;

    if !resp.status().is_success() && msg.image_url.is_some() {
        let fallback_body = json!({
            "id": msg.id,
            "room_id": msg.room_id,
            "sender_id": msg.sender_id,
            "receiver_id": msg.receiver_id,
            "sender_username": msg.sender_username,
            "sender_display_name": msg.sender_display_name,
            "content": msg.content,
            "created_at": msg.created_at,
            "sent_at": now_millis() as i64,
        });
        if let Ok(r2) = client
            .post(&url)
            .header("apikey", &cfg.supabase_anon_key)
            .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
            .header("Prefer", "return=minimal")
            .json(&fallback_body)
            .send()
            .await
        {
            resp = r2;
        }
    }

    if !resp.status().is_success() {
        let code = resp.status().as_u16();
        let text = resp.text().await.unwrap_or_default();
        return Err(format!("Gửi DM ({code}): {text}"));
    }
    Ok(())
}

#[derive(Clone)]
pub struct SpyJamRtHandle {
    cmd_tx: mpsc::UnboundedSender<RtCommand>,
    events: Arc<Mutex<Vec<RtEvent>>>,
}

impl SpyJamRtHandle {
    pub fn start(
        cfg: FerrumCloudConfig,
        user_id: String,
        username: String,
        display_name: String,
    ) -> Self {
        let (cmd_tx, mut cmd_rx) = mpsc::unbounded_channel::<RtCommand>();
        let events = Arc::new(Mutex::new(Vec::new()));
        let events_bg = Arc::clone(&events);

        std::thread::spawn(move || {
            let Ok(rt) = tokio::runtime::Builder::new_multi_thread()
                .enable_all()
                .worker_threads(2)
                .build()
            else {
                push_event(
                    &events_bg,
                    RtEvent::ConnectionState(false, "Không khởi tạo được Tokio RT".to_string()),
                );
                return;
            };

            rt.block_on(async move {
                run_realtime_loop(cfg, user_id, username, display_name, &mut cmd_rx, &events_bg)
                    .await;
            });
        });

        Self { cmd_tx, events }
    }

    pub fn drain_events(&self) -> Vec<RtEvent> {
        let Ok(mut guard) = self.events.lock() else {
            return Vec::new();
        };
        std::mem::take(&mut *guard)
    }

    pub fn set_active_server(&self, server_id: String) {
        let _ = self.cmd_tx.send(RtCommand::SetActiveServer(server_id));
    }

    pub fn send_chat_broadcast(&self, msg: SpyJamMessage) {
        let _ = self.cmd_tx.send(RtCommand::SendChatBroadcast(msg));
    }

    pub fn set_listening(&self, listening: Option<ListeningInfo>) {
        let _ = self.cmd_tx.send(RtCommand::SetListening(listening));
    }

    pub fn set_voice_state(&self, server_id: String, channel_id: String, muted: bool) {
        let _ = self.cmd_tx.send(RtCommand::SetVoiceState {
            server_id,
            channel_id,
            muted,
        });
    }

    pub fn leave_voice(&self, server_id: String) {
        let _ = self.cmd_tx.send(RtCommand::LeaveVoice { server_id });
    }

    pub fn send_dm_notify(&self, room_id: String, receiver_id: String, msg: SpyJamDmMessage) {
        let _ = self.cmd_tx.send(RtCommand::SendDmNotify {
            room_id,
            receiver_id,
            msg,
        });
    }

    pub fn send_call_invite(&self, invite: CallInvite) {
        let _ = self.cmd_tx.send(RtCommand::SendCallInvite(invite));
    }

    pub fn send_call_accepted(&self, from_user_id: String, channel_id: String, is_dm_call: bool) {
        let _ = self.cmd_tx.send(RtCommand::SendCallAccepted {
            from_user_id,
            channel_id,
            is_dm_call,
        });
    }

    pub fn send_call_declined(
        &self,
        from_user_id: String,
        channel_id: String,
        is_dm_call: bool,
        declined_by_name: String,
    ) {
        let _ = self.cmd_tx.send(RtCommand::SendCallDeclined {
            from_user_id,
            channel_id,
            is_dm_call,
            declined_by_name,
        });
    }

    pub fn send_call_cancel(
        &self,
        target_user_id: String,
        channel_id: String,
        from_user_name: String,
    ) {
        let _ = self.cmd_tx.send(RtCommand::SendCallCancel {
            target_user_id,
            channel_id,
            from_user_name,
        });
    }

    pub fn send_server_invite_update(&self, action: String, invite: CloudServerInvite) {
        let _ = self
            .cmd_tx
            .send(RtCommand::SendServerInviteUpdate { action, invite });
    }

    pub fn send_watch_party_sync(&self, server_id: String, state: WatchPartyState) {
        let _ = self
            .cmd_tx
            .send(RtCommand::SendWatchPartySync { server_id, state });
    }

    pub fn update_identity(&self, user_id: String, username: String, display_name: String) {
        let _ = self.cmd_tx.send(RtCommand::UpdateIdentity {
            user_id,
            username,
            display_name,
        });
    }

    pub fn set_remote_host(&self, enabled: bool, device_name: String) {
        let _ = self.cmd_tx.send(RtCommand::SetRemoteHost {
            enabled,
            device_name,
        });
    }

    pub fn broadcast_remote_state(&self, state: Value) {
        let _ = self.cmd_tx.send(RtCommand::BroadcastRemoteState(state));
    }

    pub fn shutdown(&self) {
        let _ = self.cmd_tx.send(RtCommand::Shutdown);
    }
}

fn push_event(events: &Arc<Mutex<Vec<RtEvent>>>, ev: RtEvent) {
    if let Ok(mut guard) = events.lock() {
        guard.push(ev);
    }
}

async fn run_realtime_loop(
    cfg: FerrumCloudConfig,
    mut user_id: String,
    mut username: String,
    mut display_name: String,
    cmd_rx: &mut mpsc::UnboundedReceiver<RtCommand>,
    events: &Arc<Mutex<Vec<RtEvent>>>,
) {
    let Some(ws_url) = cfg.realtime_ws_url() else {
        push_event(
            events,
            RtEvent::ConnectionState(false, "Thiếu cấu hình Supabase Realtime".to_string()),
        );
        return;
    };

    let mut active_server_id: Option<String> = None;
    let mut current_listening: Option<ListeningInfo> = None;
    let mut voice_state: Option<(String, String, bool)> = None;
    let mut remote_host_enabled: bool = false;
    let mut remote_device_name: String = "Spytify Ferrum Desktop".to_string();
    let mut ref_counter: u64 = 1;

    loop {
        push_event(
            events,
            RtEvent::ConnectionState(false, "Đang kết nối Supabase WS...".to_string()),
        );

        let conn_res = tokio_tungstenite::connect_async(&ws_url).await;
        let Ok((ws_stream, _)) = conn_res else {
            let err_msg = match conn_res {
                Err(e) => format!("Mất kết nối WS: {e}"),
                Ok(_) => String::new(),
            };
            push_event(events, RtEvent::ConnectionState(false, err_msg));

            tokio::select! {
                _ = tokio::time::sleep(Duration::from_secs(4)) => {}
                cmd = cmd_rx.recv() => {
                    match cmd {
                        Some(RtCommand::Shutdown) | None => return,
                        Some(RtCommand::SetActiveServer(sid)) => active_server_id = Some(sid),
                        Some(RtCommand::SetListening(l)) => current_listening = l,
                        Some(RtCommand::SetVoiceState { server_id, channel_id, muted }) => {
                            voice_state = Some((server_id, channel_id, muted));
                        }
                        Some(RtCommand::LeaveVoice { .. }) => voice_state = None,
                        Some(RtCommand::UpdateIdentity { user_id: uid, username: uname, display_name: dname }) => {
                            user_id = uid;
                            username = uname;
                            display_name = dname;
                        }
                        Some(RtCommand::SetRemoteHost { enabled, device_name }) => {
                            remote_host_enabled = enabled;
                            if !device_name.is_empty() {
                                remote_device_name = device_name;
                            }
                        }
                        Some(_) => {}
                    }
                }
            }
            continue;
        };

        push_event(
            events,
            RtEvent::ConnectionState(true, "Supabase Realtime: Kết nối".to_string()),
        );

        let (mut write, mut read) = ws_stream.split();

        let next_ref = |c: &mut u64| {
            let r = *c;
            *c += 1;
            r
        };

        let _ = write
            .send(WsMessage::Text(build_phoenix_join(
                "realtime:spytify_global_social",
                next_ref(&mut ref_counter),
            )))
            .await;

        if let Some(ref sid) = active_server_id {
            let topic = format!("realtime:spytify_server_{sid}");
            let _ = write
                .send(WsMessage::Text(build_phoenix_join(
                    &topic,
                    next_ref(&mut ref_counter),
                )))
                .await;
        }

        if remote_host_enabled && user_id != "guest" {
            let rtopic = format!("realtime:spytify_remote_{user_id}");
            let _ = write
                .send(WsMessage::Text(build_phoenix_join(
                    &rtopic,
                    next_ref(&mut ref_counter),
                )))
                .await;
            let host_online = build_phoenix_broadcast(
                &rtopic,
                "host_online",
                json!({
                    "hostId": user_id,
                    "name": remote_device_name,
                    "timestamp": now_millis(),
                }),
                next_ref(&mut ref_counter),
            );
            let _ = write.send(WsMessage::Text(host_online)).await;
        }

        let presence_payload = build_presence_payload(
            &user_id,
            &username,
            &display_name,
            "online",
            current_listening.as_ref(),
        );
        let _ = write
            .send(WsMessage::Text(build_phoenix_broadcast(
                "realtime:spytify_global_social",
                "user_presence",
                presence_payload,
                next_ref(&mut ref_counter),
            )))
            .await;

        let mut heartbeat_tick = tokio::time::interval(Duration::from_secs(25));
        heartbeat_tick.tick().await;
        let mut presence_tick = tokio::time::interval(Duration::from_secs(15));
        presence_tick.tick().await;

        let mut should_shutdown = false;

        loop {
            tokio::select! {
                ws_msg = read.next() => {
                    match ws_msg {
                        Some(Ok(WsMessage::Text(txt))) => {
                            if let Some(ev) = parse_phoenix_frame(&txt) {
                                push_event(events, ev);
                            }
                        }
                        Some(Ok(WsMessage::Close(_))) | None => break,
                        Some(Err(_)) => break,
                        _ => {}
                    }
                }
                _ = heartbeat_tick.tick() => {
                    let hb = build_phoenix_heartbeat(next_ref(&mut ref_counter));
                    if write.send(WsMessage::Text(hb)).await.is_err() {
                        break;
                    }
                }
                _ = presence_tick.tick() => {
                    let payload = build_presence_payload(
                        &user_id,
                        &username,
                        &display_name,
                        "online",
                        current_listening.as_ref(),
                    );
                    let frame = build_phoenix_broadcast(
                        "realtime:spytify_global_social",
                        "user_presence",
                        payload,
                        next_ref(&mut ref_counter),
                    );
                    if write.send(WsMessage::Text(frame)).await.is_err() {
                        break;
                    }
                    if let Some((ref sid, ref cid, muted)) = voice_state {
                        let vp = json!({
                            "action": "heartbeat",
                            "userId": user_id,
                            "displayName": display_name,
                            "channelId": cid,
                            "muted": muted,
                        });
                        let topic = format!("realtime:spytify_server_{sid}");
                        let vframe = build_phoenix_broadcast(
                            &topic,
                            "voice_presence",
                            vp,
                            next_ref(&mut ref_counter),
                        );
                        let _ = write.send(WsMessage::Text(vframe)).await;
                    }
                }
                cmd = cmd_rx.recv() => {
                    match cmd {
                        Some(RtCommand::Shutdown) | None => {
                            let offline_payload = build_presence_payload(
                                &user_id,
                                &username,
                                &display_name,
                                "offline",
                                None,
                            );
                            let frame = build_phoenix_broadcast(
                                "realtime:spytify_global_social",
                                "user_presence",
                                offline_payload,
                                next_ref(&mut ref_counter),
                            );
                            let _ = write.send(WsMessage::Text(frame)).await;
                            if let Some((sid, _, _)) = voice_state.take() {
                                let topic = format!("realtime:spytify_server_{sid}");
                                let vp = json!({ "action": "leave", "userId": user_id });
                                let vframe = build_phoenix_broadcast(
                                    &topic,
                                    "voice_presence",
                                    vp,
                                    next_ref(&mut ref_counter),
                                );
                                let _ = write.send(WsMessage::Text(vframe)).await;
                            }
                            let _ = write.close().await;
                            should_shutdown = true;
                            break;
                        }
                        Some(RtCommand::SetActiveServer(sid)) => {
                            if active_server_id.as_deref() != Some(sid.as_str()) {
                                active_server_id = Some(sid.clone());
                                let topic = format!("realtime:spytify_server_{sid}");
                                let join = build_phoenix_join(&topic, next_ref(&mut ref_counter));
                                if write.send(WsMessage::Text(join)).await.is_err() {
                                    break;
                                }
                            }
                        }
                        Some(RtCommand::SendChatBroadcast(msg)) => {
                            let topic = format!("realtime:spytify_server_{}", msg.server_id);
                            if let Ok(payload) = serde_json::to_value(&msg) {
                                let frame = build_phoenix_broadcast(
                                    &topic,
                                    "new_message",
                                    payload,
                                    next_ref(&mut ref_counter),
                                );
                                if write.send(WsMessage::Text(frame)).await.is_err() {
                                    break;
                                }
                            }
                        }
                        Some(RtCommand::SetListening(listening)) => {
                            current_listening = listening;
                            let payload = build_presence_payload(
                                &user_id,
                                &username,
                                &display_name,
                                "online",
                                current_listening.as_ref(),
                            );
                            let frame = build_phoenix_broadcast(
                                "realtime:spytify_global_social",
                                "user_presence",
                                payload,
                                next_ref(&mut ref_counter),
                            );
                            if write.send(WsMessage::Text(frame)).await.is_err() {
                                break;
                            }
                        }
                        Some(RtCommand::SetVoiceState { server_id, channel_id, muted }) => {
                            voice_state = Some((server_id.clone(), channel_id.clone(), muted));
                            let topic = format!("realtime:spytify_server_{server_id}");
                            let vp = json!({
                                "action": "join",
                                "userId": user_id,
                                "displayName": display_name,
                                "channelId": channel_id,
                                "muted": muted,
                            });
                            let frame = build_phoenix_broadcast(
                                &topic,
                                "voice_presence",
                                vp,
                                next_ref(&mut ref_counter),
                            );
                            if write.send(WsMessage::Text(frame)).await.is_err() {
                                break;
                            }
                        }
                        Some(RtCommand::LeaveVoice { server_id }) => {
                            voice_state = None;
                            let topic = format!("realtime:spytify_server_{server_id}");
                            let vp = json!({
                                "action": "leave",
                                "userId": user_id,
                            });
                            let frame = build_phoenix_broadcast(
                                &topic,
                                "voice_presence",
                                vp,
                                next_ref(&mut ref_counter),
                            );
                            let _ = write.send(WsMessage::Text(frame)).await;
                        }
                        Some(RtCommand::SendDmNotify { room_id, receiver_id, msg }) => {
                            let payload = json!({
                                "roomId": room_id,
                                "senderId": user_id,
                                "receiverId": receiver_id,
                                "message": {
                                    "id": msg.id,
                                    "server_id": "dm_private",
                                    "channel_id": room_id,
                                    "user_id": user_id,
                                    "sender_id": user_id,
                                    "receiver_id": receiver_id,
                                    "username": msg.sender_username,
                                    "sender_username": msg.sender_username,
                                    "display_name": msg.sender_display_name,
                                    "sender_display_name": msg.sender_display_name,
                                    "content": msg.content,
                                    "image_url": msg.image_url,
                                    "created_at": msg.created_at,
                                },
                            });
                            let frame = build_phoenix_broadcast(
                                "realtime:spytify_global_social",
                                "dm_message_notify",
                                payload,
                                next_ref(&mut ref_counter),
                            );
                            if write.send(WsMessage::Text(frame)).await.is_err() {
                                break;
                            }
                        }
                        Some(RtCommand::SendCallInvite(invite)) => {
                            if let Ok(payload) = serde_json::to_value(&invite) {
                                let frame = build_phoenix_broadcast(
                                    "realtime:spytify_global_social",
                                    "voice_call_invite",
                                    payload,
                                    next_ref(&mut ref_counter),
                                );
                                if write.send(WsMessage::Text(frame)).await.is_err() {
                                    break;
                                }
                            }
                        }
                        Some(RtCommand::SendCallAccepted { from_user_id, channel_id, is_dm_call }) => {
                            let payload = json!({
                                "isDmCall": is_dm_call,
                                "fromUserId": from_user_id,
                                "acceptedByUserId": user_id,
                                "channelId": channel_id,
                            });
                            let frame = build_phoenix_broadcast(
                                "realtime:spytify_global_social",
                                "voice_call_accepted",
                                payload,
                                next_ref(&mut ref_counter),
                            );
                            let _ = write.send(WsMessage::Text(frame)).await;
                        }
                        Some(RtCommand::SendCallDeclined { from_user_id, channel_id, is_dm_call, declined_by_name }) => {
                            let payload = json!({
                                "isDmCall": is_dm_call,
                                "fromUserId": from_user_id,
                                "declinedByUserId": user_id,
                                "declinedByName": declined_by_name,
                                "channelId": channel_id,
                            });
                            let frame = build_phoenix_broadcast(
                                "realtime:spytify_global_social",
                                "voice_call_declined",
                                payload,
                                next_ref(&mut ref_counter),
                            );
                            let _ = write.send(WsMessage::Text(frame)).await;
                        }
                        Some(RtCommand::SendCallCancel { target_user_id, channel_id, from_user_name }) => {
                            let payload = json!({
                                "targetUserId": target_user_id,
                                "channelId": channel_id,
                                "fromUserId": user_id,
                                "fromUserName": from_user_name,
                            });
                            let frame = build_phoenix_broadcast(
                                "realtime:spytify_global_social",
                                "voice_call_cancel",
                                payload,
                                next_ref(&mut ref_counter),
                            );
                            let _ = write.send(WsMessage::Text(frame)).await;
                        }
                        Some(RtCommand::SendServerInviteUpdate { action, invite }) => {
                            let payload = json!({
                                "action": action,
                                "invite": invite,
                            });
                            let frame = build_phoenix_broadcast(
                                "realtime:spytify_global_social",
                                "server_invite_update",
                                payload,
                                next_ref(&mut ref_counter),
                            );
                            let _ = write.send(WsMessage::Text(frame)).await;
                        }
                        Some(RtCommand::SendWatchPartySync { server_id, state }) => {
                            let topic = if server_id == "dm_private" || server_id.is_empty() {
                                "realtime:spytify_global_social".to_string()
                            } else {
                                format!("realtime:spytify_server_{server_id}")
                            };
                            if let Ok(payload) = serde_json::to_value(&state) {
                                let frame = build_phoenix_broadcast(
                                    &topic,
                                    "watch_party_sync",
                                    payload,
                                    next_ref(&mut ref_counter),
                                );
                                let _ = write.send(WsMessage::Text(frame)).await;
                            }
                        }
                        Some(RtCommand::UpdateIdentity { user_id: uid, username: uname, display_name: dname }) => {
                            user_id = uid;
                            username = uname;
                            display_name = dname;
                            let payload = build_presence_payload(
                                &user_id,
                                &username,
                                &display_name,
                                "online",
                                current_listening.as_ref(),
                            );
                            let frame = build_phoenix_broadcast(
                                "realtime:spytify_global_social",
                                "user_presence",
                                payload,
                                next_ref(&mut ref_counter),
                            );
                            let _ = write.send(WsMessage::Text(frame)).await;
                            if remote_host_enabled && user_id != "guest" {
                                let rtopic = format!("realtime:spytify_remote_{user_id}");
                                let _ = write
                                    .send(WsMessage::Text(build_phoenix_join(
                                        &rtopic,
                                        next_ref(&mut ref_counter),
                                    )))
                                    .await;
                                let host_online = build_phoenix_broadcast(
                                    &rtopic,
                                    "host_online",
                                    json!({
                                        "hostId": user_id,
                                        "name": remote_device_name,
                                        "timestamp": now_millis(),
                                    }),
                                    next_ref(&mut ref_counter),
                                );
                                let _ = write.send(WsMessage::Text(host_online)).await;
                            }
                        }
                        Some(RtCommand::SetRemoteHost { enabled, device_name }) => {
                            remote_host_enabled = enabled;
                            if !device_name.is_empty() {
                                remote_device_name = device_name;
                            }
                            if remote_host_enabled && user_id != "guest" {
                                let rtopic = format!("realtime:spytify_remote_{user_id}");
                                let _ = write
                                    .send(WsMessage::Text(build_phoenix_join(
                                        &rtopic,
                                        next_ref(&mut ref_counter),
                                    )))
                                    .await;
                                let host_online = build_phoenix_broadcast(
                                    &rtopic,
                                    "host_online",
                                    json!({
                                        "hostId": user_id,
                                        "name": remote_device_name,
                                        "timestamp": now_millis(),
                                    }),
                                    next_ref(&mut ref_counter),
                                );
                                let _ = write.send(WsMessage::Text(host_online)).await;
                            }
                        }
                        Some(RtCommand::BroadcastRemoteState(state)) => {
                            if remote_host_enabled && user_id != "guest" {
                                let rtopic = format!("realtime:spytify_remote_{user_id}");
                                let frame = build_phoenix_broadcast(
                                    &rtopic,
                                    "state_update",
                                    state,
                                    next_ref(&mut ref_counter),
                                );
                                let _ = write.send(WsMessage::Text(frame)).await;
                            }
                        }
                    }
                }
            }
        }

        if should_shutdown {
            return;
        }
        push_event(
            events,
            RtEvent::ConnectionState(false, "Đang kết nối lại Realtime...".to_string()),
        );
        tokio::time::sleep(Duration::from_secs(3)).await;
    }
}

fn build_presence_payload(
    user_id: &str,
    username: &str,
    display_name: &str,
    status: &str,
    listening: Option<&ListeningInfo>,
) -> Value {
    json!({
        "id": user_id,
        "username": username,
        "display_name": display_name,
        "status": status,
        "listening": listening.map(|l| l.label.as_str()),
        "listeningTrack": listening.and_then(|l| l.track.as_ref()),
        "listeningProgress": listening.map(|l| l.progress_secs),
        "listeningUpdatedAt": listening.map(|l| l.updated_ms),
    })
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
pub struct ReadStateSnapshot {
    #[serde(default)]
    pub dm_read_at: HashMap<String, u64>,
    #[serde(default)]
    pub channel_read_at: HashMap<String, u64>,
    #[serde(default)]
    pub updated_at: u64,
}

#[allow(dead_code)]
pub fn merge_read_states(local: &ReadStateSnapshot, remote: &ReadStateSnapshot) -> ReadStateSnapshot {
    let mut dm_read_at = local.dm_read_at.clone();
    for (k, &v) in &remote.dm_read_at {
        dm_read_at
            .entry(k.clone())
            .and_modify(|cur| *cur = (*cur).max(v))
            .or_insert(v);
    }
    let mut channel_read_at = local.channel_read_at.clone();
    for (k, &v) in &remote.channel_read_at {
        channel_read_at
            .entry(k.clone())
            .and_modify(|cur| *cur = (*cur).max(v))
            .or_insert(v);
    }
    ReadStateSnapshot {
        dm_read_at,
        channel_read_at,
        updated_at: local.updated_at.max(remote.updated_at),
    }
}

#[allow(dead_code)]
pub fn is_timestamp_unread(msg_ts_ms: u64, last_read_ms: u64) -> bool {
    msg_ts_ms > 0 && msg_ts_ms > last_read_ms
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_phoenix_user_presence_and_new_message() {
        let presence_raw = r#"{
            "topic":"realtime:spytify_global_social",
            "event":"broadcast",
            "payload":{
                "type":"broadcast",
                "event":"user_presence",
                "payload":{
                    "id":"usr_abc",
                    "username":"minhtriet",
                    "display_name":"Triết",
                    "status":"online",
                    "listening":"Nightcall — Kavinsky",
                    "listeningTrack":{"id":"yt_123","title":"Nightcall","artist":"Kavinsky","source":"YouTube"},
                    "listeningProgress":42.5,
                    "listeningUpdatedAt":1700000000000
                }
            },
            "ref":null
        }"#;
        match parse_phoenix_frame(presence_raw).expect("should parse presence") {
            RtEvent::PeerPresence(p) => {
                assert_eq!(p.id, "usr_abc");
                assert_eq!(p.username, "minhtriet");
                assert_eq!(p.listening.as_deref(), Some("Nightcall — Kavinsky"));
                assert!(p.listening_track.is_some());
                assert_eq!(p.listening_progress_secs, Some(42.5));
            }
            _ => panic!("expected PeerPresence"),
        }

        let msg_raw = r#"{
            "topic":"realtime:spytify_server_srv1",
            "event":"broadcast",
            "payload":{
                "type":"broadcast",
                "event":"new_message",
                "payload":{
                    "id":"msg_1",
                    "server_id":"srv1",
                    "channel_id":"ch1",
                    "sender_id":"usr_abc",
                    "sender_username":"minhtriet",
                    "sender_display_name":"Triết",
                    "content":"Hello Ferrum!",
                    "created_at":"2026-12-08T12:00:00Z"
                }
            },
            "ref":null
        }"#;
        match parse_phoenix_frame(msg_raw).expect("should parse message") {
            RtEvent::IncomingMessage(m) => {
                assert_eq!(m.id, "msg_1");
                assert_eq!(m.content, "Hello Ferrum!");
            }
            _ => panic!("expected IncomingMessage"),
        }
    }

    #[test]
    fn parses_phase5_dm_call_and_watch_party_events() {
        let dm_raw = r#"{
            "topic":"realtime:spytify_global_social",
            "event":"broadcast",
            "payload":{
                "type":"broadcast",
                "event":"dm_message_notify",
                "payload":{
                    "roomId":"dm_u1_u2",
                    "senderId":"u1",
                    "receiverId":"u2",
                    "message":{
                        "id":"dm_42",
                        "user_id":"u1",
                        "username":"alice",
                        "display_name":"Alice",
                        "content":"Hey!",
                        "created_at":"20:00"
                    }
                }
            },
            "ref":null
        }"#;
        match parse_phoenix_frame(dm_raw).expect("should parse dm notify") {
            RtEvent::IncomingDm(dm) => {
                assert_eq!(dm.id, "dm_42");
                assert_eq!(dm.room_id, "dm_u1_u2");
                assert_eq!(dm.sender_id, "u1");
                assert_eq!(dm.receiver_id, "u2");
                assert_eq!(dm.content, "Hey!");
            }
            _ => panic!("expected IncomingDm"),
        }

        let invite_raw = r#"{
            "topic":"realtime:spytify_global_social",
            "event":"broadcast",
            "payload":{
                "type":"broadcast",
                "event":"voice_call_invite",
                "payload":{
                    "callId":"call_1",
                    "isDmCall":true,
                    "roomId":"dm_u1_u2",
                    "fromUserId":"u1",
                    "fromUserName":"Alice",
                    "targetUserId":"u2",
                    "serverId":"dm_private",
                    "serverName":"DM",
                    "channelId":"dm_voice_dm_u1_u2",
                    "channelName":"Voice"
                }
            },
            "ref":null
        }"#;
        match parse_phoenix_frame(invite_raw).expect("should parse call invite") {
            RtEvent::IncomingCallInvite(inv) => {
                assert_eq!(inv.call_id, "call_1");
                assert!(inv.is_dm_call);
                assert_eq!(inv.from_user_id, "u1");
                assert_eq!(inv.target_user_id, "u2");
            }
            _ => panic!("expected IncomingCallInvite"),
        }

        let wp_raw = r#"{
            "topic":"realtime:spytify_server_srv1",
            "event":"broadcast",
            "payload":{
                "type":"broadcast",
                "event":"watch_party_sync",
                "payload":{
                    "roomId":"srv1",
                    "videoId":"sVx1mJDeUj8",
                    "title":"After Dark",
                    "hostName":"Alice",
                    "isPlaying":true,
                    "positionSecs":18.5,
                    "updatedMs":1700000000000
                }
            },
            "ref":null
        }"#;
        match parse_phoenix_frame(wp_raw).expect("should parse watch party") {
            RtEvent::WatchPartySync(wp) => {
                assert_eq!(wp.video_id, "sVx1mJDeUj8");
                assert!(wp.is_playing);
                assert_eq!(wp.position_secs, 18.5);
            }
            _ => panic!("expected WatchPartySync"),
        }
    }

    #[test]
    fn extracts_server_invite_from_dm_text() {
        assert!(extract_server_invite_from_dm("Hello friend!").is_none());
        let sample = r#"📩 Mời bạn tham gia máy chủ "Night City Radio": spytify://station/join/srv_abc123"#;
        let parsed = extract_server_invite_from_dm(sample).expect("should parse invite");
        assert_eq!(parsed.0, "srv_abc123");
        assert_eq!(parsed.1, "Night City Radio");
    }

    #[test]
    fn prunes_stale_and_offline_peers() {
        let mut peers = HashMap::new();
        peers.insert(
            "fresh".to_string(),
            OnlinePeer {
                id: "fresh".to_string(),
                username: "a".to_string(),
                display_name: "A".to_string(),
                status: "online".to_string(),
                listening: None,
                listening_track: None,
                listening_progress_secs: None,
                listening_updated_ms: None,
                last_seen_ms: 95_000,
            },
        );
        peers.insert(
            "stale".to_string(),
            OnlinePeer {
                id: "stale".to_string(),
                username: "b".to_string(),
                display_name: "B".to_string(),
                status: "online".to_string(),
                listening: None,
                listening_track: None,
                listening_progress_secs: None,
                listening_updated_ms: None,
                last_seen_ms: 10_000,
            },
        );
        peers.insert(
            "off".to_string(),
            OnlinePeer {
                id: "off".to_string(),
                username: "c".to_string(),
                display_name: "C".to_string(),
                status: "offline".to_string(),
                listening: None,
                listening_track: None,
                listening_progress_secs: None,
                listening_updated_ms: None,
                last_seen_ms: 99_000,
            },
        );

        let removed = prune_stale_peers(&mut peers, 100_000, 45_000);
        assert_eq!(removed, 2);
        assert_eq!(peers.len(), 1);
        assert!(peers.contains_key("fresh"));
    }

    #[test]
    fn builds_valid_phoenix_frames() {
        let join = build_phoenix_join("realtime:spytify_global_social", 1);
        let jv: Value = serde_json::from_str(&join).unwrap();
        assert_eq!(jv["event"], "phx_join");
        assert_eq!(jv["ref"], "1");

        let hb = build_phoenix_heartbeat(2);
        let hbv: Value = serde_json::from_str(&hb).unwrap();
        assert_eq!(hbv["topic"], "phoenix");
        assert_eq!(hbv["event"], "heartbeat");
    }

    #[test]
    fn dm_room_id_is_symmetric_and_sorted() {
        assert_eq!(dm_room_id("u_b", "u_a"), "dm_u_a_u_b");
        assert_eq!(dm_room_id("u_a", "u_b"), "dm_u_a_u_b");
    }

    #[test]
    fn parses_spytify_remote_commands() {
        let toggle_raw = r#"{
            "topic":"realtime:spytify_remote_u1",
            "event":"broadcast",
            "payload":{"type":"broadcast","event":"remote_cmd","payload":{"type":"TOGGLE_PLAY"}}
        }"#;
        assert!(matches!(
            parse_phoenix_frame(toggle_raw),
            Some(RtEvent::RemoteCmd(RemoteCommand::TogglePlay))
        ));

        let seek_raw = r#"{
            "topic":"realtime:spytify_remote_u1",
            "event":"broadcast",
            "payload":{"type":"broadcast","event":"remote_cmd","payload":{"type":"SEEK","time":45.5}}
        }"#;
        assert!(matches!(
            parse_phoenix_frame(seek_raw),
            Some(RtEvent::RemoteCmd(RemoteCommand::Seek(t))) if (t - 45.5).abs() < 0.01
        ));

        let vol_raw = r#"{
            "topic":"realtime:spytify_remote_u1",
            "event":"broadcast",
            "payload":{"type":"broadcast","event":"remote_cmd","payload":{"type":"SET_VOLUME","volume":0.65}}
        }"#;
        assert!(matches!(
            parse_phoenix_frame(vol_raw),
            Some(RtEvent::RemoteCmd(RemoteCommand::SetVolume(v))) if (v - 0.65).abs() < 0.01
        ));

        let req_raw = r#"{
            "topic":"realtime:spytify_remote_u1",
            "event":"broadcast",
            "payload":{"type":"broadcast","event":"remote_cmd","payload":{"type":"REQUEST_STATE"}}
        }"#;
        assert!(matches!(
            parse_phoenix_frame(req_raw),
            Some(RtEvent::RemoteCmd(RemoteCommand::RequestState))
        ));
    }

    #[test]
    fn official_community_server_respects_opt_out_and_places_first() {
        let mut srvs = vec![SpyJamServer {
            id: "srv_custom".to_string(),
            name: "Custom".to_string(),
            owner_id: "u1".to_string(),
            channels: Vec::new(),
            member_ids: Vec::new(),
        }];
        ensure_official_server_in_list(&mut srvs, "u1", "tester", false);
        assert_eq!(srvs.len(), 2);
        assert_eq!(srvs[0].id, OFFICIAL_COMMUNITY_SERVER_ID);
        assert_eq!(srvs[0].channels.len(), 4);
        assert!(srvs[0].member_ids.iter().any(|m| m == "u1"));

        ensure_official_server_in_list(&mut srvs, "u1", "tester", true);
        assert_eq!(srvs.len(), 1);
        assert_eq!(srvs[0].id, "srv_custom");
    }

    #[test]
    fn slash_command_filter_matches_prefix_and_ignores_args() {
        let all = filter_slash_commands("/");
        assert_eq!(all.len(), BOT_SLASH_COMMANDS.len());

        let p_cmds = filter_slash_commands("/p");
        assert!(p_cmds.iter().any(|c| c.name == "/play"));
        assert!(p_cmds.iter().any(|c| c.name == "/pause"));
        assert!(!p_cmds.iter().any(|c| c.name == "/stop"));

        assert!(filter_slash_commands("/play skyfall").is_empty());
        assert!(filter_slash_commands("hello").is_empty());
    }

    #[test]
    fn extracts_watch_party_video_ids_from_all_url_forms() {
        assert_eq!(
            extract_watch_party_video_id("dQw4w9WgXcQ"),
            Some("dQw4w9WgXcQ".to_string())
        );
        assert_eq!(
            extract_watch_party_video_id("https://www.youtube.com/watch?v=4xDzrJKXOOY&t=12s"),
            Some("4xDzrJKXOOY".to_string())
        );
        assert_eq!(
            extract_watch_party_video_id("https://youtu.be/jfKfPfyJRdk?si=abc"),
            Some("jfKfPfyJRdk".to_string())
        );
        assert_eq!(
            extract_watch_party_video_id("https://youtube.com/shorts/MV_3Dpw-BRY"),
            Some("MV_3Dpw-BRY".to_string())
        );
        assert_eq!(
            extract_watch_party_video_id("https://www.youtube.com/live/5yx6BWlEVcY?feature=share"),
            Some("5yx6BWlEVcY".to_string())
        );
        assert_eq!(extract_watch_party_video_id("lofi hip hop"), None);
    }

    #[test]
    fn merges_read_states_keeping_newest_timestamps() {
        let mut local = ReadStateSnapshot {
            dm_read_at: HashMap::from([("u1".to_string(), 100), ("u2".to_string(), 500)]),
            channel_read_at: HashMap::from([("c1".to_string(), 200)]),
            updated_at: 500,
        };
        let remote = ReadStateSnapshot {
            dm_read_at: HashMap::from([("u1".to_string(), 300), ("u3".to_string(), 400)]),
            channel_read_at: HashMap::from([("c1".to_string(), 150), ("c2".to_string(), 600)]),
            updated_at: 600,
        };
        let merged = merge_read_states(&local, &remote);
        assert_eq!(merged.dm_read_at.get("u1"), Some(&300));
        assert_eq!(merged.dm_read_at.get("u2"), Some(&500));
        assert_eq!(merged.dm_read_at.get("u3"), Some(&400));
        assert_eq!(merged.channel_read_at.get("c1"), Some(&200));
        assert_eq!(merged.channel_read_at.get("c2"), Some(&600));
        assert_eq!(merged.updated_at, 600);
        assert!(is_timestamp_unread(250, 200));
        assert!(!is_timestamp_unread(200, 200));
        local.updated_at = 700;
        assert_eq!(merge_read_states(&local, &remote).updated_at, 700);
    }
}
