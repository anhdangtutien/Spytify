use serde::{Deserialize, Serialize};
use serde_json::Value;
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

pub fn append_cache_buster(url: &str, nonce: u64) -> String {
    let trimmed = url.trim();
    if trimmed.contains('?') {
        format!("{trimmed}&cb={nonce}")
    } else {
        format!("{trimmed}?cb={nonce}")
    }
}

pub async fn check_for_update(
    current_version: &str,
    force_nocache: bool,
) -> Result<ReleaseInfoDto, String> {
    let client = reqwest::Client::builder()
        .user_agent("Spytify-Ferrum")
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
        .map_err(|e| format!("Không thể kết nối GitHub Releases: {e}"))?;

    if !res.status().is_success() {
        return Err(format!("GitHub API trả về HTTP {}", res.status()));
    }

    let data: Value = res
        .json()
        .await
        .map_err(|e| format!("Lỗi đọc thông tin phát hành: {e}"))?;

    let tag_name = data
        .get("tag_name")
        .and_then(|v| v.as_str())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| format!("v{current_version}"));

    let latest_version = tag_name.trim_start_matches(['v', 'V']).to_string();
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
        });

    let notes = data
        .get("body")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();

    Ok(ReleaseInfoDto {
        tag_name,
        has_update: compare_semver(&latest_version, current_version) == Ordering::Greater,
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
