use crate::env_config::{api_origin, supabase_anon_key, supabase_url};
use crate::library_db::LibraryDb;
use crate::security::{
    secure_store_get, secure_store_remove, secure_store_set, sign_client_attestation_with_secret,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::io::{Read, Write};
use std::net::TcpListener;
use std::time::{Duration, Instant};

const CLOUD_SESSION_KEY: &str = "spytify_cloud_session";
const ACCOUNT_API_URL: &str = "https://www.spytify.stream/api/account";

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

pub async fn sign_in_password(email: &str, password: &str) -> Result<AuthSessionDto, String> {
    let clean_id = email.trim();
    if clean_id.is_empty() || password.is_empty() {
        return Err("Vui lòng nhập tên đăng nhập/email và mật khẩu.".to_string());
    }
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(10))
        .build()
        .map_err(|e| e.to_string())?;

    let mut req = client
        .post(ACCOUNT_API_URL)
        .header("Content-Type", "application/json")
        .json(&json!({
            "action": "login",
            "identifier": clean_id,
            "password": password,
        }));
    if let Some((ts, sig)) = sign_client_attestation_with_secret("POST", "/api/account", None, None)
    {
        req = req
            .header("x-spytify-client-ts", ts)
            .header("x-spytify-client-sig", sig);
    }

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
                return Err(server_msg
                    .unwrap_or_else(|| "Tên đăng nhập/email hoặc mật khẩu không đúng.".to_string()));
            }
            if matches!(status.as_u16(), 404 | 503) {
                true
            } else {
                return Err(format!("Đăng nhập thất bại (HTTP {status})."));
            }
        }
        Err(_) => true,
    };

    if should_fallback && !clean_id.contains('@') {
        return Err(
            "Không thể kết nối máy chủ tài khoản Spytify. Vui lòng thử lại hoặc đăng nhập bằng Email."
                .to_string(),
        );
    }

    let base = supabase_url();
    let anon = supabase_anon_key();
    let resp = client
        .post(format!("{base}/auth/v1/token?grant_type=password"))
        .header("apikey", &anon)
        .header("Content-Type", "application/json")
        .json(&json!({ "email": clean_id, "password": password }))
        .send()
        .await
        .map_err(|e| format!("Không thể kết nối máy chủ xác thực: {e}"))?;

    if !resp.status().is_success() {
        let txt = resp.text().await.unwrap_or_default();
        return Err(format!("Đăng nhập thất bại: {}", txt.trim()));
    }

    let val: Value = resp.json().await.map_err(|e| e.to_string())?;
    persist_supabase_session(&val, clean_id)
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
        return Err("Tài khoản đang bật xác thực 2FA.".to_string());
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
        Err("Google OAuth trên desktop chỉ hỗ trợ Windows trong bản này.".to_string())
    }
}

fn wait_for_oauth_loopback(listener: TcpListener) -> Result<(String, String), String> {
    let html_page = r#"<!DOCTYPE html>
<html lang="vi">
<head><meta charset="utf-8"><title>Spytify Ferrum — Google OAuth</title></head>
<body style="margin:0;background:#09090d;color:#f4f4f5;font-family:system-ui,sans-serif;display:flex;align-items:center;justify-content:center;height:100vh;">
  <div style="background:#13131a;border:1px solid #27272a;border-radius:14px;padding:24px 28px;max-width:420px;text-align:center;">
    <h2 style="margin:0 0 8px;font-size:18px;">Spytify Ferrum</h2>
    <p id="status" style="margin:0;color:#a1a1aa;font-size:13px;">Đang hoàn tất đăng nhập Google...</p>
  </div>
  <script>
    (async () => {
      const statusEl = document.getElementById('status');
      const hashParams = new URLSearchParams(window.location.hash.replace(/^#/, ''));
      const queryParams = new URLSearchParams(window.location.search);
      const access_token = hashParams.get('access_token') || queryParams.get('access_token') || '';
      const refresh_token = hashParams.get('refresh_token') || queryParams.get('refresh_token') || '';
      const error = hashParams.get('error_description') || hashParams.get('error') || queryParams.get('error_description') || queryParams.get('error') || '';
      try {
        await fetch('/complete', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ access_token, refresh_token, error })
        });
      } catch (_) {}
      if (access_token) {
        statusEl.textContent = 'Đăng nhập Google thành công! Bạn có thể đóng tab này và quay lại Spytify Ferrum.';
      } else {
        statusEl.textContent = error || 'Đăng nhập chưa hoàn tất. Vui lòng thử lại trong ứng dụng.';
      }
    })();
  </script>
</body>
</html>"#;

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
    let oauth_url = format!(
        "{}/auth/v1/authorize?provider=google&redirect_to={}&prompt=select_account",
        supabase_url(),
        percent_encode_component(&redirect_to)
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
    build_google_session_from_user_json(access_token, refresh_token, &user_val)
}

pub async fn send_otp_email(email: &str, create_user: bool) -> Result<(), String> {
    let clean_email = email.trim().to_ascii_lowercase();
    if !clean_email.contains('@') || !clean_email.contains('.') {
        return Err("Email nhận mã OTP không hợp lệ.".to_string());
    }
    let endpoint = format!("{}/api/otp", api_origin());
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(12))
        .build()
        .map_err(|e| e.to_string())?;
    let resp = client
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
    fn parses_google_oauth_callback_tokens() {
        let ok = parse_google_oauth_tokens(r#"{"access_token":"tok_abc","refresh_token":"ref_xyz"}"#)
            .expect("valid callback tokens");
        assert_eq!(ok.0, "tok_abc");
        assert_eq!(ok.1, "ref_xyz");

        let err = parse_google_oauth_tokens(r#"{"access_token":"","error":"access_denied"}"#)
            .unwrap_err();
        assert!(err.contains("access_denied"));
    }
}
