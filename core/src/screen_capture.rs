//! Cross-module desktop screen capture for SpyJam live screen sharing.
//!
//! Uses direct Win32 GDI / User32 calls (`user32` / `gdi32`) with zero extra crates
//! and encodes frames as standard 24-bit BMP buffers for fast decoding
//! in Flutter (`Image.memory(..., gaplessPlayback: true)`).

use crate::i18n::tr;
use crate::tr_format;

const BMP_FILE_HEADER_LEN: usize = 14;
const BMP_INFO_HEADER_LEN: usize = 40;
const BMP_TOTAL_HEADER_LEN: usize = BMP_FILE_HEADER_LEN + BMP_INFO_HEADER_LEN;
const PRIMARY_SCREEN_ID: &str = "screen:0";
const MAX_ENUMERATED_WINDOWS: usize = 24;

#[derive(Debug, Clone, serde::Serialize, serde::Deserialize)]
pub struct ScreenShareSourceDto {
    pub id: String,
    pub title: String,
    pub kind: String,
}

/// Computes scaled dimensions preserving aspect ratio, clamped to `[320, 1920]`
/// and rounded down to an even width (minimum 2x2).
pub fn scaled_dimensions(src_w: u32, src_h: u32, max_width: u32) -> (u32, u32) {
    let safe_src_w = src_w.max(2);
    let safe_src_h = src_h.max(2);
    let clamped_max = max_width.clamp(320, 1920);

    let (dst_w, dst_h) = if safe_src_w <= clamped_max {
        (safe_src_w, safe_src_h)
    } else {
        let w = clamped_max;
        let h = ((safe_src_h as u64 * w as u64) / safe_src_w as u64) as u32;
        (w, h)
    };

    ((dst_w & !1).max(2), dst_h.max(2))
}

/// Computes the 4-byte-aligned row stride for a 24-bit BGR BMP image.
pub fn bmp_row_stride(width: u32) -> usize {
    ((width as usize) * 3 + 3) & !3
}

/// Wraps raw bottom-up 24-bit BGR pixel bytes in a valid 54-byte Windows BMP header.
pub fn build_bmp_24(width: u32, height: u32, pixels: &[u8]) -> Result<Vec<u8>, String> {
    let stride = bmp_row_stride(width);
    let expected_len = stride
        .checked_mul(height as usize)
        .ok_or_else(|| tr("Kích thước ảnh chụp màn hình vượt giới hạn.", "The screen capture is too large.").to_string())?;
    if pixels.len() != expected_len {
        return Err(tr_format!(
            "Kích thước pixel không khớp: nhận {} byte, cần {} byte.", "Pixel data size mismatch: got {} bytes, need {} bytes.",
            pixels.len(),
            expected_len
        ));
    }

    let file_size = BMP_TOTAL_HEADER_LEN
        .checked_add(expected_len)
        .ok_or_else(|| tr("Dung lượng file BMP vượt giới hạn.", "The BMP file is too large.").to_string())?;
    if file_size > u32::MAX as usize {
        return Err(tr("Dung lượng file BMP vượt quá 4GB.", "The BMP file is larger than 4 GB.").to_string());
    }

    let mut out = Vec::with_capacity(file_size);

    // BITMAPFILEHEADER (14 bytes)
    out.extend_from_slice(b"BM");
    out.extend_from_slice(&(file_size as u32).to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes()); // bfReserved1
    out.extend_from_slice(&0u16.to_le_bytes()); // bfReserved2
    out.extend_from_slice(&(BMP_TOTAL_HEADER_LEN as u32).to_le_bytes()); // bfOffBits

    // BITMAPINFOHEADER (40 bytes)
    out.extend_from_slice(&(BMP_INFO_HEADER_LEN as u32).to_le_bytes()); // biSize
    out.extend_from_slice(&(width as i32).to_le_bytes()); // biWidth
    out.extend_from_slice(&(height as i32).to_le_bytes()); // biHeight (positive = bottom-up)
    out.extend_from_slice(&1u16.to_le_bytes()); // biPlanes
    out.extend_from_slice(&24u16.to_le_bytes()); // biBitCount
    out.extend_from_slice(&0u32.to_le_bytes()); // biCompression (BI_RGB)
    out.extend_from_slice(&(expected_len as u32).to_le_bytes()); // biSizeImage
    out.extend_from_slice(&0i32.to_le_bytes()); // biXPelsPerMeter
    out.extend_from_slice(&0i32.to_le_bytes()); // biYPelsPerMeter
    out.extend_from_slice(&0u32.to_le_bytes()); // biClrUsed
    out.extend_from_slice(&0u32.to_le_bytes()); // biClrImportant

    out.extend_from_slice(pixels);
    Ok(out)
}

