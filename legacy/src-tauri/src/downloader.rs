use crate::models::{Track, TrackSource};
use crate::scanner;
use base64::engine::general_purpose::STANDARD as BASE64;
use base64::Engine;
use sha2::{Digest, Sha256};
use std::fs::{self, File};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::Command as SyncCommand;
use tokio::process::Command as AsyncCommand;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DownloadMode {
    AudioOnly,
    VideoMp4,
}

impl DownloadMode {
    pub fn from_opt(raw: Option<&str>) -> Self {
        match raw.map(|s| s.trim().to_ascii_lowercase()).as_deref() {
            Some("video") | Some("video_mp4") | Some("mp4") => Self::VideoMp4,
            _ => Self::AudioOnly,
        }
    }
}

pub struct Downloader;

impl Downloader {
    pub fn get_default_download_dir() -> PathBuf {
        let music_dir = dirs_fallback_music().unwrap_or_else(|| {
            std::env::var("USERPROFILE")
                .map(|p| PathBuf::from(p).join("Music"))
                .unwrap_or_else(|_| std::env::temp_dir())
        });
        let target = music_dir.join("Spytify");
        let _ = fs::create_dir_all(&target);
        target
    }

    pub fn sanitize_filename(name: &str) -> String {
        let forbidden = ['\\', '/', ':', '*', '?', '"', '<', '>', '|', '%'];
        let mut clean = String::new();
        for c in name.chars() {
            if c.is_control() || forbidden.contains(&c) {
                clean.push('_');
            } else {
                clean.push(c);
            }
        }
        let trimmed = clean.trim().trim_start_matches(['.', '-']).trim().to_string();
        if trimmed.is_empty() {
            "track".to_string()
        } else {
            trimmed
        }
    }

    pub fn is_valid_youtube_video_id(id: &str) -> bool {
        (6..=32).contains(&id.len())
            && id
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
    }

    pub fn is_safe_soundcloud_url(raw: &str) -> bool {
        let s = raw.trim();
        if s.is_empty()
            || s.starts_with('-')
            || s.contains("..")
            || s.contains('@')
            || s.chars().any(|c| c.is_whitespace() || c.is_control())
            || !s.starts_with("https://")
        {
            return false;
        }
        let rest = &s["https://".len()..];
        let host_end = rest.find(['/', '?', '#']).unwrap_or(rest.len());
        let host = rest[..host_end].to_ascii_lowercase();
        if host.is_empty() || host.contains(':') {
            return false;
        }
        matches!(
            host.as_str(),
            "soundcloud.com"
                | "www.soundcloud.com"
                | "m.soundcloud.com"
                | "on.soundcloud.com"
                | "api.soundcloud.com"
                | "api-v2.soundcloud.com"
                | "sndcdn.com"
        ) || host.ends_with(".soundcloud.com")
            || host.ends_with(".sndcdn.com")
    }

    pub fn find_node_bin() -> Option<PathBuf> {
        // 1. Common Windows locations
        #[cfg(target_os = "windows")]
        {
            let d_node = PathBuf::from("D:\\NodeJS\\node.exe");
            if d_node.exists() {
                return Some(d_node);
            }
            let pf_node = PathBuf::from("C:\\Program Files\\nodejs\\node.exe");
            if pf_node.exists() {
                return Some(pf_node);
            }
        }

        // 2. Common macOS / Linux locations
        #[cfg(not(target_os = "windows"))]
        {
            for p in &["/usr/local/bin/node", "/opt/homebrew/bin/node", "/usr/bin/node"] {
                let pb = PathBuf::from(p);
                if pb.exists() {
                    return Some(pb);
                }
            }
        }

        // 3. Check system PATH
        #[cfg(target_os = "windows")]
        let cmd = "where";
        #[cfg(not(target_os = "windows"))]
        let cmd = "which";

        if let Ok(output) = SyncCommand::new(cmd).arg("node").output() {
            if output.status.success() {
                let s = String::from_utf8_lossy(&output.stdout);
                if let Some(line) = s.lines().next() {
                    let p = PathBuf::from(line.trim());
                    if p.exists() {
                        return Some(p);
                    }
                }
            }
        }
        None
    }

    pub fn find_ffmpeg_bin() -> Option<PathBuf> {
        #[cfg(target_os = "windows")]
        if let Ok(appdata) = std::env::var("APPDATA") {
            let p = PathBuf::from(appdata).join("snutify").join("bin").join("ffmpeg.exe");
            if p.exists() {
                return Some(p);
            }
        }
        #[cfg(not(target_os = "windows"))]
        if let Ok(home) = std::env::var("HOME") {
            let home_path = PathBuf::from(&home);
            let p = home_path.join(".local").join("bin").join("ffmpeg");
            if p.exists() {
                return Some(p);
            }
            let p2 = home_path.join(".spytify").join("bin").join("ffmpeg");
            if p2.exists() {
                return Some(p2);
            }
        }

        #[cfg(not(target_os = "windows"))]
        for p in &["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/usr/bin/ffmpeg"] {
            let pb = PathBuf::from(p);
            if pb.exists() {
                return Some(pb);
            }
        }

        #[cfg(target_os = "windows")]
        let cmd = "where";
        #[cfg(not(target_os = "windows"))]
        let cmd = "which";

        if let Ok(output) = SyncCommand::new(cmd).arg("ffmpeg").output() {
            if output.status.success() {
                let s = String::from_utf8_lossy(&output.stdout);
                if let Some(line) = s.lines().next() {
                    let p = PathBuf::from(line.trim());
                    if p.exists() {
                        return Some(p);
                    }
                }
            }
        }
        None
    }

