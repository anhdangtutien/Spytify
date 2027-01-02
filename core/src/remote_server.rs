use std::collections::HashMap;
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream, UdpSocket};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use uuid::Uuid;

use crate::audio_engine::{global_audio, PlaybackSnapshot};
use crate::i18n::tr;
use crate::tr_format;

const PAIRING_ALPHABET: &[u8] = b"ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const MAX_FAILED_ATTEMPTS: u32 = 5;
const FAILURE_WINDOW: Duration = Duration::from_secs(60);
const LOCKOUT_DURATION: Duration = Duration::from_secs(30);

pub fn generate_pairing_code() -> String {
    let bytes = Uuid::new_v4();
    let b = bytes.as_bytes();
    let mut suffix = String::with_capacity(6);
    for &byte in &b[..6] {
        let idx = (byte as usize) % PAIRING_ALPHABET.len();
        suffix.push(PAIRING_ALPHABET[idx] as char);
    }
    format!("SPY-{suffix}")
}

#[derive(Default)]
struct AttemptRecord {
    failures: u32,
    window_start: Option<Instant>,
    locked_until: Option<Instant>,
}

#[derive(Default)]
struct RateLimiter {
    entries: HashMap<String, AttemptRecord>,
}

impl RateLimiter {
    fn check_locked(&mut self, ip: &str) -> Option<u64> {
        let now = Instant::now();
        let rec = self.entries.get_mut(ip)?;
        if let Some(until) = rec.locked_until {
            if until > now {
                return Some(until.duration_since(now).as_secs().max(1));
            }
            rec.locked_until = None;
            rec.failures = 0;
            rec.window_start = None;
        }
        None
    }

    fn record_failure(&mut self, ip: &str) -> Option<u64> {
        let now = Instant::now();
        let rec = self.entries.entry(ip.to_string()).or_default();
        if let Some(until) = rec.locked_until {
            if until > now {
                return Some(until.duration_since(now).as_secs().max(1));
            }
            rec.locked_until = None;
            rec.failures = 0;
            rec.window_start = None;
        }
        match rec.window_start {
            Some(start) if now.duration_since(start) <= FAILURE_WINDOW => {
                rec.failures += 1;
            }
            _ => {
                rec.window_start = Some(now);
                rec.failures = 1;
            }
        }
        if rec.failures >= MAX_FAILED_ATTEMPTS {
            rec.locked_until = Some(now + LOCKOUT_DURATION);
            return Some(LOCKOUT_DURATION.as_secs());
        }
        None
    }

    fn record_success(&mut self, ip: &str) {
        self.entries.remove(ip);
    }
}

#[derive(Debug, Clone)]
pub struct RemoteServerInfoDto {
    pub running: bool,
    pub port: u16,
    pub lan_url: String,
    pub pairing_code: String,
}

#[derive(Default)]
struct ServerState {
    running: bool,
    port: u16,
    stop: Option<Arc<AtomicBool>>,
    handle: Option<JoinHandle<()>>,
    code: Option<Arc<Mutex<String>>>,
}

static GLOBAL_REMOTE: OnceLock<Mutex<ServerState>> = OnceLock::new();

fn global_state() -> &'static Mutex<ServerState> {
    GLOBAL_REMOTE.get_or_init(|| Mutex::new(ServerState::default()))
}

fn detect_lan_ip() -> String {
    if let Ok(sock) = UdpSocket::bind("0.0.0.0:0") {
        if sock.connect("8.8.8.8:80").is_ok() {
            if let Ok(addr) = sock.local_addr() {
                let ip = addr.ip();
                if !ip.is_unspecified() {
                    return ip.to_string();
                }
            }
        }
    }
    "127.0.0.1".to_string()
}

fn build_lan_url(port: u16, code: &str) -> String {
    if port == 0 {
        return "https://www.spytify.stream/remote".to_string();
    }
    format!("http://{}:{}/?code={}", detect_lan_ip(), port, code)
}

