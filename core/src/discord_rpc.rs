use crate::i18n::tr;
use crate::tr_format;
use serde_json::json;
use std::io::{Read, Write};
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

#[cfg(unix)]
use std::os::unix::net::UnixStream;

#[cfg(target_os = "windows")]
use std::fs::{File, OpenOptions};

pub const DEFAULT_DISCORD_RPC_CLIENT_ID: &str = "1580652090181685371";

/// ID giả mà các bản trước đã lưu vào file cài đặt. Discord từ chối chúng.
const PLACEHOLDER_CLIENT_IDS: [&str; 2] = ["1580652090123456789", "1324567890123456789"];

const OP_HANDSHAKE: u32 = 0;
const OP_FRAME: u32 = 1;
const OP_CLOSE: u32 = 2;
const OP_PING: u32 = 3;
const OP_PONG: u32 = 4;
const MAX_FRAME_LEN: usize = 256 * 1024;

/// Trả về ID đã lưu, hoặc ID của Spytify nếu ID đó trống hay là ID giả.
pub fn resolve_client_id(raw: &str) -> &str {
    let id = raw.trim();
    if id.is_empty() || PLACEHOLDER_CLIENT_IDS.contains(&id) {
        DEFAULT_DISCORD_RPC_CLIENT_ID
    } else {
        id
    }
}

/// Discord từ chối cả hoạt động khi một dòng chữ ngắn hơn 2 hoặc dài hơn 128 ký tự.
fn fit_activity_text(raw: &str) -> String {
    let mut units = 0;
    let mut text: String = raw
        .trim()
        .chars()
        .take_while(|c| {
            units += c.len_utf16();
            units <= 128
        })
        .collect();
    while text.encode_utf16().count() < 2 {
        text.push('\u{200b}');
    }
    text
}

#[cfg(target_os = "windows")]
type IpcStream = File;
#[cfg(unix)]
type IpcStream = UnixStream;

#[cfg(any(target_os = "windows", unix))]
struct DiscordIpcConnection {
    stream: IpcStream,
    client_id: String,
    nonce: u64,
}

#[cfg(any(target_os = "windows", unix))]
static DISCORD_IPC: Mutex<Option<DiscordIpcConnection>> = Mutex::new(None);

pub fn is_valid_discord_client_id(raw: &str) -> bool {
    let trimmed = raw.trim();
    (15..=22).contains(&trimmed.len()) && trimmed.bytes().all(|b| b.is_ascii_digit())
}

pub fn build_activity_payload(
    details: &str,
    state: &str,
    large_text: &str,
    is_playing: bool,
    now_secs: u64,
    elapsed_secs: u64,
    remaining_secs: Option<u64>,
) -> serde_json::Value {
    let mut activity = json!({
        "type": 2,
        "details": fit_activity_text(details),
        "state": fit_activity_text(state),
        "assets": {
            "large_text": fit_activity_text(large_text),
            "small_text": if is_playing { "Playing on Spytify" } else { "Paused" }
        }
    });

    if is_playing {
        let start = now_secs.saturating_sub(elapsed_secs);
        if let Some(rem) = remaining_secs.filter(|&r| r > 0) {
            activity["timestamps"] = json!({
                "start": start,
                "end": now_secs.saturating_add(rem),
            });
        } else {
            activity["timestamps"] = json!({ "start": start });
        }
    }

    activity
}

#[cfg(target_os = "windows")]
fn open_discord_socket() -> Option<IpcStream> {
    for i in 0..10 {
        let pipe_path = format!(r"\\.\pipe\discord-ipc-{i}");
        if let Ok(file) = OpenOptions::new().read(true).write(true).open(&pipe_path) {
            return Some(file);
        }
    }
    None
}

#[cfg(unix)]
fn open_discord_socket() -> Option<IpcStream> {
    let dirs = [
        std::env::var("XDG_RUNTIME_DIR").ok(),
        std::env::var("TMPDIR").ok(),
        std::env::var("TMP").ok(),
        std::env::var("TEMP").ok(),
        Some("/tmp".to_string()),
    ];
    for dir in dirs.into_iter().flatten() {
        let base = dir.trim_end_matches('/');
        for i in 0..10 {
            let sock_path = format!("{base}/discord-ipc-{i}");
            if let Ok(stream) = UnixStream::connect(&sock_path) {
                let _ = stream.set_read_timeout(Some(std::time::Duration::from_secs(2)));
                let _ = stream.set_write_timeout(Some(std::time::Duration::from_secs(2)));
                return Some(stream);
            }
        }
    }
    None
}

#[cfg(any(target_os = "windows", unix))]
fn write_frame(
    stream: &mut impl Write,
    opcode: u32,
    payload: &serde_json::Value,
) -> std::io::Result<()> {
    let body = serde_json::to_vec(payload)
        .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))?;
    let len = body.len() as u32;
    let mut packet = Vec::with_capacity(8 + body.len());
    packet.extend_from_slice(&opcode.to_le_bytes());
    packet.extend_from_slice(&len.to_le_bytes());
    packet.extend_from_slice(&body);
    stream.write_all(&packet)?;
    stream.flush()
}