    pub fn verify_sha256_bytes(bytes: &[u8], expected_hex: &str) -> bool {
        let normalized = expected_hex.trim().to_ascii_lowercase();
        if normalized.len() != 64 || !normalized.chars().all(|c| c.is_ascii_hexdigit()) {
            return false;
        }
        let actual_hex = format!("{:x}", Sha256::digest(bytes));
        actual_hex == normalized
    }

    pub fn parse_sha256_for_asset(sums_text: &str, asset_name: &str) -> Option<String> {
        let target = asset_name.trim().to_ascii_lowercase();
        for line in sums_text.lines() {
            let trimmed = line.trim();
            if trimmed.is_empty() || trimmed.starts_with('#') {
                continue;
            }
            let mut parts = trimmed.split_whitespace();
            let hash = match parts.next() {
                Some(h) if h.len() == 64 && h.chars().all(|c| c.is_ascii_hexdigit()) => h,
                _ => continue,
            };
            let rest = match parts.next() {
                Some(r) => r.trim_start_matches('*').trim_start_matches("./"),
                None => continue,
            };
            let file_only = rest.rsplit(&['/', '\\'][..]).next().unwrap_or(rest);
            if file_only.eq_ignore_ascii_case(&target) {
                return Some(hash.to_ascii_lowercase());
            }
        }
        None
    }

    pub async fn ensure_ffmpeg_available() -> Result<PathBuf, String> {
        if let Some(existing) = Self::find_ffmpeg_bin() {
            return Ok(existing);
        }

        #[cfg(target_os = "windows")]
        let (bin_dir, dest, tmp_dest, download_url, expected_sha256) = {
            let appdata = std::env::var("APPDATA")
                .map(PathBuf::from)
                .unwrap_or_else(|_| std::env::temp_dir());
            let dir = appdata.join("snutify").join("bin");
            (
                dir.clone(),
                dir.join("ffmpeg.exe"),
                dir.join("ffmpeg.exe.tmp"),
                "https://github.com/eugeneware/ffmpeg-static/releases/download/b6.1.1/ffmpeg-win32-x64",
                "04e1307997530f9cf2fe35cba2ca7e8875ca91da02f89d6c7243df819c94ad00",
            )
        };

        #[cfg(all(target_os = "macos", target_arch = "aarch64"))]
        let (bin_dir, dest, tmp_dest, download_url, expected_sha256) = {
            let home = std::env::var("HOME")
                .map(PathBuf::from)
                .unwrap_or_else(|_| std::env::temp_dir());
            let dir = home.join(".spytify").join("bin");
            (
                dir.clone(),
                dir.join("ffmpeg"),
                dir.join("ffmpeg.tmp"),
                "https://github.com/eugeneware/ffmpeg-static/releases/download/b6.1.1/ffmpeg-darwin-arm64",
                "a90e3db6a3fd35f6074b013f948b1aa45b31c6375489d39e572bea3f18336584",
            )
        };

        #[cfg(all(target_os = "macos", not(target_arch = "aarch64")))]
        let (bin_dir, dest, tmp_dest, download_url, expected_sha256) = {
            let home = std::env::var("HOME")
                .map(PathBuf::from)
                .unwrap_or_else(|_| std::env::temp_dir());
            let dir = home.join(".spytify").join("bin");
            (
                dir.clone(),
                dir.join("ffmpeg"),
                dir.join("ffmpeg.tmp"),
                "https://github.com/eugeneware/ffmpeg-static/releases/download/b6.1.1/ffmpeg-darwin-x64",
                "ebdddc936f61e14049a2d4b549a412b8a40deeff6540e58a9f2a2da9e6b18894",
            )
        };

        #[cfg(all(not(target_os = "windows"), not(target_os = "macos")))]
        let (bin_dir, dest, tmp_dest, download_url, expected_sha256) = {
            let home = std::env::var("HOME")
                .map(PathBuf::from)
                .unwrap_or_else(|_| std::env::temp_dir());
            let dir = home.join(".spytify").join("bin");
            (
                dir.clone(),
                dir.join("ffmpeg"),
                dir.join("ffmpeg.tmp"),
                "https://github.com/eugeneware/ffmpeg-static/releases/download/b6.1.1/ffmpeg-linux-x64",
                "e7e7fb30477f717e6f55f9180a70386c62677ef8a4d4d1a5d948f4098aa3eb99",
            )
        };

        let _ = fs::create_dir_all(&bin_dir);

        let client = reqwest::Client::builder()
            .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36")
            .timeout(std::time::Duration::from_secs(180))
            .connect_timeout(std::time::Duration::from_secs(15))
            .build()
            .map_err(|e| e.to_string())?;

        let res = client
            .get(download_url)
            .send()
            .await
            .map_err(|e| format!("Không thể kết nối tải công cụ ghép MP4 (ffmpeg): {}", e))?;
        if !res.status().is_success() {
            return Err(format!("Lỗi tải ffmpeg: HTTP {}", res.status()));
        }

        let bytes = res
            .bytes()
            .await
            .map_err(|e| format!("Lỗi tải dữ liệu ffmpeg: {}", e))?;
        if bytes.len() <= 1_000_000 {
            return Err("Dữ liệu ffmpeg tải về không hợp lệ.".to_string());
        }
        if !Self::verify_sha256_bytes(&bytes, expected_sha256) {
            return Err("Mã kiểm tra SHA-256 của ffmpeg không khớp — đã hủy cài đặt để đảm bảo an toàn.".to_string());
        }

        {
            let mut file = File::create(&tmp_dest)
                .map_err(|e| format!("Không tạo được file tạm ffmpeg: {}", e))?;
            if let Err(e) = file.write_all(&bytes) {
                let _ = fs::remove_file(&tmp_dest);
                return Err(format!("Lỗi lưu ffmpeg: {}", e));
            }
            if let Err(e) = file.flush() {
                let _ = fs::remove_file(&tmp_dest);
                return Err(format!("Lỗi hoàn tất ffmpeg: {}", e));
            }
        }

        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            if let Ok(meta) = fs::metadata(&tmp_dest) {
                let mut perms = meta.permissions();
                perms.set_mode(0o755);
                let _ = fs::set_permissions(&tmp_dest, perms);
            }
        }

