use crate::env_config::{api_origin, supabase_anon_key, supabase_url};
use crate::library_db::LibraryDb;
use crate::security::{
    secure_store_get, secure_store_remove, secure_store_set, sign_client_attestation_with_secret,
};
use base64::Engine as _;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::io::{Read, Write};
use std::net::TcpListener;
use std::sync::OnceLock;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

const CLOUD_SESSION_KEY: &str = "spytify_cloud_session";
const ACCOUNT_API_URL: &str = "https://www.spytify.stream/api/account";

fn auth_http_client() -> &'static reqwest::Client {
    static CLIENT: OnceLock<reqwest::Client> = OnceLock::new();
    CLIENT.get_or_init(|| {
        reqwest::Client::builder()
            .connect_timeout(Duration::from_secs(6))
            .timeout(Duration::from_secs(12))
            .pool_max_idle_per_host(6)
            .build()
            .unwrap_or_else(|_| reqwest::Client::new())
    })
}

fn attach_attestation(
    mut req: reqwest::RequestBuilder,
    method: &str,
    path: &str,
) -> reqwest::RequestBuilder {
    let now_secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .ok();
    if let Some((ts, sig)) = sign_client_attestation_with_secret(method, path, None, now_secs) {
        req = req
            .header("x-spytify-client-ts", ts)
            .header("x-spytify-client-sig", sig);
    }
    req
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AccountLookupDto {
    pub found: bool,
    pub user_id: String,
    pub username: String,
    pub display_name: String,
    pub email: String,
    pub masked_email: String,
    pub has_2fa: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AuthSessionDto {
    pub user_id: String,
    pub email: String,
    pub display_name: String,
    pub authenticated: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct StoredCloudSession {
    access_token: String,
    refresh_token: String,
    user_id: String,
    email: String,
    display_name: String,
}

impl StoredCloudSession {
    fn to_dto(&self) -> AuthSessionDto {
        AuthSessionDto {
            user_id: self.user_id.clone(),
            email: self.email.clone(),
            display_name: self.display_name.clone(),
            authenticated: !self.access_token.is_empty(),
        }
    }
}

pub(crate) fn load_access_token() -> Option<(String, String, String)> {
    let raw = secure_store_get(CLOUD_SESSION_KEY).ok().flatten()?;
    let parsed: StoredCloudSession = serde_json::from_str(&raw).ok()?;
    if parsed.access_token.is_empty() {
        return None;
    }
    Some((parsed.access_token, parsed.user_id, parsed.display_name))
}

pub(crate) fn load_cloud_session_identity() -> Option<(String, String, String, String)> {
    let raw = secure_store_get(CLOUD_SESSION_KEY).ok().flatten()?;
    let parsed: StoredCloudSession = serde_json::from_str(&raw).ok()?;
    if parsed.access_token.is_empty() {
        return None;
    }
    Some((
        parsed.access_token,
        parsed.user_id,
        parsed.email,
        parsed.display_name,
    ))
}

pub(crate) async fn refresh_access_token_if_possible() -> Option<String> {
    let raw = secure_store_get(CLOUD_SESSION_KEY).ok().flatten()?;
    let mut stored: StoredCloudSession = serde_json::from_str(&raw).ok()?;
    let refresh_tok = stored.refresh_token.trim().to_string();
    if refresh_tok.is_empty() {
        return None;
    }
    let url = format!("{}/auth/v1/token?grant_type=refresh_token", supabase_url());
    let anon = supabase_anon_key();
    let resp = auth_http_client()
        .post(&url)
        .header("apikey", &anon)
        .header("Content-Type", "application/json")
        .json(&json!({ "refresh_token": refresh_tok }))
        .send()
        .await
        .ok()?;
    if !resp.status().is_success() {
        return None;
    }
    let val: Value = resp.json().await.ok()?;
    let new_access = val
        .get("access_token")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())?
        .to_string();
    let new_refresh = val
        .get("refresh_token")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
        .unwrap_or(refresh_tok);
    stored.access_token = new_access.clone();
    stored.refresh_token = new_refresh;
    if let Ok(serialized) = serde_json::to_string(&stored) {
        let _ = secure_store_set(CLOUD_SESSION_KEY, &serialized);
    }
    Some(new_access)
}

pub fn restore_session() -> AuthSessionDto {
    match secure_store_get(CLOUD_SESSION_KEY) {
        Ok(Some(raw)) => match serde_json::from_str::<StoredCloudSession>(&raw) {
            Ok(session) => session.to_dto(),
            Err(_) => empty_session(),
        },
        _ => empty_session(),
    }
}

fn empty_session() -> AuthSessionDto {
    AuthSessionDto {
        user_id: String::new(),
        email: String::new(),
        display_name: String::new(),
        authenticated: false,
    }
}

pub fn sign_out() -> Result<AuthSessionDto, String> {
    secure_store_remove(CLOUD_SESSION_KEY)?;
    Ok(empty_session())
}

pub async fn sign_in_password(
    email: &str,
    password: &str,
    totp_code: Option<&str>,
) -> Result<AuthSessionDto, String> {
    let raw_id = email.trim();
    let clean_id = if raw_id.contains('@') {
        raw_id
    } else {
        raw_id.trim_start_matches('@')
    };
    if clean_id.is_empty() || password.is_empty() {
        return Err("Vui lòng nhập tên đăng nhập/email và mật khẩu.".to_string());
    }
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(10))
        .build()
        .map_err(|e| e.to_string())?;

    let mut login_body = json!({
        "action": "login",
        "identifier": clean_id,
        "password": password,
    });
    if let Some(code) = totp_code.map(str::trim).filter(|s| !s.is_empty()) {
        if let Some(map) = login_body.as_object_mut() {
            map.insert("totpCode".to_string(), json!(code));
        }
    }

    let mut req = client
        .post(ACCOUNT_API_URL)
        .header("Content-Type", "application/json")
        .json(&login_body);
    if let Some((ts, sig)) = sign_client_attestation_with_secret("POST", "/api/account", None, None)
    {
        req = req
            .header("x-spytify-client-ts", ts)
            .header("x-spytify-client-sig", sig);
    }

    let mut account_invalid_creds = false;
    let should_fallback = match req.send().await {
        Ok(resp) => {
            let status = resp.status();
            let txt = resp.text().await.unwrap_or_default();
            if status.is_success() {
                if let Ok(val) = serde_json::from_str::<Value>(&txt) {
                    let stored = parse_account_api_login_response(&val, clean_id)?;
                    let serialized = serde_json::to_string(&stored).map_err(|e| e.to_string())?;
                    secure_store_set(CLOUD_SESSION_KEY, &serialized)?;
                    return Ok(stored.to_dto());
                }
            }
            if matches!(status.as_u16(), 400 | 401 | 403) {
                let server_msg = serde_json::from_str::<Value>(&txt)
                    .ok()
                    .and_then(|v| {
                        v.get("error")
                            .or_else(|| v.get("message"))
                            .or_else(|| v.get("msg"))
                            .and_then(|s| s.as_str())
                            .map(|s| s.trim().to_string())
                    })
                    .filter(|s| !s.is_empty());
                if let Some(msg) = server_msg {
                    if msg.eq_ignore_ascii_case("Invalid credentials") {
                        account_invalid_creds = true;
                        true
                    } else {
                        return Err(msg);
                    }
                } else {
                    account_invalid_creds = true;
                    true
                }
            } else if matches!(status.as_u16(), 404 | 503) {
                true
            } else {
                return Err(format!("Đăng nhập thất bại (HTTP {status})."));
            }
        }
        Err(_) => true,
    };

    if !should_fallback {
        return Err("Tên đăng nhập/email hoặc mật khẩu không đúng.".to_string());
    }

    let base = supabase_url();
    let anon = supabase_anon_key();
    let fallback_email = if clean_id.contains('@') {
        Some(clean_id.to_string())
    } else {
        let encoded = percent_encode_component(clean_id);
        let lookup_url = format!(
            "{base}/rest/v1/spytify_profiles?username=ilike.{encoded}&select=email&limit=1"
        );
        match client
            .get(&lookup_url)
            .header("apikey", &anon)
            .header("Authorization", format!("Bearer {anon}"))
            .send()
            .await
        {
            Ok(resp) if resp.status().is_success() => resp
                .json::<Vec<Value>>()
                .await
                .ok()
                .and_then(|rows| rows.into_iter().next())
                .and_then(|row| {
                    row.get("email")
                        .and_then(|v| v.as_str())
                        .map(str::trim)
                        .filter(|s| s.contains('@'))
                        .map(str::to_string)
                }),
            _ => None,
        }
    };

    let Some(resolved_email) = fallback_email else {
        if account_invalid_creds {
            return Err(
                "Sai tên đăng nhập hoặc mật khẩu. Nếu tài khoản liên kết Google mới, hãy đăng nhập bằng Google rồi đặt lại mật khẩu trong Cài đặt."
                    .to_string(),
            );
        }
        return Err(
            "Không thể kết nối máy chủ tài khoản Spytify. Vui lòng thử lại hoặc đăng nhập bằng Email."
                .to_string(),
        );
    };

    let resp = client
        .post(format!("{base}/auth/v1/token?grant_type=password"))
        .header("apikey", &anon)
        .header("Content-Type", "application/json")
        .json(&json!({ "email": resolved_email, "password": password }))
        .send()
        .await
        .map_err(|e| format!("Không thể kết nối máy chủ xác thực: {e}"))?;

    if !resp.status().is_success() {
        if account_invalid_creds {
            return Err(
                "Sai tên đăng nhập hoặc mật khẩu. Nếu tài khoản liên kết Google mới, hãy đăng nhập bằng Google rồi đặt lại mật khẩu trong Cài đặt."
                    .to_string(),
            );
        }
        let txt = resp.text().await.unwrap_or_default();
        return Err(format!("Đăng nhập thất bại: {}", txt.trim()));
    }

    let val: Value = resp.json().await.map_err(|e| e.to_string())?;
    persist_supabase_session(&val, &resolved_email)
}

fn parse_account_api_login_response(
    val: &Value,
    fallback_identifier: &str,
) -> Result<StoredCloudSession, String> {
    if val.get("requires2fa").and_then(|v| v.as_bool()) == Some(true)
        && val
            .get("token")
            .and_then(|v| v.as_str())
            .map(|s| s.trim().is_empty())
            .unwrap_or(true)
    {
        return Err("REQUIRES_2FA".to_string());
    }
    let ok = val.get("ok").and_then(|v| v.as_bool()).unwrap_or(false);
    let profile = val
        .get("profile")
        .ok_or_else(|| "Tên đăng nhập/email hoặc mật khẩu không đúng.".to_string())?;
    let user_id = profile
        .get("id")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .ok_or_else(|| "Phản hồi đăng nhập thiếu profile.id.".to_string())?
        .to_string();
    if !ok {
        return Err("Tên đăng nhập/email hoặc mật khẩu không đúng.".to_string());
    }

    let raw_token = val
        .get("token")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .unwrap_or("")
        .to_string();
    let access_token = if raw_token.is_empty() {
        format!("spytify_profile_{user_id}")
    } else {
        raw_token
    };
    let email = val
        .get("email")
        .or_else(|| profile.get("email"))
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(fallback_identifier)
        .to_string();
    let display_name = profile
        .get("display_name")
        .or_else(|| profile.get("username"))
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(fallback_identifier)
        .to_string();

    Ok(StoredCloudSession {
        access_token,
        refresh_token: String::new(),
        user_id,
        email,
        display_name,
    })
}

pub async fn sign_up_password(
    email: &str,
    password: &str,
    display_name: &str,
) -> Result<AuthSessionDto, String> {
    let clean_email = email.trim();
    let clean_name = display_name.trim();
    if !clean_email.contains('@') {
        return Err(
            "Đăng ký tài khoản Cloud cần nhập đúng định dạng Email (ví dụ: ten@gmail.com)."
                .to_string(),
        );
    }
    if clean_email.is_empty() || password.len() < 6 {
        return Err("Email không hợp lệ hoặc mật khẩu phải từ 6 ký tự.".to_string());
    }
    let base = supabase_url();
    let anon = supabase_anon_key();
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(10))
        .build()
        .map_err(|e| e.to_string())?;

    let resp = client
        .post(format!("{base}/auth/v1/signup"))
        .header("apikey", &anon)
        .header("Content-Type", "application/json")
        .json(&json!({
            "email": clean_email,
            "password": password,
            "data": { "display_name": if clean_name.is_empty() { clean_email } else { clean_name } }
        }))
        .send()
        .await
        .map_err(|e| format!("Không thể đăng ký tài khoản: {e}"))?;

    if !resp.status().is_success() {
        let txt = resp.text().await.unwrap_or_default();
        return Err(format!("Đăng ký thất bại: {}", txt.trim()));
    }

    let val: Value = resp.json().await.map_err(|e| e.to_string())?;
    if val.get("access_token").is_some() {
        return persist_supabase_session(&val, clean_email);
    }
    Ok(AuthSessionDto {
        user_id: val
            .pointer("/user/id")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string(),
        email: clean_email.to_string(),
        display_name: if clean_name.is_empty() {
            clean_email.to_string()
        } else {
            clean_name.to_string()
        },
        authenticated: false,
    })
}

