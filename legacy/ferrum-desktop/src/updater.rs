use futures_util::StreamExt;
use serde_json::Value;
use std::path::{Path, PathBuf};
use std::process::Command as SyncCommand;
use tokio::io::AsyncWriteExt;

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

pub const CURRENT_FERRUM_VERSION: &str = env!("CARGO_PKG_VERSION");

#[derive(Debug, Clone, PartialEq)]
pub struct UpdateInfo {
    pub version: String,
    pub name: String,
    pub published_at: String,
    pub notes: String,
    pub download_url: String,
    pub release_url: String,
}

#[derive(Debug, Clone)]
pub struct UpdateCheckOutcome {
    pub has_update: bool,
    pub current_version: String,
    pub info: Option<UpdateInfo>,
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

pub fn compare_semver(v1: &str, v2: &str) -> i32 {
    let (c1, p1) = split_semver(v1);
    let (c2, p2) = split_semver(v2);
    for i in 0..3 {
        if c1[i] > c2[i] {
            return 1;
        }
        if c1[i] < c2[i] {
            return -1;
        }
    }
    match (p1, p2) {
        (None, None) => 0,
        (None, Some(_)) => 1,
        (Some(_), None) => -1,
        (Some(a), Some(b)) => match a.cmp(&b) {
            std::cmp::Ordering::Greater => 1,
            std::cmp::Ordering::Less => -1,
            std::cmp::Ordering::Equal => 0,
        },
    }
}

pub fn append_cache_buster(url: &str, nonce: u64) -> String {
    let trimmed = url.trim();
    if trimmed.contains('?') {
        format!("{trimmed}&cb={nonce}")
    } else {
        format!("{trimmed}?cb={nonce}")
    }
}

async fn fetch_latest_github_release(force_nocache: bool) -> Result<UpdateInfo, String> {
    let client = reqwest::Client::builder()
        .user_agent("Spytify-Ferrum")
        .timeout(std::time::Duration::from_secs(8))
        .connect_timeout(std::time::Duration::from_secs(5))
        .build()
        .map_err(|e| e.to_string())?;

    let api_url = if force_nocache {
        let ts = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0);
        append_cache_buster(
            "https://api.github.com/repos/anhdangtutien/Spytify/releases/latest",
            ts,
        )
    } else {
        "https://api.github.com/repos/anhdangtutien/Spytify/releases/latest".to_string()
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
        .map_err(|e| format!("Không thể kết nối GitHub Releases: {e}"))?;

    if !res.status().is_success() {
        return Err(format!("GitHub API trả về HTTP {}", res.status()));
    }

    let data: Value = res
        .json()
        .await
        .map_err(|e| format!("Lỗi đọc thông tin phát hành: {e}"))?;

    let raw_tag = data
        .get("tag_name")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .trim();
    let version = if raw_tag.is_empty() {
        format!("v{CURRENT_FERRUM_VERSION}")
    } else {
        raw_tag.to_string()
    };
    let release_url = data
        .get("html_url")
        .and_then(|v| v.as_str())
        .filter(|s| !s.trim().is_empty())
        .unwrap_or("https://github.com/anhdangtutien/Spytify/releases")
        .to_string();

    let assets = data.get("assets").and_then(|v| v.as_array());
    let picked_asset_url = assets.and_then(|arr| {
        #[cfg(target_os = "macos")]
        {
            arr.iter()
                .find(|a| {
                    a.get("name")
                        .and_then(|n| n.as_str())
                        .map(|n| n.to_ascii_lowercase().ends_with(".dmg"))
                        .unwrap_or(false)
                })
                .and_then(|a| a.get("browser_download_url").and_then(|u| u.as_str()))
        }
        #[cfg(not(target_os = "macos"))]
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
        }
    });

    let download_url = picked_asset_url.unwrap_or(&release_url).to_string();
    Ok(UpdateInfo {
        version: version.clone(),
        name: data
            .get("name")
            .and_then(|v| v.as_str())
            .filter(|s| !s.trim().is_empty())
            .unwrap_or(&version)
            .to_string(),
        published_at: data
            .get("published_at")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string(),
        notes: data
            .get("body")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string(),
        download_url,
        release_url,
    })
}

pub async fn check_github_update() -> Result<UpdateCheckOutcome, String> {
    let info = fetch_latest_github_release(false).await?;
    let has_update = compare_semver(&info.version, CURRENT_FERRUM_VERSION) > 0;
    Ok(UpdateCheckOutcome {
        has_update,
        current_version: CURRENT_FERRUM_VERSION.to_string(),
        info: Some(info),
    })
}

