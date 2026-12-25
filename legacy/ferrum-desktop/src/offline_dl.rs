use crate::models::{Track, TrackSource};
use base64::engine::general_purpose::STANDARD as BASE64;
use base64::Engine;
use sha2::{Digest, Sha256};
use std::fs::{self, File};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::Command as SyncCommand;
use tokio::process::Command as AsyncCommand;

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

pub fn get_default_download_dir() -> PathBuf {
    let base = std::env::var("USERPROFILE")
        .or_else(|_| std::env::var("HOME"))
        .map(|p| PathBuf::from(p).join("Music"))
        .unwrap_or_else(|_| std::env::temp_dir());
    let target = base.join("Spytify");
    let _ = fs::create_dir_all(&target);
    target
}

pub fn sanitize_filename(name: &str) -> String {
    let forbidden = ['\\', '/', ':', '*', '?', '"', '<', '>', '|'];
    let mut clean = String::with_capacity(name.len());
    for c in name.chars() {
        if forbidden.contains(&c) || c.is_control() {
            clean.push('_');
        } else {
            clean.push(c);
        }
    }
    let trimmed = clean.trim().trim_matches('.').trim().to_string();
    if trimmed.is_empty() {
        "track".to_string()
    } else {
        trimmed
    }
}

pub fn build_base_filename(track: &Track) -> String {
    let safe_title = sanitize_filename(&track.title);
    let safe_artist = sanitize_filename(&track.artist);
    let lower_title = safe_title.to_lowercase();
    let lower_artist = safe_artist.to_lowercase();

    if safe_artist.is_empty()
        || lower_artist == "unknown artist"
        || lower_artist == "youtube artist"
        || lower_artist == "local file"
        || lower_artist == "local audio"
        || lower_artist == "track"
        || lower_title.starts_with(&format!("{} - ", lower_artist))
    {
        safe_title
    } else {
        format!("{safe_artist} - {safe_title}")
    }
}

pub fn extract_youtube_video_id(raw: &str) -> String {
    let s = raw.trim();
    if let Some(rest) = s.split("v=").nth(1) {
        let id = rest.split(['&', '#', '/']).next().unwrap_or("").trim();
        if !id.is_empty() {
            return id.to_string();
        }
    }
    if let Some(rest) = s.split("youtu.be/").nth(1) {
        let id = rest.split(['?', '&', '#', '/']).next().unwrap_or("").trim();
        if !id.is_empty() {
            return id.to_string();
        }
    }
    if let Some(rest) = s.strip_prefix("yt_") {
        if !rest.is_empty() {
            return rest.to_string();
        }
    }
    s.to_string()
}

pub fn stable_local_track_id(path_str: &str) -> String {
    let mut hasher = Sha256::new();
    hasher.update(path_str.as_bytes());
    let digest = hasher.finalize();
    let mut hex = String::with_capacity(12);
    for b in &digest[..6] {
        hex.push_str(&format!("{b:02x}"));
    }
    format!("loc_{hex}")
}

fn hidden_sync_cmd(program: &str) -> SyncCommand {
    let cmd = SyncCommand::new(program);
    #[cfg(target_os = "windows")]
    let mut cmd = cmd;
    #[cfg(target_os = "windows")]
    cmd.creation_flags(CREATE_NO_WINDOW);
    cmd
}

