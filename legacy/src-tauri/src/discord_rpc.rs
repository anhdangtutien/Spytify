use serde_json::json;
use std::io::{Read, Write};
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

#[cfg(unix)]
use std::os::unix::net::UnixStream;

#[cfg(target_os = "windows")]
use std::fs::{File, OpenOptions};

#[cfg(target_os = "windows")]
type IpcStream = File;
#[cfg(unix)]
type IpcStream = UnixStream;

const DEFAULT_LARGE_IMAGE_URL: &str = "https://www.spytify.stream/assets/spytify-logo.png";

#[derive(Debug, Clone, PartialEq, Eq, serde::Deserialize, serde::Serialize)]
pub struct DiscordRpcButton {
    pub label: String,
    pub url: String,
}

pub fn sanitize_buttons(raw: Option<&[DiscordRpcButton]>) -> Vec<DiscordRpcButton> {
    let Some(items) = raw else {
        return Vec::new();
    };
    let mut out = Vec::with_capacity(2);
    for item in items {
        if out.len() >= 2 {
            break;
        }
        let label: String = item.label.trim().chars().take(32).collect();
        let url = item.url.trim();
        let lower = url.to_ascii_lowercase();
        if label.is_empty()
            || url.len() > 512
            || !(lower.starts_with("https://") || lower.starts_with("http://"))
        {
            continue;
        }
        out.push(DiscordRpcButton {
            label,
            url: url.to_string(),
        });
    }
    out
}

struct DiscordIpcConnection {
    stream: IpcStream,
    client_id: String,
    nonce: u64,
}

static DISCORD_IPC: Mutex<Option<DiscordIpcConnection>> = Mutex::new(None);

#[cfg(target_os = "windows")]
fn candidate_ipc_streams() -> Vec<IpcStream> {
    let mut out = Vec::new();
    for i in 0..10 {
        let pipe_path = format!(r"\\.\pipe\discord-ipc-{}", i);
        if let Ok(file) = OpenOptions::new().read(true).write(true).open(&pipe_path) {
            out.push(file);
        }
    }
    out
}

#[cfg(unix)]
fn candidate_ipc_streams() -> Vec<IpcStream> {
    let mut out = Vec::new();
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
            let sock_path = format!("{}/discord-ipc-{}", base, i);
            if let Ok(stream) = UnixStream::connect(&sock_path) {
                let _ = stream.set_read_timeout(Some(std::time::Duration::from_millis(500)));
                let _ = stream.set_write_timeout(Some(std::time::Duration::from_millis(500)));
                out.push(stream);
            }
        }
    }
    out
}

#[cfg(not(any(target_os = "windows", unix)))]
fn candidate_ipc_streams() -> Vec<IpcStream> {
    Vec::new()
}

fn write_frame(stream: &mut IpcStream, opcode: u32, payload: &serde_json::Value) -> std::io::Result<()> {
    let body = serde_json::to_vec(payload)
        .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))?;
    let len = body.len() as u32;
    let mut packet = Vec::with_capacity(8 + body.len());
    packet.extend_from_slice(&opcode.to_le_bytes());
    packet.extend_from_slice(&len.to_le_bytes());
    packet.extend_from_slice(&body);
    stream.write_all(&packet)?;
    stream.flush()?;
    Ok(())
}

fn read_frame(stream: &mut IpcStream) -> std::io::Result<(u32, serde_json::Value)> {
    let mut header = [0u8; 8];
    stream.read_exact(&mut header)?;
    let opcode = u32::from_le_bytes([header[0], header[1], header[2], header[3]]);
    let len = u32::from_le_bytes([header[4], header[5], header[6], header[7]]) as usize;
    if len > 1024 * 256 {
        return Err(std::io::Error::new(
            std::io::ErrorKind::InvalidData,
            "Discord IPC frame too large",
        ));
    }
    if len == 0 {
        return Ok((opcode, json!({})));
    }
    let mut buf = vec![0u8; len];
    stream.read_exact(&mut buf)?;
    let val = serde_json::from_slice(&buf).unwrap_or_else(|_| json!({}));
    Ok((opcode, val))
}

