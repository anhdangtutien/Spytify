use crate::env_config::FerrumCloudConfig;
use crate::updater::open_external_url;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use base64::Engine as _;
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::time::Duration;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpListener;
use uuid::Uuid;

#[derive(Debug, Clone)]
pub struct GoogleOAuthProfile {
    pub google_id: String,
    pub email: String,
    pub display_name: String,
    pub avatar: Option<String>,
}

pub fn generate_pkce_pair() -> (String, String) {
    let u1 = Uuid::new_v4();
    let u2 = Uuid::new_v4();
    let mut raw = [0u8; 32];
    raw[..16].copy_from_slice(u1.as_bytes());
    raw[16..].copy_from_slice(u2.as_bytes());
    let verifier = URL_SAFE_NO_PAD.encode(raw);
    let challenge = compute_s256_challenge(&verifier);
    (verifier, challenge)
}

pub fn compute_s256_challenge(verifier: &str) -> String {
    let mut hasher = Sha256::new();
    hasher.update(verifier.as_bytes());
    let digest = hasher.finalize();
    URL_SAFE_NO_PAD.encode(digest)
}

pub fn pct_encode_component(input: &str) -> String {
    let mut out = String::with_capacity(input.len() * 2);
    for b in input.as_bytes() {
        if b.is_ascii_alphanumeric() || matches!(*b, b'-' | b'_' | b'.' | b'~') {
            out.push(*b as char);
        } else {
            out.push_str(&format!("%{:02X}", b));
        }
    }
    out
}