        if let Err(e) = fs::rename(&tmp_dest, &dest) {
            let _ = fs::remove_file(&tmp_dest);
            return Err(format!("Không thể hoàn tất cài đặt ffmpeg: {}", e));
        }

        Ok(dest)
    }

    pub fn build_youtube_ytdlp_format(
        mode: DownloadMode,
        has_ffmpeg: bool,
        max_height: Option<u32>,
    ) -> (String, bool) {
        match mode {
            DownloadMode::AudioOnly => ("ba[ext=m4a]/ba[ext=mp3]/ba".to_string(), false),
            DownloadMode::VideoMp4 => {
                if has_ffmpeg {
                    let height = max_height.unwrap_or(2160).clamp(144, 4320);
                    (
                        format!(
                            "bv*[vcodec^=avc1][height<={h}]+ba[ext=m4a]/bv*[ext=mp4][height<={h}]+ba[ext=m4a]/bv*[height<={h}]+ba/b[ext=mp4]/b",
                            h = height
                        ),
                        true,
                    )
                } else {
                    ("b[ext=mp4]/b".to_string(), false)
                }
            }
        }
    }

pub fn find_ytdlp_bin() -> Option<PathBuf> {
    // Prefer the Spytify-branded helper so Task Manager shows "Spytify-dl"
    // instead of a third-party "yt-dlp" process.
    #[cfg(target_os = "windows")]
    if let Ok(appdata) = std::env::var("APPDATA") {
        let dir = PathBuf::from(appdata).join("snutify").join("bin");
        let branded = dir.join("Spytify-dl.exe");
        if branded.exists() {
            return Some(branded);
        }
        let legacy = dir.join("yt-dlp.exe");
        if legacy.exists() {
            if fs::copy(&legacy, &branded).is_ok() && branded.exists() {
                return Some(branded);
            }
            return Some(legacy);
        }
    }
    #[cfg(not(target_os = "windows"))]
    if let Ok(home) = std::env::var("HOME") {
        let home_path = PathBuf::from(&home);
        let spytify_dir = home_path.join(".spytify").join("bin");
        let branded = spytify_dir.join("spytify-dl");
        if branded.exists() {
            return Some(branded);
        }
        let legacy_managed = spytify_dir.join("yt-dlp");
        if legacy_managed.exists() {
            if fs::copy(&legacy_managed, &branded).is_ok() && branded.exists() {
                return Some(branded);
            }
            return Some(legacy_managed);
        }
        let p = home_path.join(".local").join("bin").join("yt-dlp");
        if p.exists() {
            return Some(p);
        }
    }

    #[cfg(not(target_os = "windows"))]
    for p in &["/opt/homebrew/bin/yt-dlp", "/usr/local/bin/yt-dlp", "/usr/bin/yt-dlp"] {
        let pb = PathBuf::from(p);
        if pb.exists() {
            return Some(pb);
        }
    }

    #[cfg(target_os = "windows")]
    let cmd = "where";
    #[cfg(not(target_os = "windows"))]
    let cmd = "which";

    if let Ok(output) = SyncCommand::new(cmd).arg("yt-dlp").output() {
        if output.status.success() {
            let s = String::from_utf8_lossy(&output.stdout);
            if let Some(line) = s.lines().next() {
                let p = PathBuf::from(line.trim());
                if p.exists() {
                    return Some(p);
                }
            }
        }
    }
    None
}

    pub async fn ensure_ytdlp_available() -> Result<PathBuf, String> {
        if let Some(existing) = Self::find_ytdlp_bin() {
            return Ok(existing);
        }

        #[cfg(target_os = "windows")]
        let (bin_dir, dest, tmp_dest, download_url, asset_name) = {
            let appdata = std::env::var("APPDATA")
                .map(PathBuf::from)
                .unwrap_or_else(|_| std::env::temp_dir());
            let dir = appdata.join("snutify").join("bin");
            (
                dir.clone(),
dir.join("Spytify-dl.exe"),
dir.join("Spytify-dl.exe.tmp"),
                "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe",
                "yt-dlp.exe",
            )
        };

        #[cfg(target_os = "macos")]
        let (bin_dir, dest, tmp_dest, download_url, asset_name) = {
            let home = std::env::var("HOME")
                .map(PathBuf::from)
                .unwrap_or_else(|_| std::env::temp_dir());
            let dir = home.join(".spytify").join("bin");
            (
                dir.clone(),
                dir.join("spytify-dl"),
                dir.join("spytify-dl.tmp"),
                "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos",
                "yt-dlp_macos",
            )
        };

        #[cfg(all(not(target_os = "windows"), not(target_os = "macos")))]
        let (bin_dir, dest, tmp_dest, download_url, asset_name) = {
            let home = std::env::var("HOME")
                .map(PathBuf::from)
                .unwrap_or_else(|_| std::env::temp_dir());
            let dir = home.join(".spytify").join("bin");
            (
                dir.clone(),
                dir.join("spytify-dl"),
                dir.join("spytify-dl.tmp"),
                "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp",
                "yt-dlp",
            )
        };

        let _ = fs::create_dir_all(&bin_dir);

        let client = reqwest::Client::builder()
            .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36")
            .timeout(std::time::Duration::from_secs(60))
            .connect_timeout(std::time::Duration::from_secs(10))
            .build()
            .map_err(|e| e.to_string())?;

        let sums_res = client
            .get("https://github.com/yt-dlp/yt-dlp/releases/latest/download/SHA2-256SUMS")
            .send()
            .await
            .map_err(|e| format!("Không thể tải mã kiểm tra SHA-256 của yt-dlp: {}", e))?;
        if !sums_res.status().is_success() {
            return Err(format!("Lỗi tải SHA2-256SUMS của yt-dlp: HTTP {}", sums_res.status()));
        }
        let sums_text = sums_res
            .text()
            .await
            .map_err(|e| format!("Lỗi đọc SHA2-256SUMS của yt-dlp: {}", e))?;
        let expected_sha256 = Self::parse_sha256_for_asset(&sums_text, asset_name)
            .ok_or_else(|| "Không tìm thấy mã kiểm tra SHA-256 cho yt-dlp.".to_string())?;

        let res = client
            .get(download_url)
            .send()
            .await
            .map_err(|e| format!("Không thể kết nối tải bộ giải mã YouTube: {}", e))?;
        if !res.status().is_success() {
            return Err(format!("Lỗi tải công cụ YouTube: HTTP {}", res.status()));
        }

        let bytes = res.bytes().await.map_err(|e| format!("Lỗi tải dữ liệu: {}", e))?;
        if !Self::verify_sha256_bytes(&bytes, &expected_sha256) {
            return Err("Mã kiểm tra SHA-256 của yt-dlp không khớp — đã hủy cài đặt để đảm bảo an toàn.".to_string());
        }

        {
            let mut file = File::create(&tmp_dest).map_err(|e| format!("Không tạo được file tạm yt-dlp: {}", e))?;
            if let Err(e) = file.write_all(&bytes) {
                let _ = fs::remove_file(&tmp_dest);
                return Err(format!("Lỗi lưu file: {}", e));
            }
            if let Err(e) = file.flush() {
                let _ = fs::remove_file(&tmp_dest);
                return Err(format!("Lỗi hoàn tất: {}", e));
            }
        }

        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            if let Ok(meta) = fs::metadata(&tmp_dest) {
                let mut perms = meta.permissions();
                perms.set_mode(0o755);
                let _ = fs::set_permissions(&tmp_dest, perms);
            }
        }

        if let Err(e) = fs::rename(&tmp_dest, &dest) {
            let _ = fs::remove_file(&tmp_dest);
            return Err(format!("Không thể hoàn tất cài đặt yt-dlp: {}", e));
        }

        Ok(dest)
    }

    fn find_downloaded_file(
        target_dir: &Path,
        base_filename: &str,
        prefer_video: bool,
        since: Option<std::time::SystemTime>,
    ) -> Option<PathBuf> {
        let candidates = if prefer_video {
            vec![
                target_dir.join(format!("{}.mp4", base_filename)),
                target_dir.join(format!("{}.mkv", base_filename)),
                target_dir.join(format!("{}.webm", base_filename)),
            ]
        } else {
            vec![
                target_dir.join(format!("{}.m4a", base_filename)),
                target_dir.join(format!("{}.mp3", base_filename)),
                target_dir.join(format!("{}.webm", base_filename)),
                target_dir.join(format!("{}.opus", base_filename)),
                target_dir.join(format!("{}.aac", base_filename)),
                target_dir.join(format!("{}.flac", base_filename)),
            ]
        };

        if let Some(dest) = candidates.into_iter().find(|p| p.exists()) {
            return Some(dest);
        }

        let allowed_exts: &[&str] = if prefer_video {
            &["mp4", "mkv", "webm"]
        } else {
            &["m4a", "mp3", "webm", "opus", "aac", "flac"]
        };

        // Fallback: only accept a media file written for THIS download. Without
        // the `since` guard a failed batch item could silently reuse the
        // previous item's freshly downloaded file.
        if let Ok(entries) = fs::read_dir(target_dir) {
            let now = std::time::SystemTime::now();
            let mut recent_files: Vec<(PathBuf, std::time::Duration)> = Vec::new();
            for entry in entries.flatten() {
                let path = entry.path();
                let ext = path.extension().and_then(|e| e.to_str()).unwrap_or("").to_lowercase();
                if allowed_exts.contains(&ext.as_str()) {
                    if let Ok(meta) = entry.metadata() {
                        if let Ok(modified) = meta.modified() {
                            let recent_enough = match since {
                                Some(started) => modified >= started,
                                None => now.duration_since(modified).map(|e| e.as_secs() < 60).unwrap_or(false),
                            };
                            if recent_enough {
                                let elapsed = now.duration_since(modified).unwrap_or_default();
                                recent_files.push((path, elapsed));
                            }
                        }
                    }
                }
            }
            recent_files.sort_by_key(|(_, elapsed)| *elapsed);
            if let Some((most_recent, _)) = recent_files.first() {
                return Some(most_recent.clone());
            }
        }
        None
    }

    pub async fn download(
        track: &Track,
        custom_target_dir: Option<String>,
        mode: DownloadMode,
        max_height: Option<u32>,
    ) -> Result<Track, String> {
        let target_dir = match custom_target_dir {
            Some(dir) if !dir.trim().is_empty() => {
                let p = PathBuf::from(dir);
                let _ = fs::create_dir_all(&p);
                p
            }
            _ => Self::get_default_download_dir(),
        };

        let safe_title = Self::sanitize_filename(&track.title);
        let safe_artist = Self::sanitize_filename(&track.artist);
        let lower_title = safe_title.to_lowercase();
        let lower_artist = safe_artist.to_lowercase();

        let base_filename = if lower_title.starts_with(&format!("{} - ", lower_artist)) {
            safe_title.clone()
        } else if safe_artist.is_empty() || lower_artist == "unknown artist" || lower_artist == "youtube artist" || lower_artist == "local file" {
            safe_title.clone()
        } else {
            format!("{} - {}", safe_artist, safe_title)
        };

        let cover_data = Self::fetch_cover_art_bytes(track.cover_art.as_deref()).await;
        let cover_ref = cover_data.as_ref().map(|(b, m)| (b.as_slice(), m.as_str()));

        let result = match track.source {
            TrackSource::Audius => {
                if !crate::proxy::is_allowed_upstream_stream_url(&track.path_or_url) {
                    return Err("URL Audius không hợp lệ.".to_string());
                }
                // Audius provides direct 320kbps MP3 stream URL
                let dest_file = target_dir.join(format!("{}.mp3", base_filename));
                Self::download_http_stream(&track.path_or_url, &dest_file).await?;
                Self::make_local_track(&dest_file, track, cover_ref)
            }
            TrackSource::YouTube => {
                let video_id = if track.path_or_url.contains("v=") {
                    track.path_or_url.split("v=").nth(1).unwrap_or(&track.path_or_url).split('&').next().unwrap_or(&track.path_or_url)
                } else if track.path_or_url.starts_with("yt_") {
                    &track.path_or_url[3..]
                } else {
                    &track.path_or_url
                };
                if !Self::is_valid_youtube_video_id(video_id) {
                    return Err("ID YouTube không hợp lệ.".to_string());
                }

                // Fast Path 1: Resolve direct audio/mp4 stream via YouTube Music + VISIONOS API (no yt-dlp needed for audio-only!)
                if mode == DownloadMode::AudioOnly {
                    if let Ok(resolved) = crate::sources::youtube::resolve_youtube_music_stream(
                        video_id,
                        &track.title,
                        &track.artist,
                    )
                    .await
                    {
                        if let Some(stream_url) = resolved.stream_url {
                            let dest_m4a = target_dir.join(format!("{}.m4a", base_filename));
                            if Self::download_http_stream(&stream_url, &dest_m4a).await.is_ok()
                                && dest_m4a.exists()
                            {
                                return Self::make_local_track(&dest_m4a, track, cover_ref);
                            }
                        }
                    }
                }

                // Fallback Path 2 (and primary Video MP4 path): yt-dlp binary with strict non-blocking async execution & timeout
                let ytdlp = Self::ensure_ytdlp_available().await?;
                let ffmpeg_bin = if mode == DownloadMode::VideoMp4 {
                    Self::ensure_ffmpeg_available().await.ok()
                } else {
                    None
                };
                let (format_spec, merge_mp4) =
                    Self::build_youtube_ytdlp_format(mode, ffmpeg_bin.is_some(), max_height);
                let (max_filesize, timeout_secs) = if mode == DownloadMode::VideoMp4 {
                    match max_height.unwrap_or(2160) {
                        h if h >= 2160 => ("3000M", 900u64),
                        h if h >= 1440 => ("1200M", 600),
                        h if h >= 1080 => ("600M", 300),
                        _ => ("250M", 180),
                    }
                } else {
                    ("60M", 45)
                };

                let yt_url = format!("https://www.youtube.com/watch?v={}", video_id);
                let out_template = target_dir.join(format!("{}.%(ext)s", base_filename));
                let out_template_str = out_template.to_string_lossy().to_string();

                let mut args = vec![
                    "-f".to_string(), format_spec.to_string(),
                    "--no-playlist".to_string(),
                    "--max-filesize".to_string(), max_filesize.to_string(),
                    "--socket-timeout".to_string(), "10".to_string(),
                    "--retries".to_string(), "3".to_string(),
                    "--no-warnings".to_string(),
                    "--no-cache-dir".to_string(),
                    "-o".to_string(), out_template_str.clone(),
                ];
                if mode == DownloadMode::VideoMp4 {
                    // Explicit re-download: let yt-dlp replace an existing MP4
                    // so the user can pick another resolution for the same URL.
                    args.push("--force-overwrites".to_string());
                }

                if merge_mp4 {
                    args.push("--merge-output-format".to_string());
                    args.push("mp4".to_string());
                    if let Some(ref ff_path) = ffmpeg_bin {
                        if let Some(ff_dir) = ff_path.parent() {
                            args.push("--ffmpeg-location".to_string());
                            args.push(ff_dir.to_string_lossy().to_string());
                        }
                    }
                }

                if let Some(node_path) = Self::find_node_bin() {
                    args.push("--js-runtimes".to_string());
                    args.push(format!("node:{}", node_path.to_string_lossy()));
                }

                args.push("--".to_string());
                args.push(yt_url);

                let download_started_at = std::time::SystemTime::now();
                let mut cmd = AsyncCommand::new(&ytdlp);
                cmd.args(&args);
                cmd.stdin(std::process::Stdio::null());

                #[cfg(target_os = "windows")]
                {
                    cmd.creation_flags(0x08000000); // CREATE_NO_WINDOW
                }

                let output_res = tokio::time::timeout(std::time::Duration::from_secs(timeout_secs), cmd.output()).await;
                let output = match output_res {
                    Ok(Ok(out)) => out,
                    Ok(Err(e)) => return Err(format!("Lỗi chạy tiến trình tải: {}", e)),
                    Err(_) => {
                        return Err(if mode == DownloadMode::VideoMp4 {
                            "Quá thời gian tải video (Timeout 180s). Vui lòng thử lại.".to_string()
                        } else {
                            "Quá thời gian tải nhạc (Timeout 45s). Vui lòng thử lại.".to_string()
                        })
                    }
                };

                if !output.status.success() {
                    let stderr = String::from_utf8_lossy(&output.stderr);
                    if mode == DownloadMode::VideoMp4
                        && ffmpeg_bin.is_none()
                        && stderr.contains("Requested format is not available")
                    {
                        return Err("YouTube hiện chỉ cung cấp luồng hình và tiếng tách rời (DASH) nên cần công cụ ffmpeg để ghép MP4, nhưng không thể tự tải ffmpeg. Vui lòng kiểm tra kết nối mạng rồi thử lại.".to_string());
                    }
                    let error_line = stderr
                        .lines()
                        .find(|l| l.contains("ERROR:"))
                        .unwrap_or_else(|| stderr.lines().find(|l| !l.trim().is_empty()).unwrap_or("Lỗi tải không xác định"));
                    return Err(format!("Lỗi tải YouTube: {}", error_line));
                }

                // Locate the downloaded file (only after yt-dlp reported success).
                let prefer_video = mode == DownloadMode::VideoMp4;
                if let Some(dest_file) = Self::find_downloaded_file(
                    &target_dir,
                    &base_filename,
                    prefer_video,
                    Some(download_started_at),
                ) {
                    return Self::make_local_track(&dest_file, track, cover_ref);
                }

                Err("Không tìm thấy file sau khi tải về hoàn tất.".to_string())
            }
            TrackSource::SoundCloud => {
                if !Self::is_safe_soundcloud_url(&track.path_or_url) {
                    return Err("URL SoundCloud không hợp lệ.".to_string());
                }
                if let Some(ytdlp) = Self::find_ytdlp_bin() {
                    let out_template = target_dir.join(format!("{}.%(ext)s", base_filename));
                    let out_template_str = out_template.to_string_lossy().to_string();

                    let download_started_at = std::time::SystemTime::now();
                    let mut cmd = AsyncCommand::new(&ytdlp);
                    cmd.args(&[
                        "-f", "ba[ext=m4a]/ba[ext=mp3]/ba",
                        "--no-playlist",
                        "--socket-timeout", "10",
                        "--retries", "3",
                        "--no-warnings",
                        "--no-cache-dir",
                        "-o", &out_template_str,
                        "--",
                        &track.path_or_url,
                    ]);
                    cmd.stdin(std::process::Stdio::null());

                    #[cfg(target_os = "windows")]
                    {
                        cmd.creation_flags(0x08000000); // CREATE_NO_WINDOW
                    }

                    let output_res = tokio::time::timeout(std::time::Duration::from_secs(45), cmd.output()).await;
                    if let Ok(Ok(out)) = output_res {
                        if !out.status.success() {
                            let stderr = String::from_utf8_lossy(&out.stderr);
                            let err_line = stderr.lines().find(|l| l.contains("ERROR:")).unwrap_or("Lỗi tải SoundCloud");
                            return Err(err_line.to_string());
                        }
                        if let Some(dest_file) = Self::find_downloaded_file(
                            &target_dir,
                            &base_filename,
                            false,
                            Some(download_started_at),
                        ) {
                            return Self::make_local_track(&dest_file, track, cover_ref);
                        }
                    }
                }

                // If direct http stream fallback
                if track.path_or_url.starts_with("http") {
                    let dest_file = target_dir.join(format!("{}.mp3", base_filename));
                    Self::download_http_stream(&track.path_or_url, &dest_file).await?;
                    Self::make_local_track(&dest_file, track, cover_ref)
                } else {
                    Err("Không thể xác định luồng âm thanh SoundCloud để tải.".to_string())
                }
            }
            TrackSource::Catalog => {
                // Spytify Catalog audio lives on Cloudflare R2 and is served
                // through a signed stream URL: save it directly like Audius.
                let dest_file = target_dir.join(format!("{}.m4a", base_filename));
                Self::download_http_stream(&track.path_or_url, &dest_file).await?;
                Self::make_local_track(&dest_file, track, cover_ref)
            }
            TrackSource::Local => {
                // Already a local track on disk
                Ok(track.clone())
            }
        };
        if let Ok(downloaded) = &result {
            if let Some((bytes, _mime)) = cover_data.as_ref() {
                let audio_path = PathBuf::from(&downloaded.path_or_url);
                let cover_path = audio_path.with_extension("jpg");
                let _ = fs::write(&cover_path, bytes);
            }
        }
        result
    }

    async fn download_http_stream(url: &str, dest_path: &Path) -> Result<(), String> {
        let client = reqwest::Client::builder()
            .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36")
            .timeout(std::time::Duration::from_secs(35))
            .connect_timeout(std::time::Duration::from_secs(10))
            .build()
            .map_err(|e| e.to_string())?;

        let res = client
            .get(url)
            .header("Origin", "https://www.youtube.com")
            .header("Referer", "https://www.youtube.com/")
            .send()
            .await
            .map_err(|e| format!("Lỗi kết nối tải: {}", e))?;

        if !res.status().is_success() {
            return Err(format!("Lỗi server HTTP: {}", res.status()));
        }

        let bytes = res.bytes().await.map_err(|e| format!("Lỗi tải dữ liệu: {}", e))?;
        let mut file = File::create(dest_path).map_err(|e| format!("Không tạo được file: {}", e))?;
        file.write_all(&bytes).map_err(|e| format!("Lỗi ghi đĩa: {}", e))?;
        file.flush().map_err(|e| format!("Lỗi hoàn tất ghi file: {}", e))?;
        Ok(())
    }

    async fn fetch_cover_art_bytes(cover_art_opt: Option<&str>) -> Option<(Vec<u8>, String)> {
        let cover_str = cover_art_opt?.trim();
        if cover_str.is_empty() {
            return None;
        }

        // 1. Data URL (data:image/jpeg;base64,...)
        if cover_str.starts_with("data:") {
            if let Some(comma_pos) = cover_str.find(',') {
                let header = &cover_str[..comma_pos];
                let data = &cover_str[comma_pos + 1..];
                let mime = if header.contains("png") {
                    "image/png"
                } else {
                    "image/jpeg"
                };
                if let Ok(bytes) = BASE64.decode(data) {
                    if !bytes.is_empty() {
                        return Some((bytes, mime.to_string()));
                    }
                }
            }
            return None;
        }

        // 2. HTTP/HTTPS URL (with 8s timeout and 5MB limit)
        if cover_str.starts_with("http://") || cover_str.starts_with("https://") {
            let client = reqwest::Client::builder()
                .timeout(std::time::Duration::from_secs(8))
                .build()
                .ok()?;
            if let Ok(res) = client.get(cover_str).send().await {
                if res.status().is_success() {
                    let content_type = res
                        .headers()
                        .get("content-type")
                        .and_then(|v| v.to_str().ok())
                        .unwrap_or("image/jpeg")
                        .to_string();
                    if let Ok(bytes) = res.bytes().await {
                        if !bytes.is_empty() && bytes.len() <= 5 * 1024 * 1024 {
                            return Some((bytes.to_vec(), content_type));
                        }
                    }
                }
            }
        }

        None
    }

    fn make_local_track(
        file_path: &Path,
        original_track: &Track,
        cover_art: Option<(&[u8], &str)>,
    ) -> Result<Track, String> {
        let artist = if original_track.artist.is_empty() || original_track.artist == "Unknown Artist" {
            "Local Artist"
        } else {
            &original_track.artist
        };
        let title = if original_track.title.is_empty() || original_track.title == "Unknown Track" {
            "Audio Track"
        } else {
            &original_track.title
        };
        let album = if original_track.album.is_empty() || original_track.album == "Unknown Album" {
            "Spytify Downloads"
        } else {
            &original_track.album
        };

        // Write tags into audio files on disk; for .mp4 containers, persist per-track cover cache
        // (inheriting from sibling .mp3/.m4a if needed) instead of rewriting video atoms.
        let is_mp4_container = file_path
            .extension()
            .and_then(|e| e.to_str())
            .map(|e| e.eq_ignore_ascii_case("mp4"))
            .unwrap_or(false);
        let mut cached_mp4_cover_url: Option<String> = None;
        if is_mp4_container {
            if let Some((bytes, mime)) = cover_art {
                cached_mp4_cover_url = scanner::save_track_cover_cache(file_path, bytes, mime);
            } else if let Some((sibling_bytes, sibling_mime)) = scanner::extract_sibling_audio_cover_bytes(file_path) {
                cached_mp4_cover_url = scanner::save_track_cover_cache(file_path, &sibling_bytes, &sibling_mime);
            }
        } else {
            let _ = scanner::write_metadata(file_path, title, artist, album, cover_art);
        }

        if let Some(mut local_track) = scanner::extract_track_info(file_path) {
            if local_track.artist == "Unknown Artist" || local_track.artist == "Local File" {
                local_track.artist = original_track.artist.clone();
            }
            if local_track.title == "Unknown Track" || local_track.title.is_empty() {
                local_track.title = original_track.title.clone();
            }
            if local_track.album == "Unknown Album" || local_track.album.is_empty() {
                local_track.album = album.to_string();
            }
            if local_track.cover_art.is_none() {
                local_track.cover_art = cached_mp4_cover_url.or_else(|| original_track.cover_art.clone());
            }
            Ok(local_track)
        } else {
            let path_str = file_path.to_string_lossy().to_string();
            Ok(Track {
                id: format!("local_{}", uuid::Uuid::new_v4().simple()),
                title: original_track.title.clone(),
                artist: original_track.artist.clone(),
                album: album.to_string(),
                duration_secs: original_track.duration_secs,
                path_or_url: path_str,
                cover_art: cached_mp4_cover_url.or_else(|| original_track.cover_art.clone()),
                source: TrackSource::Local,
                file_size_bytes: fs::metadata(file_path).map(|m| m.len()).ok(),
            })
        }
    }
}