pub fn clamp_rpc_field(raw: &str, fallback: &str) -> String {
    let source = if raw.trim().is_empty() {
        fallback.trim()
    } else {
        raw.trim()
    };
    let mut clipped = source.to_string();
    if clipped.len() > 128 {
        let mut end = 128;
        while end > 0 && !clipped.is_char_boundary(end) {
            end -= 1;
        }
        clipped.truncate(end);
    }
    if clipped.chars().count() < 2 {
        clipped.push_str(" •");
    }
    clipped
}

pub fn resolve_large_image(raw: Option<&str>) -> String {
    if let Some(s) = raw {
        let trimmed = s.trim();
        let lower = trimmed.to_ascii_lowercase();
        if (lower.starts_with("https://") || lower.starts_with("http://"))
            && !lower.contains("://127.0.0.1")
            && !lower.contains("://localhost")
            && trimmed.len() <= 256
        {
            return trimmed.to_string();
        }
    }
    DEFAULT_LARGE_IMAGE_URL.to_string()
}

pub fn build_activity_payload(
    details: &str,
    state: &str,
    large_text: &str,
    large_image: Option<&str>,
    is_playing: bool,
    elapsed_secs: Option<u64>,
    remaining_secs: Option<u64>,
    now_secs: u64,
    buttons: Option<&[DiscordRpcButton]>,
) -> serde_json::Value {
    let safe_details = clamp_rpc_field(details, "Spytify Music");
    let safe_state = clamp_rpc_field(state, "Spy Music");
    let safe_large_text = clamp_rpc_field(large_text, "Spytify");
    let safe_large_image = resolve_large_image(large_image);
    let safe_buttons = sanitize_buttons(buttons);

    let mut activity = json!({
        "type": 2,
        "details": safe_details,
        "state": safe_state,
        "assets": {
            "large_image": safe_large_image,
            "large_text": safe_large_text,
            "small_image": DEFAULT_LARGE_IMAGE_URL,
            "small_text": if is_playing { "Playing on Spytify" } else { "Paused on Spytify" }
        }
    });

    if !safe_buttons.is_empty() {
        activity["buttons"] = json!(safe_buttons);
    }

    if is_playing {
        let start = now_secs.saturating_sub(elapsed_secs.unwrap_or(0));
        if let Some(rem) = remaining_secs {
            if rem > 0 {
                activity["timestamps"] = json!({
                    "start": start,
                    "end": now_secs.saturating_add(rem),
                });
            } else {
                activity["timestamps"] = json!({ "start": start });
            }
        } else {
            activity["timestamps"] = json!({ "start": start });
        }
    }

    activity
}

fn connect_and_handshake(client_id: &str) -> Result<DiscordIpcConnection, String> {
    let streams = candidate_ipc_streams();
    if streams.is_empty() {
        return Err("Discord Desktop is not running or IPC pipe is unavailable".to_string());
    }

    let mut last_err = String::from("Failed to complete Discord IPC handshake");
    for mut stream in streams {
        let handshake = json!({
            "v": 1,
            "client_id": client_id,
        });
        if let Err(e) = write_frame(&mut stream, 0, &handshake) {
            last_err = format!("Discord IPC write error: {}", e);
            continue;
        }
        match read_frame(&mut stream) {
            Ok((2, val)) => {
                let msg = val
                    .get("message")
                    .and_then(|v| v.as_str())
                    .unwrap_or("Invalid Client ID or handshake closed");
                last_err = format!("Discord rejected Application ID: {}", msg);
            }
            Ok((1, val)) => {
                if val.get("evt").and_then(|v| v.as_str()) == Some("READY") {
                    return Ok(DiscordIpcConnection {
                        stream,
                        client_id: client_id.to_string(),
                        nonce: 1,
                    });
                }
                let err_msg = val
                    .pointer("/data/message")
                    .and_then(|v| v.as_str())
                    .unwrap_or("Unexpected Discord handshake response");
                last_err = format!("Discord handshake failed: {}", err_msg);
            }
            Ok((_, _)) => {
                last_err = "Unexpected Discord IPC opcode during handshake".to_string();
            }
            Err(e) => {
                last_err = format!("Discord IPC read error: {}", e);
            }
        }
    }

    Err(last_err)
}

