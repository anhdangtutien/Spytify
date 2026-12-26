//! Menu của biểu tượng Spytify ở khay hệ thống Windows, vẽ theo giao diện của app.
//!
//! [`layout`] xếp chỗ, [`paint`] vẽ ra ảnh nên chạy và thử được trên mọi hệ máy.
//! Chỉ [`window`] là riêng cho Windows.

mod layout;
mod paint;
mod text;
#[cfg(windows)]
mod window;

use crate::frb_generated::StreamSink;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TrayActionDto {
    Open,
    TogglePause,
    Previous,
    Next,
    ToggleLike,
    ToggleMute,
    /// Đi kèm mức âm lượng mới trong [`TrayEventDto::volume`].
    SetVolume,
    CycleSleep,
    ToggleMiniPlayer,
    Settings,
    Quit,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct TrayEventDto {
    pub action: TrayActionDto,
    pub volume: f32,
}

/// Màu của giao diện đang dùng, dạng `0xAARRGGBB`.
#[derive(Debug, Clone, PartialEq)]
pub struct TrayPaletteDto {
    pub surface: u32,
    pub border: u32,
    pub text_primary: u32,
    pub text_secondary: u32,
    pub text_muted: u32,
    pub accent: u32,
    pub is_light: bool,
}

#[derive(Debug, Clone, PartialEq)]
pub struct TrayMenuStateDto {
    pub palette: TrayPaletteDto,
    /// `solid`, `glass` hoặc `pixel`.
    pub icon_set: String,
    pub has_track: bool,
    pub title: String,
    pub credit: String,
    pub is_playing: bool,
    pub liked: bool,
    pub volume: f32,
    pub mini_player: bool,
    /// Trạng thái hẹn giờ tắt, đã theo ngôn ngữ của app.
    pub sleep_label: String,
    pub sleep_on: bool,
}

/// Ảnh bìa vuông dạng RGBA.
#[derive(Debug, Clone, PartialEq)]
pub struct TrayCoverDto {
    pub side: u32,
    pub rgba: Vec<u8>,
}

/// Có dùng được menu tự vẽ hay không. Khi đang bật trình đọc màn hình thì dùng
/// menu của Windows, vì menu tự vẽ không đọc lên được.
pub fn available() -> bool {
    #[cfg(windows)]
    return !window::screen_reader_running();
    #[cfg(not(windows))]
    false
}

/// Mở menu cạnh con trỏ chuột. `events` đóng lại khi menu đóng.
pub fn open(state: TrayMenuStateDto, events: StreamSink<TrayEventDto>) {
    #[cfg(windows)]
    window::open(state, move |event| {
        let _ = events.add(event);
    });
    #[cfg(not(windows))]
    drop((state, events));
}

/// Vẽ lại menu đang mở theo trạng thái mới. Không làm gì khi menu đã đóng.
pub fn update(state: TrayMenuStateDto) {
    #[cfg(windows)]
    window::update(state);
    #[cfg(not(windows))]
    drop(state);
}

/// Đổi ảnh bìa của menu đang mở, `None` khi bài không có ảnh.
pub fn set_cover(cover: Option<TrayCoverDto>) {
    let cover = cover.filter(|c| c.side > 0 && c.rgba.len() == (c.side * c.side * 4) as usize);
    #[cfg(windows)]
    window::set_cover(cover);
    #[cfg(not(windows))]
    drop(cover);
}

#[cfg(test)]
mod tests;