fn dirs_fallback_music() -> Option<PathBuf> {
    std::env::var("USERPROFILE")
        .ok()
        .map(|p| PathBuf::from(p).join("Music"))
}

#[cfg(test)]
mod tests {
    use super::Downloader;

    #[test]
    fn soundcloud_url_validator_blocks_argument_injection_and_untrusted_hosts() {
        assert!(!Downloader::is_safe_soundcloud_url("--config-locations=\\\\attacker\\share\\evil.conf"));
        assert!(!Downloader::is_safe_soundcloud_url("--exec=calc.exe"));
        assert!(!Downloader::is_safe_soundcloud_url("http://soundcloud.com/a/b"));
        assert!(!Downloader::is_safe_soundcloud_url("https://evil.com/soundcloud.com/a"));
        assert!(Downloader::is_safe_soundcloud_url("https://soundcloud.com/artist/track"));
        assert!(Downloader::is_safe_soundcloud_url("https://on.soundcloud.com/xyz123"));
    }

    #[test]
    fn youtube_id_validator_blocks_flags_and_shell_metacharacters() {
        assert!(Downloader::is_valid_youtube_video_id("dQw4w9WgXcQ"));
        assert!(Downloader::is_valid_youtube_video_id("-tKVN2mAKRI"));
        assert!(!Downloader::is_valid_youtube_video_id("--exec calc"));
        assert!(!Downloader::is_valid_youtube_video_id("abc;whoami"));
        assert!(!Downloader::is_valid_youtube_video_id("short"));
    }

