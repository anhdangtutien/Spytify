//! Chữ ký cho trạng thái trực tuyến.
//!
//! Mỗi lần mở app có một cặp khóa tạm. Máy chủ ký giấy chứng nhận "khóa này là
//! của người kia", app ký từng trạng thái bằng khóa của mình, nên không ai phát
//! được trạng thái mang tên người khác.

use base64::engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD};
use base64::Engine;
use ring::rand::SystemRandom;
use ring::signature::{Ed25519KeyPair, KeyPair, UnparsedPublicKey, ED25519};
use serde::Deserialize;
use std::sync::OnceLock;

const CERT_CONTEXT: &str = "spytify_presence_cert_v1:";
const STATE_CONTEXT: &str = "spytify_presence_v1:";

/// Người đã được máy chủ xác nhận là chủ của một trạng thái.
#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct PresenceOwner {
    #[serde(rename = "sub")]
    pub user_id: String,
    pub username: String,
    pub display_name: String,
}

#[derive(Deserialize)]
struct Certificate {
    #[serde(flatten)]
    owner: PresenceOwner,
    key: String,
    exp_ms: i64,
}

fn new_key_pair() -> Option<Ed25519KeyPair> {
    let seed = Ed25519KeyPair::generate_pkcs8(&SystemRandom::new()).ok()?;
    Ed25519KeyPair::from_pkcs8(seed.as_ref()).ok()
}

fn own_key() -> Option<&'static Ed25519KeyPair> {
    static KEY: OnceLock<Option<Ed25519KeyPair>> = OnceLock::new();
    KEY.get_or_init(new_key_pair).as_ref()
}

pub fn public_key() -> String {
    own_key()
        .map(|key| STANDARD.encode(key.public_key().as_ref()))
        .unwrap_or_default()
}

pub fn sign_state(body: &str) -> String {
    own_key().map(|key| sign_with(key, body)).unwrap_or_default()
}

fn sign_with(key: &Ed25519KeyPair, body: &str) -> String {
    STANDARD.encode(key.sign(format!("{STATE_CONTEXT}{body}").as_bytes()))
}

fn verify(key: &[u8], message: &str, signature: &[u8]) -> bool {
    UnparsedPublicKey::new(&ED25519, key)
        .verify(message.as_bytes(), signature)
        .is_ok()
}

/// Trả về chủ của trạng thái khi cả giấy chứng nhận lẫn chữ ký đều đúng.
pub fn open_state(
    server_key: &str,
    certificate: &str,
    body: &str,
    signature: &str,
    now_ms: i64,
) -> Option<PresenceOwner> {
    let (payload, cert_signature) = certificate.split_once('.')?;
    let server_key = STANDARD.decode(server_key).ok()?;
    let cert_signature = URL_SAFE_NO_PAD.decode(cert_signature).ok()?;
    if !verify(&server_key, &format!("{CERT_CONTEXT}{payload}"), &cert_signature) {
        return None;
    }
    let certificate: Certificate =
        serde_json::from_slice(&URL_SAFE_NO_PAD.decode(payload).ok()?).ok()?;
    if certificate.exp_ms <= now_ms {
        return None;
    }
    let owner_key = STANDARD.decode(&certificate.key).ok()?;
    let signature = STANDARD.decode(signature).ok()?;
    verify(&owner_key, &format!("{STATE_CONTEXT}{body}"), &signature).then_some(certificate.owner)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn certificate(server: &Ed25519KeyPair, user_id: &str, key: &Ed25519KeyPair, exp_ms: i64) -> String {
        let payload = URL_SAFE_NO_PAD.encode(
            serde_json::json!({
                "sub": user_id, "username": "an", "display_name": "An",
                "key": STANDARD.encode(key.public_key().as_ref()), "exp_ms": exp_ms,
            })
            .to_string(),
        );
        let signature = server.sign(format!("{CERT_CONTEXT}{payload}").as_bytes());
        format!("{payload}.{}", URL_SAFE_NO_PAD.encode(signature))
    }

    #[test]
    fn only_the_certified_key_can_speak_for_a_user() {
        let (server, an, mallory) = (
            new_key_pair().unwrap(),
            new_key_pair().unwrap(),
            new_key_pair().unwrap(),
        );
        let server_key = STANDARD.encode(server.public_key().as_ref());
        let body = r#"{"status":"online"}"#;
        let cert = certificate(&server, "usr_an", &an, 1_000);
        let open = |cert: &str, body: &str, key: &Ed25519KeyPair, now: i64| {
            open_state(&server_key, cert, body, &sign_with(key, "{\"status\":\"online\"}"), now)
        };

        assert_eq!(open(&cert, body, &an, 999).unwrap().user_id, "usr_an");
        assert_eq!(open(&cert, body, &mallory, 999), None);
        assert_eq!(open(&cert, r#"{"status":"dnd"}"#, &an, 999), None);
        assert_eq!(open(&cert, body, &an, 1_000), None);
        // Giấy tự ký, không phải của máy chủ.
        let forged = certificate(&mallory, "usr_an", &mallory, 1_000);
        assert_eq!(open(&forged, body, &mallory, 999), None);
    }

    /// Giấy do website/api/_realtime.js cấp, để hai bên không lệch định dạng.
    #[test]
    fn accepts_a_certificate_issued_by_the_api() {
        let fixture: serde_json::Value =
            serde_json::from_str(include_str!("../../tests/presence-certificate.json")).unwrap();
        let text = |key: &str| fixture[key].as_str().unwrap();
        let owner = open_state(
            text("serverKey"),
            text("certificate"),
            text("body"),
            text("signature"),
            fixture["nowMs"].as_i64().unwrap(),
        )
        .unwrap();
        assert_eq!(owner.user_id, "usr_an");
        assert_eq!(owner.display_name, "Ẩn");
    }
}