fn primary_screen_source() -> ScreenShareSourceDto {
    ScreenShareSourceDto {
        id: PRIMARY_SCREEN_ID.to_string(),
        title: tr("Toàn màn hình (Màn hình chính)", "Entire screen (main display)").to_string(),
        kind: "screen".to_string(),
    }
}

/// Lists available screen share sources: primary desktop first, followed by up to 24
/// visible non-minimized top-level windows on Windows.
#[cfg(windows)]
pub fn list_screen_share_sources() -> Vec<ScreenShareSourceDto> {
    use std::ffi::c_void;

    #[repr(C)]
    struct Rect {
        left: i32,
        top: i32,
        right: i32,
        bottom: i32,
    }

    #[link(name = "user32")]
    extern "system" {
        fn EnumWindows(
            lp_enum_func: unsafe extern "system" fn(*mut c_void, isize) -> i32,
            l_param: isize,
        ) -> i32;
        fn IsWindowVisible(hwnd: *mut c_void) -> i32;
        fn IsIconic(hwnd: *mut c_void) -> i32;
        fn GetWindowTextLengthW(hwnd: *mut c_void) -> i32;
        fn GetWindowTextW(hwnd: *mut c_void, lp_string: *mut u16, n_max_count: i32) -> i32;
        fn GetWindowRect(hwnd: *mut c_void, lp_rect: *mut Rect) -> i32;
    }

    unsafe extern "system" fn enum_proc(hwnd: *mut c_void, l_param: isize) -> i32 {
        let out = &mut *(l_param as *mut Vec<ScreenShareSourceDto>);
        if out.len() >= MAX_ENUMERATED_WINDOWS + 1 {
            return 0;
        }
        if IsWindowVisible(hwnd) == 0 || IsIconic(hwnd) != 0 {
            return 1;
        }
        let title_len = GetWindowTextLengthW(hwnd);
        if title_len <= 0 {
            return 1;
        }
        let mut rect = Rect {
            left: 0,
            top: 0,
            right: 0,
            bottom: 0,
        };
        if GetWindowRect(hwnd, &mut rect) == 0 {
            return 1;
        }
        let w = rect.right - rect.left;
        let h = rect.bottom - rect.top;
        if w < 120 || h < 80 {
            return 1;
        }
        let mut buf = vec![0u16; (title_len as usize) + 1];
        let copied = GetWindowTextW(hwnd, buf.as_mut_ptr(), buf.len() as i32);
        if copied <= 0 {
            return 1;
        }
        let title = String::from_utf16_lossy(&buf[..copied as usize])
            .trim()
            .to_string();
        if title.is_empty() {
            return 1;
        }
        out.push(ScreenShareSourceDto {
            id: format!("hwnd:{}", hwnd as isize),
            title,
            kind: "window".to_string(),
        });
        1
    }

    let mut sources = vec![primary_screen_source()];
    unsafe {
        EnumWindows(enum_proc, (&mut sources as *mut Vec<ScreenShareSourceDto>) as isize);
    }
    sources
}

#[cfg(not(windows))]
pub fn list_screen_share_sources() -> Vec<ScreenShareSourceDto> {
    vec![primary_screen_source()]
}

