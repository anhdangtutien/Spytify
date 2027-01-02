use crate::i18n::tr;
use crate::tr_format;
use base64::engine::general_purpose::{STANDARD, URL_SAFE, URL_SAFE_NO_PAD};
use base64::Engine;
use hmac::{Hmac, Mac};
use serde::Deserialize;
use sha2::Sha256;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

type HmacSha256 = Hmac<Sha256>;

const MAX_STORE_VALUE_BYTES: usize = 512 * 1024;
const MAX_URL_LEN: usize = 2048;

#[cfg(target_os = "windows")]
mod secret_protect {
    use super::*;
    use std::ffi::c_void;

    #[repr(C)]
    struct DataBlob {
        cb_data: u32,
        pb_data: *mut u8,
    }

    #[link(name = "crypt32")]
    extern "system" {
        fn CryptProtectData(
            p_data_in: *const DataBlob,
            sz_data_descr: *const u16,
            p_optional_entropy: *const DataBlob,
            pv_reserved: *mut c_void,
            p_prompt_struct: *const c_void,
            dw_flags: u32,
            p_data_out: *mut DataBlob,
        ) -> i32;
        fn CryptUnprotectData(
            p_data_in: *const DataBlob,
            ppsz_data_descr: *mut *mut u16,
            p_optional_entropy: *const DataBlob,
            pv_reserved: *mut c_void,
            p_prompt_struct: *const c_void,
            dw_flags: u32,
            p_data_out: *mut DataBlob,
        ) -> i32;
    }

    #[link(name = "kernel32")]
    extern "system" {
        fn LocalFree(h_mem: *mut c_void) -> *mut c_void;
    }

    const CRYPTPROTECT_UI_FORBIDDEN: u32 = 0x1;

    fn blob(bytes: &[u8]) -> DataBlob {
        DataBlob {
            cb_data: bytes.len() as u32,
            pb_data: bytes.as_ptr() as *mut u8,
        }
    }

    pub fn is_available() -> bool {
        true
    }

    pub fn protect_strict(secret: &str) -> Result<String, String> {
        let bytes = secret.as_bytes();
        if bytes.is_empty() {
            return Ok(String::new());
        }
        let input = blob(bytes);
        let mut output = DataBlob {
            cb_data: 0,
            pb_data: std::ptr::null_mut(),
        };
        let ok = unsafe {
            CryptProtectData(
                &input,
                std::ptr::null(),
                std::ptr::null(),
                std::ptr::null_mut(),
                std::ptr::null(),
                CRYPTPROTECT_UI_FORBIDDEN,
                &mut output,
            )
        };
        if ok == 0 || output.pb_data.is_null() {
            return Err("Windows DPAPI CryptProtectData failed".to_string());
        }
        let cipher =
            unsafe { std::slice::from_raw_parts(output.pb_data, output.cb_data as usize) }.to_vec();
        unsafe {
            LocalFree(output.pb_data as *mut c_void);
        }
        Ok(format!("enc1:{}", STANDARD.encode(cipher)))
    }

    pub fn reveal(stored: &str) -> Option<String> {
        let Some(encoded) = stored.strip_prefix("enc1:") else {
            return Some(stored.to_string());
        };
        let cipher = STANDARD.decode(encoded).ok()?;
        if cipher.is_empty() {
            return Some(String::new());
        }
        let input = blob(&cipher);
        let mut output = DataBlob {
            cb_data: 0,
            pb_data: std::ptr::null_mut(),
        };
        let ok = unsafe {
            CryptUnprotectData(
                &input,
                std::ptr::null_mut(),
                std::ptr::null(),
                std::ptr::null_mut(),
                std::ptr::null(),
                CRYPTPROTECT_UI_FORBIDDEN,
                &mut output,
            )
        };
        if ok == 0 || output.pb_data.is_null() {
            return None;
        }
        let plain =
            unsafe { std::slice::from_raw_parts(output.pb_data, output.cb_data as usize) }.to_vec();
        unsafe {
            LocalFree(output.pb_data as *mut c_void);
        }
        String::from_utf8(plain).ok()
    }
}