fn ensure_connected<'a>(
    guard: &'a mut Option<DiscordIpcConnection>,
    client_id: &str,
) -> Result<&'a mut DiscordIpcConnection, String> {
    let needs_reconnect = match guard {
        Some(conn) => conn.client_id != client_id,
        None => true,
    };

    if needs_reconnect {
        *guard = None;
        let conn = connect_and_handshake(client_id)?;
        *guard = Some(conn);
    }

    guard
        .as_mut()
        .ok_or_else(|| "Discord IPC connection unavailable".to_string())
}

pub fn update_presence_blocking(
    client_id: String,
    details: String,
    state: String,
    large_text: String,
    large_image: Option<String>,
    is_playing: bool,
    elapsed_secs: Option<u64>,
    remaining_secs: Option<u64>,
    buttons: Option<Vec<DiscordRpcButton>>,
) -> Result<String, String> {
    let clean_id = client_id.trim();
    if clean_id.is_empty() {
        return Err("Discord Application ID is empty".to_string());
    }

    let mut guard = DISCORD_IPC
        .lock()
        .map_err(|_| "Discord IPC mutex poisoned".to_string())?;

    let pid = std::process::id();
    let now_secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);

    let activity = build_activity_payload(
        &details,
        &state,
        &large_text,
        large_image.as_deref(),
        is_playing,
        elapsed_secs,
        remaining_secs,
        now_secs,
        buttons.as_deref(),
    );

    for attempt in 0..2 {
        let conn = ensure_connected(&mut guard, clean_id)?;
        conn.nonce = conn.nonce.wrapping_add(1);
        let frame = json!({
            "cmd": "SET_ACTIVITY",
            "args": {
                "pid": pid,
                "activity": activity,
            },
            "nonce": format!("spytify-{}", conn.nonce),
        });
        if write_frame(&mut conn.stream, 1, &frame).is_ok() {
            match read_frame(&mut conn.stream) {
                Ok((2, val)) => {
                    let msg = val
                        .get("message")
                        .and_then(|v| v.as_str())
                        .unwrap_or("Discord closed IPC connection");
                    *guard = None;
                    return Err(format!("Discord closed IPC connection: {}", msg));
                }
                Ok((_, val)) => {
                    if val.get("evt").and_then(|v| v.as_str()) == Some("ERROR") {
                        let msg = val
                            .pointer("/data/message")
                            .and_then(|v| v.as_str())
                            .unwrap_or("Invalid activity");
                        return Err(format!("Discord RPC error: {}", msg));
                    }
                    return Ok("connected".to_string());
                }
                Err(e) => {
                    *guard = None;
                    if attempt == 1 {
                        return Err(format!("Discord IPC read error: {}", e));
                    }
                    continue;
                }
            }
        }
        // Broken pipe (e.g. Discord restarted) -> reset and retry once
        *guard = None;
        if attempt == 1 {
            return Err("Discord IPC write failed after retry".to_string());
        }
    }

    Err("Discord IPC update failed".to_string())
}