pub fn start_remote_server(code: String) -> Result<RemoteServerInfoDto, String> {
    let raw_code = code.trim();
    let clean_code = if raw_code.is_empty() || raw_code == "SPY-7492" {
        generate_pairing_code()
    } else {
        raw_code.to_string()
    };
    let mut guard = global_state().lock().map_err(|e| e.to_string())?;
    if guard.running {
        if let Some(shared) = &guard.code {
            if let Ok(mut c) = shared.lock() {
                *c = clean_code.clone();
            }
        }
        return Ok(RemoteServerInfoDto {
            running: true,
            port: guard.port,
            lan_url: build_lan_url(guard.port, &clean_code),
            pairing_code: clean_code,
        });
    }

    let listener = TcpListener::bind("0.0.0.0:17890")
        .or_else(|_| TcpListener::bind("0.0.0.0:0"))
        .map_err(|e| tr_format!("Không mở được cổng LAN Remote: {e}", "Could not open the remote port: {e}"))?;
    let port = listener
        .local_addr()
        .map_err(|e| tr_format!("Lỗi đọc địa chỉ cổng: {e}", "Could not read the remote port: {e}"))?
        .port();
    listener
        .set_nonblocking(true)
        .map_err(|e| tr_format!("Lỗi cấu hình socket: {e}", "Could not set up the remote connection: {e}"))?;

    let stop = Arc::new(AtomicBool::new(false));
    let shared_code = Arc::new(Mutex::new(clean_code.clone()));
    let stop_clone = Arc::clone(&stop);
    let code_clone = Arc::clone(&shared_code);
    let limiter = Arc::new(Mutex::new(RateLimiter::default()));
    let handle = thread::spawn(move || accept_loop(listener, stop_clone, code_clone, limiter));

    guard.running = true;
    guard.port = port;
    guard.stop = Some(stop);
    guard.handle = Some(handle);
    guard.code = Some(shared_code);

    Ok(RemoteServerInfoDto {
        running: true,
        port,
        lan_url: build_lan_url(port, &clean_code),
        pairing_code: clean_code,
    })
}

pub fn stop_remote_server() -> Result<(), String> {
    let (stop, handle) = {
        let mut guard = global_state().lock().map_err(|e| e.to_string())?;
        guard.running = false;
        guard.port = 0;
        guard.code = None;
        (guard.stop.take(), guard.handle.take())
    };
    if let Some(flag) = stop {
        flag.store(true, Ordering::SeqCst);
    }
    if let Some(join) = handle {
        let _ = join.join();
    }
    Ok(())
}

pub fn remote_server_status() -> RemoteServerInfoDto {
    let guard = match global_state().lock() {
        Ok(g) => g,
        Err(_) => {
            return RemoteServerInfoDto {
                running: false,
                port: 0,
                lan_url: "https://www.spytify.stream/remote".to_string(),
                pairing_code: String::new(),
            }
        }
    };
    let code = guard
        .code
        .as_ref()
        .and_then(|m| m.lock().ok().map(|s| s.clone()))
        .unwrap_or_default();
    RemoteServerInfoDto {
        running: guard.running,
        port: guard.port,
        lan_url: if guard.running {
            build_lan_url(guard.port, &code)
        } else {
            "https://www.spytify.stream/remote".to_string()
        },
        pairing_code: code,
    }
}

fn accept_loop(
    listener: TcpListener,
    stop: Arc<AtomicBool>,
    shared_code: Arc<Mutex<String>>,
    limiter: Arc<Mutex<RateLimiter>>,
) {
    while !stop.load(Ordering::SeqCst) {
        match listener.accept() {
            Ok((stream, addr)) => {
                let peer_ip = addr.ip().to_string();
                let code = shared_code
                    .lock()
                    .map(|s| s.clone())
                    .unwrap_or_default();
                handle_connection(stream, &code, &peer_ip, &limiter);
            }
            Err(err) if err.kind() == std::io::ErrorKind::WouldBlock => {
                thread::sleep(Duration::from_millis(50));
            }
            Err(_) => break,
        }
    }
}

