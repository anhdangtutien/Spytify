use base64::Engine;
use std::collections::HashSet;
use std::net::IpAddr;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, OnceLock};
use tokio::io::{AsyncReadExt, AsyncSeekExt, AsyncWriteExt};
use tokio::net::TcpListener;

static PROXY_RUNNING: AtomicBool = AtomicBool::new(false);
pub const PROXY_PORT: u16 = 45455;

static PROXY_TOKEN: OnceLock<String> = OnceLock::new();
static ALLOWED_AUDIO_ROOTS: OnceLock<Mutex<Vec<PathBuf>>> = OnceLock::new();
static ALLOWED_AUDIO_FILES: OnceLock<Mutex<HashSet<PathBuf>>> = OnceLock::new();

pub fn get_cover_cache_dir() -> PathBuf {
    std::env::var("LOCALAPPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(|_| {
            std::env::var("APPDATA")
                .map(PathBuf::from)
                .unwrap_or_else(|_| std::env::temp_dir())
        })
        .join("Spytify")
        .join("covers")
}

pub fn is_valid_cover_filename(name: &str) -> bool {
    let trimmed = name.trim();
    if trimmed.is_empty() || trimmed.len() > 40 || trimmed.contains('/') || trimmed.contains('\\') || trimmed.contains("..") {
        return false;
    }
    let Some((stem, ext)) = trimmed.rsplit_once('.') else {
        return false;
    };
    let valid_ext = matches!(ext, "jpg" | "png" | "webp");
    let valid_stem = (16..=32).contains(&stem.len())
        && stem
            .chars()
            .all(|c| matches!(c, '0'..='9' | 'a'..='f'));
    valid_ext && valid_stem
}

pub fn get_local_cover_url(filename: &str) -> String {
    format!("http://127.0.0.1:{}/cover/{}", PROXY_PORT, filename)
}

pub fn prune_cover_cache_in_dir(dir: &Path, max_files: usize, max_bytes: u64) -> u64 {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return 0;
    };

    let mut files: Vec<(PathBuf, u64, std::time::SystemTime)> = Vec::new();
    let mut total_bytes: u64 = 0;

    for entry in entries.flatten() {
        let path = entry.path();
        if !path.is_file() {
            continue;
        }
        let Some(name) = path.file_name().and_then(|s| s.to_str()) else {
            continue;
        };
        if !is_valid_cover_filename(name) {
            continue;
        }
        let Ok(meta) = entry.metadata() else {
            continue;
        };
        let len = meta.len();
        let modified = meta.modified().unwrap_or(std::time::SystemTime::UNIX_EPOCH);
        total_bytes = total_bytes.saturating_add(len);
        files.push((path, len, modified));
    }

    if files.len() <= max_files && total_bytes <= max_bytes {
        return 0;
    }

    // Evict oldest modified files first
    files.sort_by_key(|item| item.2);
    let mut remaining_files = files.len();
    let mut removed: u64 = 0;

    for (path, len, _) in files {
        if remaining_files <= max_files && total_bytes <= max_bytes {
            break;
        }
        if std::fs::remove_file(&path).is_ok() {
            remaining_files = remaining_files.saturating_sub(1);
            total_bytes = total_bytes.saturating_sub(len);
            removed += 1;
        }
    }

    removed
}

pub fn prune_cover_cache(max_files: usize, max_bytes: u64) -> u64 {
    prune_cover_cache_in_dir(&get_cover_cache_dir(), max_files, max_bytes)
}

pub fn get_proxy_token() -> &'static str {
    PROXY_TOKEN
        .get_or_init(|| {
            format!(
                "{}{}",
                uuid::Uuid::new_v4().simple(),
                uuid::Uuid::new_v4().simple()
            )
        })
        .as_str()
}

fn roots_store() -> &'static Mutex<Vec<PathBuf>> {
    ALLOWED_AUDIO_ROOTS.get_or_init(|| Mutex::new(Vec::new()))
}

fn files_store() -> &'static Mutex<HashSet<PathBuf>> {
    ALLOWED_AUDIO_FILES.get_or_init(|| Mutex::new(HashSet::new()))
}

