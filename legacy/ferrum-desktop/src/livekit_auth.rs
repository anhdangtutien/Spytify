use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use base64::Engine;
use hmac::{Hmac, Mac};
use serde::{Deserialize, Serialize};
use sha2::Sha256;
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use uuid::Uuid;

type HmacSha256 = Hmac<Sha256>;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LiveKitVideoGrant {
    pub room: String,
    pub room_join: bool,
    pub can_publish: bool,
    pub can_subscribe: bool,
    pub can_publish_data: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct LiveKitJwtHeader {
    alg: &'static str,
    typ: &'static str,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct LiveKitJwtClaims {
    iss: String,
    sub: String,
    name: String,
    nbf: u64,
    exp: u64,
    jti: String,
    video: LiveKitVideoGrant,
}

pub fn create_livekit_token(
    api_key: &str,
    api_secret: &str,
    room: &str,
    identity: &str,
    name: &str,
    ttl_secs: u64,
) -> Result<String, String> {
    let key = api_key.trim();
    let secret = api_secret.trim();
    if key.is_empty() || secret.is_empty() {
        return Err("Thiếu LiveKit API key hoặc API secret".to_string());
    }
    if room.trim().is_empty() || identity.trim().is_empty() {
        return Err("Thiếu tên phòng hoặc định danh người tham gia LiveKit".to_string());
    }

    let now_secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|e| format!("Lỗi đồng hồ hệ thống: {e}"))?
        .as_secs();

    let header = LiveKitJwtHeader {
        alg: "HS256",
        typ: "JWT",
    };
    let claims = LiveKitJwtClaims {
        iss: key.to_string(),
        sub: identity.to_string(),
        name: if name.trim().is_empty() {
            identity.to_string()
        } else {
            name.trim().to_string()
        },
        nbf: now_secs.saturating_sub(5),
        exp: now_secs.saturating_add(ttl_secs.max(60)),
        jti: Uuid::new_v4().to_string(),
        video: LiveKitVideoGrant {
            room: room.to_string(),
            room_join: true,
            can_publish: true,
            can_subscribe: true,
            can_publish_data: true,
        },
    };

    let header_b64 = URL_SAFE_NO_PAD.encode(
        serde_json::to_vec(&header).map_err(|e| format!("Serialize header: {e}"))?,
    );
    let claims_b64 = URL_SAFE_NO_PAD.encode(
        serde_json::to_vec(&claims).map_err(|e| format!("Serialize claims: {e}"))?,
    );
    let signing_input = format!("{header_b64}.{claims_b64}");

    let mut mac =
        HmacSha256::new_from_slice(secret.as_bytes()).map_err(|e| format!("HMAC init: {e}"))?;
    mac.update(signing_input.as_bytes());
    let sig_b64 = URL_SAFE_NO_PAD.encode(mac.finalize().into_bytes());

    Ok(format!("{signing_input}.{sig_b64}"))
}

#[allow(dead_code)]
pub async fn validate_livekit_session(ws_url: &str, token: &str) -> Result<String, String> {
    let base = ws_url.trim().trim_end_matches('/');
    let http_base = if let Some(rest) = base.strip_prefix("wss://") {
        format!("https://{rest}")
    } else if let Some(rest) = base.strip_prefix("ws://") {
        format!("http://{rest}")
    } else if base.starts_with("https://") || base.starts_with("http://") {
        base.to_string()
    } else {
        format!("https://{base}")
    };

    let endpoint =
        format!("{http_base}/rtc/validate?access_token={token}&auto_subscribe=1&sdk=rust&version=0.1");

    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(6))
        .build()
        .map_err(|e| format!("HTTP client: {e}"))?;

    let resp = client
        .get(&endpoint)
        .send()
        .await
        .map_err(|e| format!("Kết nối LiveKit SFU thất bại: {e}"))?;

    let status = resp.status();
    let body = resp.text().await.unwrap_or_default();
    if status.is_success() {
        Ok("LiveKit SFU Verified".to_string())
    } else {
        Err(format!(
            "LiveKit SFU từ chối ({}): {}",
            status.as_u16(),
            body.trim()
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn generates_valid_hs256_livekit_jwt() {
        let token = create_livekit_token(
            "API_TEST_KEY",
            "test_secret_1234567890",
            "spytify_room_demo",
            "usr_001",
            "Scout",
            3600,
        )
        .expect("token should be created");

        let parts: Vec<&str> = token.split('.').collect();
        assert_eq!(parts.len(), 3);

        let header_json: serde_json::Value = serde_json::from_slice(
            &URL_SAFE_NO_PAD.decode(parts[0]).expect("valid header b64"),
        )
        .expect("valid header json");
        assert_eq!(header_json["alg"], "HS256");
        assert_eq!(header_json["typ"], "JWT");

        let payload_json: serde_json::Value = serde_json::from_slice(
            &URL_SAFE_NO_PAD.decode(parts[1]).expect("valid payload b64"),
        )
        .expect("valid payload json");
        assert_eq!(payload_json["iss"], "API_TEST_KEY");
        assert_eq!(payload_json["sub"], "usr_001");
        assert_eq!(payload_json["name"], "Scout");
        assert_eq!(payload_json["video"]["room"], "spytify_room_demo");
        assert_eq!(payload_json["video"]["roomJoin"], true);

        let signing_input = format!("{}.{}", parts[0], parts[1]);
        let sig_bytes = URL_SAFE_NO_PAD.decode(parts[2]).expect("valid sig b64");
        let mut verifier = HmacSha256::new_from_slice(b"test_secret_1234567890").unwrap();
        verifier.update(signing_input.as_bytes());
        verifier
            .verify_slice(&sig_bytes)
            .expect("signature must match HS256");
    }
}