pub fn clear_presence_blocking() {
    let mut guard = match DISCORD_IPC.lock() {
        Ok(g) => g,
        Err(_) => return,
    };
    let Some(conn) = guard.as_mut() else {
        return;
    };
    conn.nonce = conn.nonce.wrapping_add(1);
    let pid = std::process::id();
    let frame = json!({
        "cmd": "SET_ACTIVITY",
        "args": {
            "pid": pid,
        },
        "nonce": format!("spytify-clear-{}", conn.nonce),
    });
    if write_frame(&mut conn.stream, 1, &frame).is_err() {
        *guard = None;
    } else if read_frame(&mut conn.stream).is_err() {
        *guard = None;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn clamp_rpc_field_handles_empty_short_and_utf8_boundaries() {
        assert_eq!(clamp_rpc_field("   ", "Spytify Music"), "Spytify Music");
        assert_eq!(clamp_rpc_field("A", "Fallback"), "A •");

        let long_vn = "Bài hát tiếng Việt rất dài ".repeat(10);
        let clipped = clamp_rpc_field(&long_vn, "Fallback");
        assert!(clipped.len() <= 128);
        assert!(std::str::from_utf8(clipped.as_bytes()).is_ok());
    }

    #[test]
    fn resolve_large_image_uses_http_url_or_falls_back_to_spytify_logo() {
        assert_eq!(
            resolve_large_image(Some("https://i.ytimg.com/vi/abc/hqdefault.jpg")),
            "https://i.ytimg.com/vi/abc/hqdefault.jpg"
        );
        assert_eq!(
            resolve_large_image(Some(r"C:\Users\Music\cover.jpg")),
            DEFAULT_LARGE_IMAGE_URL
        );
        assert_eq!(resolve_large_image(None), DEFAULT_LARGE_IMAGE_URL);
    }

    #[test]
    fn build_activity_payload_includes_large_image_and_correct_timestamps() {
        let playing = build_activity_payload(
            "Attention",
            "by Joji",
            "In Tongues",
            Some("https://example.com/cover.png"),
            true,
            Some(30),
            Some(120),
            1_000,
            None,
        );
        assert_eq!(playing["type"], 2);
        assert_eq!(playing["details"], "Attention");
        assert_eq!(playing["state"], "by Joji");
        assert_eq!(playing["assets"]["large_image"], "https://example.com/cover.png");
        assert_eq!(playing["assets"]["small_image"], DEFAULT_LARGE_IMAGE_URL);
        assert_eq!(playing["timestamps"]["start"], 970);
        assert_eq!(playing["timestamps"]["end"], 1120);

        let paused = build_activity_payload(
            "Attention",
            "by Joji",
            "In Tongues",
            None,
            false,
            Some(30),
            Some(120),
            1_000,
            None,
        );
        assert!(paused.get("timestamps").is_none());
        assert_eq!(paused["assets"]["large_image"], DEFAULT_LARGE_IMAGE_URL);
        assert_eq!(paused["assets"]["small_text"], "Paused on Spytify");
    }

    #[test]
    fn sanitize_buttons_enforces_http_max_two_and_label_limit() {
        let long_label = "Nghe chung nhạc trên Spytify ngay bây giờ nhé bạn";
        let inputs = vec![
            DiscordRpcButton {
                label: "Bad scheme".to_string(),
                url: "spytify://listen?s=yt&id=abc".to_string(),
            },
            DiscordRpcButton {
                label: "Javascript".to_string(),
                url: "javascript:alert(1)".to_string(),
            },
            DiscordRpcButton {
                label: long_label.to_string(),
                url: "https://www.spytify.stream/listen.html?s=yt&id=dQw4w9WgXcQ".to_string(),
            },
            DiscordRpcButton {
                label: "Tải Spytify".to_string(),
                url: "https://www.spytify.stream/#download".to_string(),
            },
            DiscordRpcButton {
                label: "Extra third button".to_string(),
                url: "https://www.spytify.stream".to_string(),
            },
        ];

        let sanitized = sanitize_buttons(Some(&inputs));
        assert_eq!(sanitized.len(), 2);
        assert_eq!(sanitized[0].label.chars().count(), 32);
        assert_eq!(
            sanitized[0].url,
            "https://www.spytify.stream/listen.html?s=yt&id=dQw4w9WgXcQ"
        );
        assert_eq!(sanitized[1].label, "Tải Spytify");
        assert_eq!(sanitized[1].url, "https://www.spytify.stream/#download");

        let payload = build_activity_payload(
            "PIXELATED KISSES",
            "by Joji",
            "Joji Mix",
            None,
            true,
            Some(24),
            Some(87),
            1_000,
            Some(&inputs),
        );
        let btns = payload["buttons"].as_array().expect("buttons array");
        assert_eq!(btns.len(), 2);
    }
}