pub fn register_allowed_audio_root<P: AsRef<Path>>(dir: P) {
    let p = dir.as_ref();
    if let Ok(canon) = std::fs::canonicalize(p) {
        if canon.is_dir() {
            if let Ok(mut list) = roots_store().lock() {
                if !list.contains(&canon) {
                    list.push(canon);
                }
            }
        }
    }
}

pub fn register_allowed_audio_file<P: AsRef<Path>>(file: P) {
    let p = file.as_ref();
    if !is_allowed_audio_extension(p) {
        return;
    }
    if let Ok(canon) = std::fs::canonicalize(p) {
        if canon.is_file() {
            if let Ok(mut set) = files_store().lock() {
                set.insert(canon.clone());
            }
            if let Some(parent) = canon.parent() {
                register_allowed_audio_root(parent);
            }
        }
    }
}

fn constant_time_eq(a: &str, b: &str) -> bool {
    let ab = a.as_bytes();
    let bb = b.as_bytes();
    if ab.len() != bb.len() || ab.is_empty() {
        return false;
    }
    let mut diff: u8 = 0;
    for (&x, &y) in ab.iter().zip(bb.iter()) {
        diff |= x ^ y;
    }
    diff == 0
}

pub fn is_allowed_audio_extension(path: &Path) -> bool {
    let Some(ext) = path.extension().and_then(|s| s.to_str()) else {
        return false;
    };
    matches!(
        ext.to_ascii_lowercase().as_str(),
        "mp3" | "flac" | "wav" | "m4a" | "ogg" | "aac" | "opus" | "wma" | "webm" | "mp4"
    )
}

fn is_allowed_local_audio_path(raw: &str) -> Option<PathBuf> {
    let trimmed = raw.trim();
    if trimmed.is_empty() || trimmed.starts_with(r"\\") || trimmed.starts_with("//") {
        return None;
    }
    let candidate = Path::new(trimmed);
    if !is_allowed_audio_extension(candidate) {
        return None;
    }
    let canon = std::fs::canonicalize(candidate).ok()?;
    if !canon.is_file() || !is_allowed_audio_extension(&canon) {
        return None;
    }

    if let Ok(set) = files_store().lock() {
        if set.contains(&canon) {
            return Some(canon);
        }
    }
    if let Ok(roots) = roots_store().lock() {
        if roots.iter().any(|root| canon.starts_with(root)) {
            return Some(canon);
        }
    }
    None
}

pub fn percent_decode(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out: Vec<u8> = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(hex_str) = std::str::from_utf8(&bytes[i + 1..i + 3]) {
                if let Ok(val) = u8::from_str_radix(hex_str, 16) {
                    out.push(val);
                    i += 3;
                    continue;
                }
            }
        } else if bytes[i] == b'+' {
            out.push(b' ');
            i += 1;
            continue;
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).to_string()
}

pub fn extract_and_verify_token<'a>(
    uri: &'a str,
    header_token: Option<&str>,
    expected_token: &str,
) -> Option<String> {
    // 1. Path-prefix token: /t/<token>/local?... or /t/<token>/stream?...
    if let Some(after_prefix) = uri.strip_prefix("/t/") {
        if let Some(slash_idx) = after_prefix.find('/') {
            let token_part = &after_prefix[..slash_idx];
            let stripped_uri = &after_prefix[slash_idx..];
            if constant_time_eq(token_part, expected_token) {
                return Some(stripped_uri.to_string());
            }
        }
    }

    // 2. X-Spytify-Token HTTP header
    if let Some(htok) = header_token {
        if constant_time_eq(htok.trim(), expected_token) {
            return Some(uri.to_string());
        }
    }

    // 3. Query param token=<token>
    if let Some(q_idx) = uri.find('?') {
        let query = &uri[q_idx + 1..];
        for param in query.split('&') {
            if let Some(eq_idx) = param.find('=') {
                if &param[..eq_idx] == "token" && constant_time_eq(&param[eq_idx + 1..], expected_token) {
                    return Some(uri.to_string());
                }
            }
        }
    }

    None
}

