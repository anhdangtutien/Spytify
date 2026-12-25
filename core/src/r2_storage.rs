use crate::i18n::tr;
use crate::tr_format;
use crate::cloud_auth::load_access_token;
use crate::env_config::api_origin;
use base64::engine::general_purpose::STANDARD;
use base64::Engine;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::path::Path;
use std::time::Duration;

const MAX_R2_IMAGE_BYTES: usize = 1_572_864; // 1.5 MiB
const MAX_R2_FILE_BYTES: usize = 1_572_864;
const ALLOWED_IMAGE_FOLDERS: &[&str] = &[
    "chat", "avatars", "banners", "servers", "bots", "covers", "artists",
];

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct R2UploadResultDto {
    pub url: String,
    pub key: String,
    pub size: u64,
    pub content_type: String,
}

pub fn detect_image_mime(path: &Path, bytes: &[u8]) -> Option<&'static str> {
    if bytes.len() >= 8 && bytes.starts_with(&[0x89, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A]) {
        return Some("image/png");
    }
    if bytes.len() >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF {
        return Some("image/jpeg");
    }
    if bytes.len() >= 6 && (bytes.starts_with(b"GIF87a") || bytes.starts_with(b"GIF89a")) {
        return Some("image/gif");
    }
    if bytes.len() >= 12 && bytes.starts_with(b"RIFF") && &bytes[8..12] == b"WEBP" {
        return Some("image/webp");
    }
    if bytes.len() >= 12 && &bytes[4..8] == b"ftyp" && (&bytes[8..12] == b"avif" || &bytes[8..12] == b"avis") {
        return Some("image/avif");
    }

    match path
        .extension()
        .and_then(|s| s.to_str())
        .map(|s| s.to_ascii_lowercase())
        .as_deref()
    {
        Some("png") => Some("image/png"),
        Some("jpg") | Some("jpeg") => Some("image/jpeg"),
        Some("webp") => Some("image/webp"),
        Some("gif") => Some("image/gif"),
        Some("avif") => Some("image/avif"),
        _ => None,
    }
}

pub fn detect_file_mime(path: &Path) -> &'static str {
    match path
        .extension()
        .and_then(|s| s.to_str())
        .map(|s| s.to_ascii_lowercase())
        .as_deref()
    {
        Some("mp3") => "audio/mpeg",
        Some("m4a") | Some("aac") => "audio/mp4",
        Some("flac") => "audio/flac",
        Some("wav") => "audio/wav",
        Some("ogg") | Some("opus") => "audio/ogg",
        Some("mp4") => "video/mp4",
        Some("webm") => "video/webm",
        Some("mov") => "video/quicktime",
        Some("pdf") => "application/pdf",
        Some("txt") | Some("md") | Some("lrc") | Some("srt") | Some("vtt") => "text/plain",
        Some("json") => "application/json",
        Some("csv") => "text/csv",
        Some("zip") => "application/zip",
        Some("png") => "image/png",
        Some("jpg") | Some("jpeg") => "image/jpeg",
        Some("webp") => "image/webp",
        Some("gif") => "image/gif",
        _ => "application/octet-stream",
    }
}

pub fn parse_r2_response(status: u16, body: &str) -> Result<R2UploadResultDto, String> {
    let val: Value = serde_json::from_str(body).unwrap_or(Value::Null);
    if !(200..300).contains(&status) {
        let err_msg = val
            .get("error")
            .and_then(|v| v.as_str())
            .filter(|s| !s.is_empty())
            .unwrap_or(tr("Tải lên Cloudflare R2 thất bại", "Upload failed"));
        return Err(format!("R2 HTTP {status}: {err_msg}"));
    }

    let url = val
        .get("url")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| s.starts_with("http://") || s.starts_with("https://"))
        .ok_or_else(|| tr("Phản hồi R2 thiếu URL công khai hợp lệ", "The upload server didn't send a link").to_string())?
        .to_string();

    let key = val
        .get("key")
        .and_then(|v| v.as_str())
        .unwrap_or_default()
        .to_string();
    let size = val.get("size").and_then(|v| v.as_u64()).unwrap_or(0);
    let content_type = val
        .get("contentType")
        .and_then(|v| v.as_str())
        .unwrap_or("application/octet-stream")
        .to_string();

    Ok(R2UploadResultDto {
        url,
        key,
        size,
        content_type,
    })
}