fn persist_supabase_session(val: &Value, fallback_email: &str) -> Result<AuthSessionDto, String> {
    let access_token = val
        .get("access_token")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();
    if access_token.is_empty() {
        return Err("Phản hồi thiếu access_token.".to_string());
    }
    let refresh_token = val
        .get("refresh_token")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();
    let user_id = val
        .pointer("/user/id")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();
    let email = val
        .pointer("/user/email")
        .and_then(|v| v.as_str())
        .unwrap_or(fallback_email)
        .to_string();
    let display_name = val
        .pointer("/user/user_metadata/display_name")
        .or_else(|| val.pointer("/user/user_metadata/full_name"))
        .and_then(|v| v.as_str())
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| email.split('@').next().unwrap_or("Listener"))
        .to_string();

    let stored = StoredCloudSession {
        access_token,
        refresh_token,
        user_id,
        email,
        display_name,
    };
    let serialized = serde_json::to_string(&stored).map_err(|e| e.to_string())?;
    secure_store_set(CLOUD_SESSION_KEY, &serialized)?;
    Ok(stored.to_dto())
}

pub async fn sync_favorites_to_cloud() -> Result<u32, String> {
    let (token, user_id, _) =
        load_access_token().ok_or_else(|| "Chưa đăng nhập tài khoản Spytify Cloud.".to_string())?;
    let favorites = LibraryDb::open_default()?.get_favorites()?;
    let payload_rows: Vec<Value> = favorites
        .iter()
        .map(|t| {
            json!({
                "user_id": user_id,
                "track_id": t.id,
                "title": t.title,
                "artist": t.artist,
                "album": t.album,
                "duration_secs": t.duration_secs,
                "path_or_url": t.path_or_url,
                "source": t.source.as_str(),
            })
        })
        .collect();

    let base = supabase_url();
    let anon = supabase_anon_key();
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(10))
        .build()
        .map_err(|e| e.to_string())?;

    let resp = client
        .post(format!("{base}/rest/v1/user_favorites"))
        .header("apikey", &anon)
        .header("Authorization", format!("Bearer {token}"))
        .header("Prefer", "resolution=merge-duplicates")
        .json(&payload_rows)
        .send()
        .await
        .map_err(|e| format!("Lỗi đồng bộ yêu thích: {e}"))?;

    if !resp.status().is_success() {
        return Err(format!("Máy chủ đồng bộ trả về HTTP {}", resp.status()));
    }
    Ok(favorites.len() as u32)
}