fn handle_connection(
    mut stream: TcpStream,
    expected_code: &str,
    peer_ip: &str,
    limiter: &Arc<Mutex<RateLimiter>>,
) {
    let _ = stream.set_read_timeout(Some(Duration::from_secs(2)));
    let mut buf = [0u8; 4096];
    let n = match stream.read(&mut buf) {
        Ok(n) if n > 0 => n,
        _ => return,
    };
    let req = String::from_utf8_lossy(&buf[..n]);
    let mut lines = req.lines();
    let request_line = lines.next().unwrap_or("");
    let mut parts = request_line.split_whitespace();
    let method = parts.next().unwrap_or("GET");
    let target = parts.next().unwrap_or("/");

    if method == "OPTIONS" {
        let _ = write_http(&mut stream, "204 No Content", "text/plain; charset=utf-8", "");
        return;
    }

    let (path, query) = match target.split_once('?') {
        Some((p, q)) => (p, q),
        None => (target, ""),
    };

    if path == "/" || path == "/remote" {
        let html = build_remote_html();
        let _ = write_http(&mut stream, "200 OK", "text/html; charset=utf-8", &html);
        return;
    }

    let header_code = lines
        .filter_map(|line| line.split_once(':'))
        .find(|(k, _)| k.trim().eq_ignore_ascii_case("x-spy-code"))
        .map(|(_, v)| v.trim().to_string());
    let query_code = query_param(query, "code");
    let supplied_code = header_code.or(query_code).unwrap_or_default();

    if let Ok(mut guard) = limiter.lock() {
        if let Some(retry_after) = guard.check_locked(peer_ip) {
            let body = serde_json::json!({
                "error": "rate_limited",
                "retry_after_secs": retry_after,
            })
            .to_string();
            let _ = write_http(
                &mut stream,
                "429 Too Many Requests",
                "application/json; charset=utf-8",
                &body,
            );
            return;
        }
    }

    if expected_code.is_empty() || !constant_time_eq(&supplied_code, expected_code) {
        let locked = limiter
            .lock()
            .ok()
            .and_then(|mut g| g.record_failure(peer_ip));
        if let Some(retry_after) = locked {
            let body = serde_json::json!({
                "error": "rate_limited",
                "retry_after_secs": retry_after,
            })
            .to_string();
            let _ = write_http(
                &mut stream,
                "429 Too Many Requests",
                "application/json; charset=utf-8",
                &body,
            );
        } else {
            let _ = write_http(
                &mut stream,
                "401 Unauthorized",
                "application/json; charset=utf-8",
                r#"{"error":"unauthorized"}"#,
            );
        }
        return;
    }

    if let Ok(mut guard) = limiter.lock() {
        guard.record_success(peer_ip);
    }

    let snap = match (method, path) {
        ("GET", "/api/status") => global_audio().snapshot(),
        ("POST", "/api/toggle") => global_audio().toggle_pause(),
        ("POST", "/api/next") => global_audio()
            .next_track()
            .unwrap_or_else(|_| global_audio().snapshot()),
        ("POST", "/api/prev") => global_audio()
            .prev_track()
            .unwrap_or_else(|_| global_audio().snapshot()),
        ("POST", "/api/volume") => {
            let v = query_param(query, "v")
                .and_then(|raw| raw.parse::<f32>().ok())
                .unwrap_or(0.8)
                .clamp(0.0, 1.0);
            global_audio().set_volume(v)
        }
        _ => {
            let _ = write_http(
                &mut stream,
                "404 Not Found",
                "application/json; charset=utf-8",
                r#"{"error":"not_found"}"#,
            );
            return;
        }
    };

    let body = snapshot_to_json(&snap);
    let _ = write_http(&mut stream, "200 OK", "application/json; charset=utf-8", &body);
}

fn query_param(query: &str, key: &str) -> Option<String> {
    query.split('&').find_map(|pair| {
        let (k, v) = pair.split_once('=')?;
        if k == key {
            Some(v.to_string())
        } else {
            None
        }
    })
}

fn snapshot_to_json(snap: &PlaybackSnapshot) -> String {
    serde_json::json!({
        "is_playing": snap.is_playing,
        "has_track": snap.has_track,
        "track_id": snap.track_id,
        "title": snap.title,
        "artist": snap.artist,
        "source": snap.source,
        "position_sec": snap.position_sec,
        "duration_sec": snap.duration_sec,
        "volume": snap.volume,
    })
    .to_string()
}

fn constant_time_eq(a: &str, b: &str) -> bool {
    let ab = a.as_bytes();
    let bb = b.as_bytes();
    if ab.len() != bb.len() {
        return false;
    }
    let mut diff: u8 = 0;
    for (&x, &y) in ab.iter().zip(bb.iter()) {
        diff |= x ^ y;
    }
    diff == 0
}

