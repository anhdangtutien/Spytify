use crate::db::DatabaseManager;
use crate::models::User;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use base64::Engine as _;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::time::Duration;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpListener;
use tokio::sync::Mutex;
use uuid::Uuid;

#[derive(Default)]
pub struct OAuthCallbackState {
    pub listener: Mutex<Option<TcpListener>>,
}

#[derive(Serialize, Debug, Clone)]
pub struct OAuthCallbackResult {
    pub code: Option<String>,
    pub access_token: Option<String>,
    pub refresh_token: Option<String>,
    pub error: Option<String>,
}

fn decode_percent(input: &str) -> String {
    let mut bytes = Vec::with_capacity(input.len());
    let raw = input.as_bytes();
    let mut i = 0;
    while i < raw.len() {
        if raw[i] == b'%' && i + 2 < raw.len() {
            if let Ok(hex) = std::str::from_utf8(&raw[i + 1..i + 3]) {
                if let Ok(val) = u8::from_str_radix(hex, 16) {
                    bytes.push(val);
                    i += 3;
                    continue;
                }
            }
        } else if raw[i] == b'+' {
            bytes.push(b' ');
            i += 1;
            continue;
        }
        bytes.push(raw[i]);
        i += 1;
    }
    String::from_utf8_lossy(&bytes).into_owned()
}

fn parse_query_params(query: &str) -> HashMap<String, String> {
    let mut map = HashMap::new();
    for pair in query.split('&') {
        if let Some((k, v)) = pair.split_once('=') {
            map.insert(k.to_string(), decode_percent(v));
        }
    }
    map
}

fn spytify_logo_data_uri() -> String {
    let encoded = base64::engine::general_purpose::STANDARD
        .encode(include_bytes!("../icons/128x128.png"));
    format!("data:image/png;base64,{}", encoded)
}

fn escape_html(input: &str) -> String {
    input
        .replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
        .replace('\'', "&#39;")
}

