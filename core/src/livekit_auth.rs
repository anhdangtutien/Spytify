use crate::i18n::tr;
use crate::tr_format;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use base64::Engine;
use hmac::{Hmac, Mac};
use serde::{Deserialize, Serialize};
use sha2::Sha256;
use std::time::{SystemTime, UNIX_EPOCH};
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
        return Err(tr("Thiếu LiveKit API key hoặc API secret", "The voice server isn't set up").to_string());
    }
    if room.trim().is_empty() || identity.trim().is_empty() {
        return Err(tr("Thiếu tên phòng hoặc định danh người tham gia LiveKit", "The voice room or participant is missing").to_string());
    }

    let now_secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|e| tr_format!("Lỗi đồng hồ hệ thống: {e}", "System clock error: {e}"))?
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

        let payload_json: serde_json::Value = serde_json::from_slice(
            &URL_SAFE_NO_PAD.decode(parts[1]).expect("valid payload b64"),
        )
        .expect("valid payload json");
        assert_eq!(payload_json["iss"], "API_TEST_KEY");
        assert_eq!(payload_json["sub"], "usr_001");
        assert_eq!(payload_json["video"]["room"], "spytify_room_demo");

        let signing_input = format!("{}.{}", parts[0], parts[1]);
        let sig_bytes = URL_SAFE_NO_PAD.decode(parts[2]).expect("valid sig b64");
        let mut verifier = HmacSha256::new_from_slice(b"test_secret_1234567890").unwrap();
        verifier.update(signing_input.as_bytes());
        verifier.verify_slice(&sig_bytes).expect("signature must match HS256");
    }
}