fn write_http(
    stream: &mut TcpStream,
    status: &str,
    content_type: &str,
    body: &str,
) -> std::io::Result<()> {
    let header = format!(
        "HTTP/1.1 {status}\r\n\
         Content-Type: {content_type}\r\n\
         Content-Length: {}\r\n\
         Cache-Control: no-store\r\n\
         X-Content-Type-Options: nosniff\r\n\
         X-Frame-Options: DENY\r\n\
         Referrer-Policy: no-referrer\r\n\
         Connection: close\r\n\r\n",
        body.len()
    );
    stream.write_all(header.as_bytes())?;
    stream.write_all(body.as_bytes())?;
    stream.flush()
}

fn build_remote_html() -> String {
    format!(
        r#"<!doctype html>
<html lang="{lang}">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>Spytify Remote Control</title>
<style>
body{{margin:0;background:#09090d;color:#f8fafc;font-family:system-ui,-apple-system,sans-serif;display:flex;justify-content:center;padding:24px}}
.card{{width:100%;max-width:420px;background:#12121a;border:1px solid #262636;border-radius:18px;padding:20px}}
.title{{font-size:18px;font-weight:800;margin:0 0 4px}}
.sub{{font-size:13px;color:#94a3b8;margin:0 0 18px}}
.row{{display:flex;gap:10px;margin:14px 0}}
button{{flex:1;padding:12px;border-radius:12px;border:1px solid #2e2e42;background:#1c1c28;color:#fff;font-weight:700;cursor:pointer}}
button.primary{{background:#ff2a55;border-color:#ff2a55}}
input[type=text]{{flex:1;padding:10px 12px;border-radius:12px;border:1px solid #2e2e42;background:#09090d;color:#fff;font-weight:700;letter-spacing:1px}}
input[type=range]{{width:100%}}
.hidden{{display:none}}
</style>
</head>
<body>
<div class="card">
  <h1 class="title" id="track">Spytify Desktop Remote</h1>
  <p class="sub" id="artist">{wait}</p>
  <form id="pairForm" class="row" onsubmit="pair(event)">
    <input type="text" id="codeInput" placeholder="SPY-XXXXXX" autocomplete="off" />
    <button type="submit" class="primary">{connect}</button>
  </form>
  <div id="controls" class="hidden">
    <div class="row">
      <button onclick="cmd('prev')">{prev}</button>
      <button class="primary" onclick="cmd('toggle')" id="playBtn">{toggle}</button>
      <button onclick="cmd('next')">{next}</button>
    </div>
    <label class="sub">{volume}: <span id="volLabel">80%</span></label>
    <input type="range" min="0" max="100" value="80" id="vol" onchange="setVol(this.value)" />
  </div>
</div>
<script>
const p = new URLSearchParams(location.search);
let code = p.get('code') || sessionStorage.getItem('spy_code') || '';
if (p.has('code')) {{
  sessionStorage.setItem('spy_code', code);
  history.replaceState(null, '', location.pathname);
}}
function showPaired(ok) {{
  document.getElementById('pairForm').classList.toggle('hidden', ok);
  document.getElementById('controls').classList.toggle('hidden', !ok);
}}
async function pair(e) {{
  e.preventDefault();
  code = (document.getElementById('codeInput').value || '').trim().toUpperCase();
  if (!code) return;
  sessionStorage.setItem('spy_code', code);
  await refresh();
}}
async function refresh() {{
  if (!code) {{ showPaired(false); return; }}
  const r = await fetch('/api/status', {{ headers: {{ 'X-Spy-Code': code }} }});
  if (!r.ok) {{
    if (r.status === 401) {{
      sessionStorage.removeItem('spy_code');
      showPaired(false);
    }}
    return;
  }}
  showPaired(true);
  const s = await r.json();
  document.getElementById('track').textContent = s.has_track ? s.title : '{empty}';
  document.getElementById('artist').textContent = s.has_track ? (s.artist + ' · ' + s.source) : '{connected}';
  document.getElementById('playBtn').textContent = s.is_playing ? '{pause}' : '{play}';
  const pct = Math.round((s.volume || 0) * 100);
  document.getElementById('vol').value = pct;
  document.getElementById('volLabel').textContent = pct + '%';
}}
async function cmd(action) {{
  if (!code) return;
  await fetch('/api/' + action, {{ method: 'POST', headers: {{ 'X-Spy-Code': code }} }});
  await refresh();
}}
async function setVol(pct) {{
  if (!code) return;
  await fetch('/api/volume?v=' + (pct / 100).toFixed(2), {{ method: 'POST', headers: {{ 'X-Spy-Code': code }} }});
  await refresh();
}}
refresh();
setInterval(refresh, 1500);
</script>
</body>
</html>"#,
        lang = tr("vi", "en"),
        wait = tr("Nhập mã ghép đôi hiển thị trên Spytify", "Enter the pairing code shown in Spytify"),
        connect = tr("Kết nối", "Connect"),
        prev = tr("⏮ Trước", "⏮ Previous"),
        toggle = tr("⏯ Phát / Dừng", "⏯ Play / Pause"),
        next = tr("Tiếp ⏭", "Next ⏭"),
        volume = tr("Âm lượng", "Volume"),
        empty = tr("Chưa phát bài hát", "Nothing playing"),
        connected = tr("Đã kết nối với Spytify trên máy tính", "Connected to Spytify on your computer"),
        pause = tr("⏸ Tạm dừng", "⏸ Pause"),
        play = tr("▶ Phát", "▶ Play"),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn remote_server_enforces_pairing_code_and_returns_status() {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind ephemeral port");
        let port = listener.local_addr().unwrap().port();
        listener.set_nonblocking(true).unwrap();

        let stop = Arc::new(AtomicBool::new(false));
        let code = Arc::new(Mutex::new("SPY-9999".to_string()));
        let limiter = Arc::new(Mutex::new(RateLimiter::default()));
        let stop_clone = Arc::clone(&stop);
        let code_clone = Arc::clone(&code);
        let handle = thread::spawn(move || accept_loop(listener, stop_clone, code_clone, limiter));

        // 1. Unauthorized without code
        let mut unauth = TcpStream::connect(("127.0.0.1", port)).expect("connect unauth");
        unauth
            .write_all(b"GET /api/status HTTP/1.1\r\nHost: localhost\r\n\r\n")
            .unwrap();
        let mut buf = String::new();
        unauth.read_to_string(&mut buf).unwrap();
        assert!(buf.contains("401 Unauthorized"), "got {buf}");

        // 2. HTML landing page must not leak the pairing code or set wildcard CORS
        let mut html_stream = TcpStream::connect(("127.0.0.1", port)).expect("connect html");
        html_stream
            .write_all(b"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n")
            .unwrap();
        let mut html_buf = String::new();
        html_stream.read_to_string(&mut html_buf).unwrap();
        assert!(html_buf.contains("200 OK"), "got {html_buf}");
        assert!(!html_buf.contains("SPY-9999"), "HTML leaked pairing code!");
        assert!(!html_buf.contains("Access-Control-Allow-Origin: *"), "wildcard CORS present");
        assert!(html_buf.contains("X-Frame-Options: DENY"));
        assert!(html_buf.contains("Cache-Control: no-store"));

        // 3. Authorized with matching pairing code via X-Spy-Code header
        let mut ok_stream = TcpStream::connect(("127.0.0.1", port)).expect("connect ok");
        ok_stream
            .write_all(b"GET /api/status HTTP/1.1\r\nHost: localhost\r\nX-Spy-Code: SPY-9999\r\n\r\n")
            .unwrap();
        let mut ok_buf = String::new();
        ok_stream.read_to_string(&mut ok_buf).unwrap();
        assert!(ok_buf.contains("200 OK"), "got {ok_buf}");
        assert!(ok_buf.contains("\"is_playing\""), "got {ok_buf}");

        stop.store(true, Ordering::SeqCst);
        let _ = handle.join();
    }

    #[test]
    fn generates_random_six_char_csprng_pairing_code() {
        let c1 = generate_pairing_code();
        let c2 = generate_pairing_code();
        assert!(c1.starts_with("SPY-"), "got {c1}");
        assert_eq!(c1.len(), 10, "expected SPY-XXXXXX, got {c1}");
        assert_ne!(c1, "SPY-7492");
        assert_ne!(c1, c2);
        for ch in c1[4..].bytes() {
            assert!(PAIRING_ALPHABET.contains(&ch), "invalid char {ch}");
        }
    }

    #[test]
    fn rate_limiter_locks_after_five_failures_and_clears_on_success() {
        let mut limiter = RateLimiter::default();
        for _ in 0..4 {
            assert_eq!(limiter.record_failure("10.0.0.5"), None);
        }
        assert!(limiter.record_failure("10.0.0.5").is_some());
        assert!(limiter.check_locked("10.0.0.5").is_some());

        limiter.record_success("10.0.0.5");
        assert_eq!(limiter.check_locked("10.0.0.5"), None);
    }
}
