use serde_json::Value;
use std::process::Command as SyncCommand;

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

pub async fn check_github_update() -> Result<UpdateCheckOutcome, String> {
    let client = reqwest::Client::builder()
        .user_agent("Spytify-Ferrum")
        .timeout(std::time::Duration::from_secs(8))
        .connect_timeout(std::time::Duration::from_secs(5))
        .build()
        .map_err(|e| e.to_string())?;

    let res = client
        .get("https://api.github.com/repos/anhdangtutien/Spytify/releases/latest")
        .header("Accept", "application/vnd.github.v3+json")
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
    let info = UpdateInfo {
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
    };

    let has_update = compare_semver(&info.version, CURRENT_FERRUM_VERSION) > 0;
    Ok(UpdateCheckOutcome {
        has_update,
        current_version: CURRENT_FERRUM_VERSION.to_string(),
        info: Some(info),
    })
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
}
