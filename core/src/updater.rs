use crate::i18n::tr;
use crate::tr_format;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::cmp::Ordering;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const GITHUB_LATEST_RELEASE_API: &str =
    "https://api.github.com/repos/anhdangtutien/Spytify/releases/latest";

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ReleaseInfoDto {
    pub tag_name: String,
    pub latest_version: String,
    pub current_version: String,
    pub has_update: bool,
    /// Bản đang chạy đã bị ngừng hỗ trợ, phải cập nhật mới dùng tiếp được.
    pub mandatory: bool,
    pub notes: String,
    pub installer_url: Option<String>,
    pub release_url: String,
}

fn split_semver(raw: &str) -> ([u64; 3], Option<String>) {
    let stripped = raw.trim().trim_start_matches(['v', 'V']);
    let without_build = stripped.split('+').next().unwrap_or("");
    let (core_str, pre_str) = match without_build.split_once('-') {
        Some((c, p)) if !p.trim().is_empty() => (c, Some(p.trim().to_string())),
        Some((c, _)) => (c, None),
        None => (without_build, None),
    };
    let mut nums = [0u64; 3];
    for (idx, part) in core_str.split('.').take(3).enumerate() {
        nums[idx] = part.parse::<u64>().unwrap_or(0);
    }
    (nums, pre_str)
}

pub fn compare_semver(a: &str, b: &str) -> Ordering {
    let (c1, p1) = split_semver(a);
    let (c2, p2) = split_semver(b);
    for i in 0..3 {
        if c1[i] != c2[i] {
            return c1[i].cmp(&c2[i]);
        }
    }
    match (p1, p2) {
        (None, None) => Ordering::Equal,
        (None, Some(_)) => Ordering::Greater,
        (Some(_), None) => Ordering::Less,
        (Some(x), Some(y)) => x.cmp(&y),
    }
}

/// Số bản build lấy từ tên file phát hành, như `Spytify_2.0.1_x64-setup.exe`.
///
/// Đọc từ tên file vì đó là số của chính bộ cài sẽ tải, kể cả khi tag đặt khác đi.
fn build_version(release: &Value) -> Option<String> {
    release["assets"].as_array()?.iter().find_map(|asset| {
        let version = asset["name"].as_str()?.strip_prefix("Spytify_")?.split('_').next()?;
        let numeric = version.split('.').count() == 3
            && version.split('.').all(|n| !n.is_empty() && n.bytes().all(|b| b.is_ascii_digit()));
        numeric.then(|| version.to_string())
    })
}

pub fn append_cache_buster(url: &str, nonce: u64) -> String {
    let trimmed = url.trim();
    if trimmed.contains('?') {
        format!("{trimmed}&cb={nonce}")
    } else {
        format!("{trimmed}?cb={nonce}")
    }
}

const RELEASE_DOWNLOAD_PREFIX: &str =
    "https://github.com/anhdangtutien/Spytify/releases/download/";

/// Có bắt buộc cập nhật hay không, theo cấu hình đặt ở trang quản trị.
///
/// Chỉ bắt buộc khi thật sự có bản mới hơn để tải, nên cấu hình sai không thể
/// khóa người dùng ngoài app.
fn is_mandatory(config: &Value, current: &str, has_update: bool) -> bool {
    let below_min = config["minSupportedVersion"]
        .as_str()
        .filter(|v| !v.trim().is_empty())
        .is_some_and(|min| compare_semver(current, min) == Ordering::Less);
    has_update && (below_min || config["forceUpdate"].as_bool().unwrap_or(false))
}

/// Cấu hình từ xa dùng chung với bản 1.x. Không đọc được thì coi như không có.
pub(crate) async fn fetch_remote_config(client: &reqwest::Client) -> Option<Value> {
    let anon = crate::env_config::supabase_anon_key();
    let rows: Value = client
        .get(format!(
            "{}/rest/v1/spytify_direct_messages?id=eq.remote_config_current&select=content",
            crate::env_config::supabase_url()
        ))
        .header("apikey", &anon)
        .bearer_auth(&anon)
        .send()
        .await
        .ok()?
        .error_for_status()
        .ok()?
        .json()
        .await
        .ok()?;
    match &rows[0]["content"] {
        Value::String(raw) => serde_json::from_str(raw).ok(),
        Value::Object(_) => Some(rows[0]["content"].clone()),
        _ => None,
    }
}

/// Mã SHA-256 của `file_name` trong nội dung kiểu `sha256sum`.
fn checksum_for(sums: &str, file_name: &str) -> Option<String> {
    sums.lines().find_map(|line| {
        let (hash, name) = line.trim().split_once(char::is_whitespace)?;
        let matches = name.trim().trim_start_matches('*') == file_name;
        (matches && hash.len() == 64).then(|| hash.to_ascii_lowercase())
    })
}