pub fn is_allowed_upstream_stream_url(raw: &str) -> bool {
    let Ok(parsed) = reqwest::Url::parse(raw.trim()) else {
        return false;
    };
    if parsed.scheme() != "https" {
        return false;
    }
    let Some(host) = parsed.host_str() else {
        return false;
    };
    let lower = host.to_ascii_lowercase();
    if lower == "localhost"
        || lower.ends_with(".localhost")
        || lower.ends_with(".local")
        || lower.ends_with(".internal")
        || lower.parse::<IpAddr>().is_ok()
    {
        return false;
    }

    // Must be a multi-label public domain
    let labels: Vec<&str> = lower.split('.').collect();
    if labels.len() < 2 || labels.iter().any(|l| l.is_empty()) {
        return false;
    }
    let tld = labels.last().copied().unwrap_or("");
    if tld.len() < 2 || tld.chars().all(|c| c.is_ascii_digit()) {
        return false;
    }

    true
}

/// Returns the machine's primary local LAN IP address (e.g. 192.168.1.15).
pub fn get_local_ip() -> Option<String> {
    let socket = std::net::UdpSocket::bind("0.0.0.0:0").ok()?;
    socket.connect("8.8.8.8:80").ok()?;
    socket.local_addr().ok().map(|addr| addr.ip().to_string())
}

/// Starts the authenticated LAN & Local Audio Streaming Server on `0.0.0.0:45455`.
/// Requires the per-session cryptographic token and restricts `/local` strictly to scanned/loaded audio files.
pub fn start_audio_proxy() {
    let _ = get_proxy_token();
    if PROXY_RUNNING.swap(true, Ordering::SeqCst) {
        return;
    }

    tauri::async_runtime::spawn(async move {
        let addr = format!("0.0.0.0:{}", PROXY_PORT);
        let listener = match TcpListener::bind(&addr).await {
            Ok(l) => {
                let local_ip = get_local_ip().unwrap_or_else(|| "127.0.0.1".to_string());
                println!(
                    "[Spytify Server] Authenticated HTTP Audio Stream Server ready at http://{}:{}",
                    local_ip, PROXY_PORT
                );
                l
            }
            Err(e) => {
                eprintln!("[Spytify Server] Failed to bind 0.0.0.0:{}: {}", PROXY_PORT, e);
                PROXY_RUNNING.store(false, Ordering::SeqCst);
                return;
            }
        };

        let client = reqwest::Client::builder()
            .timeout(std::time::Duration::from_secs(60))
            .build()
            .unwrap_or_default();

        loop {
            match listener.accept().await {
                Ok((mut socket, _)) => {
                    let client = client.clone();
                    tokio::spawn(async move {
                        let _ = handle_socket(&mut socket, client).await;
                    });
                }
                Err(e) => {
                    eprintln!("[Spytify Server] Accept error: {}", e);
                }
            }
        }
    });
}

/// Formats a direct stream URL into a CORS-safe local proxy URL scoped with the session token.
pub fn get_cors_proxy_url(direct_url: &str) -> String {
    let token = get_proxy_token();
    let b64 = base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(direct_url.as_bytes());
    format!("http://127.0.0.1:{}/t/{}/stream?b64={}", PROXY_PORT, token, b64)
}

/// Formats a stream URL suitable for LAN streaming to paired mobile devices.
pub fn get_lan_stream_url(direct_url: &str) -> String {
    let ip = get_local_ip().unwrap_or_else(|| "127.0.0.1".to_string());
    let token = get_proxy_token();
    let b64 = base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(direct_url.as_bytes());
    format!("http://{}:{}/t/{}/stream?b64={}", ip, PROXY_PORT, token, b64)
}

/// Base LAN stream URL embedding the per-session proxy token so paired devices can append `/local?path=...`.
pub fn get_lan_stream_base_url() -> Option<String> {
    let ip = get_local_ip()?;
    let token = get_proxy_token();
    Some(format!("http://{}:{}/t/{}", ip, PROXY_PORT, token))
}

