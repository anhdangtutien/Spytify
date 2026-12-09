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

struct DiscordIpcConnection {
    stream: IpcStream,
    client_id: String,
    nonce: u64,
}

static DISCORD_IPC: Mutex<Option<DiscordIpcConnection>> = Mutex::new(None);

#[cfg(target_os = "windows")]
fn open_discord_socket() -> Option<IpcStream> {
    for i in 0..10 {
        let pipe_path = format!(r"\\.\pipe\discord-ipc-{}", i);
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
            let sock_path = format!("{}/discord-ipc-{}", base, i);
            if let Ok(stream) = UnixStream::connect(&sock_path) {
                let _ = stream.set_read_timeout(Some(std::time::Duration::from_millis(500)));
                let _ = stream.set_write_timeout(Some(std::time::Duration::from_millis(500)));
                return Some(stream);
            }
        }
    }
    None
}

#[cfg(not(any(target_os = "windows", unix)))]
fn open_discord_socket() -> Option<IpcStream> {
    None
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
        let handshake = json!({
            "v": 1,
            "client_id": client_id,
        });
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
    client_id: String,
    details: String,
    state: String,
    large_text: String,
    is_playing: bool,
    remaining_secs: Option<u64>,
) {
    let clean_id = client_id.trim();
    if clean_id.is_empty() {
        return;
    }

    let mut guard = match DISCORD_IPC.lock() {
        Ok(g) => g,
        Err(_) => return,
    };

    let pid = std::process::id();
    let now_secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);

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
        if let Some(rem) = remaining_secs {
            if rem > 0 {
                activity["timestamps"] = json!({
                    "start": now_secs,
                    "end": now_secs.saturating_add(rem),
                });
            } else {
                activity["timestamps"] = json!({ "start": now_secs });
            }
        } else {
            activity["timestamps"] = json!({ "start": now_secs });
        }
    }

    for attempt in 0..2 {
        let Some(conn) = ensure_connected(&mut guard, clean_id) else {
            return;
        };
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
            let _ = read_frame_drain(&mut conn.stream);
            return;
        }
        // Broken pipe (e.g. Discord restarted) -> reset and retry once
        *guard = None;
        if attempt == 1 {
            return;
        }
    }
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
    } else {
        let _ = read_frame_drain(&mut conn.stream);
    }
}