fn percent_encode_component(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    for b in raw.as_bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(*b as char);
            }
            _ => out.push_str(&format!("%{:02X}", b)),
        }
    }
    out
}

pub fn parse_google_oauth_tokens(json_body: &str) -> Result<(String, String), String> {
    let val: Value =
        serde_json::from_str(json_body).map_err(|_| "Dữ liệu OAuth không hợp lệ.".to_string())?;
    let access_token = val
        .get("access_token")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .ok_or_else(|| {
            val.get("error_description")
                .or_else(|| val.get("error"))
                .and_then(|v| v.as_str())
                .unwrap_or("Không nhận được access_token từ Google.")
                .to_string()
        })?
        .to_string();
    let refresh_token = val
        .get("refresh_token")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .trim()
        .to_string();
    Ok((access_token, refresh_token))
}

pub fn build_google_session_from_user_json(
    access_token: String,
    refresh_token: String,
    user_val: &Value,
) -> Result<AuthSessionDto, String> {
    let user_id = user_val
        .get("id")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .trim()
        .to_string();
    let email = user_val
        .get("email")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .trim()
        .to_string();
    let display_name = user_val
        .pointer("/user_metadata/full_name")
        .or_else(|| user_val.pointer("/user_metadata/name"))
        .or_else(|| user_val.pointer("/user_metadata/display_name"))
        .and_then(|v| v.as_str())
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| email.split('@').next().unwrap_or("Google User"))
        .trim()
        .to_string();

    if user_id.is_empty() && email.is_empty() {
        return Err("Không lấy được thông tin tài khoản từ Google OAuth.".to_string());
    }

    let stored = StoredCloudSession {
        access_token,
        refresh_token,
        user_id,
        email,
        display_name,
    };
    let serialized = serde_json::to_string(&stored).map_err(|e| e.to_string())?;
    secure_store_set(CLOUD_SESSION_KEY, &serialized)?;
    Ok(stored.to_dto())
}

fn open_system_browser(url: &str) -> Result<(), String> {
    #[cfg(target_os = "windows")]
    {
        std::process::Command::new("rundll32")
            .args(["url.dll,FileProtocolHandler", url])
            .spawn()
            .map_err(|e| format!("Không mở được trình duyệt: {e}"))?;
        return Ok(());
    }
    #[cfg(not(target_os = "windows"))]
    {
        let _ = url;
        Err("Đăng nhập Google chưa hỗ trợ trên thiết bị này. Hãy đăng nhập bằng email.".to_string())
    }
}