pub fn find_node_bin() -> Option<PathBuf> {
    #[cfg(target_os = "windows")]
    {
        for p in [
            "D:\\NodeJS\\node.exe",
            "C:\\Program Files\\nodejs\\node.exe",
            "C:\\Program Files (x86)\\nodejs\\node.exe",
        ] {
            let pb = PathBuf::from(p);
            if pb.exists() {
                return Some(pb);
            }
        }
    }

    let lookup = if cfg!(target_os = "windows") { "where" } else { "which" };
    if let Ok(output) = hidden_sync_cmd(lookup).arg("node").output() {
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

pub fn find_ytdlp_bin() -> Option<PathBuf> {
    #[cfg(target_os = "windows")]
    if let Ok(appdata) = std::env::var("APPDATA") {
        let p = PathBuf::from(appdata).join("snutify").join("bin").join("yt-dlp.exe");
        if p.exists() {
            return Some(p);
        }
    }

    #[cfg(not(target_os = "windows"))]
    if let Ok(home) = std::env::var("HOME") {
        let hp = PathBuf::from(home);
        for rel in [".local/bin/yt-dlp", ".spytify/bin/yt-dlp"] {
            let p = hp.join(rel);
            if p.exists() {
                return Some(p);
            }
        }
    }

    let local_bin = if cfg!(target_os = "windows") {
        PathBuf::from("bin").join("yt-dlp.exe")
    } else {
        PathBuf::from("bin").join("yt-dlp")
    };
    if local_bin.exists() {
        return Some(local_bin);
    }

    let lookup = if cfg!(target_os = "windows") { "where" } else { "which" };
    if let Ok(output) = hidden_sync_cmd(lookup).arg("yt-dlp").output() {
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
    if let Some(existing) = find_ytdlp_bin() {
        return Ok(existing);
    }

    #[cfg(target_os = "windows")]
    let (bin_dir, dest, download_url) = {
        let appdata = std::env::var("APPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|_| std::env::temp_dir());
        let dir = appdata.join("snutify").join("bin");
        (
            dir.clone(),
            dir.join("yt-dlp.exe"),
            "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe",
        )
    };

    #[cfg(target_os = "macos")]
    let (bin_dir, dest, download_url) = {
        let home = std::env::var("HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|_| std::env::temp_dir());
        let dir = home.join(".spytify").join("bin");
        (
            dir.clone(),
            dir.join("yt-dlp"),
            "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos",
        )
    };

    #[cfg(all(not(target_os = "windows"), not(target_os = "macos")))]
    let (bin_dir, dest, download_url) = {
        let home = std::env::var("HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|_| std::env::temp_dir());
        let dir = home.join(".spytify").join("bin");
        (
            dir.clone(),
            dir.join("yt-dlp"),
            "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp",
        )
    };

    let _ = fs::create_dir_all(&bin_dir);
    let client = reqwest::Client::builder()
        .user_agent("Spytify-Ferrum/0.2")
        .timeout(std::time::Duration::from_secs(45))
        .connect_timeout(std::time::Duration::from_secs(10))
        .build()
        .map_err(|e| e.to_string())?;

    let res = client
        .get(download_url)
        .send()
        .await
        .map_err(|e| format!("Không thể tải công cụ giải mã YouTube: {e}"))?;
    if !res.status().is_success() {
        return Err(format!("Lỗi tải yt-dlp: HTTP {}", res.status()));
    }
    let bytes = res.bytes().await.map_err(|e| format!("Lỗi đọc dữ liệu tải: {e}"))?;
    let mut file = File::create(&dest).map_err(|e| format!("Không tạo được yt-dlp: {e}"))?;
    file.write_all(&bytes).map_err(|e| format!("Lỗi lưu yt-dlp: {e}"))?;
    file.flush().map_err(|e| format!("Lỗi hoàn tất lưu yt-dlp: {e}"))?;

    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        if let Ok(meta) = fs::metadata(&dest) {
            let mut perms = meta.permissions();
            perms.set_mode(0o755);
            let _ = fs::set_permissions(&dest, perms);
        }
    }

    Ok(dest)
}

async fn download_http_stream(url: &str, dest_path: &Path) -> Result<(), String> {
    let client = reqwest::Client::builder()
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36")
        .timeout(std::time::Duration::from_secs(40))
        .connect_timeout(std::time::Duration::from_secs(10))
        .build()
        .map_err(|e| e.to_string())?;

    let res = client
        .get(url)
        .header("Origin", "https://www.youtube.com")
        .header("Referer", "https://www.youtube.com/")
        .send()
        .await
        .map_err(|e| format!("Lỗi kết nối tải nhạc: {e}"))?;

    if !res.status().is_success() {
        return Err(format!("Máy chủ trả về HTTP {}", res.status()));
    }

    let bytes = res.bytes().await.map_err(|e| format!("Lỗi nhận luồng âm thanh: {e}"))?;
    if bytes.is_empty() {
        return Err("Dữ liệu âm thanh tải về trống.".to_string());
    }
    let mut file = File::create(dest_path).map_err(|e| format!("Không tạo được file nhạc: {e}"))?;
    file.write_all(&bytes).map_err(|e| format!("Lỗi ghi đĩa: {e}"))?;
    file.flush().map_err(|e| format!("Lỗi hoàn tất ghi file: {e}"))?;
    Ok(())
}

async fn fetch_cover_art_bytes(cover_art_opt: Option<&str>) -> Option<(Vec<u8>, &'static str)> {
    let cover_str = cover_art_opt?.trim();
    if cover_str.is_empty() {
        return None;
    }

    if cover_str.starts_with("data:") {
        if let Some((header, b64)) = cover_str.split_once(',') {
            let ext = if header.contains("png") { "png" } else { "jpg" };
            if let Ok(bytes) = BASE64.decode(b64.trim()) {
                if !bytes.is_empty() && bytes.len() <= 5 * 1024 * 1024 {
                    return Some((bytes, ext));
                }
            }
        }
        return None;
    }

    if cover_str.starts_with("http://") || cover_str.starts_with("https://") {
        let client = reqwest::Client::builder()
            .user_agent("Spytify-Ferrum/0.2")
            .timeout(std::time::Duration::from_secs(8))
            .build()
            .ok()?;
        let res = client.get(cover_str).send().await.ok()?;
        if !res.status().is_success() {
            return None;
        }
        let ct = res
            .headers()
            .get(reqwest::header::CONTENT_TYPE)
            .and_then(|v| v.to_str().ok())
            .unwrap_or("")
            .to_lowercase();
        let ext = if ct.contains("png") { "png" } else { "jpg" };
        let bytes = res.bytes().await.ok()?;
        if !bytes.is_empty() && bytes.len() <= 5 * 1024 * 1024 {
            return Some((bytes.to_vec(), ext));
        }
    }
    None
}

fn find_downloaded_file(target_dir: &Path, base_filename: &str) -> Option<PathBuf> {
    for ext in ["m4a", "mp3", "webm", "opus", "aac", "flac"] {
        let p = target_dir.join(format!("{base_filename}.{ext}"));
        if p.exists() {
            return Some(p);
        }
    }

    if let Ok(entries) = fs::read_dir(target_dir) {
        let now = std::time::SystemTime::now();
        let mut recent: Vec<(PathBuf, std::time::Duration)> = Vec::new();
        for entry in entries.flatten() {
            let path = entry.path();
            let ext = path
                .extension()
                .and_then(|e| e.to_str())
                .unwrap_or("")
                .to_ascii_lowercase();
            if matches!(ext.as_str(), "m4a" | "mp3" | "webm" | "opus" | "aac" | "flac") {
                if let Ok(meta) = entry.metadata() {
                    if let Ok(modified) = meta.modified() {
                        if let Ok(elapsed) = now.duration_since(modified) {
                            if elapsed.as_secs() < 60 {
                                recent.push((path, elapsed));
                            }
                        }
                    }
                }
            }
        }
        recent.sort_by_key(|(_, elapsed)| *elapsed);
        return recent.into_iter().next().map(|(p, _)| p);
    }
    None
}

fn finalize_local_track(dest_file: &Path, orig: &Track, cover_data: Option<&(Vec<u8>, &'static str)>) -> Track {
    if let Some((bytes, ext)) = cover_data {
        let sidecar = dest_file.with_extension(ext);
        if !sidecar.exists() {
            let _ = fs::write(&sidecar, bytes);
        }
    }
    let path_str = dest_file.to_string_lossy().to_string();
    let size = fs::metadata(dest_file).map(|m| m.len()).ok();
    Track {
        id: stable_local_track_id(&path_str),
        title: orig.title.clone(),
        artist: orig.artist.clone(),
        album: "Nhạc máy tính".to_string(),
        duration_secs: orig.duration_secs,
        path_or_url: path_str,
        cover_art: orig.cover_art.clone(),
        source: TrackSource::Local,
        file_size_bytes: size,
    }
}

pub async fn download_track_offline(
    track: &Track,
    custom_target_dir: Option<&str>,
) -> Result<Track, String> {
    if track.source == TrackSource::Local {
        return Ok(track.clone());
    }

    let target_dir = match custom_target_dir {
        Some(dir) if !dir.trim().is_empty() => {
            let p = PathBuf::from(dir.trim());
            let _ = fs::create_dir_all(&p);
            p
        }
        _ => get_default_download_dir(),
    };

    let base_filename = build_base_filename(track);
    let cover_data = fetch_cover_art_bytes(track.cover_art.as_deref()).await;

    match track.source {
        TrackSource::Audius => {
            let dest = target_dir.join(format!("{base_filename}.mp3"));
            download_http_stream(&track.path_or_url, &dest).await?;
            Ok(finalize_local_track(&dest, track, cover_data.as_ref()))
        }
        TrackSource::YouTube => {
            let video_id = extract_youtube_video_id(&track.path_or_url);
            if let Ok(resolved) = crate::sources::youtube::resolve_youtube_music_stream(
                &video_id,
                &track.title,
                &track.artist,
            )
            .await
            {
                if let Some(stream_url) = resolved.stream_url {
                    let dest_m4a = target_dir.join(format!("{base_filename}.m4a"));
                    if download_http_stream(&stream_url, &dest_m4a).await.is_ok()
                        && dest_m4a.exists()
                    {
                        return Ok(finalize_local_track(&dest_m4a, track, cover_data.as_ref()));
                    }
                }
            }

            let ytdlp = ensure_ytdlp_available().await?;
            let yt_url = format!("https://www.youtube.com/watch?v={video_id}");
            let out_template = target_dir
                .join(format!("{base_filename}.%(ext)s"))
                .to_string_lossy()
                .to_string();

            let mut args = vec![
                "-f".to_string(),
                "ba[ext=m4a]/ba[ext=mp3]/ba".to_string(),
                "--no-playlist".to_string(),
                "--max-filesize".to_string(),
                "60M".to_string(),
                "--socket-timeout".to_string(),
                "10".to_string(),
                "--retries".to_string(),
                "3".to_string(),
                "--no-warnings".to_string(),
                "--no-cache-dir".to_string(),
                "-o".to_string(),
                out_template,
            ];
            if let Some(node_path) = find_node_bin() {
                args.push("--js-runtimes".to_string());
                args.push(format!("node:{}", node_path.to_string_lossy()));
            }
            args.push(yt_url);

            let mut cmd = AsyncCommand::new(&ytdlp);
            cmd.args(&args).stdin(std::process::Stdio::null());
            #[cfg(target_os = "windows")]
            cmd.creation_flags(CREATE_NO_WINDOW);

            let out = tokio::time::timeout(std::time::Duration::from_secs(45), cmd.output())
                .await
                .map_err(|_| "Quá thời gian tải nhạc (45s). Vui lòng thử lại.".to_string())?
                .map_err(|e| format!("Lỗi chạy tiến trình tải: {e}"))?;

            if let Some(dest) = find_downloaded_file(&target_dir, &base_filename) {
                return Ok(finalize_local_track(&dest, track, cover_data.as_ref()));
            }

            if !out.status.success() {
                let stderr = String::from_utf8_lossy(&out.stderr);
                let line = stderr
                    .lines()
                    .find(|l| l.contains("ERROR:"))
                    .or_else(|| stderr.lines().find(|l| !l.trim().is_empty()))
                    .unwrap_or("Không thể tải luồng YouTube");
                return Err(format!("Lỗi tải YouTube: {line}"));
            }
            Err("Không tìm thấy file nhạc sau khi tải.".to_string())
        }
        TrackSource::SoundCloud => {
            if let Some(ytdlp) = find_ytdlp_bin() {
                let out_template = target_dir
                    .join(format!("{base_filename}.%(ext)s"))
                    .to_string_lossy()
                    .to_string();
                let mut cmd = AsyncCommand::new(&ytdlp);
                cmd.args([
                    "-f",
                    "ba[ext=m4a]/ba[ext=mp3]/ba",
                    "--no-playlist",
                    "--socket-timeout",
                    "10",
                    "--retries",
                    "3",
                    "--no-warnings",
                    "--no-cache-dir",
                    "-o",
                    &out_template,
                    &track.path_or_url,
                ])
                .stdin(std::process::Stdio::null());
                #[cfg(target_os = "windows")]
                cmd.creation_flags(CREATE_NO_WINDOW);

                if let Ok(Ok(out)) =
                    tokio::time::timeout(std::time::Duration::from_secs(45), cmd.output()).await
                {
                    if let Some(dest) = find_downloaded_file(&target_dir, &base_filename) {
                        return Ok(finalize_local_track(&dest, track, cover_data.as_ref()));
                    }
                    if !out.status.success() {
                        let stderr = String::from_utf8_lossy(&out.stderr);
                        if let Some(err_line) = stderr.lines().find(|l| l.contains("ERROR:")) {
                            return Err(err_line.to_string());
                        }
                    }
                }
            }

            if track.path_or_url.starts_with("http://") || track.path_or_url.starts_with("https://")
            {
                let dest = target_dir.join(format!("{base_filename}.mp3"));
                download_http_stream(&track.path_or_url, &dest).await?;
                Ok(finalize_local_track(&dest, track, cover_data.as_ref()))
            } else {
                Err("Không thể xác định luồng âm thanh SoundCloud để tải.".to_string())
            }
        }
        TrackSource::Local => Ok(track.clone()),
    }
}

pub fn pick_folder_native(initial_dir: Option<&str>) -> Option<String> {
    #[cfg(target_os = "windows")]
    {
        let init_line = initial_dir
            .map(str::trim)
            .filter(|s| !s.is_empty() && Path::new(s).exists())
            .map(|s| {
                let esc = s.replace('\'', "''");
                format!("if (Test-Path '{esc}') {{ $d.SelectedPath = '{esc}' }}")
            })
            .unwrap_or_default();

        let script = format!(
            "[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; \
             Add-Type -AssemblyName System.Windows.Forms; \
             $d = New-Object System.Windows.Forms.FolderBrowserDialog; \
             $d.Description = 'Chọn thư mục nhạc Spytify'; \
             $d.ShowNewFolderButton = $true; \
             {init_line}; \
             if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {{ Write-Output $d.SelectedPath }}"
        );

        let utf16_le: Vec<u8> = script.encode_utf16().flat_map(|u| u.to_le_bytes()).collect();
        let encoded = BASE64.encode(utf16_le);

        let out = hidden_sync_cmd("powershell.exe")
            .args(["-NoProfile", "-STA", "-EncodedCommand", &encoded])
            .output()
            .ok()?;
        if !out.status.success() {
            return None;
        }
        let picked = String::from_utf8_lossy(&out.stdout).trim().to_string();
        if picked.is_empty() {
            None
        } else {
            Some(picked)
        }
    }

    #[cfg(not(target_os = "windows"))]
    {
        let _ = initial_dir;
        None
    }
}

pub fn open_folder_in_explorer(dir: &str) -> Result<(), String> {
    let target = if dir.trim().is_empty() {
        get_default_download_dir()
    } else {
        let p = PathBuf::from(dir.trim());
        let _ = fs::create_dir_all(&p);
        p
    };
    #[cfg(target_os = "windows")]
    {
        SyncCommand::new("explorer.exe")
            .arg(&target)
            .spawn()
            .map_err(|e| format!("Không thể mở thư mục: {e}"))?;
        return Ok(());
    }
    #[cfg(target_os = "macos")]
    {
        SyncCommand::new("open")
            .arg(&target)
            .spawn()
            .map_err(|e| format!("Không thể mở thư mục: {e}"))?;
        return Ok(());
    }
    #[cfg(all(not(target_os = "windows"), not(target_os = "macos")))]
    {
        SyncCommand::new("xdg-open")
            .arg(&target)
            .spawn()
            .map_err(|e| format!("Không thể mở thư mục: {e}"))?;
        Ok(())
    }
}

pub fn pick_json_save_path_native(default_name: &str) -> Option<String> {
    #[cfg(target_os = "windows")]
    {
        let clean_name = default_name.replace('\'', "''");
        let script = format!(
            "[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; \
             Add-Type -AssemblyName System.Windows.Forms; \
             $d = New-Object System.Windows.Forms.SaveFileDialog; \
             $d.Filter = 'Spytify Vault (*.json)|*.json'; \
             $d.DefaultExt = 'json'; \
             $d.AddExtension = $true; \
             $d.FileName = '{clean_name}'; \
             if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {{ Write-Output $d.FileName }}"
        );
        let utf16_le: Vec<u8> = script.encode_utf16().flat_map(|u| u.to_le_bytes()).collect();
        let encoded = BASE64.encode(utf16_le);
        let out = hidden_sync_cmd("powershell.exe")
            .args(["-NoProfile", "-STA", "-EncodedCommand", &encoded])
            .output()
            .ok()?;
        if !out.status.success() {
            return None;
        }
        let picked = String::from_utf8_lossy(&out.stdout).trim().to_string();
        if picked.is_empty() {
            None
        } else {
            Some(picked)
        }
    }
    #[cfg(not(target_os = "windows"))]
    {
        let _ = default_name;
        None
    }
}

pub fn pick_json_open_path_native() -> Option<String> {
    #[cfg(target_os = "windows")]
    {
        let script = "[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; \
             Add-Type -AssemblyName System.Windows.Forms; \
             $d = New-Object System.Windows.Forms.OpenFileDialog; \
             $d.Filter = 'Spytify Vault (*.json)|*.json'; \
             if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { Write-Output $d.FileName }";
        let utf16_le: Vec<u8> = script.encode_utf16().flat_map(|u| u.to_le_bytes()).collect();
        let encoded = BASE64.encode(utf16_le);
        let out = hidden_sync_cmd("powershell.exe")
            .args(["-NoProfile", "-STA", "-EncodedCommand", &encoded])
            .output()
            .ok()?;
        if !out.status.success() {
            return None;
        }
        let picked = String::from_utf8_lossy(&out.stdout).trim().to_string();
        if picked.is_empty() {
            None
        } else {
            Some(picked)
        }
    }
    #[cfg(not(target_os = "windows"))]
    {
        None
    }
}

pub fn get_windows_autostart_enabled() -> bool {
    #[cfg(target_os = "windows")]
    {
        hidden_sync_cmd("reg.exe")
            .args([
                "query",
                r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run",
                "/v",
                "Spytify",
            ])
            .output()
            .map(|o| o.status.success())
            .unwrap_or(false)
    }
    #[cfg(not(target_os = "windows"))]
    {
        false
    }
}

pub fn set_windows_autostart_enabled(enable: bool) -> Result<(), String> {
    #[cfg(target_os = "windows")]
    {
        const RUN_KEY: &str = r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run";
        if enable {
            let exe = std::env::current_exe()
                .map_err(|e| format!("Không tìm thấy đường dẫn thực thi: {e}"))?;
            let val = format!("\"{}\"", exe.to_string_lossy());
            let out = hidden_sync_cmd("reg.exe")
                .args(["add", RUN_KEY, "/v", "Spytify", "/t", "REG_SZ", "/d", &val, "/f"])
                .output()
                .map_err(|e| format!("Lỗi chạy reg.exe: {e}"))?;
            if !out.status.success() {
                return Err(String::from_utf8_lossy(&out.stderr).trim().to_string());
            }
        } else {
            let _ = hidden_sync_cmd("reg.exe")
                .args(["delete", RUN_KEY, "/v", "Spytify", "/f"])
                .output();
        }
        Ok(())
    }
    #[cfg(not(target_os = "windows"))]
    {
        let _ = enable;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_track(title: &str, artist: &str) -> Track {
        Track {
            id: "yt_abc12345678".to_string(),
            title: title.to_string(),
            artist: artist.to_string(),
            album: String::new(),
            duration_secs: 200,
            path_or_url: "https://www.youtube.com/watch?v=abc12345678".to_string(),
            cover_art: None,
            source: TrackSource::YouTube,
            file_size_bytes: None,
        }
    }

    #[test]
    fn sanitizes_filenames_and_deduplicates_artist_prefix() {
        assert_eq!(sanitize_filename("Song: <Live>?/\\*"), "Song_ _Live_____");
        assert_eq!(sanitize_filename("..."), "track");

        let t1 = sample_track("Sơn Tùng M-TP - Lạc Trôi", "Sơn Tùng M-TP");
        assert_eq!(build_base_filename(&t1), "Sơn Tùng M-TP - Lạc Trôi");

        let t2 = sample_track("Why Do I?", "Unknown Brain");
        assert_eq!(build_base_filename(&t2), "Unknown Brain - Why Do I_");

        let t3 = sample_track("Nightcore Mix", "YouTube Artist");
        assert_eq!(build_base_filename(&t3), "Nightcore Mix");
    }

    #[test]
    fn extracts_youtube_video_id_variants() {
        assert_eq!(
            extract_youtube_video_id("https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=RD1"),
            "dQw4w9WgXcQ"
        );
        assert_eq!(
            extract_youtube_video_id("https://youtu.be/kXYiU_JCYtU?t=30"),
            "kXYiU_JCYtU"
        );
        assert_eq!(extract_youtube_video_id("yt_9bZkp7q19f0"), "9bZkp7q19f0");
        assert_eq!(extract_youtube_video_id("fJ9rUzIMcZQ"), "fJ9rUzIMcZQ");
    }
}