pub async fn upload_image_to_r2(
    folder: &str,
    scope: &str,
    file_path: &str,
) -> Result<R2UploadResultDto, String> {
    let clean_folder = folder.trim();
    if !ALLOWED_IMAGE_FOLDERS.contains(&clean_folder) {
        return Err(tr_format!("Thư mục R2 không hợp lệ: {clean_folder}", "Invalid upload folder: {clean_folder}"));
    }

    let path = Path::new(file_path);
    let bytes = tokio::fs::read(path)
        .await
        .map_err(|e| tr_format!("Không đọc được file ảnh: {e}", "Couldn't read the image: {e}"))?;
    if bytes.is_empty() {
        return Err(tr("File ảnh rỗng", "The image file is empty").to_string());
    }
    if bytes.len() > MAX_R2_IMAGE_BYTES {
        return Err(tr("Ảnh vượt quá giới hạn 1.5 MiB của Cloudflare R2", "The image is larger than 1.5 MB").to_string());
    }

    let mime = detect_image_mime(path, &bytes)
        .ok_or_else(|| tr("Định dạng ảnh không được R2 hỗ trợ (hỗ trợ PNG/JPG/WEBP/GIF/AVIF)", "Use a PNG, JPG, WEBP, GIF or AVIF image").to_string())?;
    let b64 = STANDARD.encode(&bytes);
    let data_url = format!("data:{mime};base64,{b64}");

    let endpoint = format!("{}/api/r2-upload", api_origin());
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(12))
        .build()
        .map_err(|e| tr_format!("Không khởi tạo HTTP client R2: {e}", "Couldn't start the upload: {e}"))?;

    let mut req = client.post(&endpoint).json(&json!({
        "folder": clean_folder,
        "scope": if scope.trim().is_empty() { "general" } else { scope.trim() },
        "dataUrl": data_url,
    }));

    if let Some((token, _, _)) = load_access_token() {
        req = req.bearer_auth(token);
    }

    let res = req
        .send()
        .await
        .map_err(|e| tr_format!("Lỗi kết nối R2: {e}", "Couldn't reach the upload server: {e}"))?;
    let status = res.status().as_u16();
    let text = res.text().await.unwrap_or_default();
    parse_r2_response(status, &text)
}

pub async fn upload_file_to_r2(scope: &str, file_path: &str) -> Result<R2UploadResultDto, String> {
    let path = Path::new(file_path);
    let bytes = tokio::fs::read(path)
        .await
        .map_err(|e| tr_format!("Không đọc được tệp đính kèm: {e}", "Couldn't read the attachment: {e}"))?;
    if bytes.is_empty() {
        return Err(tr("Tệp đính kèm rỗng", "The attachment is empty").to_string());
    }
    if bytes.len() > MAX_R2_FILE_BYTES {
        return Err(tr("Tệp vượt quá giới hạn 1.5 MiB của endpoint /api/r2-upload", "The file is larger than 1.5 MB").to_string());
    }

    let file_name = path
        .file_name()
        .and_then(|s| s.to_str())
        .filter(|s| !s.trim().is_empty())
        .unwrap_or("attachment.bin");
    let mime = detect_file_mime(path);
    let b64 = STANDARD.encode(&bytes);

    let endpoint = format!("{}/api/r2-upload", api_origin());
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(20))
        .build()
        .map_err(|e| tr_format!("Không khởi tạo HTTP client R2: {e}", "Couldn't start the upload: {e}"))?;

    let mut req = client.post(&endpoint).json(&json!({
        "folder": "files",
        "scope": if scope.trim().is_empty() { "general" } else { scope.trim() },
        "fileName": file_name,
        "mimeType": mime,
        "dataBase64": b64,
    }));

    if let Some((token, _, _)) = load_access_token() {
        req = req.bearer_auth(token);
    }

    let res = req
        .send()
        .await
        .map_err(|e| tr_format!("Lỗi kết nối R2: {e}", "Couldn't reach the upload server: {e}"))?;
    let status = res.status().as_u16();
    let text = res.text().await.unwrap_or_default();
    parse_r2_response(status, &text)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_image_mime_from_magic_and_extension() {
        let png_bytes = [0x89, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A, 0x00];
        assert_eq!(detect_image_mime(Path::new("x.bin"), &png_bytes), Some("image/png"));

        let jpg_bytes = [0xFF, 0xD8, 0xFF, 0xE0];
        assert_eq!(detect_image_mime(Path::new("x.bin"), &jpg_bytes), Some("image/jpeg"));

        let webp_bytes = b"RIFF\x00\x00\x00\x00WEBP";
        assert_eq!(detect_image_mime(Path::new("x.bin"), webp_bytes), Some("image/webp"));

        assert_eq!(detect_image_mime(Path::new("cover.avif"), b"unknown"), Some("image/avif"));
        assert_eq!(detect_image_mime(Path::new("readme.txt"), b"hello"), None);
    }

    #[test]
    fn detects_file_mime_by_extension() {
        assert_eq!(detect_file_mime(Path::new("song.flac")), "audio/flac");
        assert_eq!(detect_file_mime(Path::new("track.mp3")), "audio/mpeg");
        assert_eq!(detect_file_mime(Path::new("doc.pdf")), "application/pdf");
        assert_eq!(detect_file_mime(Path::new("data.unknown")), "application/octet-stream");
    }

    #[test]
    fn parses_r2_upload_responses() {
        let ok_json = r#"{"ok":true,"key":"avatars/u1/abc.png","url":"https://cdn.spytify.stream/avatars/u1/abc.png","size":2048,"contentType":"image/png"}"#;
        let parsed = parse_r2_response(200, ok_json).expect("valid R2 response");
        assert_eq!(parsed.url, "https://cdn.spytify.stream/avatars/u1/abc.png");
        assert_eq!(parsed.key, "avatars/u1/abc.png");
        assert_eq!(parsed.size, 2048);
        assert_eq!(parsed.content_type, "image/png");

        let err_json = r#"{"ok":false,"error":"Cloudflare R2 is not configured"}"#;
        let err = parse_r2_response(503, err_json).unwrap_err();
        assert!(err.contains("503"));
        assert!(err.contains("Cloudflare R2 is not configured"));
    }
}