fn wait_for_oauth_loopback(listener: TcpListener) -> Result<(String, String), String> {
    const SPYTIFY_MARK_PNG: &[u8] =
        include_bytes!("../../ferrum-flutter/assets/icons/spytify_mark.png");
    let logo_b64 = base64::engine::general_purpose::STANDARD.encode(SPYTIFY_MARK_PNG);
    let html_page_template = r##"<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Spytify Ferrum — Google OAuth</title>
  <link rel="icon" type="image/png" href="data:image/png;base64,__SPYTIFY_LOGO_B64__">
  <style>
    :root {
      color-scheme: dark;
      --bg: #07070b;
      --card-bg: rgba(17, 17, 25, 0.86);
      --card-border: rgba(255, 255, 255, 0.09);
      --text-primary: #f4f4f6;
      --text-secondary: #a1a1aa;
      --text-muted: #71717a;
      --glow-a: rgba(99, 102, 241, 0.24);
      --glow-b: rgba(139, 92, 246, 0.16);
      --accent: #6366f1;
      --accent-soft: rgba(99, 102, 241, 0.14);
      --emerald: #10b981;
      --danger: #ef4444;
    }

    body[data-state="success"] {
      --glow-a: rgba(16, 185, 129, 0.24);
      --glow-b: rgba(244, 63, 94, 0.12);
      --accent: #10b981;
      --accent-soft: rgba(16, 185, 129, 0.14);
    }

    body[data-state="error"] {
      --glow-a: rgba(239, 68, 68, 0.22);
      --glow-b: rgba(249, 115, 22, 0.1);
      --accent: #ef4444;
      --accent-soft: rgba(239, 68, 68, 0.14);
    }

    * {
      box-sizing: border-box;
    }

    html, body {
      margin: 0;
      padding: 0;
      min-height: 100%;
    }

    body {
      position: relative;
      min-height: 100vh;
      display: flex;
      align-items: center;
      justify-content: center;
      padding: 24px 0;
      background: var(--bg);
      color: var(--text-primary);
      font-family: "Inter", "Segoe UI", system-ui, -apple-system, BlinkMacSystemFont, sans-serif;
      overflow: hidden;
      -webkit-font-smoothing: antialiased;
    }

    .ambient {
      position: fixed;
      inset: -20%;
      pointer-events: none;
      z-index: 0;
      background:
        radial-gradient(circle at 38% 36%, var(--glow-a), transparent 44%),
        radial-gradient(circle at 66% 68%, var(--glow-b), transparent 46%);
      filter: blur(28px);
      transition: background 0.65s ease, opacity 0.65s ease;
      animation: drift 10s ease-in-out infinite alternate;
    }

    .grid-overlay {
      position: fixed;
      inset: 0;
      pointer-events: none;
      z-index: 0;
      background-image:
        linear-gradient(rgba(255, 255, 255, 0.022) 1px, transparent 1px),
        linear-gradient(90deg, rgba(255, 255, 255, 0.022) 1px, transparent 1px);
      background-size: 40px 40px;
      mask-image: radial-gradient(circle at center, rgba(0, 0, 0, 0.72), transparent 72%);
      -webkit-mask-image: radial-gradient(circle at center, rgba(0, 0, 0, 0.72), transparent 72%);
    }

    @keyframes drift {
      from { transform: translate3d(-1.5%, -1%, 0) scale(1); }
      to { transform: translate3d(1.5%, 1.2%, 0) scale(1.06); }
    }

    .card {
      position: relative;
      z-index: 1;
      width: calc(100% - 32px);
      max-width: 440px;
      padding: 36px 32px 32px;
      border-radius: 24px;
      background: var(--card-bg);
      border: 1px solid var(--card-border);
      backdrop-filter: blur(20px);
      -webkit-backdrop-filter: blur(20px);
      box-shadow:
        0 28px 80px rgba(0, 0, 0, 0.62),
        0 8px 24px rgba(0, 0, 0, 0.4),
        inset 0 1px 0 rgba(255, 255, 255, 0.1);
      text-align: center;
      overflow: hidden;
      animation: card-enter 0.45s cubic-bezier(0.22, 1, 0.36, 1) both;
    }

    .card::before {
      content: "";
      position: absolute;
      top: 0;
      left: 14%;
      right: 14%;
      height: 1px;
      background: linear-gradient(90deg, transparent, rgba(255, 255, 255, 0.28), transparent);
      pointer-events: none;
    }

    @keyframes card-enter {
      from {
        opacity: 0;
        transform: translateY(14px) scale(0.97);
      }
      to {
        opacity: 1;
        transform: translateY(0) scale(1);
      }
    }

    .brand-pill {
      display: inline-flex;
      align-items: center;
      gap: 8px;
      padding: 6px 13px 6px 10px;
      margin-bottom: 26px;
      border-radius: 999px;
      background: rgba(255, 255, 255, 0.045);
      border: 1px solid rgba(255, 255, 255, 0.08);
      font-size: 12px;
      font-weight: 600;
      letter-spacing: 0.02em;
      color: #e4e4e7;
    }

    .brand-mark {
      width: 18px;
      height: 18px;
      display: flex;
      align-items: center;
      justify-content: center;
      color: var(--accent);
      transition: color 0.4s ease;
    }

    .status-wrap {
      position: relative;
      width: 72px;
      height: 72px;
      margin: 0 auto 22px;
    }

    .icon-box {
      position: absolute;
      inset: 0;
      border-radius: 50%;
      display: flex;
      align-items: center;
      justify-content: center;
      opacity: 0;
      transform: scale(0.75);
      transition: opacity 0.35s ease, transform 0.45s cubic-bezier(0.22, 1, 0.36, 1);
      pointer-events: none;
    }

    body[data-state="loading"] .icon-loading,
    body[data-state="success"] .icon-success,
    body[data-state="error"] .icon-error {
      opacity: 1;
      transform: scale(1);
    }

    .spinner {
      width: 58px;
      height: 58px;
      border-radius: 50%;
      border: 3px solid rgba(255, 255, 255, 0.1);
      border-top-color: #818cf8;
      border-right-color: rgba(129, 140, 248, 0.45);
      animation: spin 0.85s linear infinite;
    }

    @keyframes spin {
      to { transform: rotate(360deg); }
    }

    .icon-success {
      background: radial-gradient(circle at 30% 30%, rgba(52, 211, 153, 0.24), rgba(16, 185, 129, 0.1));
      border: 1.5px solid rgba(52, 211, 153, 0.48);
      box-shadow: 0 0 36px rgba(16, 185, 129, 0.28);
    }

    .icon-success::after {
      content: "";
      position: absolute;
      inset: -1px;
      border-radius: 50%;
      border: 1.5px solid rgba(52, 211, 153, 0.55);
      opacity: 0;
    }

    body[data-state="success"] .icon-success::after {
      animation: pulse-ring 1.8s cubic-bezier(0.16, 1, 0.3, 1) infinite;
    }

    @keyframes pulse-ring {
      0% {
        transform: scale(1);
        opacity: 0.65;
      }
      100% {
        transform: scale(1.42);
        opacity: 0;
      }
    }

    .check-path {
      stroke-dasharray: 42;
      stroke-dashoffset: 42;
      transition: stroke-dashoffset 0.55s cubic-bezier(0.65, 0, 0.35, 1) 0.12s;
    }

    body[data-state="success"] .check-path {
      stroke-dashoffset: 0;
    }

    .icon-error {
      background: radial-gradient(circle at 30% 30%, rgba(248, 113, 113, 0.22), rgba(239, 68, 68, 0.1));
      border: 1.5px solid rgba(248, 113, 113, 0.45);
      box-shadow: 0 0 32px rgba(239, 68, 68, 0.22);
    }

    h1 {
      margin: 0 0 10px;
      font-size: 22px;
      font-weight: 700;
      letter-spacing: -0.02em;
      line-height: 1.3;
      color: var(--text-primary);
    }

    #status {
      margin: 0 auto;
      max-width: 340px;
      font-size: 14px;
      line-height: 1.6;
      color: var(--text-secondary);
    }

    .verified-pill {
      display: none;
      align-items: center;
      justify-content: center;
      gap: 8px;
      margin: 22px auto 0;
      padding: 6px 13px;
      width: fit-content;
      border-radius: 999px;
      background: rgba(16, 185, 129, 0.1);
      border: 1px solid rgba(52, 211, 153, 0.26);
      font-size: 12px;
      font-weight: 500;
      color: #6ee7b7;
    }

    body[data-state="success"] .verified-pill {
      display: inline-flex;
      animation: fade-up 0.4s ease 0.2s both;
    }

    .live-dot {
      width: 7px;
      height: 7px;
      border-radius: 50%;
      background: #34d399;
      box-shadow: 0 0 10px #34d399;
      animation: blink 2s ease-in-out infinite;
    }

    @keyframes blink {
      0%, 100% { opacity: 1; transform: scale(1); }
      50% { opacity: 0.45; transform: scale(0.85); }
    }

    .actions {
      display: none;
      flex-direction: column;
      align-items: center;
      gap: 10px;
      margin-top: 26px;
    }

    body[data-state="success"] .actions,
    body[data-state="error"] .actions {
      display: flex;
      animation: fade-up 0.4s ease 0.26s both;
    }

    @keyframes fade-up {
      from {
        opacity: 0;
        transform: translateY(6px);
      }
      to {
        opacity: 1;
        transform: translateY(0);
      }
    }

    .btn-close {
      appearance: none;
      border: 1px solid rgba(255, 255, 255, 0.14);
      border-radius: 12px;
      padding: 11px 22px;
      width: 100%;
      background: linear-gradient(180deg, rgba(255, 255, 255, 0.12), rgba(255, 255, 255, 0.06));
      color: #fafafa;
      font-family: inherit;
      font-size: 13.5px;
      font-weight: 600;
      cursor: pointer;
      transition: transform 0.16s ease, border-color 0.2s ease, background 0.2s ease, box-shadow 0.2s ease;
    }

    body[data-state="success"] .btn-close {
      background: linear-gradient(180deg, #10b981, #059669);
      border-color: rgba(110, 231, 183, 0.45);
      color: #03150e;
      box-shadow: 0 10px 26px rgba(16, 185, 129, 0.28);
    }

    .btn-close:hover {
      transform: translateY(-1px);
      filter: brightness(1.06);
    }

    .btn-close:active {
      transform: translateY(0) scale(0.99);
    }

    .close-hint {
      display: none;
      margin: 2px 0 0;
      font-size: 12px;
      color: var(--text-muted);
    }

    .close-hint.visible {
      display: block;
    }

    kbd {
      display: inline-block;
      padding: 1px 6px;
      border-radius: 5px;
      background: rgba(255, 255, 255, 0.07);
      border: 1px solid rgba(255, 255, 255, 0.12);
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
      font-size: 11px;
      color: #d4d4d8;
    }
  </style>
</head>
<body data-state="loading">
  <div class="ambient" aria-hidden="true"></div>
  <div class="grid-overlay" aria-hidden="true"></div>

  <main class="card" role="status" aria-live="polite">
    <div class="brand-pill">
      <span class="brand-mark" aria-hidden="true">
        <img src="data:image/png;base64,__SPYTIFY_LOGO_B64__" alt="Spytify" width="18" height="18" style="display:block;border-radius:4px;object-fit:contain;">
      </span>
      <span>Spytify Ferrum</span>
    </div>

    <div class="status-wrap" aria-hidden="true">
      <div class="icon-box icon-loading">
        <div class="spinner"></div>
      </div>

      <div class="icon-box icon-success">
        <svg viewBox="0 0 36 36" width="34" height="34" fill="none">
          <path class="check-path" d="M9.5 18.5L15.2 24.2L26.5 12" stroke="#34d399" stroke-width="3.2" stroke-linecap="round" stroke-linejoin="round"/>
        </svg>
      </div>

      <div class="icon-box icon-error">
        <svg viewBox="0 0 36 36" width="32" height="32" fill="none">
          <path d="M12.5 12.5L23.5 23.5M23.5 12.5L12.5 23.5" stroke="#f87171" stroke-width="3" stroke-linecap="round"/>
        </svg>
      </div>
    </div>

    <h1 id="title">Đang hoàn tất đăng nhập...</h1>
    <p id="status">Đang đồng bộ phiên Google với Spytify Ferrum.</p>

    <div class="verified-pill">
      <span class="live-dot" aria-hidden="true"></span>
      <span>Google OAuth • spytify.stream</span>
    </div>

    <div class="actions">
      <button type="button" id="closeBtn" class="btn-close">Đóng tab này</button>
      <p id="closeHint" class="close-hint">Nhấn <kbd>Ctrl</kbd> + <kbd>W</kbd> nếu trình duyệt không tự đóng tab.</p>
    </div>
  </main>

  <script>
    (async () => {
      const body = document.body;
      const titleEl = document.getElementById('title');
      const statusEl = document.getElementById('status');
      const closeBtn = document.getElementById('closeBtn');
      const closeHint = document.getElementById('closeHint');

      const hashParams = new URLSearchParams(window.location.hash.replace(/^#/, ''));
      const queryParams = new URLSearchParams(window.location.search);
      const access_token = hashParams.get('access_token') || queryParams.get('access_token') || '';
      const refresh_token = hashParams.get('refresh_token') || queryParams.get('refresh_token') || '';
      const error = hashParams.get('error_description') || hashParams.get('error') || queryParams.get('error_description') || queryParams.get('error') || '';

      try {
        window.history.replaceState(null, '', '/oauth/callback');
      } catch (_) {}

      closeBtn.addEventListener('click', () => {
        try { window.close(); } catch (_) {}
        setTimeout(() => {
          closeHint.classList.add('visible');
        }, 180);
      });

      try {
        await fetch('/complete', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ access_token, refresh_token, error })
        });
      } catch (_) {}

      if (access_token) {
        body.setAttribute('data-state', 'success');
        titleEl.textContent = 'Đăng nhập thành công!';
        statusEl.textContent = 'Tài khoản Google của bạn đã được kết nối. Bạn có thể đóng tab này và quay lại ứng dụng Spytify Ferrum.';
        document.title = 'Đăng nhập thành công — Spytify Ferrum';
      } else {
        body.setAttribute('data-state', 'error');
        titleEl.textContent = 'Đăng nhập chưa hoàn tất';
        statusEl.textContent = error || 'Vui lòng quay lại Spytify Ferrum và thử đăng nhập lại.';
        document.title = 'Đăng nhập chưa hoàn tất — Spytify Ferrum';
      }
    })();
  </script>