    #[test]
    fn sanitize_filename_strips_ytdlp_template_and_leading_dot_dash() {
        let cleaned = Downloader::sanitize_filename("..--%(title)s/evil\\track");
        assert!(!cleaned.contains('%'));
        assert!(!cleaned.contains('/'));
        assert!(!cleaned.contains('\\'));
        assert!(!cleaned.starts_with('.'));
        assert!(!cleaned.starts_with('-'));
    }

    #[test]
    fn download_mode_parsing_and_ytdlp_format_selection() {
        use super::DownloadMode;

        assert_eq!(DownloadMode::from_opt(None), DownloadMode::AudioOnly);
        assert_eq!(DownloadMode::from_opt(Some("audio")), DownloadMode::AudioOnly);
        assert_eq!(DownloadMode::from_opt(Some("video")), DownloadMode::VideoMp4);
        assert_eq!(DownloadMode::from_opt(Some(" VIDEO_MP4 ")), DownloadMode::VideoMp4);
        assert_eq!(DownloadMode::from_opt(Some("mp4")), DownloadMode::VideoMp4);

        let (audio_fmt, audio_merge) = Downloader::build_youtube_ytdlp_format(DownloadMode::AudioOnly, true, None);
        assert_eq!(audio_fmt, "ba[ext=m4a]/ba[ext=mp3]/ba");
        assert!(!audio_merge);

        let (vid_ff_fmt, vid_ff_merge) = Downloader::build_youtube_ytdlp_format(DownloadMode::VideoMp4, true, None);
        assert!(vid_ff_fmt.contains("vcodec^=avc1"));
        assert!(vid_ff_merge);
        // "auto" keeps the best stream up to 4K.
        assert!(vid_ff_fmt.contains("height<=2160"));

        // Explicit resolutions are threaded into the yt-dlp format selector.
        let (vid_720_fmt, _) = Downloader::build_youtube_ytdlp_format(DownloadMode::VideoMp4, true, Some(720));
        assert!(vid_720_fmt.contains("height<=720"));
        let (vid_1440_fmt, _) = Downloader::build_youtube_ytdlp_format(DownloadMode::VideoMp4, true, Some(1440));
        assert!(vid_1440_fmt.contains("height<=1440"));

        let (vid_noff_fmt, vid_noff_merge) = Downloader::build_youtube_ytdlp_format(DownloadMode::VideoMp4, false, None);
        assert!(vid_noff_fmt.contains("b[ext=mp4]"));
        assert!(!vid_noff_merge);
    }