fn build_html_response(title: &str, heading: &str, subtitle: &str, is_error: bool) -> String {
    let logo_uri = spytify_logo_data_uri();
    let safe_title = escape_html(title);
    let safe_heading = escape_html(heading);
    let safe_subtitle = escape_html(subtitle);

    let (accent, accent_glow, accent_bg, accent_border, badge_text, status_bar, icon_svg) = if is_error {
        (
            "#ff2a55",
            "rgba(255, 42, 85, 0.24)",
            "rgba(255, 42, 85, 0.12)",
            "rgba(255, 42, 85, 0.35)",
            "XÁC THỰC THẤT BẠI",
            "",
            r#"<svg class="status-svg error-svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><line x1="18" y1="6" x2="6" y2="18"></line><line x1="6" y1="6" x2="18" y2="18"></line></svg>"#,
        )
    } else {
        (
            "#10b981",
            "rgba(16, 185, 129, 0.22)",
            "rgba(16, 185, 129, 0.12)",
            "rgba(16, 185, 129, 0.35)",
            "ĐÃ XÁC THỰC",
            r#"<div class="sync-pill"><span class="live-dot"></span><span>Phiên đăng nhập đã được đồng bộ với Spytify Desktop</span></div>"#,
            r#"<svg class="status-svg check-svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><polyline class="check-path" points="20 6 9 17 4 12"></polyline></svg>"#,
        )
    };

    let body = format!(
        r#"<!DOCTYPE html>
<html lang="vi">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{safe_title}</title>
<link rel="icon" type="image/png" href="{logo_uri}">
<style>
  *,*::before,*::after{{box-sizing:border-box}}
  html,body{{height:100%;margin:0;padding:0}}
  body{{
    background:#07070a;
    color:#f4f4f5;
    font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,'Inter',sans-serif;
    display:flex;
    align-items:center;
    justify-content:center;
    padding:24px;
    overflow:hidden;
    position:relative;
    -webkit-font-smoothing:antialiased;
  }}
  .ambient-glow{{
    position:fixed;
    inset:0;
    pointer-events:none;
    background:
      radial-gradient(620px circle at 50% 42%, {accent_glow}, transparent 68%),
      radial-gradient(520px circle at 50% 100%, rgba(255,42,85,0.08), transparent 70%);
  }}
  .dot-grid{{
    position:fixed;
    inset:0;
    pointer-events:none;
    background-image:radial-gradient(rgba(255,255,255,0.08) 1px, transparent 1px);
    background-size:24px 24px;
    -webkit-mask-image:radial-gradient(ellipse 65% 60% at 50% 48%, #000 20%, transparent 100%);
    mask-image:radial-gradient(ellipse 65% 60% at 50% 48%, #000 20%, transparent 100%);
  }}
  .card{{
    position:relative;
    width:100%;
    max-width:440px;
    background:linear-gradient(180deg, rgba(20,21,30,0.96) 0%, rgba(14,15,22,0.98) 100%);
    border:1px solid rgba(255,255,255,0.09);
    border-radius:24px;
    padding:28px 28px 24px;
    box-shadow:0 28px 80px rgba(0,0,0,0.75), 0 0 0 1px rgba(255,255,255,0.03) inset;
    overflow:hidden;
    text-align:center;
    animation:cardIn .45s cubic-bezier(.16,1,.3,1) both;
  }}
  .card::before{{
    content:"";
    position:absolute;
    top:0;
    left:14%;
    right:14%;
    height:1px;
    background:linear-gradient(90deg, transparent, {accent}, transparent);
    opacity:.7;
  }}
  .brand-row{{
    display:flex;
    align-items:center;
    justify-content:space-between;
    padding-bottom:20px;
    margin-bottom:24px;
    border-bottom:1px solid rgba(255,255,255,0.07);
  }}
  .brand-left{{
    display:flex;
    align-items:center;
    gap:10px;
  }}
  .brand-logo{{
    width:28px;
    height:28px;
    border-radius:8px;
    object-fit:cover;
    box-shadow:0 4px 14px rgba(0,0,0,0.45);
  }}
  .brand-name{{
    font-size:13px;
    font-weight:800;
    letter-spacing:0.12em;
    color:#ffffff;
  }}
  .status-badge{{
    font-size:10px;
    font-weight:700;
    letter-spacing:0.08em;
    padding:4px 10px;
    border-radius:999px;
    color:{accent};
    background:{accent_bg};
    border:1px solid {accent_border};
  }}
  .icon-wrap{{
    position:relative;
    width:68px;
    height:68px;
    margin:0 auto 18px;
    border-radius:999px;
    display:flex;
    align-items:center;
    justify-content:center;
    background:{accent_bg};
    border:1px solid {accent_border};
    color:{accent};
    box-shadow:0 0 36px {accent_glow};
  }}
  .icon-wrap::after{{
    content:"";
    position:absolute;
    inset:-7px;
    border-radius:999px;
    border:1px solid {accent_border};
    opacity:.45;
    animation:ringPulse 2.4s ease-out infinite;
  }}
  .status-svg{{
    width:30px;
    height:30px;
  }}
  .check-path{{
    stroke-dasharray:32;
    stroke-dashoffset:32;
    animation:drawCheck .5s .15s cubic-bezier(.65,0,.35,1) forwards;
  }}
  .error-svg{{
    animation:shakeIn .4s .1s ease both;
  }}
  h1{{
    margin:0 0 8px;
    font-size:22px;
    font-weight:700;
    letter-spacing:-0.02em;
    color:#fafafa;
    line-height:1.28;
  }}
  .subtitle{{
    margin:0 auto;
    max-width:360px;
    font-size:14px;
    line-height:1.6;
    color:#a1a1aa;
  }}
  .sync-pill{{
    margin:18px auto 0;
    display:inline-flex;
    align-items:center;
    gap:8px;
    padding:8px 14px;
    border-radius:12px;
    background:rgba(255,255,255,0.035);
    border:1px solid rgba(255,255,255,0.07);
    font-size:12px;
    font-weight:500;
    color:#d4d4d8;
  }}
  .live-dot{{
    width:7px;
    height:7px;
    border-radius:999px;
    background:#10b981;
    box-shadow:0 0 10px #10b981;
    flex-shrink:0;
    animation:dotPulse 1.8s ease-in-out infinite;
  }}
  .shortcut-hint{{
    margin-top:20px;
    padding:10px 14px;
    border-radius:12px;
    background:rgba(255,255,255,0.03);
    border:1px solid rgba(255,255,255,0.07);
    display:flex;
    align-items:center;
    justify-content:center;
    gap:6px;
    font-size:12px;
    color:#a1a1aa;
  }}
  kbd{{
    display:inline-flex;
    align-items:center;
    justify-content:center;
    min-width:24px;
    height:22px;
    padding:0 7px;
    border-radius:6px;
    background:rgba(255,255,255,0.08);
    border:1px solid rgba(255,255,255,0.16);
    box-shadow:0 1px 0 rgba(0,0,0,0.5);
    font-family:ui-monospace,SFMono-Regular,Menlo,Monaco,Consolas,monospace;
    font-size:11px;
    font-weight:700;
    color:#f4f4f5;
  }}
  .footer{{
    margin-top:20px;
    padding-top:14px;
    border-top:1px solid rgba(255,255,255,0.06);
    font-size:11px;
    color:#52525b;
    letter-spacing:0.03em;
  }}
  @keyframes cardIn{{
    from{{opacity:0;transform:translateY(14px) scale(.97)}}
    to{{opacity:1;transform:translateY(0) scale(1)}}
  }}
  @keyframes drawCheck{{
    to{{stroke-dashoffset:0}}
  }}
  @keyframes ringPulse{{
    0%{{transform:scale(.96);opacity:.55}}
    70%{{transform:scale(1.12);opacity:0}}
    100%{{transform:scale(1.12);opacity:0}}
  }}
  @keyframes dotPulse{{
    0%,100%{{opacity:1;transform:scale(1)}}
    50%{{opacity:.55;transform:scale(.82)}}
  }}
  @keyframes shakeIn{{
    0%,100%{{transform:translateX(0)}}
    25%{{transform:translateX(-4px)}}
    75%{{transform:translateX(4px)}}
  }}
</style>
</head>
<body>
  <div class="ambient-glow"></div>
  <div class="dot-grid"></div>
  <main class="card">
    <div class="brand-row">
      <div class="brand-left">
        <img class="brand-logo" src="{logo_uri}" alt="Spytify">
        <span class="brand-name">SPYTIFY</span>
      </div>
      <span class="status-badge">{badge_text}</span>
    </div>
    <div class="icon-wrap">{icon_svg}</div>
    <h1>{safe_heading}</h1>
    <p class="subtitle">{safe_subtitle}</p>
    {status_bar}
    <div class="shortcut-hint">
      <span>Nhấn</span>
      <kbd id="mod-key">Ctrl</kbd>
      <span>+</span>
      <kbd>W</kbd>
      <span>để đóng tab này</span>
    </div>
    <div class="footer">Spytify Desktop &bull; OAuth 2.0 PKCE</div>
  </main>
  <script>
    (function(){{
      var mod = document.getElementById('mod-key');
      if (mod && /Mac|iPhone|iPad|iPod/i.test(navigator.platform || navigator.userAgent || '')) {{
        mod.textContent = '⌘';
      }}
      if (window.opener) {{
        try {{ window.close(); }} catch (e) {{}}
      }}
    }})();
  </script>
</body>
</html>"#,
        safe_title = safe_title,
        logo_uri = logo_uri,
        accent_glow = accent_glow,
        accent = accent,
        accent_bg = accent_bg,
        accent_border = accent_border,
        badge_text = badge_text,
        icon_svg = icon_svg,
        safe_heading = safe_heading,
        safe_subtitle = safe_subtitle,
        status_bar = status_bar,
    );

    format!(
        "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
        body.len(),
        body
    )
}

fn build_loading_html_response() -> String {
    let logo_uri = spytify_logo_data_uri();
    let body = format!(
        r#"<!DOCTYPE html>
<html lang="vi">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Spytify - Đang xác thực...</title>
<link rel="icon" type="image/png" href="{logo_uri}">
<style>
  *,*::before,*::after{{box-sizing:border-box}}
  html,body{{height:100%;margin:0;padding:0}}
  body{{
    background:#07070a;
    color:#f4f4f5;
    font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,'Inter',sans-serif;
    display:flex;
    align-items:center;
    justify-content:center;
    padding:24px;
    background-image:radial-gradient(560px circle at 50% 45%, rgba(255,42,85,0.16), transparent 70%);
  }}
  .card{{
    width:100%;
    max-width:380px;
    background:#101118;
    border:1px solid rgba(255,255,255,0.09);
    border-radius:22px;
    padding:32px 28px;
    text-align:center;
    box-shadow:0 24px 70px rgba(0,0,0,0.7);
  }}
  .logo{{width:44px;height:44px;border-radius:12px;margin-bottom:16px}}
  .spinner{{
    width:28px;
    height:28px;
    margin:0 auto 16px;
    border-radius:999px;
    border:2.5px solid rgba(255,255,255,0.12);
    border-top-color:#ff2a55;
    animation:spin .8s linear infinite;
  }}
  p{{margin:0;font-size:14px;font-weight:600;color:#e4e4e7}}
  @keyframes spin{{to{{transform:rotate(360deg)}}}}
</style>
</head>
<body>
  <main class="card">
    <img class="logo" src="{logo_uri}" alt="Spytify">
    <div class="spinner"></div>
    <p>Đang hoàn tất xác thực Spytify...</p>
  </main>
  <script>if(window.location.hash){{window.location.replace('/oauth/callback?'+window.location.hash.slice(1));}}</script>
</body>
</html>"#,
        logo_uri = logo_uri,
    );

    format!(
        "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
        body.len(),
        body
    )
}

pub async fn prepare_callback_server(state: &OAuthCallbackState) -> Result<String, String> {
    let listener = match TcpListener::bind("127.0.0.1:8989").await {
        Ok(l) => l,
        Err(_) => TcpListener::bind("127.0.0.1:0")
            .await
            .map_err(|e| format!("Không thể mở cổng loopback để nhận đăng nhập Google: {}", e))?,
    };
    let port = listener
        .local_addr()
        .map_err(|e| format!("Không lấy được cổng loopback: {}", e))?
        .port();

    let mut guard = state.listener.lock().await;
    *guard = Some(listener);

    Ok(format!("http://127.0.0.1:{}/oauth/callback", port))
}

pub async fn wait_for_callback(state: &OAuthCallbackState) -> Result<OAuthCallbackResult, String> {
    let listener = {
        let mut guard = state.listener.lock().await;
        guard
            .take()
            .ok_or_else(|| "Chưa khởi tạo máy chủ callback OAuth2.".to_string())?
    };

    let timeout = Duration::from_secs(120);
    let result = tokio::time::timeout(timeout, async move {
        loop {
            let (mut stream, _) = listener
                .accept()
                .await
                .map_err(|e| format!("Lỗi kết nối callback Google: {}", e))?;

            let mut buf = [0u8; 8192];
            let n = stream
                .read(&mut buf)
                .await
                .map_err(|e| format!("Lỗi đọc dữ liệu callback Google: {}", e))?;

            if n == 0 {
                continue;
            }

            let req_text = String::from_utf8_lossy(&buf[..n]);
            let first_line = req_text.lines().next().unwrap_or("");
            let path = first_line.split_whitespace().nth(1).unwrap_or("");

            if path.starts_with("/favicon.ico") {
                let _ = stream
                    .write_all(b"HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n")
                    .await;
                let _ = stream.flush().await;
                continue;
            }

            if let Some((_, query)) = path.split_once('?') {
                let params = parse_query_params(query);
                if let Some(err_msg) = params.get("error_description").or_else(|| params.get("error")) {
                    let resp = build_html_response(
                        "Spytify - Đăng nhập thất bại",
                        "Đăng nhập chưa hoàn tất",
                        "Quá trình xác thực Google bị hủy hoặc gặp sự cố. Bạn có thể đóng tab này và thử lại trong Spytify.",
                        true,
                    );
                    let _ = stream.write_all(resp.as_bytes()).await;
                    let _ = stream.flush().await;
                    return Ok::<OAuthCallbackResult, String>(OAuthCallbackResult {
                        code: None,
                        access_token: None,
                        refresh_token: None,
                        error: Some(err_msg.clone()),
                    });
                }

                if params.contains_key("code") || params.contains_key("access_token") {
                    let resp = build_html_response(
                        "Spytify - Đăng nhập thành công",
                        "Đăng nhập thành công!",
                        "Ứng dụng Spytify đang được mở lại. Bạn có thể đóng tab trình duyệt này.",
                        false,
                    );
                    let _ = stream.write_all(resp.as_bytes()).await;
                    let _ = stream.flush().await;
                    return Ok::<OAuthCallbackResult, String>(OAuthCallbackResult {
                        code: params.get("code").cloned(),
                        access_token: params.get("access_token").cloned(),
                        refresh_token: params.get("refresh_token").cloned(),
                        error: None,
                    });
                }
            }

            // Fallback: If Supabase redirected with URL hash fragment (#access_token=...), forward fragment to query
            let forward_resp = build_loading_html_response();
            let _ = stream.write_all(forward_resp.as_bytes()).await;
            let _ = stream.flush().await;
        }
    })
    .await
    .map_err(|_| "Hết thời gian chờ đăng nhập Google từ trình duyệt (120s).".to_string())??;

    Ok(result)
}

// Default Google OAuth Client ID for desktop applications (or user-provided)
const DEFAULT_CLIENT_ID: &str = "YOUR_GOOGLE_CLIENT_ID.apps.googleusercontent.com";

#[derive(Deserialize, Debug)]
struct GoogleTokenResponse {
    access_token: Option<String>,
}

#[derive(Deserialize, Debug)]
struct GoogleUserInfo {
    sub: String, // Google unique ID
    email: String,
    name: Option<String>,
    picture: Option<String>,
}

pub async fn perform_google_oauth(
    custom_client_id: Option<String>,
    client_secret: Option<String>,
    db: &DatabaseManager,
) -> Result<User, String> {
    let client_id = custom_client_id
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| DEFAULT_CLIENT_ID.to_string());

    if client_id == DEFAULT_CLIENT_ID {
        return Err(
            "Cần cấu hình Google Client ID từ Google Cloud Console để kích hoạt đăng nhập Google OAuth chính thức."
                .to_string(),
        );
    }

    if client_id.len() > 200
        || !client_id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-'))
    {
        return Err("Google Client ID không hợp lệ.".to_string());
    }

    // 1. Bind local listener on 127.0.0.1:8989
    let redirect_uri = "http://127.0.0.1:8989/oauth/callback";
    let listener = TcpListener::bind("127.0.0.1:8989")
        .await
        .map_err(|e| format!("Không thể mở cổng 8989 để nhận callback Google: {}", e))?;

    // 2. Build official Google OAuth 2.0 Auth URL with state + S256 PKCE
    let state = Uuid::new_v4().simple().to_string();
    let code_verifier = format!(
        "{}{}",
        Uuid::new_v4().simple(),
        Uuid::new_v4().simple()
    );
    let code_challenge = URL_SAFE_NO_PAD.encode(Sha256::digest(code_verifier.as_bytes()));
    let auth_url = format!(
        "https://accounts.google.com/o/oauth2/v2/auth?client_id={}&redirect_uri={}&response_type=code&scope=openid%20email%20profile&access_type=offline&prompt=select_account&state={}&code_challenge={}&code_challenge_method=S256",
        client_id, redirect_uri, state, code_challenge
    );

    // Open user's default browser to Google login page (without spawning cmd.exe shell)
    #[cfg(target_os = "windows")]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x08000000;
        let _ = std::process::Command::new("rundll32")
            .args(["url.dll,FileProtocolHandler", &auth_url])
            .creation_flags(CREATE_NO_WINDOW)
            .spawn();
    }
    #[cfg(target_os = "macos")]
    {
        let _ = std::process::Command::new("open")
            .arg(&auth_url)
            .spawn();
    }
    #[cfg(target_os = "linux")]
    {
        let _ = std::process::Command::new("xdg-open")
            .arg(&auth_url)
            .spawn();
    }

    // 3. Wait for browser callback with timeout (90 seconds), validating OAuth state
    let timeout = Duration::from_secs(90);
    let expected_state = state.clone();
    let code = tokio::time::timeout(timeout, async {
        loop {
            let (mut stream, _) = match listener.accept().await {
                Ok(conn) => conn,
                Err(err) => return Err(format!("Lỗi kết nối callback Google: {}", err)),
            };
            let mut buf = [0u8; 4096];
            let n = match stream.read(&mut buf).await {
                Ok(n) => n,
                Err(_) => continue,
            };
            let req_text = String::from_utf8_lossy(&buf[..n]);
            let first_line = req_text.lines().next().unwrap_or("");
            let path = first_line.split_whitespace().nth(1).unwrap_or("");
            if !path.starts_with("/oauth/callback") {
                let _ = stream
                    .write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n")
                    .await;
                continue;
            }

            let query = path.split_once('?').map(|(_, q)| q).unwrap_or("");
            let params = parse_query_params(query);
            if params.get("state").map(|s| s.as_str()) != Some(expected_state.as_str()) {
                let response = build_html_response(
                    "Spytify - Xác thực thất bại",
                    "Xác thực thất bại",
                    "Phiên đăng nhập Google không hợp lệ. Vui lòng thử lại từ Spytify.",
                    true,
                );
                let _ = stream.write_all(response.as_bytes()).await;
                let _ = stream.flush().await;
                continue;
            }

            if let Some(code_val) = params.get("code").filter(|value| !value.is_empty()) {
                let response = build_html_response(
                    "Spytify - Đăng nhập thành công",
                    "Đăng nhập thành công!",
                    "Ứng dụng Spytify đang được mở lại. Bạn có thể đóng tab trình duyệt này.",
                    false,
                );
                let _ = stream.write_all(response.as_bytes()).await;
                let _ = stream.flush().await;
                return Ok(code_val.clone());
            }

            let response = build_html_response(
                "Spytify - Xác thực thất bại",
                "Xác thực thất bại",
                "Không nhận được mã xác thực từ Google. Vui lòng thử lại.",
                true,
            );
            let _ = stream.write_all(response.as_bytes()).await;
            let _ = stream.flush().await;
            return Err("Không nhận được mã xác thực từ Google".to_string());
        }
    })
    .await
    .map_err(|_| "Hết thời gian chờ đăng nhập từ trình duyệt Google (90s)".to_string())??;

    // 4. Exchange code for access token
    let client = reqwest::Client::new();
    let mut params = HashMap::new();
    params.insert("code", code.as_str());
    params.insert("client_id", client_id.as_str());
    params.insert("redirect_uri", redirect_uri);
    params.insert("grant_type", "authorization_code");
    params.insert("code_verifier", code_verifier.as_str());
    if let Some(secret) = client_secret.as_deref() {
        params.insert("client_secret", secret);
    }

    let token_res = client
        .post("https://oauth2.googleapis.com/token")
        .form(&params)
        .send()
        .await
        .map_err(|e| format!("Lỗi trao đổi token Google: {}", e))?;

    let token_data: GoogleTokenResponse = token_res
        .json()
        .await
        .map_err(|e| format!("Phản hồi token không hợp lệ từ Google: {}", e))?;

    let access_token = token_data
        .access_token
        .ok_or_else(|| "Google không trả về access_token hợp lệ".to_string())?;

    // 5. Fetch verified Google user info
    let user_info_res = client
        .get("https://www.googleapis.com/oauth2/v3/userinfo")
        .bearer_auth(access_token)
        .send()
        .await
        .map_err(|e| format!("Lỗi lấy thông tin Google User: {}", e))?;

    let user_info: GoogleUserInfo = user_info_res
        .json()
        .await
        .map_err(|e| format!("Dữ liệu người dùng Google không hợp lệ: {}", e))?;

    // 6. Save or login user in SQLite
    let name = user_info.name.unwrap_or_else(|| user_info.email.split('@').next().unwrap_or("Google User").to_string());
    db.google_login(&user_info.sub, &user_info.email, &name, user_info.picture.as_deref())
}