/// iOS keeps every secret in the Keychain; nothing sensitive touches disk.
#[cfg(target_os = "ios")]
mod keychain {
    use crate::tr_format;
    use security_framework::access_control::{ProtectionMode, SecAccessControl};
    use security_framework::passwords::{
        delete_generic_password, get_generic_password, set_generic_password_options,
        PasswordOptions,
    };

    const SERVICE: &str = "stream.spytify.ferrum.secure-store";
    const ERR_ITEM_NOT_FOUND: i32 = -25300;

    pub fn set(key: &str, value: &str) -> Result<(), String> {
        remove(key)?;
        let mut options = PasswordOptions::new_generic_password(SERVICE, key);
        // Readable while locked (after first unlock) so tokens can refresh during
        // background playback; never synced or restored to another device.
        let access = SecAccessControl::create_with_protection(
            Some(ProtectionMode::AccessibleAfterFirstUnlockThisDeviceOnly),
            0,
        )
        .map_err(|e| format!("Keychain: {e}"))?;
        options.set_access_control(access);
        set_generic_password_options(value.as_bytes(), options)
            .map_err(|e| tr_format!("Không lưu được vào Keychain: {e}", "Couldn't save to the Keychain: {e}"))
    }

    pub fn get(key: &str) -> Result<Option<String>, String> {
        match get_generic_password(SERVICE, key) {
            Ok(bytes) => Ok(String::from_utf8(bytes).ok()),
            Err(e) if e.code() == ERR_ITEM_NOT_FOUND => Ok(None),
            Err(e) => Err(tr_format!("Không đọc được Keychain: {e}", "Couldn't read the Keychain: {e}")),
        }
    }

    pub fn remove(key: &str) -> Result<(), String> {
        match delete_generic_password(SERVICE, key) {
            Ok(()) => Ok(()),
            Err(e) if e.code() == ERR_ITEM_NOT_FOUND => Ok(()),
            Err(e) => Err(tr_format!("Không xóa được mục Keychain: {e}", "Couldn't delete the Keychain item: {e}")),
        }
    }
}

/// Mã hóa bằng khóa trong kho của hệ điều hành; không có kho thì giữ nguyên.
#[cfg(any(target_os = "linux", target_os = "android"))]
mod secret_protect {
    use crate::master_key;

    pub fn is_available() -> bool {
        false
    }
    pub fn protect_strict(secret: &str) -> Result<String, String> {
        match master_key::load() {
            Some(key) => master_key::seal(&key, secret),
            None => Ok(secret.to_string()),
        }
    }
    pub fn reveal(stored: &str) -> Option<String> {
        if master_key::is_sealed(stored) {
            return master_key::open(&master_key::load()?, stored);
        }
        Some(stored.to_string())
    }
}

#[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "android")))]
mod secret_protect {
    pub fn is_available() -> bool {
        false
    }
    pub fn protect_strict(secret: &str) -> Result<String, String> {
        Ok(secret.to_string())
    }
    pub fn reveal(stored: &str) -> Option<String> {
        Some(stored.to_string())
    }
}

pub fn dpapi_available() -> bool {
    secret_protect::is_available()
}

