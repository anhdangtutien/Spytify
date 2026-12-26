use crate::i18n::tr;
use crate::tr_format;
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

/// Chủ của album và bài yêu thích trên máy lúc này, rỗng khi chưa đăng nhập.
pub(crate) fn library_owner() -> String {
    load_cloud_session_identity()
        .map(|(_, user_id, email, _)| if user_id.is_empty() { email } else { user_id })
        .unwrap_or_default()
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
        return Err(tr("Vui lòng nhập tên đăng nhập/email và mật khẩu.", "Enter your username or email and your password.").to_string());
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
                return Err(tr_format!("Đăng nhập thất bại (HTTP {status}).", "Couldn't sign in (HTTP {status})."));
            }
        }
        Err(_) => true,
    };

    if !should_fallback {
        return Err(tr("Tên đăng nhập/email hoặc mật khẩu không đúng.", "Wrong username, email or password.").to_string());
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
                tr("Sai tên đăng nhập hoặc mật khẩu. Nếu tài khoản liên kết Google mới, hãy đăng nhập bằng Google rồi đặt lại mật khẩu trong Cài đặt.", "Wrong username or password. If you signed up with Google, sign in with Google and set a password in Settings.")
                    .to_string(),
            );
        }
        return Err(
            tr("Không thể kết nối máy chủ tài khoản Spytify. Vui lòng thử lại hoặc đăng nhập bằng Email.", "Couldn't reach the Spytify account server. Try again or sign in with your email.")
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
        .map_err(|e| tr_format!("Không thể kết nối máy chủ xác thực: {e}", "Couldn't reach the sign-in server: {e}"))?;

    if !resp.status().is_success() {
        if account_invalid_creds {
            return Err(
                tr("Sai tên đăng nhập hoặc mật khẩu. Nếu tài khoản liên kết Google mới, hãy đăng nhập bằng Google rồi đặt lại mật khẩu trong Cài đặt.", "Wrong username or password. If you signed up with Google, sign in with Google and set a password in Settings.")
                    .to_string(),
            );
        }
        let txt = resp.text().await.unwrap_or_default();
        return Err(tr_format!("Đăng nhập thất bại: {}", "Couldn't sign in: {}", txt.trim()));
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
        .ok_or_else(|| tr("Tên đăng nhập/email hoặc mật khẩu không đúng.", "Wrong username, email or password.").to_string())?;
    let user_id = profile
        .get("id")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .ok_or_else(|| tr("Phản hồi đăng nhập thiếu profile.id.", "The sign-in response is missing your profile.").to_string())?
        .to_string();
    if !ok {
        return Err(tr("Tên đăng nhập/email hoặc mật khẩu không đúng.", "Wrong username, email or password.").to_string());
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
            tr("Đăng ký tài khoản Cloud cần nhập đúng định dạng Email (ví dụ: ten@gmail.com).", "Enter a valid email address to sign up, such as name@gmail.com.")
                .to_string(),
        );
    }
    if clean_email.is_empty() || password.len() < 6 {
        return Err(tr("Email không hợp lệ hoặc mật khẩu phải từ 6 ký tự.", "Enter a valid email and a password of at least 6 characters.").to_string());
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
        .map_err(|e| tr_format!("Không thể đăng ký tài khoản: {e}", "Couldn't create the account: {e}"))?;

    if !resp.status().is_success() {
        let txt = resp.text().await.unwrap_or_default();
        return Err(tr_format!("Đăng ký thất bại: {}", "Couldn't create the account: {}", txt.trim()));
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
        return Err(tr("Phản hồi thiếu access_token.", "The sign-in response is missing an access token.").to_string());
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
        load_access_token().ok_or_else(|| tr("Chưa đăng nhập tài khoản Spytify Cloud.", "You're not signed in to Spytify.").to_string())?;
    let favorites = LibraryDb::open_default()?.get_favorites(&library_owner())?;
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
        .map_err(|e| tr_format!("Lỗi đồng bộ yêu thích: {e}", "Couldn't sync liked songs: {e}"))?;

    if !resp.status().is_success() {
        return Err(tr_format!("Máy chủ đồng bộ trả về HTTP {}", "The sync server returned HTTP {}", resp.status()));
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
        serde_json::from_str(json_body).map_err(|_| tr("Dữ liệu OAuth không hợp lệ.", "The Google sign-in data is invalid.").to_string())?;
    let access_token = val
        .get("access_token")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .ok_or_else(|| {
            val.get("error_description")
                .or_else(|| val.get("error"))
                .and_then(|v| v.as_str())
                .unwrap_or(tr("Không nhận được access_token từ Google.", "Google didn't send an access token."))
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
        return Err(tr("Không lấy được thông tin tài khoản từ Google OAuth.", "Couldn't get your account details from Google.").to_string());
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

/// Trang đăng nhập đã mở. Trên iPhone, bỏ giá trị này thì trang tự đóng; nơi
/// khác là một tab trình duyệt mà app không điều khiển được.
struct OpenedBrowser {
    #[cfg(target_os = "ios")]
    page: crate::ios_browser::SignInPage,
}

impl OpenedBrowser {
    /// Lý do người dùng không thể đăng nhập tiếp trên trang này nữa.
    fn close_reason(&self) -> Option<String> {
        #[cfg(target_os = "ios")]
        return self.page.close_reason();
        #[cfg(not(target_os = "ios"))]
        None
    }
}

#[cfg(target_os = "ios")]
fn open_sign_in_page(url: &str) -> Result<OpenedBrowser, String> {
    Ok(OpenedBrowser {
        page: crate::ios_browser::SignInPage::open(url),
    })
}

#[cfg(not(target_os = "ios"))]
fn open_sign_in_page(url: &str) -> Result<OpenedBrowser, String> {
    open_system_browser(url).map(|()| OpenedBrowser {})
}

#[cfg(not(target_os = "ios"))]
fn open_system_browser(url: &str) -> Result<(), String> {
    #[cfg(target_os = "windows")]
    {
        std::process::Command::new("rundll32")
            .args(["url.dll,FileProtocolHandler", url])
            .spawn()
            .map_err(|e| tr_format!("Không mở được trình duyệt: {e}", "Couldn't open the browser: {e}"))?;
        return Ok(());
    }
    #[cfg(any(target_os = "macos", target_os = "linux"))]
    {
        let opener = if cfg!(target_os = "macos") { "open" } else { "xdg-open" };
        std::process::Command::new(opener)
            .arg(url)
            .spawn()
            .map_err(|e| tr_format!("Không mở được trình duyệt: {e}", "Couldn't open the browser: {e}"))?;
        Ok(())
    }
    #[cfg(target_os = "android")]
    {
        crate::android_support::open_url(url)
            .map_err(|e| tr_format!("Không mở được trình duyệt: {e}", "Couldn't open the browser: {e}"))
    }
}

/// Trang trình duyệt hiện sau khi đăng nhập Google, theo ngôn ngữ của app.
fn oauth_result_page() -> String {
    let encode = |bytes: &[u8]| base64::engine::general_purpose::STANDARD.encode(bytes);
    let english = crate::settings_store::load_settings().locale != "vi";
    include_str!("oauth_result.html")
        .replace("__LANG__", if english { "en" } else { "vi" })
        .replace(
            "__LOGO__",
            &encode(include_bytes!("../../app/assets/icons/spytify_mark.png")),
        )
        .replace(
            "__FONT__",
            &encode(include_bytes!("../../app/assets/fonts/Phudu-Bold.ttf")),
        )
}

/// Đọc trọn một yêu cầu, vì trình duyệt có thể gửi phần thân ở gói sau.
fn read_http_request(stream: &mut impl Read) -> String {
    let mut data = Vec::new();
    let mut buf = [0u8; 16384];
    loop {
        match stream.read(&mut buf) {
            Ok(n) if n > 0 => data.extend_from_slice(&buf[..n]),
            _ => break,
        }
        let text = String::from_utf8_lossy(&data);
        if let Some((head, body)) = text.split_once("\r\n\r\n") {
            let expected = head
                .lines()
                .filter_map(|line| line.split_once(':'))
                .find(|(name, _)| name.eq_ignore_ascii_case("content-length"))
                .and_then(|(_, value)| value.trim().parse::<usize>().ok())
                .unwrap_or(0);
            if body.len() >= expected {
                break;
            }
        }
        if data.len() > 1024 * 1024 {
            break;
        }
    }
    String::from_utf8_lossy(&data).into_owned()
}

fn wait_for_oauth_loopback(
    mut listener: TcpListener,
    close_reason: impl Fn() -> Option<String>,
) -> Result<(String, String), String> {
    let port_error = |e: std::io::Error| tr_format!("Lỗi cổng OAuth cục bộ: {e}", "Google sign-in failed on this device: {e}");
    let address = listener.local_addr().map_err(port_error)?;
    let html_page = oauth_result_page();

    let deadline = Instant::now() + Duration::from_secs(180);
    loop {
        if Instant::now() >= deadline {
            return Err(tr("Hết thời gian chờ đăng nhập Google (180 giây).", "Google sign-in timed out after 180 seconds.").to_string());
        }
        match listener.accept() {
            Ok((mut stream, _)) => {
                // Trên iOS và macOS, kết nối mới thừa hưởng chế độ không chờ của
                // cổng, làm trang trả về bị cắt giữa chừng.
                let _ = stream.set_nonblocking(false);
                let _ = stream.set_read_timeout(Some(Duration::from_secs(5)));
                let raw_req = read_http_request(&mut stream);
                if raw_req.is_empty() {
                    continue;
                }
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
                if let Some(reason) = close_reason() {
                    return Err(reason);
                }
                std::thread::sleep(Duration::from_millis(80));
            }
            // iOS thu hồi cổng khi app ngủ, ví dụ lúc người dùng sang app khác
            // lấy mã xác minh của Google. Mở lại đúng cổng cũ để chờ tiếp.
            Err(_) if cfg!(target_os = "ios") => {
                std::thread::sleep(Duration::from_millis(80));
                drop(listener);
                listener = TcpListener::bind(address).map_err(port_error)?;
                listener.set_nonblocking(true).map_err(port_error)?;
            }
            Err(e) => return Err(port_error(e)),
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
            .map_err(|e| tr_format!("Không mở được cổng OAuth: {e}", "Couldn't start Google sign-in: {e}"))?,
    };
    listener
        .set_nonblocking(true)
        .map_err(|e| tr_format!("Không cấu hình nonblocking OAuth: {e}", "Couldn't set up Google sign-in: {e}"))?;
    let port = listener
        .local_addr()
        .map_err(|e| tr_format!("Không đọc được port OAuth: {e}", "Couldn't read the Google sign-in port: {e}"))?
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
    let browser = open_sign_in_page(&oauth_url)?;

    let (access_token, refresh_token) =
        tokio::task::spawn_blocking(move || {
            wait_for_oauth_loopback(listener, || browser.close_reason())
        })
            .await
            .map_err(|e| tr_format!("Lỗi tác vụ Google OAuth: {e}", "Google sign-in stopped unexpectedly: {e}"))??;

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
        .map_err(|e| tr_format!("Không lấy được hồ sơ Google: {e}", "Couldn't get your Google profile: {e}"))?;

    if !user_resp.status().is_success() {
        return Err(tr_format!(
            "Xác thực Google thất bại (HTTP {}).", "Google sign-in failed (HTTP {}).",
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
        let status = acct_resp.status().as_u16();
        if matches!(status, 401 | 403) {
            let refusal: Value = acct_resp.json().await.unwrap_or(Value::Null);
            if refusal.get("requires2fa").and_then(|v| v.as_bool()) == Some(true) {
                let pending = parse_google_two_factor_challenge(&refusal, &fallback_name)?;
                *pending_google_login() = Some(pending);
                return Err("REQUIRES_2FA".to_string());
            }
            return Err(tr_format!(
                "Xác thực Google thất bại (HTTP {}).", "Google sign-in failed (HTTP {}).",
                status
            ));
        }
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

/// Đăng nhập Google đang chờ mã 2FA. Chỉ nằm trong bộ nhớ.
struct PendingGoogleLogin {
    challenge_token: String,
    session: StoredCloudSession,
}

fn pending_google_login() -> std::sync::MutexGuard<'static, Option<PendingGoogleLogin>> {
    static PENDING: std::sync::Mutex<Option<PendingGoogleLogin>> = std::sync::Mutex::new(None);
    PENDING.lock().unwrap_or_else(|e| e.into_inner())
}

fn parse_google_two_factor_challenge(
    val: &Value,
    fallback_name: &str,
) -> Result<PendingGoogleLogin, String> {
    let text = |pointer: &str| {
        val.pointer(pointer)
            .and_then(|v| v.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_string)
    };
    let (Some(challenge_token), Some(user_id)) =
        (text("/twoFactorChallengeToken"), text("/profile/id"))
    else {
        return Err(tr("Phản hồi đăng nhập không hợp lệ.", "The sign-in response is invalid.").to_string());
    };
    Ok(PendingGoogleLogin {
        challenge_token,
        session: StoredCloudSession {
            access_token: String::new(),
            refresh_token: String::new(),
            user_id,
            email: text("/email").unwrap_or_default(),
            display_name: text("/profile/display_name")
                .or_else(|| text("/profile/username"))
                .unwrap_or_else(|| fallback_name.to_string()),
        },
    })
}

/// Bước hai của đăng nhập Google: đổi mã 2FA lấy phiên Spytify.
pub async fn complete_google_two_factor(code: &str) -> Result<AuthSessionDto, String> {
    let clean_code = code.trim();
    if clean_code.len() != 6 || !clean_code.chars().all(|c| c.is_ascii_digit()) {
        return Err(tr("Vui lòng nhập mã xác thực 2FA gồm 6 chữ số.", "Enter your 6-digit 2FA code.").to_string());
    }
    let expired = || tr("Phiên đăng nhập đã hết hạn. Hãy đăng nhập Google lại.", "This sign-in has expired. Sign in with Google again.").to_string();
    let payload = {
        let pending = pending_google_login();
        let login = pending.as_ref().ok_or_else(expired)?;
        json!({
            "action": "verify_2fa",
            "userId": login.session.user_id,
            "code": clean_code,
            "challengeToken": login.challenge_token,
        })
    };
    let req = attach_attestation(
        auth_http_client()
            .post(format!("{}/api/account", api_origin()))
            .json(&payload),
        "POST",
        "/api/account",
    );
    let resp = req
        .send()
        .await
        .map_err(|e| tr_format!("Không kiểm tra được mã 2FA: {e}", "Couldn't check the 2FA code: {e}"))?;
    if resp.status().as_u16() == 429 {
        return Err(tr("Bạn thử quá nhiều lần. Hãy đợi vài phút.", "Too many attempts. Wait a few minutes.").to_string());
    }
    let val: Value = resp.json().await.unwrap_or(Value::Null);
    if val.get("valid").and_then(|v| v.as_bool()) != Some(true) {
        return Err(tr("Mã 2FA không đúng hoặc đã hết hạn.", "The 2FA code is wrong or has expired.").to_string());
    }
    let token = val.get("token").and_then(|v| v.as_str()).ok_or_else(expired)?;
    let mut login = pending_google_login().take().ok_or_else(expired)?;
    login.session.access_token = token.to_string();
    let serialized = serde_json::to_string(&login.session).map_err(|e| e.to_string())?;
    secure_store_set(CLOUD_SESSION_KEY, &serialized)?;
    Ok(login.session.to_dto())
}

/// Đổi phiên đang lưu sang phiên Spytify mới do máy chủ cấp, ví dụ sau khi bật 2FA.
pub(crate) fn adopt_session_token(token: &str) -> Result<(), String> {
    if !token.starts_with("spytify_v1.") {
        return Ok(());
    }
    let Some(raw) = secure_store_get(CLOUD_SESSION_KEY)? else {
        return Ok(());
    };
    let mut stored: StoredCloudSession = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
    stored.access_token = token.to_string();
    stored.refresh_token = String::new();
    let serialized = serde_json::to_string(&stored).map_err(|e| e.to_string())?;
    secure_store_set(CLOUD_SESSION_KEY, &serialized)
}

pub async fn send_otp_email(email: &str, create_user: bool) -> Result<(), String> {
    let clean_email = email.trim().to_ascii_lowercase();
    if !clean_email.contains('@') || !clean_email.contains('.') {
        return Err(tr("Email nhận mã OTP không hợp lệ.", "Enter a valid email to receive the code.").to_string());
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
        .map_err(|e| tr_format!("Lỗi gửi yêu cầu OTP: {e}", "Couldn't request a code: {e}"))?;

    if !resp.status().is_success() {
        let val: Value = resp.json().await.unwrap_or(Value::Null);
        let msg = val
            .get("error")
            .and_then(|v| v.as_str())
            .unwrap_or(tr("Không gửi được email OTP.", "Couldn't email the code."));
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
        return Err(tr("Vui lòng nhập email hoặc username.", "Enter your email or username.").to_string());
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
        .map_err(|e| tr_format!("Không tra cứu được tài khoản: {e}", "Couldn't look up the account: {e}"))?;
    let val: Value = resp.json().await.unwrap_or(Value::Null);
    if val.get("ok").and_then(|v| v.as_bool()) != Some(true) {
        let msg = val
            .get("error")
            .and_then(|v| v.as_str())
            .unwrap_or(tr("Không tìm thấy tài khoản.", "Account not found."));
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
            .map_err(|e| tr_format!("Lỗi xác thực mã OTP: {e}", "Couldn't check the code: {e}"))?;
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
                .unwrap_or(tr("Mã OTP không hợp lệ hoặc đã hết hạn.", "The code is wrong or has expired."));
            return Err(msg.to_string());
        }
    }
    Err(tr("Mã OTP không hợp lệ hoặc đã hết hạn.", "The code is wrong or has expired.").to_string())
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
        return Err(tr("Email không hợp lệ.", "Enter a valid email address.").to_string());
    }
    if clean_code.len() < 6 || !clean_code.chars().all(|c| c.is_ascii_digit()) {
        return Err(tr("Vui lòng nhập mã OTP gồm 6 chữ số từ email.", "Enter the 6-digit code from your email.").to_string());
    }
    if new_password.len() < 6 {
        return Err(tr("Mật khẩu mới phải có ít nhất 6 ký tự.", "The new password needs at least 6 characters.").to_string());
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
        .map_err(|e| tr_format!("Lỗi đặt lại mật khẩu: {e}", "Couldn't reset the password: {e}"))?;
    let status_ok = resp.status().is_success();
    let val: Value = resp.json().await.unwrap_or(Value::Null);
    if !status_ok || val.get("ok").and_then(|v| v.as_bool()) != Some(true) {
        let msg = val
            .get("error")
            .and_then(|v| v.as_str())
            .unwrap_or(tr("Không đặt lại được mật khẩu.", "Couldn't reset the password."));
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
        return Err(tr("Không xác định được tài khoản.", "Couldn't identify the account.").to_string());
    }
    if clean_code.len() != 6 || !clean_code.chars().all(|c| c.is_ascii_digit()) {
        return Err(tr("Vui lòng nhập mã xác thực 2FA gồm 6 chữ số.", "Enter your 6-digit 2FA code.").to_string());
    }
    if new_password.len() < 6 {
        return Err(tr("Mật khẩu mới phải có ít nhất 6 ký tự.", "The new password needs at least 6 characters.").to_string());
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
        .map_err(|e| tr_format!("Lỗi đặt lại mật khẩu bằng 2FA: {e}", "Couldn't reset the password with 2FA: {e}"))?;
    let status_ok = resp.status().is_success();
    let val: Value = resp.json().await.unwrap_or(Value::Null);
    if !status_ok || val.get("ok").and_then(|v| v.as_bool()) != Some(true) {
        let msg = val
            .get("error")
            .and_then(|v| v.as_str())
            .unwrap_or(tr("Mã 2FA không đúng hoặc đã hết hạn.", "The 2FA code is wrong or has expired."));
        return Err(msg.to_string());
    }
    Ok(())
}

pub async fn change_password_cloud(
    current_password: &str,
    new_password: &str,
) -> Result<(), String> {
    if new_password.len() < 6 {
        return Err(tr("Mật khẩu mới phải có ít nhất 6 ký tự.", "The new password needs at least 6 characters.").to_string());
    }
    let (token, _, _) =
        load_access_token().ok_or_else(|| tr("Vui lòng đăng nhập để đổi mật khẩu.", "Sign in to change your password.").to_string())?;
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
        .map_err(|e| tr_format!("Không thể kết nối máy chủ tài khoản: {e}", "Couldn't reach the account server: {e}"))?;
    let status_ok = resp.status().is_success();
    let val: Value = resp.json().await.unwrap_or(Value::Null);
    if !status_ok || val.get("ok").and_then(|v| v.as_bool()) != Some(true) {
        let msg = val
            .get("error")
            .and_then(|v| v.as_str())
            .unwrap_or(tr("Đổi mật khẩu thất bại. Vui lòng kiểm tra lại.", "Couldn't change the password. Check it and try again."));
        return Err(msg.to_string());
    }
    // Đổi mật khẩu làm mọi phiên cũ hết hạn, nên giữ phiên mới cho máy này.
    if let Some(token) = val.get("token").and_then(|v| v.as_str()) {
        adopt_session_token(token)?;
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
        Err(tr("Đã đăng xuất thiết bị này (chưa xác nhận thu hồi phiên từ xa).", "Signed out on this device. The server hasn't confirmed ending the session.").to_string())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn oauth_request_body_may_arrive_later() {
        let head: &[u8] = b"POST /complete HTTP/1.1\r\ncontent-length: 9\r\n\r\n";
        let mut request = head.chain(&b"{\"a\":"[..]).chain(&b"12}"[..]);
        assert!(read_http_request(&mut request).ends_with("{\"a\":12}"));
    }

    #[test]
    fn oauth_loopback_serves_the_whole_page_then_returns_tokens() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        listener.set_nonblocking(true).unwrap();
        let address = listener.local_addr().unwrap();
        let waiting = std::thread::spawn(move || wait_for_oauth_loopback(listener, || None));
        let send = |request: &str| {
            let mut stream = std::net::TcpStream::connect(address).unwrap();
            // Trình duyệt mở kết nối trước, một lát sau mới gửi yêu cầu.
            std::thread::sleep(Duration::from_millis(200));
            stream.write_all(request.as_bytes()).unwrap();
            let mut reply = String::new();
            stream.read_to_string(&mut reply).unwrap();
            reply
        };
        assert!(send("GET /oauth/callback HTTP/1.1\r\n\r\n").trim_end().ends_with("</html>"));
        let body = r#"{"access_token":"a","refresh_token":"b"}"#;
        send(&format!("POST /complete HTTP/1.1\r\ncontent-length: {}\r\n\r\n{body}", body.len()));
        assert_eq!(waiting.join().unwrap().unwrap(), ("a".into(), "b".into()));
    }

    #[test]
    fn oauth_wait_stops_when_the_page_is_closed() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        listener.set_nonblocking(true).unwrap();
        let result = wait_for_oauth_loopback(listener, || Some("closed".into()));
        assert_eq!(result.unwrap_err(), "closed");
    }

    #[test]
    fn oauth_page_has_no_unfilled_parts() {
        let page = oauth_result_page();
        for part in ["__LANG__", "__LOGO__", "__FONT__", "Ferrum"] {
            assert!(!page.contains(part), "{part}");
        }
    }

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
    fn google_two_factor_challenge_never_carries_a_session() {
        let pending = parse_google_two_factor_challenge(
            &json!({
                "requires2fa": true,
                "email": "an@example.com",
                "profile": {"id": "usr_1", "username": "an", "display_name": "An"},
                "twoFactorChallengeToken": "spytify_2fa_v1.a.b"
            }),
            "Google User",
        )
        .unwrap();
        assert_eq!(pending.session.display_name, "An");
        assert!(!pending.session.to_dto().authenticated);
        assert!(parse_google_two_factor_challenge(&json!({"requires2fa": true}), "x").is_err());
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
