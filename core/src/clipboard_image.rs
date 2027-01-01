//! Ảnh vừa chụp màn hình hoặc sao chép, để dán vào ô chat.

/// Đường dẫn ảnh đang có trong bộ nhớ tạm. Ảnh chụp thì lưu ra tệp tạm
/// `spytify_clip_*.png`, tệp ảnh đã sao chép thì trả về chính tệp đó.
#[cfg(any(target_os = "windows", target_os = "macos", target_os = "linux"))]
pub fn image_path() -> Option<String> {
    let mut clipboard = arboard::Clipboard::new().ok()?;
    if let Ok(files) = clipboard.get().file_list() {
        if let Some(file) = files.iter().find(|f| is_image_file(f)) {
            return Some(file.to_string_lossy().into_owned());
        }
    }
    let picture = clipboard.get_image().ok()?;
    let bytes = with_visible_alpha(picture.bytes.into_owned());
    save_png(&bytes, picture.width as u32, picture.height as u32)
}

#[cfg(not(any(target_os = "windows", target_os = "macos", target_os = "linux")))]
pub fn image_path() -> Option<String> {
    None
}

#[cfg(any(target_os = "windows", target_os = "macos", target_os = "linux"))]
fn is_image_file(path: &std::path::Path) -> bool {
    let extension = path
        .extension()
        .and_then(|e| e.to_str())
        .unwrap_or_default()
        .to_ascii_lowercase();
    matches!(extension.as_str(), "png" | "jpg" | "jpeg" | "webp" | "gif") && path.is_file()
}

/// Vài app chép ảnh với độ trong suốt bằng 0 ở mọi điểm, nhìn ra ảnh trống.
#[cfg(any(target_os = "windows", target_os = "macos", target_os = "linux"))]
fn with_visible_alpha(mut rgba: Vec<u8>) -> Vec<u8> {
    if rgba.chunks_exact(4).all(|px| px[3] == 0) {
        rgba.chunks_exact_mut(4).for_each(|px| px[3] = 255);
    }
    rgba
}

#[cfg(any(target_os = "windows", target_os = "macos", target_os = "linux"))]
fn save_png(rgba: &[u8], width: u32, height: u32) -> Option<String> {
    use image::codecs::png::{CompressionType, FilterType, PngEncoder};
    use image::{ExtendedColorType, ImageEncoder};

    let path = std::env::temp_dir().join(format!("spytify_clip_{}.png", uuid::Uuid::new_v4()));
    let file = std::io::BufWriter::new(std::fs::File::create(&path).ok()?);
    let saved = PngEncoder::new_with_quality(file, CompressionType::Fast, FilterType::Adaptive)
        .write_image(rgba, width, height, ExtendedColorType::Rgba8);
    if saved.is_err() {
        let _ = std::fs::remove_file(&path);
        return None;
    }
    Some(path.to_string_lossy().into_owned())
}

#[cfg(all(test, any(target_os = "windows", target_os = "macos", target_os = "linux")))]
mod tests {
    use super::*;

    #[test]
    fn a_picture_with_no_alpha_becomes_visible() {
        let pixels = with_visible_alpha(vec![10, 20, 30, 0, 40, 50, 60, 0]);
        assert_eq!(pixels, [10, 20, 30, 255, 40, 50, 60, 255]);
        let mixed = vec![10, 20, 30, 0, 40, 50, 60, 128];
        assert_eq!(with_visible_alpha(mixed.clone()), mixed);
    }

    #[test]
    fn a_screenshot_is_saved_as_png() {
        let path = save_png(&[1, 2, 3, 255, 4, 5, 6, 255], 2, 1).unwrap();
        let saved = image::open(&path).unwrap().to_rgba8();
        std::fs::remove_file(&path).unwrap();
        assert_eq!(saved.dimensions(), (2, 1));
        assert_eq!(saved.get_pixel(1, 0).0, [4, 5, 6, 255]);
    }

    #[test]
    fn only_existing_pictures_count_as_image_files() {
        assert!(!is_image_file(std::path::Path::new("/khong-co/anh.png")));
        assert!(!is_image_file(&std::env::current_exe().unwrap()));
    }
}