/// Tải bộ cài (Windows `.exe` hoặc Android `.apk`) về thư mục tạm và đối chiếu mã SHA-256.
/// Trả về đường dẫn file; sai mã thì không để lại file nào.
pub async fn download_installer(installer_url: &str) -> Result<String, String> {
    let (base, file_name) = installer_url
        .strip_prefix(RELEASE_DOWNLOAD_PREFIX)
        .and_then(|_| installer_url.rsplit_once('/'))
        .ok_or(tr("Địa chỉ bộ cài không hợp lệ.", "The installer address is invalid."))?;
    let safe_name = file_name
        .chars()
        .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-'));
    let is_apk = file_name.ends_with(".apk");
    let is_exe = file_name.ends_with(".exe");
    if !safe_name || (!is_exe && !is_apk) {
        return Err(tr("Tên bộ cài không hợp lệ.", "The installer name is invalid.").to_string());
    }
    let client = reqwest::Client::builder()
        .user_agent("Spytify")
        .connect_timeout(Duration::from_secs(10))
        .read_timeout(Duration::from_secs(60))
        .build()
        .map_err(|e| e.to_string())?;
    let get = |url: String| {
        let client = client.clone();
        async move {
            client
                .get(url)
                .send()
                .await
                .and_then(|r| r.error_for_status())
                .map_err(|e| tr_format!("Không tải được bản mới: {e}", "Couldn't download the update: {e}"))
        }
    };
    let sums_file = if is_apk {
        "SHA256SUMS-android.txt"
    } else {
        "SHA256SUMS-windows.txt"
    };
    let sums = get(format!("{base}/{sums_file}"))
        .await?
        .text()
        .await
        .map_err(|e| e.to_string())?;
    let expected = checksum_for(&sums, file_name).ok_or(tr(
        "Bản phát hành thiếu mã kiểm tra.",
        "This release has no checksum.",
    ))?;
    let bytes = get(installer_url.to_string())
        .await?
        .bytes()
        .await
        .map_err(|e| tr_format!("Tải bản mới bị ngắt giữa chừng: {e}", "The update download was interrupted: {e}"))?;
    if is_apk && (bytes.len() < 4 || &bytes[..4] != b"PK\x03\x04") {
        return Err(tr("File APK tải về không hợp lệ.", "The downloaded APK file is invalid.").to_string());
    }
    if format!("{:x}", Sha256::digest(&bytes)) != expected {
        return Err(tr("File tải về không khớp mã kiểm tra, đã hủy cài đặt.", "The download doesn't match its checksum, so it wasn't installed.").to_string());
    }
    let path = std::env::temp_dir().join(file_name);
    std::fs::write(&path, &bytes).map_err(|e| tr_format!("Không lưu được bộ cài: {e}", "Couldn't save the installer: {e}"))?;
    Ok(path.to_string_lossy().into_owned())
}