#[cfg(any(target_os = "windows", unix))]
fn read_frame(stream: &mut impl Read) -> std::io::Result<(u32, serde_json::Value)> {
    let mut header = [0u8; 8];
    stream.read_exact(&mut header)?;
    let [o0, o1, o2, o3, l0, l1, l2, l3] = header;
    let len = u32::from_le_bytes([l0, l1, l2, l3]) as usize;
    if len > MAX_FRAME_LEN {
        return Err(std::io::ErrorKind::InvalidData.into());
    }
    let mut body = vec![0u8; len];
    stream.read_exact(&mut body)?;
    let payload = serde_json::from_slice(&body).unwrap_or_default();
    Ok((u32::from_le_bytes([o0, o1, o2, o3]), payload))
}

#[cfg(any(target_os = "windows", unix))]
enum IpcError {
    /// Mất kết nối, có thể nối lại.
    Io(std::io::Error),
    /// Discord đã trả lời và từ chối, gửi lại cũng vô ích.
    Rejected(String),
}

#[cfg(any(target_os = "windows", unix))]
impl From<std::io::Error> for IpcError {
    fn from(error: std::io::Error) -> Self {
        Self::Io(error)
    }
}

#[cfg(any(target_os = "windows", unix))]
fn rejection(payload: &serde_json::Value) -> IpcError {
    let message = payload["data"]["message"]
        .as_str()
        .or_else(|| payload["message"].as_str())
        .unwrap_or("unknown error");
    IpcError::Rejected(message.to_string())
}

/// Đọc đến khi gặp câu trả lời mang `nonce`, hoặc READY của lúc bắt tay khi là `None`.
#[cfg(any(target_os = "windows", unix))]
fn read_reply(stream: &mut (impl Read + Write), nonce: Option<&str>) -> Result<(), IpcError> {
    loop {
        let (opcode, payload) = read_frame(stream)?;
        match opcode {
            OP_CLOSE => return Err(rejection(&payload)),
            OP_PING => write_frame(stream, OP_PONG, &payload)?,
            OP_FRAME if payload["nonce"].as_str() == nonce => {
                return if payload["evt"] == "ERROR" {
                    Err(rejection(&payload))
                } else {
                    Ok(())
                };
            }
            _ => {}
        }
    }
}

#[cfg(any(target_os = "windows", unix))]
fn handshake(stream: &mut (impl Read + Write), client_id: &str) -> Result<(), IpcError> {
    write_frame(stream, OP_HANDSHAKE, &json!({ "v": 1, "client_id": client_id }))?;
    read_reply(stream, None)
}

#[cfg(any(target_os = "windows", unix))]
fn set_activity(
    stream: &mut (impl Read + Write),
    nonce: u64,
    activity: Option<&serde_json::Value>,
) -> Result<(), IpcError> {
    let nonce = format!("spytify-{nonce}");
    let mut args = json!({ "pid": std::process::id() });
    if let Some(activity) = activity {
        args["activity"] = activity.clone();
    }
    let frame = json!({ "cmd": "SET_ACTIVITY", "args": args, "nonce": nonce });
    write_frame(stream, OP_FRAME, &frame)?;
    match read_reply(stream, Some(&nonce)) {
        // Discord trả lời chậm: lệnh đã gửi đi, ngắt kết nối sẽ làm mất trạng thái.
        Err(IpcError::Io(e))
            if matches!(
                e.kind(),
                std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut
            ) =>
        {
            Ok(())
        }
        result => result,
    }
}

#[cfg(any(target_os = "windows", unix))]
fn rejected_message(reason: &str) -> String {
    tr_format!("Discord từ chối: {reason}", "Discord refused: {reason}")
}

#[cfg(any(target_os = "windows", unix))]
fn connect(client_id: &str) -> Result<DiscordIpcConnection, String> {
    let not_running = || {
        tr(
            "Không tìm thấy Discord desktop đang chạy",
            "The Discord desktop app isn't running",
        )
        .to_string()
    };
    let mut stream = open_discord_socket().ok_or_else(not_running)?;
    handshake(&mut stream, client_id).map_err(|error| match error {
        IpcError::Io(_) => not_running(),
        IpcError::Rejected(reason) => rejected_message(&reason),
    })?;
    Ok(DiscordIpcConnection {
        stream,
        client_id: client_id.to_string(),
        nonce: 0,
    })
}