/// Captures the primary desktop or a specific window (`source_id = Some("hwnd:...")`),
/// scaled to `max_width` (clamped 320..=1920) and encoded as a 24-bit BMP.
#[cfg(windows)]
pub fn capture_screen_frame(
    max_width: u32,
    source_id: Option<String>,
) -> Result<Vec<u8>, String> {
    use std::ffi::c_void;
    use std::ptr;

    const SM_CXSCREEN: i32 = 0;
    const SM_CYSCREEN: i32 = 1;
    const HALFTONE: i32 = 4;
    const SRCCOPY: u32 = 0x00CC_0020;
    const BI_RGB: u32 = 0;
    const DIB_RGB_COLORS: u32 = 0;
    const PW_RENDERFULLCONTENT: u32 = 2;

    #[repr(C)]
    struct Rect {
        left: i32,
        top: i32,
        right: i32,
        bottom: i32,
    }

    #[repr(C)]
    struct BitmapInfoHeader {
        bi_size: u32,
        bi_width: i32,
        bi_height: i32,
        bi_planes: u16,
        bi_bit_count: u16,
        bi_compression: u32,
        bi_size_image: u32,
        bi_x_pels_per_meter: i32,
        bi_y_pels_per_meter: i32,
        bi_clr_used: u32,
        bi_clr_important: u32,
    }

    #[repr(C)]
    struct BitmapInfo {
        bmi_header: BitmapInfoHeader,
        bmi_colors: [u32; 1],
    }

    #[link(name = "user32")]
    extern "system" {
        fn GetDC(hwnd: *mut c_void) -> *mut c_void;
        fn ReleaseDC(hwnd: *mut c_void, hdc: *mut c_void) -> i32;
        fn GetSystemMetrics(index: i32) -> i32;
        fn IsWindowVisible(hwnd: *mut c_void) -> i32;
        fn GetWindowRect(hwnd: *mut c_void, lp_rect: *mut Rect) -> i32;
        fn PrintWindow(hwnd: *mut c_void, hdc_blt: *mut c_void, n_flags: u32) -> i32;
    }

    #[link(name = "gdi32")]
    extern "system" {
        fn CreateCompatibleDC(hdc: *mut c_void) -> *mut c_void;
        fn DeleteDC(hdc: *mut c_void) -> i32;
        fn CreateCompatibleBitmap(hdc: *mut c_void, cx: i32, cy: i32) -> *mut c_void;
        fn SelectObject(hdc: *mut c_void, h: *mut c_void) -> *mut c_void;
        fn DeleteObject(ho: *mut c_void) -> i32;
        fn SetStretchBltMode(hdc: *mut c_void, mode: i32) -> i32;
        fn StretchBlt(
            hdc_dest: *mut c_void,
            x_dest: i32,
            y_dest: i32,
            w_dest: i32,
            h_dest: i32,
            hdc_src: *mut c_void,
            x_src: i32,
            y_src: i32,
            w_src: i32,
            h_src: i32,
            rop: u32,
        ) -> i32;
        fn GetDIBits(
            hdc: *mut c_void,
            hbm: *mut c_void,
            start: u32,
            lines: u32,
            bits: *mut c_void,
            bmi: *mut BitmapInfo,
            usage: u32,
        ) -> i32;
    }

    struct DcGuard {
        screen_dc: *mut c_void,
        mem_dc: *mut c_void,
        bitmap: *mut c_void,
        old_obj: *mut c_void,
    }

    impl Drop for DcGuard {
        fn drop(&mut self) {
            unsafe {
                if !self.mem_dc.is_null() && !self.old_obj.is_null() {
                    SelectObject(self.mem_dc, self.old_obj);
                }
                if !self.bitmap.is_null() {
                    DeleteObject(self.bitmap);
                }
                if !self.mem_dc.is_null() {
                    DeleteDC(self.mem_dc);
                }
                if !self.screen_dc.is_null() {
                    ReleaseDC(ptr::null_mut(), self.screen_dc);
                }
            }
        }
    }

    let window_hwnd: Option<*mut c_void> = source_id
        .as_deref()
        .map(str::trim)
        .and_then(|s| s.strip_prefix("hwnd:"))
        .and_then(|num| num.parse::<isize>().ok())
        .filter(|val| *val != 0)
        .map(|val| val as *mut c_void);

    unsafe {
        let screen_dc = GetDC(ptr::null_mut());
        if screen_dc.is_null() {
            return Err(tr("Không thể mở Desktop DC để chụp màn hình.", "Couldn't access the desktop to capture it.").to_string());
        }
        let mut guard = DcGuard {
            screen_dc,
            mem_dc: ptr::null_mut(),
            bitmap: ptr::null_mut(),
            old_obj: ptr::null_mut(),
        };

        let (src_x, src_y, src_w, src_h, is_window) = if let Some(hwnd) = window_hwnd {
            if IsWindowVisible(hwnd) == 0 {
                return Err(tr("Cửa sổ được chọn không còn hiển thị.", "The selected window is no longer visible.").to_string());
            }
            let mut rect = Rect {
                left: 0,
                top: 0,
                right: 0,
                bottom: 0,
            };
            if GetWindowRect(hwnd, &mut rect) == 0 {
                return Err(tr("Không lấy được kích thước cửa sổ đã chọn.", "Couldn't get the size of the selected window.").to_string());
            }
            let w = rect.right - rect.left;
            let h = rect.bottom - rect.top;
            if w <= 0 || h <= 0 {
                return Err(tr("Cửa sổ được chọn đang bị thu nhỏ hoặc có kích thước 0.", "The selected window is minimized.").to_string());
            }
            (rect.left, rect.top, w, h, true)
        } else {
            let w = GetSystemMetrics(SM_CXSCREEN);
            let h = GetSystemMetrics(SM_CYSCREEN);
            if w <= 0 || h <= 0 {
                return Err(tr("Không lấy được kích thước màn hình desktop.", "Couldn't get the screen size.").to_string());
            }
            (0, 0, w, h, false)
        };

        let (dst_w, dst_h) = scaled_dimensions(src_w as u32, src_h as u32, max_width);
        let stride = bmp_row_stride(dst_w);
        let pixel_len = stride
            .checked_mul(dst_h as usize)
            .ok_or_else(|| tr("Kích thước ảnh chụp màn hình vượt giới hạn.", "The screen capture is too large.").to_string())?;

        let mem_dc = CreateCompatibleDC(screen_dc);
        if mem_dc.is_null() {
            return Err(tr("Không thể tạo Compatible DC.", "Couldn't prepare the screen capture.").to_string());
        }
        guard.mem_dc = mem_dc;

        let bitmap = CreateCompatibleBitmap(screen_dc, dst_w as i32, dst_h as i32);
        if bitmap.is_null() {
            return Err(tr("Không thể tạo bitmap chụp màn hình.", "Couldn't create the screen capture image.").to_string());
        }
        guard.bitmap = bitmap;

        let old_obj = SelectObject(mem_dc, bitmap);
        if old_obj.is_null() {
            return Err(tr("Không thể chọn bitmap vào DC.", "Couldn't set up the screen capture image.").to_string());
        }
        guard.old_obj = old_obj;

        SetStretchBltMode(mem_dc, HALFTONE);

        let mut blt_done = false;
        if is_window {
            if let Some(hwnd) = window_hwnd {
                let mut full_guard = DcGuard {
                    screen_dc: ptr::null_mut(),
                    mem_dc: CreateCompatibleDC(screen_dc),
                    bitmap: ptr::null_mut(),
                    old_obj: ptr::null_mut(),
                };
                if !full_guard.mem_dc.is_null() {
                    let full_bmp = CreateCompatibleBitmap(screen_dc, src_w, src_h);
                    if !full_bmp.is_null() {
                        full_guard.bitmap = full_bmp;
                        let full_old = SelectObject(full_guard.mem_dc, full_bmp);
                        if !full_old.is_null() {
                            full_guard.old_obj = full_old;
                            if PrintWindow(hwnd, full_guard.mem_dc, PW_RENDERFULLCONTENT) != 0 {
                                let ok = StretchBlt(
                                    mem_dc,
                                    0,
                                    0,
                                    dst_w as i32,
                                    dst_h as i32,
                                    full_guard.mem_dc,
                                    0,
                                    0,
                                    src_w,
                                    src_h,
                                    SRCCOPY,
                                );
                                blt_done = ok != 0;
                            }
                        }
                    }
                }
            }
        }

        if !blt_done {
            let ok = StretchBlt(
                mem_dc,
                0,
                0,
                dst_w as i32,
                dst_h as i32,
                screen_dc,
                src_x,
                src_y,
                src_w,
                src_h,
                SRCCOPY,
            );
            if ok == 0 {
                return Err(tr("Sao chép hình ảnh màn hình (StretchBlt) thất bại.", "Couldn't copy the screen image.").to_string());
            }
        }

        let mut bmi = BitmapInfo {
            bmi_header: BitmapInfoHeader {
                bi_size: BMP_INFO_HEADER_LEN as u32,
                bi_width: dst_w as i32,
                bi_height: dst_h as i32,
                bi_planes: 1,
                bi_bit_count: 24,
                bi_compression: BI_RGB,
                bi_size_image: pixel_len as u32,
                bi_x_pels_per_meter: 0,
                bi_y_pels_per_meter: 0,
                bi_clr_used: 0,
                bi_clr_important: 0,
            },
            bmi_colors: [0],
        };

        let mut pixels = vec![0u8; pixel_len];
        let lines = GetDIBits(
            mem_dc,
            bitmap,
            0,
            dst_h,
            pixels.as_mut_ptr() as *mut c_void,
            &mut bmi,
            DIB_RGB_COLORS,
        );
        if lines == 0 {
            return Err(tr("Đọc dữ liệu pixel màn hình (GetDIBits) thất bại.", "Couldn't read the screen image.").to_string());
        }

        build_bmp_24(dst_w, dst_h, &pixels)
    }
}