pub fn snutify_appdata_dir() -> PathBuf {
    #[cfg(target_os = "windows")]
    {
        let base = std::env::var("APPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|_| std::env::temp_dir());
        base.join("snutify")
    }
    #[cfg(target_os = "ios")]
    {
        static DATA_DIR: std::sync::OnceLock<PathBuf> = std::sync::OnceLock::new();
        DATA_DIR
            .get_or_init(|| {
                let Ok(home) = std::env::var("HOME") else {
                    return std::env::temp_dir().join("snutify");
                };
                let dir = PathBuf::from(&home)
                    .join("Library/Application Support")
                    .join("snutify");
                crate::ios_support::rebase_container_paths(&dir, &home);
                dir
            })
            .clone()
    }
    #[cfg(not(any(target_os = "windows", target_os = "ios")))]
    {
        let base = std::env::var("HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|_| std::env::temp_dir());
        base.join(".spytify")
    }
}

fn secure_store_file_in(dir: &Path) -> PathBuf {
    dir.join("secure-store.json")
}

fn read_secure_store_file(path: &Path) -> serde_json::Map<String, serde_json::Value> {
    std::fs::read_to_string(path)
        .ok()
        .and_then(|raw| serde_json::from_str::<serde_json::Value>(&raw).ok())
        .and_then(|value| value.as_object().cloned())
        .unwrap_or_default()
}

/// Only the current user may read the file. macOS and Linux have no DPAPI, so
/// this is what keeps other accounts on the computer out.
#[cfg(unix)]
fn write_private(path: &Path, body: &[u8]) -> std::io::Result<()> {
    use std::io::Write;
    use std::os::unix::fs::OpenOptionsExt;
    let _ = std::fs::remove_file(path);
    std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(path)?
        .write_all(body)
}

#[cfg(not(unix))]
fn write_private(path: &Path, body: &[u8]) -> std::io::Result<()> {
    std::fs::write(path, body)
}

fn write_secure_store_file(
    path: &Path,
    map: &serde_json::Map<String, serde_json::Value>,
) -> Result<(), String> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let tmp = path.with_extension("json.tmp");
    let body = serde_json::Value::Object(map.clone()).to_string();
    write_private(&tmp, body.as_bytes()).map_err(|e| e.to_string())?;
    std::fs::rename(&tmp, path).map_err(|e| e.to_string())
}

fn validate_secure_store_key(key: &str) -> Result<(), String> {
    if key.is_empty() || key.len() > 256 || key.chars().any(|c| c.is_control()) {
        return Err(tr("Khóa lưu trữ không hợp lệ.", "Invalid storage key.").to_string());
    }
    Ok(())
}

pub fn secure_store_set_in_dir(dir: &Path, key: &str, value: &str) -> Result<(), String> {
    validate_secure_store_key(key)?;
    if value.len() > MAX_STORE_VALUE_BYTES {
        return Err(tr("Giá trị lưu trữ quá lớn.", "The stored value is too large.").to_string());
    }
    // Fail-closed: never write plaintext if DPAPI encryption fails.
    let encrypted = secret_protect::protect_strict(value)?;
    let path = secure_store_file_in(dir);
    let mut map = read_secure_store_file(&path);
    map.insert(key.to_string(), serde_json::Value::String(encrypted));
    write_secure_store_file(&path, &map)
}

pub fn secure_store_get_in_dir(dir: &Path, key: &str) -> Result<Option<String>, String> {
    validate_secure_store_key(key)?;
    let path = secure_store_file_in(dir);
    let map = read_secure_store_file(&path);
    let Some(stored) = map.get(key).and_then(|v| v.as_str()) else {
        return Ok(None);
    };
    let value = secret_protect::reveal(stored);
    // Giá trị do bản cũ ghi chưa mã hóa thì mã hóa lại ngay lần đọc đầu.
    #[cfg(any(target_os = "linux", target_os = "android"))]
    if let Some(plain) = value.as_deref() {
        if !crate::master_key::is_sealed(stored) && crate::master_key::load().is_some() {
            let _ = secure_store_set_in_dir(dir, key, plain);
        }
    }
    Ok(value)
}

pub fn secure_store_remove_in_dir(dir: &Path, key: &str) -> Result<(), String> {
    validate_secure_store_key(key)?;
    let path = secure_store_file_in(dir);
    let mut map = read_secure_store_file(&path);
    if map.remove(key).is_some() {
        write_secure_store_file(&path, &map)?;
    }
    Ok(())
}

pub fn secure_store_set(key: &str, value: &str) -> Result<(), String> {
    #[cfg(target_os = "ios")]
    {
        validate_secure_store_key(key)?;
        if value.len() > MAX_STORE_VALUE_BYTES {
            return Err(tr("Giá trị lưu trữ quá lớn.", "The stored value is too large.").to_string());
        }
        keychain::set(key, value)
    }
    #[cfg(not(target_os = "ios"))]
    secure_store_set_in_dir(&snutify_appdata_dir(), key, value)
}

pub fn secure_store_get(key: &str) -> Result<Option<String>, String> {
    #[cfg(target_os = "ios")]
    {
        validate_secure_store_key(key)?;
        keychain::get(key)
    }
    #[cfg(not(target_os = "ios"))]
    secure_store_get_in_dir(&snutify_appdata_dir(), key)
}

pub fn secure_store_remove(key: &str) -> Result<(), String> {
    #[cfg(target_os = "ios")]
    {
        validate_secure_store_key(key)?;
        keychain::remove(key)
    }
    #[cfg(not(target_os = "ios"))]
    secure_store_remove_in_dir(&snutify_appdata_dir(), key)
}

pub fn sign_client_attestation_with_secret(
    method: &str,
    path: &str,
    secret_override: Option<&str>,
    ts_override: Option<u64>,
) -> Option<(String, String)> {
    let runtime_secret = std::env::var("SPYTIFY_CLIENT_ATTEST_SECRET").ok();
    let compiled_secret = option_env!("SPYTIFY_CLIENT_ATTEST_SECRET");
    let secret = secret_override
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .or_else(|| runtime_secret.as_deref().map(str::trim).filter(|s| !s.is_empty()))
        .or_else(|| compiled_secret.map(str::trim).filter(|s| !s.is_empty()))?;

    let ts = match ts_override {
        Some(t) => t,
        None => SystemTime::now().duration_since(UNIX_EPOCH).ok()?.as_secs(),
    };
    let clean_method = method.trim().to_ascii_uppercase();
    let raw_path = path.trim();
    let clean_path = if raw_path.starts_with('/') {
        raw_path.to_string()
    } else {
        format!("/{raw_path}")
    };
    let msg = format!("{ts}:{clean_method}:{clean_path}");
    let mut mac = HmacSha256::new_from_slice(secret.as_bytes()).ok()?;
    mac.update(msg.as_bytes());
    let sig_bytes = mac.finalize().into_bytes();
    let mut hex = String::with_capacity(sig_bytes.len() * 2);
    for b in sig_bytes {
        hex.push_str(&format!("{b:02x}"));
    }
    Some((ts.to_string(), hex))
}

#[derive(Debug, Deserialize)]
struct SpytifyTokenPayload {
    sub: Option<String>,
    exp: Option<u64>,
}

/// Client-side structural and expiry pre-check for `spytify_v1.<payload>.<sig>` tokens.
///
/// SECURITY NOTE: This function does NOT verify the HMAC signature (the signing key
/// never lives in the client binary). Never use this as an authorization boundary —
/// cryptographic signature verification is enforced server-side on every API call.
pub fn is_spytify_api_token_valid_at(
    token: &str,
    min_remaining_sec: u64,
    expected_user_id: Option<&str>,
    now_secs: u64,
) -> bool {
    const MAX_TOKEN_BYTES: usize = 4096;
    let clean = token.trim();
    if clean.len() > MAX_TOKEN_BYTES || !clean.starts_with("spytify_v1.") {
        return false;
    }
    let mut parts = clean.split('.');
    let _prefix = parts.next();
    let Some(payload_b64) = parts.next() else {
        return false;
    };
    let Some(sig) = parts.next() else {
        return false;
    };
    if parts.next().is_some()
        || payload_b64.is_empty()
        || sig.is_empty()
        || sig.chars().any(|c| c.is_control() || c.is_whitespace())
    {
        return false;
    }

    let decoded = URL_SAFE_NO_PAD
        .decode(payload_b64)
        .or_else(|_| URL_SAFE.decode(payload_b64));
    let Ok(bytes) = decoded else {
        return false;
    };
    let Ok(payload) = serde_json::from_slice::<SpytifyTokenPayload>(&bytes) else {
        return false;
    };
    let Some(exp) = payload.exp else {
        return false;
    };
    if let Some(expected) = expected_user_id.map(str::trim).filter(|s| !s.is_empty()) {
        if payload.sub.as_deref() != Some(expected) {
            return false;
        }
    }
    exp > now_secs.saturating_add(min_remaining_sec)
}

pub fn is_spytify_api_token_valid(
    token: &str,
    min_remaining_sec: u64,
    expected_user_id: Option<&str>,
) -> bool {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    is_spytify_api_token_valid_at(token, min_remaining_sec, expected_user_id, now)
}

pub fn is_safe_external_url(raw: &str, allow_http: bool) -> bool {
    let trimmed = raw.trim();
    if trimmed.is_empty()
        || trimmed.len() > MAX_URL_LEN
        || trimmed.chars().any(|c| c.is_control() || c.is_whitespace())
    {
        return false;
    }
    let lower = trimmed.to_ascii_lowercase();
    if lower.starts_with("https://") {
        return trimmed.len() > "https://".len();
    }
    if allow_http && lower.starts_with("http://") {
        return trimmed.len() > "http://".len();
    }
    false
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dpapi_roundtrip_and_store_persistence() {
        let test_dir = std::env::temp_dir().join(format!(
            "ferrum_core_sec_test_{}",
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let key = "spytify_api_session_token";
        let secret = "spytify_v1.payload.sig_value";

        secure_store_set_in_dir(&test_dir, key, secret).unwrap();
        let raw_json = std::fs::read_to_string(secure_store_file_in(&test_dir)).unwrap();
        #[cfg(target_os = "windows")]
        {
            assert!(raw_json.contains("enc1:"));
            assert!(!raw_json.contains(secret));
        }

        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let mode = std::fs::metadata(secure_store_file_in(&test_dir)).unwrap().permissions().mode();
            assert_eq!(mode & 0o777, 0o600);
        }

        let loaded = secure_store_get_in_dir(&test_dir, key).unwrap();
        assert_eq!(loaded.as_deref(), Some(secret));

        secure_store_remove_in_dir(&test_dir, key).unwrap();
        assert_eq!(secure_store_get_in_dir(&test_dir, key).unwrap(), None);
        let _ = std::fs::remove_dir_all(&test_dir);
    }

    #[test]
    fn rejects_invalid_store_keys() {
        assert!(validate_secure_store_key("").is_err());
        assert!(validate_secure_store_key("bad\nkey").is_err());
        assert!(validate_secure_store_key(&"a".repeat(257)).is_err());
        assert!(validate_secure_store_key("valid_key_1").is_ok());
    }

    #[test]
    fn signs_client_attestation_hmac_sha256() {
        let (ts, sig) = sign_client_attestation_with_secret(
            "post",
            "api/account",
            Some("test-secret-key"),
            Some(1_700_000_000),
        )
        .unwrap();
        assert_eq!(ts, "1700000000");
        assert_eq!(sig.len(), 64);
        let (_, sig2) = sign_client_attestation_with_secret(
            "POST",
            "/api/account",
            Some("test-secret-key"),
            Some(1_700_000_000),
        )
        .unwrap();
        assert_eq!(sig, sig2);
    }

    #[test]
    fn validates_spytify_v1_token_expiry_and_subject() {
        let payload = URL_SAFE_NO_PAD.encode(br#"{"sub":"user-123","exp":2000}"#);
        let token = format!("spytify_v1.{payload}.signature");
        assert!(is_spytify_api_token_valid_at(&token, 60, Some("user-123"), 1900));
        assert!(!is_spytify_api_token_valid_at(&token, 60, Some("other-user"), 1900));
        assert!(!is_spytify_api_token_valid_at(&token, 60, Some("user-123"), 1950));
        assert!(!is_spytify_api_token_valid_at("bad_token", 0, None, 1000));
        assert!(!is_spytify_api_token_valid_at(
            &format!("spytify_v1.{payload}.bad sig"),
            60,
            Some("user-123"),
            1900,
        ));
        let huge = format!("spytify_v1.{payload}.{}", "a".repeat(5000));
        assert!(!is_spytify_api_token_valid_at(&huge, 60, Some("user-123"), 1900));
    }

    #[test]
    fn blocks_unsafe_external_urls() {
        assert!(is_safe_external_url("https://www.spytify.stream", false));
        assert!(is_safe_external_url("http://127.0.0.1:8080", true));
        assert!(!is_safe_external_url("http://example.com", false));
        assert!(!is_safe_external_url("javascript:alert(1)", true));
        assert!(!is_safe_external_url("file:///C:/Windows/win.ini", true));
        assert!(!is_safe_external_url("https://evil.com\nfoo", true));
    }
}