    #[test]
    fn find_downloaded_file_respects_prefer_video_flag() {
        use std::fs;
        use std::time::{SystemTime, UNIX_EPOCH};

        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(1);
        let dir = std::env::temp_dir().join(format!("spytify_dl_mode_test_{}", nonce));
        fs::create_dir_all(&dir).expect("create temp test dir");

        let base = "Daft Punk - One More Time";
        let m4a_path = dir.join(format!("{}.m4a", base));
        let mp4_path = dir.join(format!("{}.mp4", base));
        fs::write(&m4a_path, b"audio-stub").expect("write m4a");
        fs::write(&mp4_path, b"video-stub").expect("write mp4");

        let picked_video = Downloader::find_downloaded_file(&dir, base, true, None).expect("video file");
        assert_eq!(picked_video, mp4_path);

        let picked_audio = Downloader::find_downloaded_file(&dir, base, false, None).expect("audio file");
        assert_eq!(picked_audio, m4a_path);

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn find_downloaded_file_does_not_reuse_previous_batch_file() {
        use std::fs;
        use std::time::{Duration, SystemTime, UNIX_EPOCH};

        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(1);
        let dir = std::env::temp_dir().join(format!("spytify_dl_batch_test_{}", nonce));
        fs::create_dir_all(&dir).expect("create temp test dir");

        // A previous batch item already wrote a recent MP4 into the folder.
        let previous = dir.join("Artist A - Song A.mp4");
        fs::write(&previous, b"previous-video").expect("write previous mp4");

        // The next item starts later and its own file is missing: the fallback
        // must NOT hand back the previous item's file.
        let batch_started = SystemTime::now() + Duration::from_secs(2);
        let reused = Downloader::find_downloaded_file(
            &dir,
            "Artist B - Song B",
            true,
            Some(batch_started),
        );
        assert!(reused.is_none());

        // The explicit legacy fallback (no lower bound) still finds recent files.
        let legacy = Downloader::find_downloaded_file(&dir, "Artist B - Song B", true, None);
        assert_eq!(legacy, Some(previous));

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn sha256_verification_and_manifest_parsing() {
        use sha2::{Digest, Sha256};
        let sample = b"spytify-binary-check";
        let digest = Sha256::digest(sample);
        let hex = format!("{:x}", digest);
        assert!(Downloader::verify_sha256_bytes(sample, &hex));
        assert!(!Downloader::verify_sha256_bytes(sample, "0000000000000000000000000000000000000000000000000000000000000000"));
        assert!(!Downloader::verify_sha256_bytes(sample, "invalid-hex"));

        let manifest = format!(
            "# comment\n{0}  ./yt-dlp.exe\n1111111111111111111111111111111111111111111111111111111111111111  yt-dlp_macos\n",
            hex
        );
        assert_eq!(
            Downloader::parse_sha256_for_asset(&manifest, "yt-dlp.exe"),
            Some(hex.clone())
        );
        assert_eq!(
            Downloader::parse_sha256_for_asset(&manifest, "yt-dlp_macos"),
            Some("1111111111111111111111111111111111111111111111111111111111111111".to_string())
        );
        assert_eq!(Downloader::parse_sha256_for_asset(&manifest, "missing.bin"), None);
    }
}
