//! Khóa chính dùng để mã hóa `secure-store.json` trên Linux và Android.
//!
//! Linux giữ khóa trong Secret Service (GNOME Keyring, KWallet). Android bọc khóa
//! bằng Keystore rồi đưa vào qua `NativeCore`. Máy không có kho khóa thì file vẫn
//! ở dạng chỉ chủ tài khoản đọc được, như trước.

use base64::engine::general_purpose::STANDARD;
use base64::Engine;
use ring::aead::{Aad, LessSafeKey, Nonce, UnboundKey, AES_256_GCM, NONCE_LEN};
use ring::rand::{SecureRandom, SystemRandom};

pub const KEY_LEN: usize = 32;
const PREFIX: &str = "enc2:";

pub fn is_sealed(stored: &str) -> bool {
    stored.starts_with(PREFIX)
}

fn cipher(key: &[u8; KEY_LEN]) -> LessSafeKey {
    LessSafeKey::new(UnboundKey::new(&AES_256_GCM, key).expect("32-byte key"))
}

pub fn seal(key: &[u8; KEY_LEN], secret: &str) -> Result<String, String> {
    let failed = || "AES-GCM failed".to_string();
    let mut nonce = [0u8; NONCE_LEN];
    SystemRandom::new().fill(&mut nonce).map_err(|_| failed())?;
    let mut data = secret.as_bytes().to_vec();
    cipher(key)
        .seal_in_place_append_tag(Nonce::assume_unique_for_key(nonce), Aad::empty(), &mut data)
        .map_err(|_| failed())?;
    Ok(format!("{PREFIX}{}", STANDARD.encode([&nonce[..], &data].concat())))
}

pub fn open(key: &[u8; KEY_LEN], stored: &str) -> Option<String> {
    let raw = STANDARD.decode(stored.strip_prefix(PREFIX)?).ok()?;
    let (nonce, data) = raw.split_at_checked(NONCE_LEN)?;
    let mut data = data.to_vec();
    let plain = cipher(key)
        .open_in_place(Nonce::try_assume_unique_for_key(nonce).ok()?, Aad::empty(), &mut data)
        .ok()?;
    String::from_utf8(plain.to_vec()).ok()
}

#[cfg(target_os = "android")]
mod store {
    use super::KEY_LEN;
    use std::sync::OnceLock;

    static KEY: OnceLock<[u8; KEY_LEN]> = OnceLock::new();

    pub fn provide(key: [u8; KEY_LEN]) {
        let _ = KEY.set(key);
    }

    pub fn load() -> Option<[u8; KEY_LEN]> {
        KEY.get().copied()
    }
}

#[cfg(target_os = "linux")]
mod store {
    use super::KEY_LEN;
    use ring::rand::{SecureRandom, SystemRandom};
    use secret_service::{EncryptionType, SecretService};
    use std::collections::HashMap;
    use std::sync::{mpsc, OnceLock};
    use std::time::Duration;

    /// Người dùng có thể phải gõ mật khẩu để mở kho khóa.
    const UNLOCK_WAIT: Duration = Duration::from_secs(60);

    pub fn load() -> Option<[u8; KEY_LEN]> {
        static KEY: OnceLock<Option<[u8; KEY_LEN]>> = OnceLock::new();
        *KEY.get_or_init(|| {
            // Chạy ở luồng riêng: hàm này có thể được gọi từ trong một runtime tokio.
            let (tx, rx) = mpsc::channel();
            std::thread::spawn(move || {
                let runtime = tokio::runtime::Builder::new_current_thread()
                    .enable_all()
                    .build();
                let key = runtime.ok().and_then(|rt| rt.block_on(load_or_create()).ok().flatten());
                let _ = tx.send(key);
            });
            rx.recv_timeout(UNLOCK_WAIT).ok().flatten()
        })
    }

    /// Chỉ tạo khóa mới khi kho trả lời là chưa có; lỗi khác thì không ghi đè.
    async fn load_or_create() -> Result<Option<[u8; KEY_LEN]>, secret_service::Error> {
        let service = SecretService::connect(EncryptionType::Dh).await?;
        let collection = service.get_default_collection().await?;
        if collection.is_locked().await? {
            collection.unlock().await?;
        }
        let attributes = HashMap::from([("application", "stream.spytify.app"), ("type", "master-key")]);
        if let Some(item) = collection.search_items(attributes.clone()).await?.first() {
            return Ok(item.get_secret().await?.try_into().ok());
        }
        let mut key = [0u8; KEY_LEN];
        if SystemRandom::new().fill(&mut key).is_err() {
            return Ok(None);
        }
        collection
            .create_item("Spytify", attributes, &key, false, "application/octet-stream")
            .await?;
        Ok(Some(key))
    }
}

#[cfg(target_os = "android")]
pub use store::provide;

/// Trong test không đụng tới kho khóa của máy đang chạy test.
#[cfg(any(target_os = "linux", target_os = "android"))]
pub fn load() -> Option<[u8; KEY_LEN]> {
    if cfg!(test) {
        return None;
    }
    store::load()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sealed_values_open_only_with_the_same_key() {
        let key = [7u8; KEY_LEN];
        let sealed = seal(&key, "phiên").unwrap();
        assert!(is_sealed(&sealed) && !sealed.contains("phiên"));
        assert_ne!(sealed, seal(&key, "phiên").unwrap());
        assert_eq!(open(&key, &sealed).as_deref(), Some("phiên"));
        assert_eq!(open(&[8u8; KEY_LEN], &sealed), None);
        assert_eq!(open(&key, "enc2:AAAA"), None);
    }

    /// Cần Secret Service đang chạy: `cargo test -- --ignored secret_service`.
    #[cfg(target_os = "linux")]
    #[tokio::test]
    #[ignore]
    async fn secret_service_keeps_the_key() {
        let key = store::load().expect("Secret Service is running");
        assert_ne!(key, [0u8; KEY_LEN]);
        assert_eq!(store::load(), Some(key));
    }
}