</body>
</html>"##;
    let html_page = html_page_template.replace("__SPYTIFY_LOGO_B64__", &logo_b64);

    let deadline = Instant::now() + Duration::from_secs(180);
    loop {
        if Instant::now() >= deadline {
            return Err("Hết thời gian chờ đăng nhập Google (180 giây).".to_string());
        }
        match listener.accept() {
            Ok((mut stream, _)) => {
                let _ = stream.set_read_timeout(Some(Duration::from_secs(5)));
                let mut buf = [0u8; 16384];
                let n = stream.read(&mut buf).unwrap_or(0);
                if n == 0 {
                    continue;
                }
                let raw_req = String::from_utf8_lossy(&buf[..n]).to_string();
                let first_line = raw_req.lines().next().unwrap_or("");
                if first_line.starts_with("POST /complete") {
                    let body = raw_req
                        .split("\r\n\r\n")
                        .nth(1)
                        .or_else(|| raw_req.split("\n\n").nth(1))
                        .unwrap_or("")
                        .trim();
                    let resp = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\nContent-Length: 11\r\n\r\n{\"ok\":true}";
                    let _ = stream.write_all(resp.as_bytes());
                    let _ = stream.flush();
                    return parse_google_oauth_tokens(body);
                }

                let resp = format!(
                    "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\nContent-Length: {}\r\n\r\n{}",
                    html_page.len(),
                    html_page
                );
                let _ = stream.write_all(resp.as_bytes());
                let _ = stream.flush();
            }
            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                std::thread::sleep(Duration::from_millis(80));
            }
            Err(e) => return Err(format!("Lỗi cổng OAuth cục bộ: {e}")),
        }
    }
}

