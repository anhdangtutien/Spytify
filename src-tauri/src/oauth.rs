use crate::db::DatabaseManager;
use crate::models::User;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::time::Duration;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpListener;
use tokio::sync::Mutex;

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

fn build_html_response(title: &str, heading: &str, subtitle: &str, is_error: bool) -> String {
    let accent = if is_error { "#ff4d6d" } else { "#10b981" };
    let body = format!(
        "<!DOCTYPE html><html><head><meta charset='utf-8'><title>{}</title>\
         <style>body{{background:#09090d;color:#f4f4f5;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif;\
         display:flex;align-items:center;justify-content:center;height:100vh;margin:0;flex-direction:column;text-align:center;padding:24px}}\
         .card{{background:#121218;border:1px solid #242430;border-radius:20px;padding:32px 40px;max-width:420px;box-shadow:0 20px 60px rgba(0,0,0,0.6)}}\
         h1{{color:{};font-size:20px;margin:0 0 10px}}p{{color:#a1a1aa;font-size:14px;line-height:1.5;margin:0}}</style></head>\
         <body><div class='card'><h1>{}</h1><p>{}</p></div></body></html>",
        title, accent, heading, subtitle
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
                        "Đăng nhập Google chưa hoàn tất",
                        "Bạn có thể đóng tab này và thử lại trong ứng dụng Spytify.",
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
                        "✓ Đăng nhập Spytify thành công!",
                        "Bạn có thể đóng tab trình duyệt này và quay lại ứng dụng Spytify.",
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
            let forward_body = "<!DOCTYPE html><html><head><meta charset='utf-8'><title>Spytify - Đang xác thực...</title></head>\
                <body style='background:#09090d;color:#fff;font-family:sans-serif;display:flex;align-items:center;justify-content:center;height:100vh;margin:0'>\
                <p>Đang hoàn tất đăng nhập Spytify...</p>\
                <script>if(window.location.hash){window.location.replace('/oauth/callback?'+window.location.hash.slice(1));}</script>\
                </body></html>";
            let forward_resp = format!(
                "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                forward_body.len(),
                forward_body
            );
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

    // 1. Bind local listener on 127.0.0.1:8989
    let redirect_uri = "http://127.0.0.1:8989/oauth/callback";
    let listener = TcpListener::bind("127.0.0.1:8989")
        .await
        .map_err(|e| format!("Không thể mở cổng 8989 để nhận callback Google: {}", e))?;

    // 2. Build official Google OAuth 2.0 Auth URL
    let auth_url = format!(
        "https://accounts.google.com/o/oauth2/v2/auth?client_id={}&redirect_uri={}&response_type=code&scope=openid%20email%20profile&access_type=offline&prompt=select_account",
        client_id, redirect_uri
    );

    // Open user's default browser to Google login page
    #[cfg(target_os = "windows")]
    {
        let _ = std::process::Command::new("cmd")
            .args(&["/C", "start", &auth_url])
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

    // 3. Wait for browser callback with timeout (90 seconds)
    let timeout = Duration::from_secs(90);
    let code = tokio::time::timeout(timeout, async {
        if let Ok((mut stream, _)) = listener.accept().await {
            let mut buf = [0u8; 2048];
            if let Ok(n) = stream.read(&mut buf).await {
                let req_text = String::from_utf8_lossy(&buf[..n]);
                // Parse GET /oauth/callback?code=4/0A...
                if let Some(first_line) = req_text.lines().next() {
                    if let Some(query_start) = first_line.find("?code=") {
                        let query = &first_line[query_start + 6..];
                        let code_val = query.split('&').next().unwrap_or("").split(' ').next().unwrap_or("");

                        // Respond to browser with friendly message
                        let response_body = "<!DOCTYPE html><html><head><meta charset='utf-8'><title>Soundify - Đăng nhập thành công</title><style>body{background:#000;color:#fff;font-family:sans-serif;display:flex;align-items:center;justify-content:center;height:100vh;margin:0;flex-direction:column}h1{color:#00e5ff;margin-bottom:8px}p{color:#888}</style></head><body><h1>✓ Đăng nhập Soundify thành công!</h1><p>Bạn có thể đóng tab này và quay lại ứng dụng.</p></body></html>";
                        let response = format!(
                            "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                            response_body.len(),
                            response_body
                        );
                        let _ = stream.write_all(response.as_bytes()).await;
                        let _ = stream.flush().await;

                        return Ok(code_val.to_string());
                    }
                }
            }
        }
        Err("Không nhận được mã xác thực từ Google".to_string())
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