pub async fn check_for_update(
    current_version: &str,
    force_nocache: bool,
) -> Result<ReleaseInfoDto, String> {
    let client = reqwest::Client::builder()
        .user_agent("Spytify")
        .timeout(Duration::from_secs(8))
        .connect_timeout(Duration::from_secs(5))
        .build()
        .map_err(|e| e.to_string())?;

    let api_url = if force_nocache {
        let ts = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0);
        append_cache_buster(GITHUB_LATEST_RELEASE_API, ts)
    } else {
        GITHUB_LATEST_RELEASE_API.to_string()
    };

    let mut req = client
        .get(&api_url)
        .header("Accept", "application/vnd.github.v3+json");
    if force_nocache {
        req = req
            .header("Cache-Control", "no-cache")
            .header("Pragma", "no-cache");
    }

    let res = req
        .send()
        .await
        .map_err(|e| tr_format!("Không thể kết nối GitHub Releases: {e}", "Couldn't reach GitHub: {e}"))?;

    if !res.status().is_success() {
        return Err(tr_format!("GitHub API trả về HTTP {}", "GitHub returned HTTP {}", res.status()));
    }

    let data: Value = res
        .json()
        .await
        .map_err(|e| tr_format!("Lỗi đọc thông tin phát hành: {e}", "Couldn't read the release details: {e}"))?;

    let tag_name = data
        .get("tag_name")
        .and_then(|v| v.as_str())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| format!("v{current_version}"));

    let latest_version = build_version(&data)
        .unwrap_or_else(|| tag_name.trim_start_matches(['v', 'V']).to_string());
    let release_url = data
        .get("html_url")
        .and_then(|v| v.as_str())
        .filter(|s| !s.trim().is_empty())
        .unwrap_or("https://github.com/anhdangtutien/Spytify/releases")
        .to_string();

    let installer_url = data
        .get("assets")
        .and_then(|v| v.as_array())
        .and_then(|arr| {
            #[cfg(target_os = "android")]
            {
                arr.iter()
                    .find(|a| {
                        a.get("name")
                            .and_then(|n| n.as_str())
                            .map(|n| {
                                let lower = n.to_ascii_lowercase();
                                lower.ends_with("_android.apk") || lower.ends_with("-android.apk")
                            })
                            .unwrap_or(false)
                    })
                    .or_else(|| {
                        arr.iter().find(|a| {
                            a.get("name")
                                .and_then(|n| n.as_str())
                                .map(|n| n.to_ascii_lowercase().ends_with(".apk"))
                                .unwrap_or(false)
                        })
                    })
                    .and_then(|a| a.get("browser_download_url").and_then(|u| u.as_str()))
                    .map(|s| s.to_string())
            }
            #[cfg(not(target_os = "android"))]
            {
                arr.iter()
                    .find(|a| {
                        a.get("name")
                            .and_then(|n| n.as_str())
                            .map(|n| n.to_ascii_lowercase().ends_with("-setup.exe"))
                            .unwrap_or(false)
                    })
                    .or_else(|| {
                        arr.iter().find(|a| {
                            a.get("name")
                                .and_then(|n| n.as_str())
                                .map(|n| n.to_ascii_lowercase().ends_with(".exe"))
                                .unwrap_or(false)
                        })
                    })
                    .and_then(|a| a.get("browser_download_url").and_then(|u| u.as_str()))
                    .map(|s| s.to_string())
            }
        });

    let notes = data
        .get("body")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();

    let has_update = compare_semver(&latest_version, current_version) == Ordering::Greater;
    let mandatory = has_update
        && fetch_remote_config(&client)
            .await
            .is_some_and(|config| is_mandatory(&config, current_version, has_update));

    Ok(ReleaseInfoDto {
        tag_name,
        has_update,
        mandatory,
        latest_version,
        current_version: current_version.to_string(),
        notes,
        installer_url,
        release_url,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn compares_semver_with_prefixes_and_prerelease() {
        assert_eq!(compare_semver("v1.5.5", "1.5.4"), Ordering::Greater);
        assert_eq!(compare_semver("1.5.5", "v1.5.5"), Ordering::Equal);
        assert_eq!(compare_semver("1.5.5-beta.1", "1.5.5"), Ordering::Less);
    }

    #[test]
    fn update_is_mandatory_only_when_a_newer_release_exists() {
        let config = serde_json::json!({"minSupportedVersion": "2.1.0", "forceUpdate": false});
        assert!(is_mandatory(&config, "2.0.0", true));
        assert!(!is_mandatory(&config, "2.1.0", true));
        assert!(!is_mandatory(&config, "2.0.0", false));
        let forced = serde_json::json!({"forceUpdate": true});
        assert!(is_mandatory(&forced, "2.0.0", true));
        assert!(!is_mandatory(&forced, "2.0.0", false));
    }

    #[test]
    fn build_version_comes_from_file_names_not_the_tag() {
        let release = serde_json::json!({"tag_name": "v0.0.1-beta", "assets": [
            {"name": "SHA256SUMS-windows.txt"},
            {"name": "Spytify-iOS-2.0.1+4-unsigned.ipa"},
            {"name": "Spytify_universal.app.tar.gz"},
            {"name": "Spytify_2.0.1_x64-setup.exe"},
        ]});
        assert_eq!(build_version(&release).as_deref(), Some("2.0.1"));
        assert_eq!(build_version(&serde_json::json!({"assets": []})), None);
    }

    #[test]
    fn reads_checksum_by_file_name() {
        let hash = "AB".repeat(32);
        let sums = format!("{}  other.zip\n{hash} *Spytify_2.1.0_x64-setup.exe\n", "0".repeat(64));
        assert_eq!(
            checksum_for(&sums, "Spytify_2.1.0_x64-setup.exe"),
            Some("ab".repeat(32))
        );
        assert_eq!(checksum_for(&sums, "missing.exe"), None);
    }

    #[test]
    fn appends_cache_buster_cleanly() {
        assert_eq!(
            append_cache_buster("https://api.github.com/releases/latest", 42),
            "https://api.github.com/releases/latest?cb=42"
        );
        assert_eq!(
            append_cache_buster("https://example.com/a?x=1", 42),
            "https://example.com/a?x=1&cb=42"
        );
    }
}