fn build_google_oauth_start_url(
    use_custom_proxy: bool,
    api_origin: &str,
    supabase_url: &str,
    redirect_to: &str,
) -> String {
    let encoded_redirect = percent_encode_component(redirect_to);
    if use_custom_proxy {
        format!(
            "{}/api/auth-google?action=start&redirect_to={encoded_redirect}",
            api_origin.trim_end_matches('/')
        )
    } else {
        format!(
            "{}/auth/v1/authorize?provider=google&redirect_to={encoded_redirect}&prompt=select_account",
            supabase_url.trim_end_matches('/')
        )
    }
}

async fn is_custom_google_oauth_proxy_ready(origin: &str) -> bool {
    let Ok(client) = reqwest::Client::builder()
        .timeout(Duration::from_millis(2500))
        .build()
    else {
        return false;
    };
    let url = format!("{}/api/auth-google?health=1", origin.trim_end_matches('/'));
    let Ok(resp) = client.get(&url).send().await else {
        return false;
    };
    if !resp.status().is_success() {
        return false;
    }
    resp.json::<Value>()
        .await
        .ok()
        .and_then(|v| v.get("configured").and_then(|c| c.as_bool()))
        .unwrap_or(false)
}

pub async fn sign_in_with_google_oauth() -> Result<AuthSessionDto, String> {
    let listener = match TcpListener::bind("127.0.0.1:8989") {
        Ok(l) => l,
        Err(_) => TcpListener::bind("127.0.0.1:0")
            .map_err(|e| format!("Không mở được cổng OAuth: {e}"))?,
    };
    listener
        .set_nonblocking(true)
        .map_err(|e| format!("Không cấu hình nonblocking OAuth: {e}"))?;
    let port = listener
        .local_addr()
        .map_err(|e| format!("Không đọc được port OAuth: {e}"))?
        .port();

    let redirect_to = format!("http://127.0.0.1:{port}/oauth/callback");
    let origin = api_origin();
    let use_proxy = is_custom_google_oauth_proxy_ready(&origin).await;
    let oauth_url = build_google_oauth_start_url(
        use_proxy,
        &origin,
        &supabase_url(),
        &redirect_to,
    );
    open_system_browser(&oauth_url)?;

    let (access_token, refresh_token) =
        tokio::task::spawn_blocking(move || wait_for_oauth_loopback(listener))
            .await
            .map_err(|e| format!("Lỗi tác vụ Google OAuth: {e}"))??;

    let base = supabase_url();
    let anon = supabase_anon_key();
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(10))
        .build()
        .map_err(|e| e.to_string())?;
    let user_resp = client
        .get(format!("{base}/auth/v1/user"))
        .header("apikey", &anon)
        .bearer_auth(&access_token)
        .send()
        .await
        .map_err(|e| format!("Không lấy được hồ sơ Google: {e}"))?;

    if !user_resp.status().is_success() {
        return Err(format!(
            "Xác thực Google thất bại (HTTP {}).",
            user_resp.status().as_u16()
        ));
    }
    let user_val: Value = user_resp.json().await.map_err(|e| e.to_string())?;
    let fallback_email = user_val
        .get("email")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .trim()
        .to_string();
    let fallback_name = user_val
        .pointer("/user_metadata/full_name")
        .or_else(|| user_val.pointer("/user_metadata/name"))
        .or_else(|| user_val.pointer("/user_metadata/display_name"))
        .and_then(|v| v.as_str())
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| fallback_email.split('@').next().unwrap_or("Google User"))
        .trim()
        .to_string();
    let incoming_avatar = user_val
        .pointer("/user_metadata/avatar_url")
        .or_else(|| user_val.pointer("/user_metadata/picture"))
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty());

    let mut account_req = client
        .post(format!("{}/api/account", origin.trim_end_matches('/')))
        .header("Content-Type", "application/json")
        .bearer_auth(&access_token)
        .json(&json!({
            "action": "google_login",
            "displayName": fallback_name,
            "avatar": incoming_avatar,
        }));
    if let Some((ts, sig)) = sign_client_attestation_with_secret("POST", "/api/account", None, None)
    {
        account_req = account_req
            .header("x-spytify-client-ts", ts)
            .header("x-spytify-client-sig", sig);
    }

    if let Ok(acct_resp) = account_req.send().await {
        if acct_resp.status().is_success() {
            if let Ok(acct_val) = acct_resp.json::<Value>().await {
                if acct_val.get("ok").and_then(|v| v.as_bool()) == Some(true) {
                    if let Some(profile) = acct_val.get("profile") {
                        if let Some(profile_id) = profile
                            .get("id")
                            .and_then(|v| v.as_str())
                            .map(str::trim)
                            .filter(|s| !s.is_empty())
                        {
                            let resolved_token = acct_val
                                .get("token")
                                .and_then(|v| v.as_str())
                                .map(str::trim)
                                .filter(|s| !s.is_empty())
                                .map(str::to_string)
                                .unwrap_or_else(|| access_token.clone());
                            let resolved_email = acct_val
                                .get("email")
                                .or_else(|| profile.get("email"))
                                .or_else(|| user_val.get("email"))
                                .and_then(|v| v.as_str())
                                .map(str::trim)
                                .filter(|s| !s.is_empty())
                                .unwrap_or(&fallback_email)
                                .to_string();
                            let resolved_name = profile
                                .get("display_name")
                                .or_else(|| profile.get("username"))
                                .and_then(|v| v.as_str())
                                .map(str::trim)
                                .filter(|s| !s.is_empty())
                                .unwrap_or(&fallback_name)
                                .to_string();
                            let stored = StoredCloudSession {
                                access_token: resolved_token,
                                refresh_token,
                                user_id: profile_id.to_string(),
                                email: resolved_email,
                                display_name: resolved_name,
                            };
                            let serialized =
                                serde_json::to_string(&stored).map_err(|e| e.to_string())?;
                            secure_store_set(CLOUD_SESSION_KEY, &serialized)?;
                            return Ok(stored.to_dto());
                        }
                    }
                }
            }
        }
    }

    build_google_session_from_user_json(access_token, refresh_token, &user_val)
}