pub fn decode_percent(input: &str) -> String {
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

pub fn parse_oauth_query(query: &str) -> HashMap<String, String> {
    let mut map = HashMap::new();
    for pair in query.split('&') {
        if let Some((k, v)) = pair.split_once('=') {
            map.insert(decode_percent(k), decode_percent(v));
        }
    }
    map
}

pub fn build_google_authorize_url(
    supabase_url: &str,
    redirect_uri: &str,
    code_challenge: &str,
) -> String {
    let base = supabase_url.trim().trim_end_matches('/');
    format!(
        "{base}/auth/v1/authorize?provider=google&redirect_to={}&code_challenge={}&code_challenge_method=s256&access_type=offline&prompt=select_account",
        pct_encode_component(redirect_uri),
        pct_encode_component(code_challenge)
    )
}

fn build_oauth_html_response(title: &str, heading: &str, subtitle: &str, is_error: bool) -> String {
    let (accent, badge) = if is_error {
        ("#ff2a55", "XÁC THỰC THẤT BẠI")
    } else {
        ("#10b981", "ĐÃ XÁC THỰC")
    };
    let body = format!(
        r#"<!DOCTYPE html>
<html lang="vi">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{title}</title>
<style>
body{{margin:0;height:100vh;background:#07070a;color:#f4f4f5;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;display:flex;align-items:center;justify-content:center;padding:24px}}
.card{{max-width:420px;width:100%;background:#11121a;border:1px solid rgba(255,255,255,0.1);border-radius:20px;padding:28px;text-align:center;box-shadow:0 24px 70px rgba(0,0,0,0.8)}}
.badge{{display:inline-block;padding:4px 10px;border-radius:999px;font-size:10px;font-weight:700;letter-spacing:.08em;color:{accent};border:1px solid {accent};margin-bottom:14px}}
h1{{margin:0 0 8px;font-size:20px;font-weight:700}}
p{{margin:0;font-size:13px;line-height:1.55;color:#a1a1aa}}
.hint{{margin-top:18px;font-size:11.5px;color:#71717a}}
</style>
</head>
<body>
<main class="card">
<div class="badge">{badge}</div>
<h1>{heading}</h1>
<p>{subtitle}</p>
<p class="hint">Spytify Ferrum Desktop • Bạn có thể đóng tab trình duyệt này.</p>
</main>
</body>
</html>"#
    );
    format!(
        "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
        body.len(),
        body
    )
}

fn build_hash_forward_html() -> String {
    let body = r#"<!DOCTYPE html>
<html lang="vi"><head><meta charset="utf-8"><title>Spytify...</title></head>
<body style="background:#07070a;color:#fff;font-family:sans-serif;display:flex;align-items:center;justify-content:center;height:100vh;margin:0">
<p>Đang hoàn tất đăng nhập Spytify...</p>
<script>if(window.location.hash){window.location.replace('/oauth/callback?'+window.location.hash.slice(1));}</script>
</body></html>"#;
    format!(
        "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
        body.len(),
        body
    )
}

async fn bind_loopback_listener() -> Result<(TcpListener, String), String> {
    let listener = match TcpListener::bind("127.0.0.1:8989").await {
        Ok(l) => l,
        Err(_) => TcpListener::bind("127.0.0.1:0")
            .await
            .map_err(|e| format!("Không thể mở cổng đăng nhập Google: {e}"))?,
    };
    let port = listener
        .local_addr()
        .map_err(|e| format!("Không lấy được cổng loopback: {e}"))?
        .port();
    Ok((listener, format!("http://127.0.0.1:{port}/oauth/callback")))
}

async fn wait_for_oauth_callback(
    listener: TcpListener,
) -> Result<(Option<String>, Option<String>), String> {
    let result = tokio::time::timeout(Duration::from_secs(120), async move {
        loop {
            let (mut stream, _) = listener
                .accept()
                .await
                .map_err(|e| format!("Lỗi callback Google OAuth: {e}"))?;
            let mut buf = [0u8; 8192];
            let n = stream
                .read(&mut buf)
                .await
                .map_err(|e| format!("Lỗi đọc callback Google OAuth: {e}"))?;
            if n == 0 {
                continue;
            }
            let req = String::from_utf8_lossy(&buf[..n]);
            let path = req
                .lines()
                .next()
                .and_then(|l| l.split_whitespace().nth(1))
                .unwrap_or("");
            if path.starts_with("/favicon.ico") {
                let _ = stream
                    .write_all(b"HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n")
                    .await;
                let _ = stream.flush().await;
                continue;
            }
            if let Some((_, query)) = path.split_once('?') {
                let params = parse_oauth_query(query);
                if let Some(err_msg) = params
                    .get("error_description")
                    .or_else(|| params.get("error"))
                {
                    let resp = build_oauth_html_response(
                        "Spytify - Đăng nhập thất bại",
                        "Đăng nhập Google chưa hoàn tất",
                        err_msg,
                        true,
                    );
                    let _ = stream.write_all(resp.as_bytes()).await;
                    let _ = stream.flush().await;
                    return Err(err_msg.clone());
                }
                let code = params.get("code").cloned();
                let access_token = params.get("access_token").cloned();
                if code.is_some() || access_token.is_some() {
                    let resp = build_oauth_html_response(
                        "Spytify - Đăng nhập thành công",
                        "Đăng nhập Google thành công!",
                        "Phiên đăng nhập đã được đồng bộ với Spytify Ferrum Desktop.",
                        false,
                    );
                    let _ = stream.write_all(resp.as_bytes()).await;
                    let _ = stream.flush().await;
                    return Ok((code, access_token));
                }
            }
            let fwd = build_hash_forward_html();
            let _ = stream.write_all(fwd.as_bytes()).await;
            let _ = stream.flush().await;
        }
    })
    .await
    .map_err(|_| "Hết thời gian chờ đăng nhập Google từ trình duyệt (120s).".to_string())??;
    Ok(result)
}

fn extract_profile_from_supabase_user(user: &Value) -> Result<GoogleOAuthProfile, String> {
    let email = user
        .get("email")
        .and_then(|v| v.as_str())
        .map(|s| s.trim().to_lowercase())
        .filter(|s| !s.is_empty())
        .ok_or_else(|| "Không nhận được email xác thực từ Google OAuth.".to_string())?;
    let meta = user.get("user_metadata").unwrap_or(&Value::Null);
    let google_id = meta
        .get("sub")
        .or_else(|| user.get("id"))
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();
    let display_name = meta
        .get("full_name")
        .or_else(|| meta.get("name"))
        .and_then(|v| v.as_str())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| email.split('@').next().unwrap_or("Google User").to_string());
    let avatar = meta
        .get("avatar_url")
        .or_else(|| meta.get("picture"))
        .and_then(|v| v.as_str())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty());
    Ok(GoogleOAuthProfile {
        google_id,
        email,
        display_name,
        avatar,
    })
}

pub async fn run_google_oauth_login(cfg: FerrumCloudConfig) -> Result<GoogleOAuthProfile, String> {
    if !cfg.is_supabase_ready() {
        return Err("Chưa cấu hình kết nối đám mây để đăng nhập Google.".to_string());
    }
    let (verifier, challenge) = generate_pkce_pair();
    let (listener, redirect_uri) = bind_loopback_listener().await?;
    let auth_url = build_google_authorize_url(&cfg.supabase_url, &redirect_uri, &challenge);
    open_external_url(&auth_url)?;

    let (code_opt, access_token_opt) = wait_for_oauth_callback(listener).await?;
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(15))
        .build()
        .map_err(|e| format!("HTTP client: {e}"))?;

    if let Some(code) = code_opt {
        let token_url = format!("{}/auth/v1/token?grant_type=pkce", cfg.supabase_url);
        let resp = client
            .post(&token_url)
            .header("apikey", &cfg.supabase_anon_key)
            .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
            .json(&serde_json::json!({
                "auth_code": code,
                "code_verifier": verifier,
            }))
            .send()
            .await
            .map_err(|e| format!("Trao đổi mã OAuth PKCE thất bại: {e}"))?;
        if !resp.status().is_success() {
            let st = resp.status().as_u16();
            let txt = resp.text().await.unwrap_or_default();
            return Err(format!("Máy chủ Google OAuth trả lỗi ({st}): {txt}"));
        }
        let body: Value = resp
            .json()
            .await
            .map_err(|e| format!("Giải mã phiên Google thất bại: {e}"))?;
        let user = body.get("user").unwrap_or(&body);
        return extract_profile_from_supabase_user(user);
    }

    if let Some(tok) = access_token_opt {
        let user_url = format!("{}/auth/v1/user", cfg.supabase_url);
        let resp = client
            .get(&user_url)
            .header("apikey", &cfg.supabase_anon_key)
            .header("Authorization", format!("Bearer {tok}"))
            .send()
            .await
            .map_err(|e| format!("Tải thông tin Google thất bại: {e}"))?;
        if !resp.status().is_success() {
            return Err(format!("Không xác thực được phiên Google ({}).", resp.status().as_u16()));
        }
        let user: Value = resp
            .json()
            .await
            .map_err(|e| format!("Giải mã hồ sơ Google thất bại: {e}"))?;
        return extract_profile_from_supabase_user(&user);
    }

    Err("Không nhận được mã xác thực từ Google.".to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rfc7636_pkce_s256_challenge_vector() {
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk";
        let expected = "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM";
        assert_eq!(compute_s256_challenge(verifier), expected);
    }

    #[test]
    fn parses_oauth_query_and_builds_authorize_url() {
        let params = parse_oauth_query("code=abc%2B123&error_description=Hello+World%21");
        assert_eq!(params.get("code").map(String::as_str), Some("abc+123"));
        assert_eq!(
            params.get("error_description").map(String::as_str),
            Some("Hello World!")
        );

        let url = build_google_authorize_url(
            "https://demo.supabase.co/",
            "http://127.0.0.1:8989/oauth/callback",
            "CHAL_123",
        );
        assert!(url.starts_with("https://demo.supabase.co/auth/v1/authorize?provider=google"));
        assert!(url.contains("code_challenge=CHAL_123&code_challenge_method=s256"));
    }
}
