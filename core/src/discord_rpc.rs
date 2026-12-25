use crate::i18n::tr;
use serde_json::json;
use std::io::{Read, Write};
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

#[cfg(unix)]
use std::os::unix::net::UnixStream;

#[cfg(target_os = "windows")]
use std::fs::{File, OpenOptions};

pub const DEFAULT_DISCORD_RPC_CLIENT_ID: &str = "1580652090181685371";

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
    remaining_secs: Option<u64>,
) -> serde_json::Value {
    let mut activity = json!({
        "type": 2,
        "details": details,
        "state": state,
        "assets": {
            "large_text": large_text,
            "small_text": if is_playing { "Playing on Spytify" } else { "Paused" }
        }
    });

    if is_playing {
        if let Some(rem) = remaining_secs.filter(|&r| r > 0) {
            activity["timestamps"] = json!({
                "start": now_secs,
                "end": now_secs.saturating_add(rem),
            });
        } else {
            activity["timestamps"] = json!({ "start": now_secs });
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
                let _ = stream.set_read_timeout(Some(std::time::Duration::from_millis(500)));
                let _ = stream.set_write_timeout(Some(std::time::Duration::from_millis(500)));
                return Some(stream);
            }
        }
    }
    None
}

#[cfg(any(target_os = "windows", unix))]
fn write_frame(
    stream: &mut IpcStream,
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
fn read_frame_drain(stream: &mut IpcStream) -> std::io::Result<()> {
    let mut header = [0u8; 8];
    stream.read_exact(&mut header)?;
    let len = u32::from_le_bytes([header[4], header[5], header[6], header[7]]) as usize;
    if len > 0 && len <= 1024 * 256 {
        let mut buf = vec![0u8; len];
        stream.read_exact(&mut buf)?;
    }
    Ok(())
}

#[cfg(any(target_os = "windows", unix))]
fn ensure_connected<'a>(
    guard: &'a mut Option<DiscordIpcConnection>,
    client_id: &str,
) -> Option<&'a mut DiscordIpcConnection> {
    let needs_reconnect = match guard {
        Some(conn) => conn.client_id != client_id,
        None => true,
    };

    if needs_reconnect {
        *guard = None;
        let mut stream = open_discord_socket()?;
        let handshake = json!({ "v": 1, "client_id": client_id });
        if write_frame(&mut stream, 0, &handshake).is_err() {
            return None;
        }
        let _ = read_frame_drain(&mut stream);
        *guard = Some(DiscordIpcConnection {
            stream,
            client_id: client_id.to_string(),
            nonce: 1,
        });
    }

    guard.as_mut()
}

pub fn update_presence_blocking(
    client_id: &str,
    details: &str,
    state: &str,
    large_text: &str,
    is_playing: bool,
    remaining_secs: Option<u64>,
) -> Result<(), String> {
    let clean_id = client_id.trim();
    let effective_id = if clean_id.is_empty() || clean_id == "1324567890123456789" {
        DEFAULT_DISCORD_RPC_CLIENT_ID
    } else {
        clean_id
    };
    if !is_valid_discord_client_id(effective_id) {
        return Err(tr("Discord Client ID không hợp lệ", "Invalid Discord client ID").to_string());
    }

    #[cfg(any(target_os = "windows", unix))]
    {
        let mut guard = DISCORD_IPC
            .lock()
            .map_err(|_| "Discord IPC lock poisoned".to_string())?;

        let pid = std::process::id();
        let now_secs = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0);
        let activity =
            build_activity_payload(details, state, large_text, is_playing, now_secs, remaining_secs);

        for attempt in 0..2 {
            let Some(conn) = ensure_connected(&mut guard, effective_id) else {
                return Err(tr("Không tìm thấy Discord desktop đang chạy", "The Discord desktop app isn't running").to_string());
            };
            conn.nonce = conn.nonce.wrapping_add(1);
            let frame = json!({
                "cmd": "SET_ACTIVITY",
                "args": { "pid": pid, "activity": activity },
                "nonce": format!("spytify-{}", conn.nonce),
            });
            if write_frame(&mut conn.stream, 1, &frame).is_ok() {
                let _ = read_frame_drain(&mut conn.stream);
                return Ok(());
            }
            *guard = None;
            if attempt == 1 {
                return Err(tr("Gửi cập nhật Discord RPC thất bại", "Couldn't update your Discord status").to_string());
            }
        }
    }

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
        conn.nonce = conn.nonce.wrapping_add(1);
        let pid = std::process::id();
        let frame = json!({
            "cmd": "SET_ACTIVITY",
            "args": { "pid": pid },
            "nonce": format!("spytify-clear-{}", conn.nonce),
        });
        if write_frame(&mut conn.stream, 1, &frame).is_err() {
            *guard = None;
        } else {
            let _ = read_frame_drain(&mut conn.stream);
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
            Some(120),
        );
        assert_eq!(playing["type"], 2);
        assert_eq!(playing["details"], "Nightcall");
        assert_eq!(playing["assets"]["small_text"], "Playing on Spytify");
        assert_eq!(playing["timestamps"]["start"], 1_700_000_000u64);
        assert_eq!(playing["timestamps"]["end"], 1_700_000_120u64);

        let paused = build_activity_payload(
            "Nightcall",
            "by Kavinsky",
            "OutRun",
            false,
            1_700_000_000,
            Some(120),
        );
        assert_eq!(paused["assets"]["small_text"], "Paused");
        assert!(paused.get("timestamps").is_none());
    }
}