pub fn update_presence_blocking(
    client_id: &str,
    details: &str,
    state: &str,
    large_text: &str,
    is_playing: bool,
    elapsed_secs: u64,
    remaining_secs: Option<u64>,
) -> Result<(), String> {
    let effective_id = resolve_client_id(client_id);
    if !is_valid_discord_client_id(effective_id) {
        return Err(tr("Discord Client ID không hợp lệ", "Invalid Discord client ID").to_string());
    }

    #[cfg(any(target_os = "windows", unix))]
    {
        let mut guard = DISCORD_IPC
            .lock()
            .map_err(|_| "Discord IPC lock poisoned".to_string())?;

        let now_secs = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0);
        let activity =
            build_activity_payload(details, state, large_text, is_playing, now_secs, elapsed_secs, remaining_secs);

        // Kết nối cũ có thể đã chết vì Discord khởi động lại, nên thử thêm một lần.
        for _ in 0..2 {
            let mut conn = match guard.take() {
                Some(conn) if conn.client_id == effective_id => conn,
                _ => connect(effective_id)?,
            };
            conn.nonce += 1;
            match set_activity(&mut conn.stream, conn.nonce, Some(&activity)) {
                Ok(()) => {
                    *guard = Some(conn);
                    return Ok(());
                }
                Err(IpcError::Rejected(reason)) => return Err(rejected_message(&reason)),
                Err(IpcError::Io(_)) => {}
            }
        }
        Err(tr("Gửi cập nhật Discord RPC thất bại", "Couldn't update your Discord status").to_string())
    }

    #[cfg(not(any(target_os = "windows", unix)))]
    Ok(())
}

pub fn clear_presence_blocking() {
    #[cfg(any(target_os = "windows", unix))]
    {
        let Ok(mut guard) = DISCORD_IPC.lock() else {
            return;
        };
        let Some(conn) = guard.as_mut() else {
            return;
        };
        conn.nonce += 1;
        if set_activity(&mut conn.stream, conn.nonce, None).is_err() {
            *guard = None;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validates_discord_client_id_format() {
        assert!(is_valid_discord_client_id(DEFAULT_DISCORD_RPC_CLIENT_ID));
        assert!(is_valid_discord_client_id("  123456789012345  "));
        assert!(!is_valid_discord_client_id("12345"));
        assert!(!is_valid_discord_client_id("12345678901234a"));
        assert!(!is_valid_discord_client_id("12345678901234567890123"));
    }

    #[test]
    fn builds_listening_activity_payload_with_timestamps() {
        let playing = build_activity_payload(
            "Nightcall",
            "by Kavinsky",
            "OutRun",
            true,
            1_700_000_000,
            30,
            Some(120),
        );
        assert_eq!(playing["type"], 2);
        assert_eq!(playing["details"], "Nightcall");
        assert_eq!(playing["assets"]["small_text"], "Playing on Spytify");
        assert_eq!(playing["timestamps"]["start"], 1_699_999_970u64);
        assert_eq!(playing["timestamps"]["end"], 1_700_000_120u64);

        let paused = build_activity_payload(
            "Nightcall",
            "by Kavinsky",
            "OutRun",
            false,
            1_700_000_000,
            30,
            Some(120),
        );
        assert_eq!(paused["assets"]["small_text"], "Paused");
        assert!(paused.get("timestamps").is_none());
    }

    #[test]
    fn placeholder_ids_resolve_to_the_real_app() {
        for raw in ["", " ", "1580652090123456789", "1324567890123456789"] {
            assert_eq!(resolve_client_id(raw), DEFAULT_DISCORD_RPC_CLIENT_ID);
        }
        assert_eq!(resolve_client_id(" 123456789012345678 "), "123456789012345678");
    }

    #[test]
    fn activity_text_fits_discord_limits() {
        assert_eq!(fit_activity_text("7").chars().count(), 2);
        assert_eq!(fit_activity_text("Nightcall"), "Nightcall");
        assert_eq!(fit_activity_text(&"ữ".repeat(200)).chars().count(), 128);
        assert_eq!(fit_activity_text(&"🎵".repeat(200)).encode_utf16().count(), 128);
    }

    #[cfg(unix)]
    #[test]
    fn handshake_reports_a_rejected_client_id() {
        let (mut app, mut discord) = UnixStream::pair().unwrap();
        let reply = json!({ "code": 4000, "message": "Invalid Client ID" });
        write_frame(&mut discord, OP_CLOSE, &reply).unwrap();
        let result = handshake(&mut app, "1580652090123456789");
        assert!(matches!(result, Err(IpcError::Rejected(m)) if m == "Invalid Client ID"));
    }

    #[cfg(unix)]
    #[test]
    fn set_activity_answers_pings_and_waits_for_its_own_reply() {
        let (mut app, mut discord) = UnixStream::pair().unwrap();
        write_frame(&mut discord, OP_PING, &json!({})).unwrap();
        write_frame(&mut discord, OP_FRAME, &json!({ "nonce": "spytify-6" })).unwrap();
        write_frame(
            &mut discord,
            OP_FRAME,
            &json!({ "nonce": "spytify-7", "evt": "ERROR", "data": { "message": "bad" } }),
        )
        .unwrap();
        let result = set_activity(&mut app, 7, Some(&json!({ "type": 2 })));
        assert!(matches!(result, Err(IpcError::Rejected(m)) if m == "bad"));

        let (opcode, sent) = read_frame(&mut discord).unwrap();
        assert_eq!((opcode, &sent["cmd"]), (OP_FRAME, &json!("SET_ACTIVITY")));
        assert_eq!(read_frame(&mut discord).unwrap().0, OP_PONG);
    }
}