#[cfg(not(windows))]
pub fn capture_screen_frame(
    _max_width: u32,
    _source_id: Option<String>,
) -> Result<Vec<u8>, String> {
    Err(tr("Chia sẻ màn hình chỉ hỗ trợ trên Windows.", "Screen sharing is only available on Windows.").to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn builds_valid_24bit_bmp_header() {
        let (w, h) = (3u32, 2u32);
        let stride = bmp_row_stride(w);
        assert_eq!(stride, 12); // 3 * 3 = 9, aligned to 4 -> 12
        let pixels = vec![0xABu8; stride * h as usize];
        let bmp = build_bmp_24(w, h, &pixels).expect("valid bmp");

        assert_eq!(&bmp[0..2], b"BM");
        let file_size = u32::from_le_bytes(bmp[2..6].try_into().unwrap()) as usize;
        assert_eq!(file_size, 54 + pixels.len());
        assert_eq!(bmp.len(), file_size);
        let off_bits = u32::from_le_bytes(bmp[10..14].try_into().unwrap());
        assert_eq!(off_bits, 54);
        let header_size = u32::from_le_bytes(bmp[14..18].try_into().unwrap());
        assert_eq!(header_size, 40);
        let out_w = i32::from_le_bytes(bmp[18..22].try_into().unwrap());
        let out_h = i32::from_le_bytes(bmp[22..26].try_into().unwrap());
        let bpp = u16::from_le_bytes(bmp[28..30].try_into().unwrap());
        let compression = u32::from_le_bytes(bmp[30..34].try_into().unwrap());
        assert_eq!((out_w, out_h, bpp, compression), (3, 2, 24, 0));
    }

    #[test]
    fn scales_dimensions_preserving_aspect_and_clamping() {
        assert_eq!(scaled_dimensions(1920, 1080, 960), (960, 540));
        assert_eq!(scaled_dimensions(1920, 1080, 100), (320, 180));
        assert_eq!(scaled_dimensions(1920, 1080, 4000), (1920, 1080));
        assert_eq!(scaled_dimensions(801, 600, 960), (800, 600));
    }

    #[test]
    fn lists_primary_screen_first() {
        let sources = list_screen_share_sources();
        assert!(!sources.is_empty());
        assert_eq!(sources[0].id, "screen:0");
        assert_eq!(sources[0].kind, "screen");
    }

    #[cfg(windows)]
    #[test]
    fn captures_desktop_frame_when_available() {
        match capture_screen_frame(640, None) {
            Ok(bytes) => {
                assert!(bytes.len() > BMP_TOTAL_HEADER_LEN);
                assert_eq!(&bytes[0..2], b"BM");
                let w = i32::from_le_bytes(bytes[18..22].try_into().unwrap());
                let h = i32::from_le_bytes(bytes[22..26].try_into().unwrap());
                assert!(w >= 2 && w <= 640);
                assert!(h >= 2);
            }
            Err(err) => {
                // Headless CI / non-interactive desktop sessions may reject StretchBlt or GetDC.
                assert!(!err.is_empty());
            }
        }
    }
}