pub async fn send_otp_email(email: &str, create_user: bool) -> Result<(), String> {
    let clean_email = email.trim().to_ascii_lowercase();
    if !clean_email.contains('@') || !clean_email.contains('.') {
        return Err("Email nhận mã OTP không hợp lệ.".to_string());
    }
    let endpoint = format!("{}/api/otp", api_origin());
    let resp = auth_http_client()
        .post(&endpoint)
        .json(&json!({
            "email": clean_email,
            "createUser": create_user,
        }))
        .send()
        .await
        .map_err(|e| format!("Lỗi gửi yêu cầu OTP: {e}"))?;

    if !resp.status().is_success() {
        let val: Value = resp.json().await.unwrap_or(Value::Null);
        let msg = val
            .get("error")
            .and_then(|v| v.as_str())
            .unwrap_or("Không gửi được email OTP.");
        return Err(msg.to_string());
    }
    Ok(())
}

pub fn parse_account_lookup_response(val: &Value) -> AccountLookupDto {
    let found = val.get("found").and_then(|v| v.as_bool()).unwrap_or(false);
    if !found {
        return AccountLookupDto {
            found: false,
            user_id: String::new(),
            username: String::new(),
            display_name: String::new(),
            email: String::new(),
            masked_email: String::new(),
            has_2fa: false,
        };
    }
    AccountLookupDto {
        found: true,
        user_id: val
            .get("id")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .trim()
            .to_string(),
        username: val
            .get("username")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .trim()
            .to_string(),
        display_name: val
            .get("displayName")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .trim()
            .to_string(),
        email: val
            .get("email")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .trim()
            .to_string(),
        masked_email: val
            .get("maskedEmail")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .trim()
            .to_string(),
        has_2fa: val.get("has2Fa").and_then(|v| v.as_bool()).unwrap_or(false),
    }
}

pub async fn lookup_account(identifier: &str) -> Result<AccountLookupDto, String> {
    let clean = identifier.trim().trim_start_matches('@');
    if clean.is_empty() {
        return Err("Vui lòng nhập email hoặc username.".to_string());
    }
    let endpoint = format!("{}/api/account", api_origin());
    let req = attach_attestation(
        auth_http_client().post(&endpoint).json(&json!({
            "action": "lookup_account",
            "identifier": clean,
        })),
        "POST",
        "/api/account",
    );
    let resp = req
        .send()
        .await
        .map_err(|e| format!("Không tra cứu được tài khoản: {e}"))?;
    let val: Value = resp.json().await.unwrap_or(Value::Null);
    if val.get("ok").and_then(|v| v.as_bool()) != Some(true) {
        let msg = val
            .get("error")
            .and_then(|v| v.as_str())
            .unwrap_or("Không tìm thấy tài khoản.");
        return Err(msg.to_string());
    }
    Ok(parse_account_lookup_response(&val))
}

async fn verify_supabase_otp_token(email: &str, otp_code: &str) -> Result<String, String> {
    let url = format!("{}/auth/v1/verify", supabase_url());
    let anon = supabase_anon_key();
    for otp_type in ["email", "recovery"] {
        let resp = auth_http_client()
            .post(&url)
            .header("apikey", &anon)
            .json(&json!({
                "email": email,
                "token": otp_code,
                "type": otp_type,
            }))
            .send()
            .await
            .map_err(|e| format!("Lỗi xác thực mã OTP: {e}"))?;
        let status = resp.status();
        let val: Value = resp.json().await.unwrap_or(Value::Null);
        if status.is_success() {
            if let Some(tok) = val
                .get("access_token")
                .and_then(|v| v.as_str())
                .map(str::trim)
                .filter(|s| !s.is_empty())
            {
                return Ok(tok.to_string());
            }
        }
        if status.as_u16() != 400 && status.as_u16() != 401 && status.as_u16() != 403 {
            let msg = val
                .get("msg")
                .or_else(|| val.get("error_description"))
                .or_else(|| val.get("error"))
                .and_then(|v| v.as_str())
                .unwrap_or("Mã OTP không hợp lệ hoặc đã hết hạn.");
            return Err(msg.to_string());
        }
    }
    Err("Mã OTP không hợp lệ hoặc đã hết hạn.".to_string())
}

pub async fn reset_password_with_otp(
    email: &str,
    otp_code: &str,
    new_password: &str,
    user_id: Option<&str>,
) -> Result<(), String> {
    let clean_email = email.trim().to_ascii_lowercase();
    let clean_code = otp_code.trim();
    if !clean_email.contains('@') || !clean_email.contains('.') {
        return Err("Email không hợp lệ.".to_string());
    }
    if clean_code.len() < 6 || !clean_code.chars().all(|c| c.is_ascii_digit()) {
        return Err("Vui lòng nhập mã OTP gồm 6 chữ số từ email.".to_string());
    }
    if new_password.len() < 6 {
        return Err("Mật khẩu mới phải có ít nhất 6 ký tự.".to_string());
    }

    // Short-lived OTP access token stays strictly inside Rust.
    let otp_access_token = verify_supabase_otp_token(&clean_email, clean_code).await?;

    let mut payload = json!({
        "action": "reset_password",
        "newPassword": new_password,
    });
    if let Some(uid) = user_id.map(str::trim).filter(|s| !s.is_empty()) {
        payload["userId"] = json!(uid);
    }
    let endpoint = format!("{}/api/account", api_origin());
    let req = attach_attestation(
        auth_http_client()
            .post(&endpoint)
            .bearer_auth(otp_access_token)
            .json(&payload),
        "POST",
        "/api/account",
    );
    let resp = req
        .send()
        .await
        .map_err(|e| format!("Lỗi đặt lại mật khẩu: {e}"))?;
    let status_ok = resp.status().is_success();
    let val: Value = resp.json().await.unwrap_or(Value::Null);
    if !status_ok || val.get("ok").and_then(|v| v.as_bool()) != Some(true) {
        let msg = val
            .get("error")
            .and_then(|v| v.as_str())
            .unwrap_or("Không đặt lại được mật khẩu.");
        return Err(msg.to_string());
    }
    Ok(())
}

