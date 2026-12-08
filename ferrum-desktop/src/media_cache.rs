use base64::engine::general_purpose::STANDARD;
use base64::Engine;
use image::{DynamicImage, GenericImageView, ImageOutputFormat};
use sha2::{Digest, Sha256};
use std::fs;
use std::io::Cursor;
use std::path::{Path, PathBuf};
use std::time::SystemTime;
use uuid::Uuid;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MediaKind {
    Cover,
    Avatar,
}

impl MediaKind {
    pub fn subdir(self) -> &'static str {
        match self {
            MediaKind::Cover => "covers",
            MediaKind::Avatar => "avatars",
        }
    }

    pub fn max_dim(self) -> u32 {
        match self {
            MediaKind::Cover => 384,
            MediaKind::Avatar => 192,
        }
    }

    pub fn jpeg_quality(self) -> u8 {
        match self {
            MediaKind::Cover => 82,
            MediaKind::Avatar => 80,
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct DiskCacheStats {
    pub file_count: usize,
    pub total_bytes: u64,
    pub cover_count: usize,
    pub avatar_count: usize,
}

pub fn format_bytes(bytes: u64) -> String {
    if bytes < 1024 {
        format!("{bytes} B")
    } else if bytes < 1024 * 1024 {
        format!("{:.1} KB", bytes as f64 / 1024.0)
    } else {
        format!("{:.1} MB", bytes as f64 / (1024.0 * 1024.0))
    }
}

pub fn cache_file_stem(key: &str) -> String {
    let mut hasher = Sha256::new();
    hasher.update(key.trim().as_bytes());
    let hex = format!("{:x}", hasher.finalize());
    hex[..32].to_string()
}

pub fn decode_data_url_image(input: &str) -> Option<Vec<u8>> {
    let trimmed = input.trim();
    if !trimmed.starts_with("data:image/") {
        return None;
    }
    let (meta, payload) = trimmed.split_once(',')?;
    if !meta.to_ascii_lowercase().contains(";base64") {
        return None;
    }
    let clean: String = payload.chars().filter(|c| !c.is_whitespace()).collect();
    if clean.is_empty() || clean.len() > 6 * 1024 * 1024 {
        return None;
    }
    let bytes = STANDARD.decode(clean).ok()?;
    if bytes.is_empty() || bytes.len() > 4 * 1024 * 1024 {
        return None;
    }
    Some(bytes)
}

pub fn compress_image_bytes(
    raw: &[u8],
    max_dim: u32,
    jpeg_quality: u8,
) -> Result<(Vec<u8>, &'static str), String> {
    let decoded = image::load_from_memory(raw).map_err(|e| format!("Decode ảnh thất bại: {e}"))?;
    let (w, h) = decoded.dimensions();
    let resized = if w > max_dim || h > max_dim {
        decoded.thumbnail(max_dim.max(16), max_dim.max(16))
    } else {
        decoded
    };

    let has_transparency = resized.color().has_alpha()
        && resized.to_rgba8().pixels().any(|p| p[3] < 250);

    let mut out = Cursor::new(Vec::new());
    if has_transparency {
        resized
            .write_to(&mut out, ImageOutputFormat::Png)
            .map_err(|e| format!("Encode PNG thất bại: {e}"))?;
        Ok((out.into_inner(), "png"))
    } else {
        let rgb = DynamicImage::ImageRgb8(resized.to_rgb8());
        rgb.write_to(&mut out, ImageOutputFormat::Jpeg(jpeg_quality.clamp(40, 95)))
            .map_err(|e| format!("Encode JPEG thất bại: {e}"))?;
        Ok((out.into_inner(), "jpg"))
    }
}

pub struct DiskMediaCache {
    root: PathBuf,
    max_bytes: u64,
    max_files: usize,
}

impl DiskMediaCache {
    pub fn default_location() -> Result<Self, String> {
        let base = std::env::var("LOCALAPPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|_| {
                std::env::var("APPDATA")
                    .map(PathBuf::from)
                    .unwrap_or_else(|_| std::env::temp_dir())
            })
            .join("Spytify")
            .join("ferrum_media_cache");

        Self::with_root(base, 64 * 1024 * 1024, 500)
    }

    pub fn with_root(root: PathBuf, max_bytes: u64, max_files: usize) -> Result<Self, String> {
        fs::create_dir_all(root.join(MediaKind::Cover.subdir())).map_err(|e| e.to_string())?;
        fs::create_dir_all(root.join(MediaKind::Avatar.subdir())).map_err(|e| e.to_string())?;
        Ok(Self {
            root,
            max_bytes: max_bytes.max(1024),
            max_files: max_files.max(1),
        })
    }

    pub fn get(&self, kind: MediaKind, key: &str) -> Option<Vec<u8>> {
        let dir = self.root.join(kind.subdir());
        let stem = cache_file_stem(key);
        for ext in ["jpg", "png", "bin"] {
            let path = dir.join(format!("{stem}.{ext}"));
            if path.is_file() {
                if let Ok(bytes) = fs::read(&path) {
                    if !bytes.is_empty() {
                        return Some(bytes);
                    }
                }
            }
        }
        None
    }

    pub fn put_compressed(
        &self,
        kind: MediaKind,
        key: &str,
        raw_bytes: &[u8],
    ) -> Result<Vec<u8>, String> {
        let (encoded, ext) =
            match compress_image_bytes(raw_bytes, kind.max_dim(), kind.jpeg_quality()) {
                Ok(pair) => pair,
                Err(_) if !raw_bytes.is_empty() && raw_bytes.len() <= 512 * 1024 => {
                    (raw_bytes.to_vec(), "bin")
                }
                Err(err) => return Err(err),
            };

        let dir = self.root.join(kind.subdir());
        let _ = fs::create_dir_all(&dir);
        let stem = cache_file_stem(key);

        for old_ext in ["jpg", "png", "bin"] {
            let old_path = dir.join(format!("{stem}.{old_ext}"));
            let _ = fs::remove_file(old_path);
        }

        let target = dir.join(format!("{stem}.{ext}"));
        let tmp = dir.join(format!("{stem}.{ext}.tmp_{}", Uuid::new_v4().simple()));
        fs::write(&tmp, &encoded).map_err(|e| e.to_string())?;
        if target.exists() {
            let _ = fs::remove_file(&target);
        }
        if let Err(err) = fs::rename(&tmp, &target) {
            let _ = fs::remove_file(&tmp);
            return Err(format!("Lưu file cache thất bại: {err}"));
        }

        self.enforce_budget();
        Ok(encoded)
    }

    pub fn enforce_budget(&self) -> usize {
        let mut entries: Vec<(PathBuf, u64, SystemTime)> = Vec::new();
        let mut total_bytes: u64 = 0;

        for kind in [MediaKind::Cover, MediaKind::Avatar] {
            collect_files_in_dir(&self.root.join(kind.subdir()), &mut entries, &mut total_bytes);
        }

        if entries.len() <= self.max_files && total_bytes <= self.max_bytes {
            return 0;
        }

        entries.sort_by_key(|(_, _, modified)| *modified);

        let mut remaining_files = entries.len();
        let mut removed = 0usize;
        for (path, len, _) in entries {
            if remaining_files <= self.max_files && total_bytes <= self.max_bytes {
                break;
            }
            if fs::remove_file(&path).is_ok() {
                remaining_files = remaining_files.saturating_sub(1);
                total_bytes = total_bytes.saturating_sub(len);
                removed += 1;
            }
        }
        removed
    }

    pub fn stats(&self) -> DiskCacheStats {
        let mut stats = DiskCacheStats::default();
        let mut cover_entries = Vec::new();
        let mut cover_bytes = 0u64;
        collect_files_in_dir(
            &self.root.join(MediaKind::Cover.subdir()),
            &mut cover_entries,
            &mut cover_bytes,
        );

        let mut avatar_entries = Vec::new();
        let mut avatar_bytes = 0u64;
        collect_files_in_dir(
            &self.root.join(MediaKind::Avatar.subdir()),
            &mut avatar_entries,
            &mut avatar_bytes,
        );

        stats.cover_count = cover_entries.len();
        stats.avatar_count = avatar_entries.len();
        stats.file_count = stats.cover_count + stats.avatar_count;
        stats.total_bytes = cover_bytes.saturating_add(avatar_bytes);
        stats
    }

    pub fn clear_all(&self) -> Result<usize, String> {
        let mut removed = 0usize;
        for kind in [MediaKind::Cover, MediaKind::Avatar] {
            let dir = self.root.join(kind.subdir());
            if let Ok(read_dir) = fs::read_dir(&dir) {
                for entry in read_dir.flatten() {
                    let path = entry.path();
                    if path.is_file() && fs::remove_file(&path).is_ok() {
                        removed += 1;
                    }
                }
            }
        }
        Ok(removed)
    }
}

fn collect_files_in_dir(
    dir: &Path,
    entries: &mut Vec<(PathBuf, u64, SystemTime)>,
    total_bytes: &mut u64,
) {
    let Ok(read_dir) = fs::read_dir(dir) else {
        return;
    };
    for entry in read_dir.flatten() {
        let path = entry.path();
        if !path.is_file() {
            continue;
        }
        if let Some(name) = path.file_name().and_then(|n| n.to_str()) {
            if name.contains(".tmp_") {
                continue;
            }
        }
        let Ok(meta) = entry.metadata() else {
            continue;
        };
        let len = meta.len();
        let modified = meta.modified().unwrap_or(SystemTime::UNIX_EPOCH);
        *total_bytes = total_bytes.saturating_add(len);
        entries.push((path, len, modified));
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CropKind {
    Avatar,
    Banner,
    AlbumCover,
}

impl CropKind {
    pub fn viewport_size(self) -> (f64, f64) {
        match self {
            CropKind::Avatar | CropKind::AlbumCover => (260.0, 260.0),
            CropKind::Banner => (348.0, 116.0),
        }
    }

    pub fn stage_size(self) -> (f64, f64) {
        match self {
            CropKind::Avatar | CropKind::AlbumCover => (320.0, 300.0),
            CropKind::Banner => (380.0, 220.0),
        }
    }

    pub fn output_size(self) -> (u32, u32) {
        match self {
            CropKind::Avatar => (256, 256),
            CropKind::Banner => (960, 320),
            CropKind::AlbumCover => (512, 512),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CoverCropRect {
    pub sx: u32,
    pub sy: u32,
    pub sw: u32,
    pub sh: u32,
}

/// Clamp interactive pan offsets (in CSS viewport pixels) so the scaled image always covers the crop viewport.
pub fn clamp_crop_pan(
    pan_x: f64,
    pan_y: f64,
    natural_w: f64,
    natural_h: f64,
    viewport_w: f64,
    viewport_h: f64,
    zoom: f64,
) -> (f64, f64) {
    let safe_w = natural_w.max(1.0);
    let safe_h = natural_h.max(1.0);
    let safe_vp_w = viewport_w.max(1.0);
    let safe_vp_h = viewport_h.max(1.0);
    let safe_zoom = if zoom.is_finite() { zoom.max(1.0) } else { 1.0 };

    let base_scale = (safe_vp_w / safe_w).max(safe_vp_h / safe_h);
    let disp_w = safe_w * base_scale * safe_zoom;
    let disp_h = safe_h * base_scale * safe_zoom;

    let max_x = ((disp_w - safe_vp_w) / 2.0).max(0.0);
    let max_y = ((disp_h - safe_vp_h) / 2.0).max(0.0);

    let px = if pan_x.is_finite() { pan_x } else { 0.0 };
    let py = if pan_y.is_finite() { pan_y } else { 0.0 };

    let clamped_x = px.clamp(-max_x, max_x);
    let clamped_y = py.clamp(-max_y, max_y);

    (
        if clamped_x == 0.0 { 0.0 } else { clamped_x },
        if clamped_y == 0.0 { 0.0 } else { clamped_y },
    )
}

/// Convert viewport zoom & pan offsets back into source pixel crop coordinates.
pub fn compute_interactive_crop_rect(
    natural_w: f64,
    natural_h: f64,
    viewport_w: f64,
    viewport_h: f64,
    zoom: f64,
    pan_x: f64,
    pan_y: f64,
) -> CoverCropRect {
    let safe_w = natural_w.max(1.0);
    let safe_h = natural_h.max(1.0);
    let safe_vp_w = viewport_w.max(1.0);
    let safe_vp_h = viewport_h.max(1.0);
    let safe_zoom = if zoom.is_finite() { zoom.max(1.0) } else { 1.0 };

    let (cx, cy) = clamp_crop_pan(pan_x, pan_y, safe_w, safe_h, safe_vp_w, safe_vp_h, safe_zoom);
    let base_scale = (safe_vp_w / safe_w).max(safe_vp_h / safe_h);
    let scale = base_scale * safe_zoom;
    let disp_w = safe_w * scale;
    let disp_h = safe_h * scale;

    let img_left = (safe_vp_w - disp_w) / 2.0 + cx;
    let img_top = (safe_vp_h - disp_h) / 2.0 + cy;

    let max_sx = (safe_w.round() as i64).saturating_sub(1).max(0);
    let max_sy = (safe_h.round() as i64).saturating_sub(1).max(0);
    let sx = ((-img_left / scale).round() as i64).clamp(0, max_sx) as u32;
    let sy = ((-img_top / scale).round() as i64).clamp(0, max_sy) as u32;

    let rem_w = ((safe_w.round() as i64) - sx as i64).max(1);
    let rem_h = ((safe_h.round() as i64) - sy as i64).max(1);
    let sw = ((safe_vp_w / scale).round() as i64).clamp(1, rem_w) as u32;
    let sh = ((safe_vp_h / scale).round() as i64).clamp(1, rem_h) as u32;

    CoverCropRect { sx, sy, sw, sh }
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::{ImageBuffer, Rgba};

    fn temp_cache_dir(label: &str) -> PathBuf {
        std::env::temp_dir().join(format!(
            "spytify_ferrum_test_{label}_{}",
            Uuid::new_v4().simple()
        ))
    }

    fn make_png_bytes(width: u32, height: u32, alpha: u8) -> Vec<u8> {
        let img: ImageBuffer<Rgba<u8>, Vec<u8>> = ImageBuffer::from_fn(width, height, |x, y| {
            let r = ((x * 3) % 255) as u8;
            let g = ((y * 5) % 255) as u8;
            let b = (((x + y) * 2) % 255) as u8;
            Rgba([r, g, b, alpha])
        });
        let dyn_img = DynamicImage::ImageRgba8(img);
        let mut cursor = Cursor::new(Vec::new());
        dyn_img
            .write_to(&mut cursor, ImageOutputFormat::Png)
            .expect("png encode");
        cursor.into_inner()
    }

    #[test]
    fn compresses_large_opaque_png_to_compact_jpeg() {
        let raw_png = make_png_bytes(600, 600, 255);
        let (compressed, ext) = compress_image_bytes(&raw_png, 384, 82).expect("compress ok");
        assert_eq!(ext, "jpg");
        assert!(compressed.len() < raw_png.len());
        let decoded = image::load_from_memory(&compressed).expect("decode jpeg");
        assert_eq!(decoded.dimensions(), (384, 384));
    }

    #[test]
    fn preserves_png_when_image_has_transparency() {
        let raw_png = make_png_bytes(256, 256, 128);
        let (compressed, ext) = compress_image_bytes(&raw_png, 192, 80).expect("compress ok");
        assert_eq!(ext, "png");
        let decoded = image::load_from_memory(&compressed).expect("decode png");
        assert_eq!(decoded.dimensions(), (192, 192));
    }

    #[test]
    fn decodes_base64_data_url_and_caches_binary() {
        let raw_png = make_png_bytes(100, 100, 255);
        let b64 = STANDARD.encode(&raw_png);
        let data_url = format!("data:image/png;base64,{b64}");

        let decoded = decode_data_url_image(&data_url).expect("valid data url");
        assert_eq!(decoded, raw_png);
        assert!(decode_data_url_image("https://example.com/a.jpg").is_none());

        let dir = temp_cache_dir("avatar_data_url");
        let cache = DiskMediaCache::with_root(dir.clone(), 10 * 1024 * 1024, 50).unwrap();
        let stored = cache
            .put_compressed(MediaKind::Avatar, "usr_1", &decoded)
            .expect("store avatar");
        let read_back = cache.get(MediaKind::Avatar, "usr_1").expect("disk hit");
        assert_eq!(stored, read_back);

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn disk_cache_roundtrip_lru_eviction_and_clear() {
        let dir = temp_cache_dir("lru");
        let cache = DiskMediaCache::with_root(dir.clone(), 10 * 1024 * 1024, 2).unwrap();

        let png = make_png_bytes(120, 120, 255);
        for idx in 0..4 {
            std::thread::sleep(std::time::Duration::from_millis(15));
            let key = format!("https://cdn.spytify.dev/cover_{idx}.png");
            cache
                .put_compressed(MediaKind::Cover, &key, &png)
                .expect("put ok");
        }

        let stats = cache.stats();
        assert!(stats.file_count <= 2);
        assert_eq!(stats.cover_count, stats.file_count);
        assert!(cache
            .get(MediaKind::Cover, "https://cdn.spytify.dev/cover_3.png")
            .is_some());

        let cleared = cache.clear_all().expect("clear ok");
        assert!(cleared >= 1);
        assert_eq!(cache.stats().file_count, 0);

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn formats_byte_sizes_cleanly() {
        assert_eq!(format_bytes(0), "0 B");
        assert_eq!(format_bytes(512), "512 B");
        assert_eq!(format_bytes(2048), "2.0 KB");
        assert_eq!(format_bytes(3 * 1024 * 1024), "3.0 MB");
    }

    #[test]
    fn clamps_crop_pan_within_zoomed_bounds() {
        // 1000x500 in 260x260 viewport -> baseScale = 260/500 = 0.52 -> disp 520x260
        let (px, py) = clamp_crop_pan(250.0, 40.0, 1000.0, 500.0, 260.0, 260.0, 1.0);
        assert!((px - 130.0).abs() < 0.01);
        assert!(py.abs() < 0.01);

        // Zoom 2x -> disp 1040x520 -> maxX = 390, maxY = 130
        let (px2, py2) = clamp_crop_pan(-999.0, 200.0, 1000.0, 500.0, 260.0, 260.0, 2.0);
        assert!((px2 + 390.0).abs() < 0.01);
        assert!((py2 - 130.0).abs() < 0.01);
    }

    #[test]
    fn computes_interactive_crop_rect_for_avatar_and_banner() {
        // Centered 1:1 crop on 1200x800 in 260x260 viewport -> center 800x800 at sx=200
        let av = compute_interactive_crop_rect(1200.0, 800.0, 260.0, 260.0, 1.0, 0.0, 0.0);
        assert_eq!(av, CoverCropRect { sx: 200, sy: 0, sw: 800, sh: 800 });

        // Zoomed & panned avatar stays strictly inside natural bounds
        let av_pan = compute_interactive_crop_rect(1200.0, 800.0, 260.0, 260.0, 2.0, -50.0, -40.0);
        assert!(av_pan.sx + av_pan.sw <= 1200);
        assert!(av_pan.sy + av_pan.sh <= 800);
        assert!(av_pan.sw < 800);

        // Centered 3:1 banner crop on 1200x800 in 348x116 viewport -> 1200x400 at sy=200
        let bn = compute_interactive_crop_rect(1200.0, 800.0, 348.0, 116.0, 1.0, 0.0, 0.0);
        assert_eq!(bn.sw, 1200);
        assert_eq!(bn.sh, 400);
        assert_eq!(bn.sy, 200);
    }
}
