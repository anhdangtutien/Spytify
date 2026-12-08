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
    pub created_at: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OnlinePeer {
    pub id: String,
    pub username: String,
    pub display_name: String,
    pub status: String,
    pub listening: Option<String>,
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
    SetListening(Option<String>),
    SetVoiceState {
        server_id: String,
        channel_id: String,
        muted: bool,
    },
    LeaveVoice {
        server_id: String,
    },
    Shutdown,
}

#[derive(Debug, Clone)]
pub enum RtEvent {
    #[allow(dead_code)]
    ConnectionState(bool, String),
    PeerPresence(OnlinePeer),
    IncomingMessage(SpyJamMessage),
    MemberLeft {
        server_id: String,
        member_id: String,
    },
    VoicePeerUpdate(VoicePeer),
    VoicePeerLeft {
        user_id: String,
    },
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

            Some(RtEvent::PeerPresence(OnlinePeer {
                id,
                username,
                display_name,
                status,
                listening,
                last_seen_ms: now,
            }))
        }
        "new_message" => {
            let msg: SpyJamMessage = serde_json::from_value(payload.clone()).ok()?;
            Some(RtEvent::IncomingMessage(msg))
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
    let body = json!({
        "id": msg.id,
        "server_id": msg.server_id,
        "channel_id": msg.channel_id,
        "sender_id": msg.sender_id,
        "sender_username": msg.sender_username,
        "sender_display_name": msg.sender_display_name,
        "content": msg.content,
    });
    let resp = client
        .post(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .header("Prefer", "return=minimal")
        .json(&body)
        .send()
        .await
        .map_err(|e| format!("Gửi tin nhắn thất bại: {e}"))?;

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
        "{}/rest/v1/spytify_direct_messages?select=id,room_id,sender_id,receiver_id,sender_username,sender_display_name,content,created_at&room_id=eq.{room_id}&order=sent_at.desc&limit={}",
        cfg.supabase_url,
        limit.clamp(1, 100)
    );
    let resp = client
        .get(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .send()
        .await
        .map_err(|e| format!("Lỗi tải DM: {e}"))?;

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

pub async fn post_dm_message(
    cfg: FerrumCloudConfig,
    msg: &SpyJamDmMessage,
) -> Result<(), String> {
    if !cfg.is_supabase_ready() {
        return Err("Chưa cấu hình Supabase".to_string());
    }
    let client = build_supabase_client()?;
    let url = format!("{}/rest/v1/spytify_direct_messages", cfg.supabase_url);
    let body = json!({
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
    let resp = client
        .post(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .header("Prefer", "return=minimal")
        .json(&body)
        .send()
        .await
        .map_err(|e| format!("Gửi DM thất bại: {e}"))?;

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

    pub fn set_listening(&self, listening: Option<String>) {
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
    user_id: String,
    username: String,
    display_name: String,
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
    let mut current_listening: Option<String> = None;
    let mut voice_state: Option<(String, String, bool)> = None;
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
                        Some(RtCommand::SendChatBroadcast(_)) => {}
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

        let presence_payload = build_presence_payload(
            &user_id,
            &username,
            &display_name,
            "online",
            current_listening.as_deref(),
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
                        current_listening.as_deref(),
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
                                current_listening.as_deref(),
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
    listening: Option<&str>,
) -> Value {
    json!({
        "id": user_id,
        "username": username,
        "display_name": display_name,
        "status": status,
        "listening": listening,
    })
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
                    "listening":"Nightcall — Kavinsky"
                }
            },
            "ref":null
        }"#;
        match parse_phoenix_frame(presence_raw).expect("should parse presence") {
            RtEvent::PeerPresence(p) => {
                assert_eq!(p.id, "usr_abc");
                assert_eq!(p.username, "minhtriet");
                assert_eq!(p.listening.as_deref(), Some("Nightcall — Kavinsky"));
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
}