async fn handle_socket(
    socket: &mut tokio::net::TcpStream,
    client: reqwest::Client,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let mut buf = [0u8; 4096];
    let n = socket.read(&mut buf).await?;
    if n == 0 {
        return Ok(());
    }

    let request_str = String::from_utf8_lossy(&buf[..n]);
    let mut lines = request_str.lines();
    let first_line = match lines.next() {
        Some(l) => l,
        None => return Ok(()),
    };

    let parts: Vec<&str> = first_line.split_whitespace().collect();
    if parts.len() < 2 {
        return Ok(());
    }

    let method = parts[0];
    let raw_uri = parts[1];

    // Handle CORS preflight
    if method == "OPTIONS" {
        let response = "HTTP/1.1 204 No Content\r\n\
            Access-Control-Allow-Origin: *\r\n\
            Access-Control-Allow-Methods: GET, HEAD, OPTIONS\r\n\
            Access-Control-Allow-Headers: *\r\n\
            Access-Control-Max-Age: 86400\r\n\
            Connection: close\r\n\r\n";
        socket.write_all(response.as_bytes()).await?;
        return Ok(());
    }

    if method != "GET" && method != "HEAD" {
        let response = "HTTP/1.1 405 Method Not Allowed\r\n\
            Access-Control-Allow-Origin: *\r\n\
            Connection: close\r\n\r\n";
        socket.write_all(response.as_bytes()).await?;
        return Ok(());
    }

    let mut range_header: Option<String> = None;
    let mut header_token: Option<String> = None;
    for line in lines {
        let lower = line.to_lowercase();
        if lower.starts_with("range:") {
            if let Some(idx) = line.find(':') {
                range_header = Some(line[idx + 1..].trim().to_string());
            }
        } else if lower.starts_with("x-spytify-token:") {
            if let Some(idx) = line.find(':') {
                header_token = Some(line[idx + 1..].trim().to_string());
            }
        }
    }

    // Route 0: Local loopback-only cached album cover art (/cover/<sha256>.jpg|png|webp)
    if raw_uri.starts_with("/cover/") {
        let is_loopback = socket
            .peer_addr()
            .map(|addr| addr.ip().is_loopback())
            .unwrap_or(false);
        if !is_loopback {
            let response = "HTTP/1.1 403 Forbidden\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\nForbidden";
            socket.write_all(response.as_bytes()).await?;
            return Ok(());
        }
        return handle_cover_file(socket, &raw_uri["/cover/".len()..], method == "HEAD").await;
    }

    // Require valid per-session token on EVERY request (blocks unauthenticated LAN sniffing/downloads)
    let uri = match extract_and_verify_token(raw_uri, header_token.as_deref(), get_proxy_token()) {
        Some(clean_uri) => clean_uri,
        None => {
            let response = "HTTP/1.1 401 Unauthorized\r\n\
                Access-Control-Allow-Origin: *\r\n\
                Content-Type: text/plain\r\n\
                Connection: close\r\n\r\n\
                Unauthorized Spytify LAN proxy access";
            socket.write_all(response.as_bytes()).await?;
            return Ok(());
        }
    };

    // Route 1: Serve registered local audio files from disk (/local?path=... or /local?b64=...)
    if uri.starts_with("/local") {
        return handle_local_file(socket, &uri, range_header, method == "HEAD").await;
    }

    // Route 2: Upstream proxy for YouTube / external audio streams (/stream?b64=...)
    let target_url = if let Some(q_idx) = uri.find('?') {
        let query = &uri[q_idx + 1..];
        let mut resolved: Option<String> = None;
        for param in query.split('&') {
            if let Some(eq_idx) = param.find('=') {
                let key = &param[..eq_idx];
                let val = &param[eq_idx + 1..];
                if key == "b64" {
                    if let Ok(bytes) = base64::engine::general_purpose::URL_SAFE_NO_PAD.decode(val) {
                        if let Ok(s) = String::from_utf8(bytes) {
                            resolved = Some(s);
                            break;
                        }
                    }
                    if let Ok(bytes) = base64::engine::general_purpose::STANDARD.decode(val) {
                        if let Ok(s) = String::from_utf8(bytes) {
                            resolved = Some(s);
                            break;
                        }
                    }
                } else if key == "url" {
                    resolved = Some(percent_decode(val));
                    break;
                }
            }
        }
        resolved
    } else {
        None
    };

    let target_url = match target_url {
        Some(u) if is_allowed_upstream_stream_url(&u) => u,
        Some(_) => {
            let response = "HTTP/1.1 403 Forbidden\r\n\
                Access-Control-Allow-Origin: *\r\n\
                Content-Type: text/plain\r\n\
                Connection: close\r\n\r\n\
                Upstream stream target blocked";
            socket.write_all(response.as_bytes()).await?;
            return Ok(());
        }
        None => {
            let response = "HTTP/1.1 400 Bad Request\r\n\
                Access-Control-Allow-Origin: *\r\n\
                Content-Type: text/plain\r\n\
                Connection: close\r\n\r\n\
                Missing target audio stream URL (b64 parameter)";
            socket.write_all(response.as_bytes()).await?;
            return Ok(());
        }
    };

    let mut req = client.get(&target_url)
        .header("User-Agent", "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15")
        .header("Referer", "https://music.youtube.com/");

    if let Some(range) = range_header {
        req = req.header("Range", range);
    }

    let mut resp = match req.send().await {
        Ok(r) => r,
        Err(e) => {
            let err_body = format!("Upstream stream error: {}", e);
            let response = format!(
                "HTTP/1.1 502 Bad Gateway\r\n\
                Access-Control-Allow-Origin: *\r\n\
                Content-Type: text/plain\r\n\
                Content-Length: {}\r\n\
                Connection: close\r\n\r\n{}",
                err_body.len(),
                err_body
            );
            socket.write_all(response.as_bytes()).await?;
            return Ok(());
        }
    };

    let status = resp.status();
    let mut header = format!(
        "HTTP/1.1 {} {}\r\n\
        Access-Control-Allow-Origin: *\r\n\
        Access-Control-Allow-Methods: GET, HEAD, OPTIONS\r\n\
        Access-Control-Allow-Headers: *\r\n\
        Accept-Ranges: bytes\r\n",
        status.as_u16(),
        status.canonical_reason().unwrap_or("OK")
    );

    if let Some(ct) = resp.headers().get("content-type") {
        if let Ok(s) = ct.to_str() {
            header.push_str(&format!("Content-Type: {}\r\n", s));
        }
    } else {
        header.push_str("Content-Type: audio/webm\r\n");
    }

    if let Some(cl) = resp.headers().get("content-length") {
        if let Ok(s) = cl.to_str() {
            header.push_str(&format!("Content-Length: {}\r\n", s));
        }
    }

    if let Some(cr) = resp.headers().get("content-range") {
        if let Ok(s) = cr.to_str() {
            header.push_str(&format!("Content-Range: {}\r\n", s));
        }
    }

    header.push_str("Connection: close\r\n\r\n");
    socket.write_all(header.as_bytes()).await?;

    if method == "HEAD" {
        return Ok(());
    }

    while let Ok(Some(chunk)) = resp.chunk().await {
        if socket.write_all(&chunk).await.is_err() {
            break;
        }
    }

    let _ = socket.flush().await;
    Ok(())
}

