use crate::i18n::tr;
use crate::tr_format;
use crate::cloud_auth::{load_access_token, refresh_access_token_if_possible};
use crate::env_config::api_origin;
use base64::engine::general_purpose::STANDARD;
use base64::Engine;
use image::codecs::gif::{GifDecoder, GifEncoder, Repeat};
use image::codecs::jpeg::JpegEncoder;
use image::imageops::FilterType;
use image::{AnimationDecoder, DynamicImage, Frame, ImageDecoder, ImageFormat, ImageReader};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::io::Cursor;
use std::path::Path;
use std::time::Duration;

const MAX_R2_IMAGE_BYTES: usize = 1_572_864; // 1.5 MiB
const MAX_R2_FILE_BYTES: usize = 1_572_864;
/// Ảnh gốc lớn hơn mức này thì không mở để thu nhỏ, tránh tốn bộ nhớ.
const MAX_SOURCE_IMAGE_BYTES: u64 = 40 * 1024 * 1024;
const JPEG_QUALITY: u8 = 85;
const UPLOAD_TIMEOUT: Duration = Duration::from_secs(60);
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

/// Lý do tải lên thất bại, viết cho người dùng đọc.
fn upload_error_message(status: u16, detail: &str) -> String {
    match status {
        401 => tr(
            "Phiên đăng nhập đã hết hạn. Đăng xuất, đăng nhập lại rồi thử tải lên.",
            "Your session has expired. Sign out, sign in again, then retry the upload.",
        )
        .to_string(),
        413 => tr("Tệp quá nặng, máy chủ không nhận.", "The file is too large for the server.").to_string(),
        429 => tr(
            "Bạn tải lên quá nhiều lần. Đợi một phút rồi thử lại.",
            "Too many uploads. Wait a minute, then try again.",
        )
        .to_string(),
        _ => tr_format!(
            "Máy chủ chưa nhận được tệp (mã {status}: {detail}). Thử lại sau.",
            "The server couldn't take the file (code {status}: {detail}). Try again later."
        ),
    }
}