pub async fn fetch_latest_release_for_repair() -> Result<UpdateInfo, String> {
    fetch_latest_github_release(true).await
}

pub fn open_external_url(url: &str) -> Result<(), String> {
    let trimmed = url.trim();
    if !(trimmed.starts_with("http://") || trimmed.starts_with("https://")) {
        return Err("Chỉ hỗ trợ mở liên kết HTTP/HTTPS hợp lệ.".to_string());
    }

    #[cfg(target_os = "windows")]
    {
        let mut cmd = SyncCommand::new("cmd");
        cmd.args(["/C", "start", "", trimmed])
            .creation_flags(CREATE_NO_WINDOW);
        cmd.spawn()
            .map_err(|e| format!("Không thể mở trình duyệt: {e}"))?;
        return Ok(());
    }
    #[cfg(target_os = "macos")]
    {
        SyncCommand::new("open")
            .arg(trimmed)
            .spawn()
            .map_err(|e| format!("Không thể mở trình duyệt: {e}"))?;
        return Ok(());
    }
    #[cfg(all(not(target_os = "windows"), not(target_os = "macos")))]
    {
        SyncCommand::new("xdg-open")
            .arg(trimmed)
            .spawn()
            .map_err(|e| format!("Không thể mở trình duyệt: {e}"))?;
        Ok(())
    }
}

pub fn is_direct_installer_url(url: &str) -> bool {
    let trimmed = url.trim();
    if !(trimmed.starts_with("http://") || trimmed.starts_with("https://")) {
        return false;
    }
    let clean = trimmed
        .split('?')
        .next()
        .unwrap_or(trimmed)
        .split('#')
        .next()
        .unwrap_or(trimmed)
        .to_ascii_lowercase();
    clean.ends_with(".exe") || clean.ends_with(".msi") || clean.ends_with(".dmg")
}

pub fn build_installer_temp_path(version: &str, url: &str) -> PathBuf {
    let safe_ver: String = version
        .trim()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '.' || c == '_' || c == '-' {
                c
            } else {
                '_'
            }
        })
        .collect();
    let ver_part = if safe_ver.is_empty() {
        "latest"
    } else {
        safe_ver.as_str()
    };
    let clean = url
        .split('?')
        .next()
        .unwrap_or(url)
        .split('#')
        .next()
        .unwrap_or(url)
        .to_ascii_lowercase();
    let ext = if clean.ends_with(".msi") {
        ".msi"
    } else if clean.ends_with(".dmg") {
        ".dmg"
    } else {
        ".exe"
    };
    std::env::temp_dir().join(format!("Spytify-Update-{ver_part}{ext}"))
}

pub async fn download_update_installer<F>(
    url: &str,
    version: &str,
    mut on_progress: F,
) -> Result<PathBuf, String>
where
    F: FnMut(u64, Option<u64>),
{
    if !is_direct_installer_url(url) {
        return Err("Liên kết không trỏ trực tiếp tới tệp cài đặt.".to_string());
    }

    let client = reqwest::Client::builder()
        .user_agent("Spytify-Ferrum")
        .redirect(reqwest::redirect::Policy::limited(10))
        .connect_timeout(std::time::Duration::from_secs(10))
        .timeout(std::time::Duration::from_secs(300))
        .build()
        .map_err(|e| format!("Không khởi tạo được HTTP client: {e}"))?;

    let resp = client
        .get(url.trim())
        .header("Cache-Control", "no-cache")
        .header("Pragma", "no-cache")
        .send()
        .await
        .map_err(|e| format!("Lỗi tải bộ cài: {e}"))?;

    if !resp.status().is_success() {
        return Err(format!("Máy chủ trả về HTTP {}", resp.status()));
    }

    let total = resp.content_length();
    let target = build_installer_temp_path(version, url);
    let part_path = target.with_extension("part");

    let mut file = tokio::fs::File::create(&part_path)
        .await
        .map_err(|e| format!("Không thể tạo tệp tạm: {e}"))?;

    let mut stream = resp.bytes_stream();
    let mut downloaded: u64 = 0;
    let mut last_report: u64 = 0;
    on_progress(0, total);

    while let Some(chunk_res) = stream.next().await {
        let chunk = chunk_res.map_err(|e| {
            let _ = std::fs::remove_file(&part_path);
            format!("Lỗi truyền tải dữ liệu: {e}")
        })?;
        file.write_all(&chunk).await.map_err(|e| {
            let _ = std::fs::remove_file(&part_path);
            format!("Lỗi ghi đĩa: {e}")
        })?;
        downloaded = downloaded.saturating_add(chunk.len() as u64);
        if downloaded.saturating_sub(last_report) >= 131_072 {
            last_report = downloaded;
            on_progress(downloaded, total);
        }
    }

    file.flush()
        .await
        .map_err(|e| format!("Lỗi hoàn tất tệp tải: {e}"))?;
    drop(file);

    on_progress(downloaded, total);
    let _ = tokio::fs::remove_file(&target).await;
    tokio::fs::rename(&part_path, &target)
        .await
        .map_err(|e| format!("Không thể lưu bộ cài đặt: {e}"))?;

    Ok(target)
}