async fn handle_local_file(
    socket: &mut tokio::net::TcpStream,
    uri: &str,
    range_header: Option<String>,
    is_head: bool,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let raw_file_path = if let Some(q_idx) = uri.find('?') {
        let query = &uri[q_idx + 1..];
        let mut path_opt: Option<String> = None;
        for param in query.split('&') {
            if let Some(eq_idx) = param.find('=') {
                let key = &param[..eq_idx];
                let val = &param[eq_idx + 1..];
                if key == "b64" {
                    if let Ok(bytes) = base64::engine::general_purpose::URL_SAFE_NO_PAD.decode(val) {
                        if let Ok(s) = String::from_utf8(bytes) {
                            path_opt = Some(s);
                            break;
                        }
                    }
                } else if key == "path" {
                    path_opt = Some(percent_decode(val));
                    break;
                }
            }
        }
        path_opt
    } else {
        None
    };

    let raw_file_path = match raw_file_path {
        Some(p) => p,
        None => {
            let res = "HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\nMissing file path";
            socket.write_all(res.as_bytes()).await?;
            return Ok(());
        }
    };

    // Enforce audio-only extension + registered music root/file allowlist (never serve arbitrary files!)
    let allowed_path = match is_allowed_local_audio_path(&raw_file_path) {
        Some(p) => p,
        None => {
            let res = "HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\nFile path is not an authorized audio file";
            socket.write_all(res.as_bytes()).await?;
            return Ok(());
        }
    };

    let mut file = match tokio::fs::File::open(&allowed_path).await {
        Ok(f) => f,
        Err(_) => {
            let res = "HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\nFile not found";
            socket.write_all(res.as_bytes()).await?;
            return Ok(());
        }
    };

    let metadata = file.metadata().await?;
    let total_size = metadata.len();

    let lower_path = allowed_path.to_string_lossy().to_ascii_lowercase();
    let mime = if lower_path.ends_with(".flac") {
        "audio/flac"
    } else if lower_path.ends_with(".ogg") {
        "audio/ogg"
    } else if lower_path.ends_with(".mp4") {
        "video/mp4"
    } else if lower_path.ends_with(".m4a") {
        "audio/mp4"
    } else if lower_path.ends_with(".wav") {
        "audio/wav"
    } else {
        "audio/mpeg"
    };

    // Range support: bytes=start-end
    let (start, end) = if let Some(ref r) = range_header {
        if let Some(range_val) = r.strip_prefix("bytes=") {
            let mut parts = range_val.split('-');
            let start = parts.next().and_then(|s| s.parse::<u64>().ok()).unwrap_or(0);
            let end = parts.next().and_then(|s| s.parse::<u64>().ok()).unwrap_or(total_size.saturating_sub(1));
            (start, std::cmp::min(end, total_size.saturating_sub(1)))
        } else {
            (0, total_size.saturating_sub(1))
        }
    } else {
        (0, total_size.saturating_sub(1))
    };

    let content_len = if total_size > 0 && end >= start {
        end - start + 1
    } else {
        0
    };

    let is_partial = range_header.is_some();
    let status_code = if is_partial { "206 Partial Content" } else { "200 OK" };

    let mut header = format!(
        "HTTP/1.1 {}\r\n\
        Access-Control-Allow-Origin: *\r\n\
        Access-Control-Allow-Methods: GET, HEAD, OPTIONS\r\n\
        Access-Control-Allow-Headers: *\r\n\
        Accept-Ranges: bytes\r\n\
        Content-Type: {}\r\n\
        Content-Length: {}\r\n",
        status_code, mime, content_len
    );

    if is_partial {
        header.push_str(&format!("Content-Range: bytes {}-{}/{}\r\n", start, end, total_size));
    }
    header.push_str("Connection: close\r\n\r\n");
    socket.write_all(header.as_bytes()).await?;

    if is_head {
        return Ok(());
    }

    file.seek(std::io::SeekFrom::Start(start)).await?;
    let mut remaining = content_len;
    let mut chunk_buf = [0u8; 16384];

    while remaining > 0 {
        let to_read = std::cmp::min(remaining as usize, chunk_buf.len());
        let read_bytes = file.read(&mut chunk_buf[..to_read]).await?;
        if read_bytes == 0 {
            break;
        }
        if socket.write_all(&chunk_buf[..read_bytes]).await.is_err() {
            break;
        }
        remaining -= read_bytes as u64;
    }

    let _ = socket.flush().await;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn audio_extension_allowlist_blocks_sensitive_files() {
        assert!(is_allowed_audio_extension(Path::new("song.mp3")));
        assert!(is_allowed_audio_extension(Path::new("track.FLAC")));
        assert!(is_allowed_audio_extension(Path::new("clip.m4a")));
        assert!(!is_allowed_audio_extension(Path::new("spytify.db")));
        assert!(!is_allowed_audio_extension(Path::new("secrets.env")));
        assert!(!is_allowed_audio_extension(Path::new("notes.txt")));
        assert!(!is_allowed_audio_extension(Path::new("payload.exe")));
        assert!(!is_allowed_audio_extension(Path::new("id_rsa")));
    }

    #[test]
    fn upstream_stream_ssrf_guard_blocks_internal_targets() {
        assert!(!is_allowed_upstream_stream_url("http://127.0.0.1:8080/secret"));
        assert!(!is_allowed_upstream_stream_url("https://192.168.1.1/admin"));
        assert!(!is_allowed_upstream_stream_url("http://169.254.169.254/latest/meta-data/"));
        assert!(!is_allowed_upstream_stream_url("https://localhost/config"));
        assert!(!is_allowed_upstream_stream_url("file:///C:/Users/secret.txt"));
        assert!(is_allowed_upstream_stream_url("https://rr1---sn.googlevideo.com/videoplayback?id=1"));
        assert!(is_allowed_upstream_stream_url("https://discoveryprovider.audius.co/v1/tracks/1/stream"));
    }

    #[test]
    fn token_extraction_rejects_missing_or_wrong_tokens() {
        let secret = "test_secret_token_value_123456";
        assert_eq!(extract_and_verify_token("/local?path=song.mp3", None, secret), None);
        assert_eq!(extract_and_verify_token("/t/wrong/local?path=song.mp3", None, secret), None);
        assert_eq!(
            extract_and_verify_token("/t/test_secret_token_value_123456/local?path=song.mp3", None, secret),
            Some("/local?path=song.mp3".to_string())
        );
        assert_eq!(
            extract_and_verify_token("/local?path=song.mp3", Some("test_secret_token_value_123456"), secret),
            Some("/local?path=song.mp3".to_string())
        );
        assert_eq!(
            extract_and_verify_token("/local?path=song.mp3&token=test_secret_token_value_123456", None, secret),
            Some("/local?path=song.mp3&token=test_secret_token_value_123456".to_string())
        );
    }

    #[test]
    fn cover_filename_validator_blocks_traversal_and_bad_extensions() {
        assert!(is_valid_cover_filename("a1b2c3d4e5f60718.jpg"));
        assert!(is_valid_cover_filename("0123456789abcdef0123456789abcdef.webp"));
        assert!(!is_valid_cover_filename("../spytify.db"));
        assert!(!is_valid_cover_filename("a1b2c3d4e5f60718.exe"));
        assert!(!is_valid_cover_filename("short.jpg"));
        assert!(!is_valid_cover_filename("a1b2c3d4e5f60718.jpg?x=1"));
    }

    #[test]
    fn prune_cover_cache_evicts_oldest_files_over_limit() {
        let nonce = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(1);
        let dir = std::env::temp_dir().join(format!("spytify_cover_prune_test_{}", nonce));
        std::fs::create_dir_all(&dir).expect("create temp cover dir");

        let f1 = dir.join("0000000000000001.jpg");
        let f2 = dir.join("0000000000000002.jpg");
        let f3 = dir.join("0000000000000003.jpg");
        let unrelated = dir.join("keep_me.txt");

        std::fs::write(&f1, vec![b'a'; 100]).expect("write f1");
        std::thread::sleep(std::time::Duration::from_millis(20));
        std::fs::write(&f2, vec![b'b'; 100]).expect("write f2");
        std::thread::sleep(std::time::Duration::from_millis(20));
        std::fs::write(&f3, vec![b'c'; 100]).expect("write f3");
        std::fs::write(&unrelated, b"keep").expect("write unrelated");

        let removed = prune_cover_cache_in_dir(&dir, 2, 1024);
        assert_eq!(removed, 1);
        assert!(!f1.exists());
        assert!(f2.exists());
        assert!(f3.exists());
        assert!(unrelated.exists());

        let _ = std::fs::remove_dir_all(&dir);
    }
}