pub fn parse_r2_response(status: u16, body: &str) -> Result<R2UploadResultDto, String> {
    let val: Value = serde_json::from_str(body).unwrap_or(Value::Null);
    if !(200..300).contains(&status) {
        let detail = val
            .get("error")
            .and_then(|v| v.as_str())
            .unwrap_or_default();
        return Err(upload_error_message(status, detail));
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
    let source_size = tokio::fs::metadata(path)
        .await
        .map_err(|e| tr_format!("Không đọc được file ảnh: {e}", "Couldn't read the image: {e}"))?
        .len();
    if source_size > MAX_SOURCE_IMAGE_BYTES {
        return Err(tr("Ảnh nặng hơn 40 MB. Chọn ảnh nhẹ hơn.", "The image is larger than 40 MB. Choose a smaller one.").to_string());
    }
    let bytes = tokio::fs::read(path)
        .await
        .map_err(|e| tr_format!("Không đọc được file ảnh: {e}", "Couldn't read the image: {e}"))?;
    if bytes.is_empty() {
        return Err(tr("File ảnh rỗng", "The image file is empty").to_string());
    }

    let mime = detect_image_mime(path, &bytes)
        .ok_or_else(|| tr("Ảnh này không dùng được. Chọn ảnh PNG, JPG, WEBP, GIF hoặc AVIF.", "Use a PNG, JPG, WEBP, GIF or AVIF image").to_string())?;
    let (bytes, mime) = if bytes.len() > MAX_R2_IMAGE_BYTES {
        let max_side = max_image_side(clean_folder);
        tokio::task::spawn_blocking(move || shrink_image(&bytes, max_side))
            .await
            .ok()
            .flatten()
            .ok_or_else(|| tr("Ảnh nặng hơn 1,5 MB và app không thu nhỏ được. Chọn ảnh nhẹ hơn.", "The image is over 1.5 MB and couldn't be made smaller. Choose a smaller one.").to_string())?
    } else {
        (bytes, mime)
    };
    let b64 = STANDARD.encode(&bytes);

    post_upload(&json!({
        "folder": clean_folder,
        "scope": if scope.trim().is_empty() { "general" } else { scope.trim() },
        "dataUrl": format!("data:{mime};base64,{b64}"),
    }))
    .await
}

/// Cạnh dài nhất của ảnh sau khi thu nhỏ, theo chỗ ảnh được hiện.
fn max_image_side(folder: &str) -> u32 {
    match folder {
        "chat" => 2048,
        "banners" => 1600,
        "covers" => 1024,
        _ => 512,
    }
}

/// Thu nhỏ ảnh cho vừa giới hạn tải lên. Trả về `None` khi không mở được ảnh
/// hoặc ảnh vẫn quá nặng.
fn shrink_image(bytes: &[u8], max_side: u32) -> Option<(Vec<u8>, &'static str)> {
    if image::guess_format(bytes).ok()? == ImageFormat::Gif {
        return [max_side.min(512), 256, 160]
            .into_iter()
            .filter_map(|side| shrink_gif(bytes, side))
            .find(|out| out.len() <= MAX_R2_IMAGE_BYTES)
            .map(|out| (out, "image/gif"));
    }

    let mut decoder = ImageReader::new(Cursor::new(bytes))
        .with_guessed_format()
        .ok()?
        .into_decoder()
        .ok()?;
    // Ảnh chụp bằng điện thoại ghi hướng xoay trong EXIF, mã hóa lại sẽ mất.
    let orientation = decoder.orientation().ok()?;
    let mut picture = DynamicImage::from_decoder(decoder).ok()?;
    picture.apply_orientation(orientation);

    [max_side, max_side * 3 / 4, max_side / 2, max_side / 4]
        .into_iter()
        .filter_map(|side| encode_still(&fit_within(&picture, side)))
        .find(|(out, _)| out.len() <= MAX_R2_IMAGE_BYTES)
}

fn fit_within(picture: &DynamicImage, side: u32) -> DynamicImage {
    if picture.width() <= side && picture.height() <= side {
        return picture.clone();
    }
    picture.resize(side, side, FilterType::Lanczos3)
}

/// JPEG cho ảnh đặc, PNG khi ảnh có chỗ trong suốt.
fn encode_still(picture: &DynamicImage) -> Option<(Vec<u8>, &'static str)> {
    let rgba = picture.to_rgba8();
    let mut out = Vec::new();
    if rgba.pixels().any(|pixel| pixel[3] < 255) {
        rgba.write_to(&mut Cursor::new(&mut out), ImageFormat::Png).ok()?;
        return Some((out, "image/png"));
    }
    JpegEncoder::new_with_quality(&mut out, JPEG_QUALITY)
        .encode_image(&picture.to_rgb8())
        .ok()?;
    Some((out, "image/jpeg"))
}

/// Thu nhỏ từng khung để ảnh GIF vẫn chuyển động.
fn shrink_gif(bytes: &[u8], side: u32) -> Option<Vec<u8>> {
    let mut out = Vec::new();
    {
        let mut encoder = GifEncoder::new_with_speed(&mut out, 10);
        encoder.set_repeat(Repeat::Infinite).ok()?;
        for frame in GifDecoder::new(Cursor::new(bytes)).ok()?.into_frames() {
            let frame = frame.ok()?;
            let delay = frame.delay();
            let small = fit_within(&DynamicImage::ImageRgba8(frame.into_buffer()), side);
            encoder
                .encode_frame(Frame::from_parts(small.into_rgba8(), 0, 0, delay))
                .ok()?;
        }
    }
    Some(out)
}

/// Gửi ảnh hoặc tệp lên máy chủ. Phiên hết hạn thì làm mới rồi gửi lại một lần.
async fn post_upload(payload: &Value) -> Result<R2UploadResultDto, String> {
    let (token, _, _) = load_access_token()
        .ok_or_else(|| tr("Đăng nhập để tải ảnh và tệp lên.", "Sign in to upload pictures and files.").to_string())?;
    let endpoint = format!("{}/api/r2-upload", api_origin());
    send_with_refresh(&endpoint, payload, token, refresh_access_token_if_possible).await
}

async fn send_with_refresh<F, Fut>(
    endpoint: &str,
    payload: &Value,
    mut token: String,
    refresh: F,
) -> Result<R2UploadResultDto, String>
where
    F: Fn() -> Fut,
    Fut: std::future::Future<Output = Option<String>>,
{
    let client = reqwest::Client::builder()
        .timeout(UPLOAD_TIMEOUT)
        .build()
        .map_err(|e| tr_format!("Không bắt đầu tải lên được: {e}", "Couldn't start the upload: {e}"))?;

    let mut refreshed = false;
    loop {
        let res = client
            .post(endpoint)
            .bearer_auth(&token)
            .json(payload)
            .send()
            .await
            .map_err(|_| tr("Không kết nối được máy chủ. Kiểm tra mạng rồi thử lại.", "Couldn't reach the server. Check your connection and try again.").to_string())?;
        let status = res.status().as_u16();
        if status == 401 && !refreshed {
            refreshed = true;
            if let Some(fresh) = refresh().await {
                token = fresh;
                continue;
            }
        }
        let text = res.text().await.unwrap_or_default();
        return parse_r2_response(status, &text);
    }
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
        return Err(tr("Tệp nặng hơn 1,5 MB. Chọn tệp nhẹ hơn.", "The file is larger than 1.5 MB").to_string());
    }

    let file_name = path
        .file_name()
        .and_then(|s| s.to_str())
        .filter(|s| !s.trim().is_empty())
        .unwrap_or("attachment.bin");
    let mime = detect_file_mime(path);
    let b64 = STANDARD.encode(&bytes);

    post_upload(&json!({
        "folder": "files",
        "scope": if scope.trim().is_empty() { "general" } else { scope.trim() },
        "fileName": file_name,
        "mimeType": mime,
        "dataBase64": b64,
    }))
    .await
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

    /// Ảnh nhiễu nén rất kém, nên luôn vượt giới hạn tải lên.
    fn noisy_picture(width: u32, height: u32, alpha: u8) -> image::RgbaImage {
        let mut seed = 0x2545_F491u32;
        image::RgbaImage::from_fn(width, height, |_, _| {
            seed ^= seed << 13;
            seed ^= seed >> 17;
            seed ^= seed << 5;
            let [r, g, b, _] = seed.to_le_bytes();
            image::Rgba([r, g, b, alpha])
        })
    }

    fn png_bytes(picture: &image::RgbaImage) -> Vec<u8> {
        let mut out = Vec::new();
        picture
            .write_to(&mut Cursor::new(&mut out), ImageFormat::Png)
            .unwrap();
        out
    }

    #[test]
    fn shrinks_a_heavy_picture_until_it_fits() {
        for folder in ["avatars", "chat"] {
            let source = png_bytes(&noisy_picture(1800, 900, 255));
            assert!(source.len() > MAX_R2_IMAGE_BYTES);
            let (out, mime) = shrink_image(&source, max_image_side(folder)).unwrap();
            assert_eq!(mime, "image/jpeg");
            assert!(out.len() <= MAX_R2_IMAGE_BYTES);
            let small = image::load_from_memory(&out).unwrap();
            assert!(small.width() <= max_image_side(folder));
            assert_eq!(small.width(), small.height() * 2);
        }
    }

    #[test]
    fn a_shrunk_picture_keeps_its_transparency() {
        let source = png_bytes(&noisy_picture(900, 900, 120));
        let (out, mime) = shrink_image(&source, 512).unwrap();
        assert_eq!(mime, "image/png");
        assert_eq!(image::load_from_memory(&out).unwrap().to_rgba8().get_pixel(9, 9)[3], 120);
    }

    #[test]
    fn a_shrunk_gif_still_moves() {
        let mut source = Vec::new();
        {
            let mut encoder = GifEncoder::new_with_speed(&mut source, 30);
            for _ in 0..3 {
                encoder
                    .encode_frame(Frame::new(noisy_picture(900, 900, 255)))
                    .unwrap();
            }
        }
        assert!(source.len() > MAX_R2_IMAGE_BYTES);
        let (out, mime) = shrink_image(&source, 512).unwrap();
        assert_eq!(mime, "image/gif");
        assert!(out.len() <= MAX_R2_IMAGE_BYTES);
        let frames = GifDecoder::new(Cursor::new(&out)).unwrap().into_frames();
        assert_eq!(frames.count(), 3);
    }

    #[test]
    fn a_broken_picture_is_refused() {
        assert!(shrink_image(b"not a picture", 512).is_none());
    }

    /// Máy chủ giả: chỉ nhận token `fresh`, còn lại trả 401.
    fn upload_server(requests: usize) -> String {
        use std::io::{Read, Write};
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let address = format!("http://{}/api/r2-upload", listener.local_addr().unwrap());
        std::thread::spawn(move || {
            for _ in 0..requests {
                let (mut stream, _) = listener.accept().unwrap();
                let mut request = Vec::new();
                let mut chunk = [0u8; 1024];
                while !request.ends_with(b"{}") {
                    let read = stream.read(&mut chunk).unwrap();
                    request.extend_from_slice(&chunk[..read]);
                }
                let (status, body) = if String::from_utf8_lossy(&request).contains("Bearer fresh") {
                    ("200 OK", r#"{"url":"https://cdn.spytify.stream/a.png"}"#)
                } else {
                    ("401 Unauthorized", r#"{"error":"Invalid or expired authentication token"}"#)
                };
                write!(
                    stream,
                    "HTTP/1.1 {status}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                    body.len()
                )
                .unwrap();
            }
        });
        address
    }

    #[tokio::test]
    async fn an_expired_session_is_refreshed_and_the_upload_sent_again() {
        let sent = send_with_refresh(&upload_server(2), &json!({}), "old".into(), || async {
            Some("fresh".to_string())
        })
        .await
        .unwrap();
        assert_eq!(sent.url, "https://cdn.spytify.stream/a.png");
    }

    #[tokio::test]
    async fn an_upload_is_sent_only_once_more_after_a_refresh() {
        let refused = send_with_refresh(&upload_server(2), &json!({}), "old".into(), || async {
            Some("still-old".to_string())
        })
        .await;
        assert_eq!(refused.unwrap_err(), upload_error_message(401, ""));
    }
}
