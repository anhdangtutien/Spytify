//! Ngôn ngữ của các thông báo do lõi app trả về.

use std::sync::atomic::{AtomicBool, Ordering};

static VIETNAMESE: AtomicBool = AtomicBool::new(false);

/// Đổi theo ngôn ngữ trong cài đặt, mỗi khi cài đặt được đọc hoặc lưu.
pub fn set_locale(locale: &str) {
    VIETNAMESE.store(locale.trim().eq_ignore_ascii_case("vi"), Ordering::Relaxed);
}

pub fn is_vietnamese() -> bool {
    VIETNAMESE.load(Ordering::Relaxed)
}

/// Chọn câu theo ngôn ngữ đang dùng, tiếng Anh là mặc định.
pub fn tr(vi: &'static str, en: &'static str) -> &'static str {
    if is_vietnamese() {
        vi
    } else {
        en
    }
}

/// Như [`tr`] cho câu có chèn giá trị: `tr_format!("Lỗi: {e}", "Error: {e}")`.
#[macro_export]
macro_rules! tr_format {
    ($vi:literal, $en:literal $(, $arg:expr)* $(,)?) => {
        if $crate::i18n::is_vietnamese() {
            format!($vi $(, $arg)*)
        } else {
            format!($en $(, $arg)*)
        }
    };
}