pub async fn reset_password_with_2fa(
    user_id: &str,
    totp_code: &str,
    new_password: &str,
) -> Result<(), String> {
    let clean_uid = user_id.trim();
    let clean_code = totp_code.trim();
    if clean_uid.is_empty() {
        return Err("Không xác định được tài khoản.".to_string());
    }
    if clean_code.len() != 6 || !clean_code.chars().all(|c| c.is_ascii_digit()) {
        return Err("Vui lòng nhập mã xác thực 2FA gồm 6 chữ số.".to_string());
    }
    if new_password.len() < 6 {
        return Err("Mật khẩu mới phải có ít nhất 6 ký tự.".to_string());
    }
    let endpoint = format!("{}/api/account", api_origin());
    let req = attach_attestation(
        auth_http_client().post(&endpoint).json(&json!({
            "action": "reset_password",
            "userId": clean_uid,
            "totpCode": clean_code,
            "newPassword": new_password,
        })),
        "POST",
        "/api/account",
    );
    let resp = req
        .send()
        .await
        .map_err(|e| format!("Lỗi đặt lại mật khẩu bằng 2FA: {e}"))?;
    let status_ok = resp.status().is_success();
    let val: Value = resp.json().await.unwrap_or(Value::Null);
    if !status_ok || val.get("ok").and_then(|v| v.as_bool()) != Some(true) {
        let msg = val
            .get("error")
            .and_then(|v| v.as_str())
            .unwrap_or("Mã 2FA không đúng hoặc đã hết hạn.");
        return Err(msg.to_string());
    }
    Ok(())
}

pub async fn change_password_cloud(
    current_password: &str,
    new_password: &str,
) -> Result<(), String> {
    if new_password.len() < 6 {
        return Err("Mật khẩu mới phải có ít nhất 6 ký tự.".to_string());
    }
    let (token, _, _) =
        load_access_token().ok_or_else(|| "Vui lòng đăng nhập để đổi mật khẩu.".to_string())?;
    let is_setup = current_password.trim().is_empty();
    let payload = if is_setup {
        json!({
            "action": "setup_credentials",
            "newPassword": new_password,
        })
    } else {
        json!({
            "action": "change_password",
            "currentPassword": current_password,
            "newPassword": new_password,
        })
    };
    let endpoint = format!("{}/api/account", api_origin());
    let req = attach_attestation(
        auth_http_client()
            .post(&endpoint)
            .bearer_auth(token)
            .json(&payload),
        "POST",
        "/api/account",
    );
    let resp = req
        .send()
        .await
        .map_err(|e| format!("Không thể kết nối máy chủ tài khoản: {e}"))?;
    let status_ok = resp.status().is_success();
    let val: Value = resp.json().await.unwrap_or(Value::Null);
    if !status_ok || val.get("ok").and_then(|v| v.as_bool()) != Some(true) {
        let msg = val
            .get("error")
            .and_then(|v| v.as_str())
            .unwrap_or("Đổi mật khẩu thất bại. Vui lòng kiểm tra lại.");
        return Err(msg.to_string());
    }
    Ok(())
}

pub async fn logout_all_devices_cloud() -> Result<(), String> {
    let token = load_access_token().map(|(t, _, _)| t);
    let mut remote_ok = false;
    if let Some(tok) = token {
        let endpoint = format!("{}/api/account", api_origin());
        let req = attach_attestation(
            auth_http_client()
                .post(&endpoint)
                .bearer_auth(tok)
                .json(&json!({ "action": "logout_all_devices" })),
            "POST",
            "/api/account",
        );
        if let Ok(resp) = req.send().await {
            if resp.status().is_success() {
                let val: Value = resp.json().await.unwrap_or(Value::Null);
                remote_ok = val.get("ok").and_then(|v| v.as_bool()) == Some(true);
            }
        }
    }
    let _ = sign_out();
    if remote_ok {
        Ok(())
    } else {
        Err("Đã đăng xuất thiết bị này (chưa xác nhận thu hồi phiên từ xa).".to_string())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_account_api_login_response_extracts_session_fields() {
        let payload = json!({
            "ok": true,
            "token": "spytify_v1.payload.sig",
            "email": "anhdangtutien@spytify.stream",
            "profile": {
                "id": "usr_123",
                "username": "anhdangtutien",
                "display_name": "AnhDangTuTien"
            }
        });
        let stored = parse_account_api_login_response(&payload, "anhdangtutien")
            .expect("valid account api login response");
        let dto = stored.to_dto();
        assert!(dto.authenticated);
        assert_eq!(dto.user_id, "usr_123");
        assert_eq!(dto.email, "anhdangtutien@spytify.stream");
        assert_eq!(dto.display_name, "AnhDangTuTien");
    }

    #[test]
    fn parses_account_lookup_response_with_masked_email_and_2fa() {
        let found = parse_account_lookup_response(&json!({
            "ok": true,
            "found": true,
            "id": "usr_456",
            "username": "spytify_fan",
            "displayName": "Spy Fan",
            "email": "",
            "maskedEmail": "sp***@gmail.com",
            "has2Fa": true
        }));
        assert!(found.found);
        assert_eq!(found.user_id, "usr_456");
        assert_eq!(found.masked_email, "sp***@gmail.com");
        assert!(found.has_2fa);

        let missing = parse_account_lookup_response(&json!({ "ok": true, "found": false }));
        assert!(!missing.found);
    }

    #[test]
    fn parses_google_oauth_callback_tokens() {
        let ok = parse_google_oauth_tokens(r#"{"access_token":"tok_abc","refresh_token":"ref_xyz"}"#)
            .expect("valid callback tokens");
        assert_eq!(ok.0, "tok_abc");
        assert_eq!(ok.1, "ref_xyz");

        let err = parse_google_oauth_tokens(r#"{"access_token":"","error":"access_denied"}"#)
            .unwrap_err();
        assert!(err.contains("access_denied"));
    }

    #[test]
    fn builds_custom_proxy_and_supabase_oauth_urls() {
        let proxy = build_google_oauth_start_url(
            true,
            "https://www.spytify.stream/",
            "https://ggfbbmdyughnhrmyrwea.supabase.co",
            "http://127.0.0.1:8989/oauth/callback",
        );
        assert!(proxy.starts_with("https://www.spytify.stream/api/auth-google?action=start&redirect_to="));
        assert!(proxy.contains("http%3A%2F%2F127.0.0.1%3A8989%2Foauth%2Fcallback"));

        let fallback = build_google_oauth_start_url(
            false,
            "https://www.spytify.stream",
            "https://ggfbbmdyughnhrmyrwea.supabase.co/",
            "http://127.0.0.1:8989/oauth/callback",
        );
        assert!(fallback.starts_with("https://ggfbbmdyughnhrmyrwea.supabase.co/auth/v1/authorize?provider=google&redirect_to="));
        assert!(fallback.ends_with("&prompt=select_account"));
    }
}