pub fn launch_installer(path: &Path) -> Result<(), String> {
    if !path.exists() {
        return Err("Không tìm thấy tệp cài đặt đã tải.".to_string());
    }
    let ext_msi = path
        .extension()
        .and_then(|e| e.to_str())
        .map(|e| e.eq_ignore_ascii_case("msi"))
        .unwrap_or(false);

    #[cfg(target_os = "windows")]
    {
        if ext_msi {
            SyncCommand::new("msiexec")
                .args(["/i"])
                .arg(path)
                .spawn()
                .map_err(|e| format!("Không thể khởi chạy trình cài đặt MSI: {e}"))?;
        } else {
            SyncCommand::new(path)
                .spawn()
                .map_err(|e| format!("Không thể khởi chạy bộ cài đặt: {e}"))?;
        }
        return Ok(());
    }
    #[cfg(target_os = "macos")]
    {
        let _ = ext_msi;
        SyncCommand::new("open")
            .arg(path)
            .spawn()
            .map_err(|e| format!("Không thể mở bộ cài đặt: {e}"))?;
        return Ok(());
    }
    #[cfg(all(not(target_os = "windows"), not(target_os = "macos")))]
    {
        let _ = ext_msi;
        SyncCommand::new("xdg-open")
            .arg(path)
            .spawn()
            .map_err(|e| format!("Không thể mở bộ cài đặt: {e}"))?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn compares_semver_with_prefixes_and_prerelease() {
        assert_eq!(compare_semver("v1.2.8", "1.2.7"), 1);
        assert_eq!(compare_semver("V0.2.0", "0.2.0-alpha.1"), 1);
        assert_eq!(compare_semver("0.2.0-alpha.1", "v0.2.0-alpha.1"), 0);
        assert_eq!(compare_semver("0.2.0-alpha.2", "0.2.0-alpha.1"), 1);
        assert_eq!(compare_semver("0.1.9", "0.2.0-alpha.1"), -1);
    }

    #[test]
    fn rejects_non_http_external_urls() {
        assert!(open_external_url("javascript:alert(1)").is_err());
        assert!(open_external_url("file:///C:/Windows/win.ini").is_err());
        assert!(open_external_url("  ").is_err());
    }

    #[test]
    fn detects_direct_installer_urls() {
        assert!(is_direct_installer_url(
            "https://github.com/anhdangtutien/Spytify/releases/download/v1.3.4/Spytify-setup.exe"
        ));
        assert!(is_direct_installer_url(
            "https://example.com/Spytify.msi?download=1"
        ));
        assert!(!is_direct_installer_url(
            "https://github.com/anhdangtutien/Spytify/releases/latest"
        ));
        assert!(!is_direct_installer_url("file:///C:/tmp/Spytify.exe"));
    }

    #[test]
    fn builds_safe_installer_temp_filename() {
        let p = build_installer_temp_path(
            "v1.3.4/beta:1",
            "https://example.com/Spytify-1.3.4-setup.exe?raw=1",
        );
        let name = p.file_name().unwrap().to_string_lossy();
        assert_eq!(name, "Spytify-Update-v1.3.4_beta_1.exe");

        let msi = build_installer_temp_path("1.4.0", "https://example.com/Spytify.msi");
        assert_eq!(
            msi.file_name().unwrap().to_string_lossy(),
            "Spytify-Update-1.4.0.msi"
        );
    }

    #[test]
    fn appends_cache_buster_cleanly() {
        assert_eq!(
            append_cache_buster("https://example.com/Spytify-setup.exe", 99),
            "https://example.com/Spytify-setup.exe?cb=99"
        );
        assert_eq!(
            append_cache_buster("https://example.com/Spytify-setup.exe?raw=1", 42),
            "https://example.com/Spytify-setup.exe?raw=1&cb=42"
        );
    }
}