async fn handle_cover_file(
    socket: &mut tokio::net::TcpStream,
    raw_filename: &str,
    head_only: bool,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let filename = raw_filename.split('?').next().unwrap_or("").trim();
    if !is_valid_cover_filename(filename) {
        let response = "HTTP/1.1 400 Bad Request\r\nAccess-Control-Allow-Origin: *\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\nInvalid cover path";
        socket.write_all(response.as_bytes()).await?;
        return Ok(());
    }

    let path = get_cover_cache_dir().join(filename);
    let Ok(bytes) = tokio::fs::read(&path).await else {
        let response = "HTTP/1.1 404 Not Found\r\nAccess-Control-Allow-Origin: *\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\nCover not found";
        socket.write_all(response.as_bytes()).await?;
        return Ok(());
    };

    let content_type = if filename.ends_with(".png") {
        "image/png"
    } else if filename.ends_with(".webp") {
        "image/webp"
    } else {
        "image/jpeg"
    };

    let header = format!(
        "HTTP/1.1 200 OK\r\n\
         Access-Control-Allow-Origin: *\r\n\
         Content-Type: {}\r\n\
         Content-Length: {}\r\n\
         Cache-Control: public, max-age=31536000, immutable\r\n\
         X-Content-Type-Options: nosniff\r\n\
         Connection: close\r\n\r\n",
        content_type,
        bytes.len()
    );
    socket.write_all(header.as_bytes()).await?;
    if !head_only {
        socket.write_all(&bytes).await?;
    }
    Ok(())
}
