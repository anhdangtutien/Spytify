//! Cửa sổ nổi của menu trên Windows. Mỗi lần mở, menu chạy trong một luồng riêng
//! rồi tự dọn khi đóng, nên lúc không dùng thì không tốn bộ nhớ.

use super::layout::{volume_at, Area, Layout, Target, SHADOW};
use super::paint::{frame_size, paint, Cover, Frame};
use super::text::Fonts;
use super::{TrayActionDto, TrayCoverDto, TrayEventDto, TrayMenuStateDto};
use std::cell::{Cell, RefCell};
use std::path::PathBuf;
use std::ptr::{null, null_mut};
use std::sync::{Mutex, MutexGuard, PoisonError};
use tiny_skia::Pixmap;
use windows_sys::Win32::Foundation::{HWND, LPARAM, LRESULT, POINT, RECT, SIZE, WPARAM};
use windows_sys::Win32::Graphics::Gdi::{
    CreateCompatibleDC, CreateDIBSection, DeleteDC, DeleteObject, GetMonitorInfoW,
    MonitorFromPoint, SelectObject, AC_SRC_ALPHA, AC_SRC_OVER, BITMAPINFO, BITMAPINFOHEADER,
    BI_RGB, BLENDFUNCTION, DIB_RGB_COLORS, MONITORINFO, MONITOR_DEFAULTTONEAREST,
};
use windows_sys::Win32::System::LibraryLoader::GetModuleHandleW;
use windows_sys::Win32::UI::Controls::WM_MOUSELEAVE;
use windows_sys::Win32::UI::HiDpi::{GetDpiForMonitor, MDT_EFFECTIVE_DPI};
use windows_sys::Win32::UI::Input::KeyboardAndMouse::{
    GetAsyncKeyState, GetKeyState, ReleaseCapture, SetCapture, TrackMouseEvent, TME_LEAVE,
    TRACKMOUSEEVENT, VK_DOWN, VK_ESCAPE, VK_LBUTTON, VK_LEFT, VK_RBUTTON, VK_RETURN, VK_RIGHT, VK_SHIFT, VK_SPACE, VK_TAB, VK_UP,
};
use windows_sys::Win32::UI::WindowsAndMessaging::*;

const STATE_CHANGED: u32 = WM_APP + 1;
const FOCUS_TIMER: usize = 1;
const VOLUME_STEP: f32 = 0.05;
/// Khoảng cách tối thiểu tới mép vùng làm việc của màn hình.
const SCREEN_MARGIN: i32 = 4;

/// Phần dùng chung giữa luồng của menu và luồng gọi từ app.
struct Shared {
    /// Cửa sổ đang mở, 0 khi menu đã đóng.
    window: isize,
    /// Tăng mỗi lần mở, để menu cũ đóng muộn không xóa nhầm menu mới.
    generation: u64,
    state: Option<TrayMenuStateDto>,
    cover: Option<TrayCoverDto>,
    cover_changed: bool,
}

static SHARED: Mutex<Shared> = Mutex::new(Shared {
    window: 0,
    generation: 0,
    state: None,
    cover: None,
    cover_changed: false,
});

fn shared() -> MutexGuard<'static, Shared> {
    SHARED.lock().unwrap_or_else(PoisonError::into_inner)
}

pub fn screen_reader_running() -> bool {
    let mut running = 0i32;
    let asked = unsafe {
        SystemParametersInfoW(SPI_GETSCREENREADER, 0, (&raw mut running).cast(), 0)
    };
    asked != 0 && running != 0
}

pub fn open(state: TrayMenuStateDto, emit: impl Fn(TrayEventDto) + Send + 'static) {
    let generation = {
        let mut shared = shared();
        close_window(shared.window);
        shared.window = 0;
        shared.generation += 1;
        shared.state = None;
        shared.cover = None;
        shared.cover_changed = false;
        shared.generation
    };
    std::thread::spawn(move || {
        run(state, Box::new(emit), generation);
        let mut shared = shared();
        if shared.generation == generation {
            shared.window = 0;
            shared.cover = None;
        }
    });
}

pub fn update(state: TrayMenuStateDto) {
    let mut shared = shared();
    shared.state = Some(state);
    notify(shared.window);
}

pub fn set_cover(cover: Option<TrayCoverDto>) {
    let mut shared = shared();
    shared.cover = cover;
    shared.cover_changed = true;
    notify(shared.window);
}

fn notify(window: isize) {
    if window != 0 {
        unsafe { PostMessageW(window as HWND, STATE_CHANGED, 0, 0) };
    }
}

fn close_window(window: isize) {
    if window != 0 {
        unsafe { PostMessageW(window as HWND, WM_CLOSE, 0, 0) };
    }
}

struct Menu {
    window: HWND,
    state: TrayMenuStateDto,
    layout: Layout,
    fonts: Fonts,
    logo: Option<Pixmap>,
    cover: Option<Cover>,
    emit: Box<dyn Fn(TrayEventDto)>,
    scale: f32,
    /// Góc trên trái của cửa sổ, và cạnh dưới cần giữ yên khi menu đổi chiều cao.
    left: i32,
    top: i32,
    grows_up: bool,
    hover: Option<Target>,
    pressed: Option<Target>,
    keyboard: bool,
}

thread_local! {
    static MENU: RefCell<Option<Menu>> = const { RefCell::new(None) };
    /// Cửa sổ có tiêu điểm lúc menu vừa mở, thường chính là menu.
    static FOREGROUND: Cell<HWND> = const { Cell::new(null_mut()) };
}

fn wide(text: &str) -> Vec<u16> {
    text.encode_utf16().chain([0]).collect()
}

fn assets_dir() -> Option<PathBuf> {
    let exe = std::env::current_exe().ok()?;
    Some(exe.parent()?.join("data/flutter_assets/assets"))
}

fn system_fonts_dir() -> PathBuf {
    let windows = std::env::var_os("SystemRoot").unwrap_or_else(|| r"C:\Windows".into());
    PathBuf::from(windows).join("Fonts")
}

fn run(state: TrayMenuStateDto, emit: Box<dyn Fn(TrayEventDto)>, generation: u64) {
    let Some(assets) = assets_dir() else { return };
    let Some(fonts) = Fonts::load(&assets.join("fonts"), system_fonts_dir(), &state.icon_set)
    else {
        return;
    };
    let logo = Pixmap::load_png(assets.join("icons/spytify_mark.png")).ok();

    let mut cursor = POINT { x: 0, y: 0 };
    let mut info = MONITORINFO {
        cbSize: size_of::<MONITORINFO>() as u32,
        ..Default::default()
    };
    let (mut dpi, mut dpi_y) = (96, 96);
    unsafe {
        GetCursorPos(&mut cursor);
        let monitor = MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
        GetMonitorInfoW(monitor, &mut info);
        GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &mut dpi, &mut dpi_y);
    }
    let scale = dpi as f32 / 96.0;
    let layout = Layout::new(&state);
    let size = frame_size(&layout, scale);
    let (left, top, grows_up) = place(cursor, info.rcWork, size, (SHADOW * scale) as i32);

    let class = wide("SpytifyTrayMenu");
    let title = wide("Spytify menu");
    let window = unsafe {
        let instance = GetModuleHandleW(null());
        // Lần mở sau lớp cửa sổ đã có sẵn, đăng ký lại thất bại cũng không sao.
        RegisterClassW(&WNDCLASSW {
            lpfnWndProc: Some(window_proc),
            hInstance: instance,
            hCursor: LoadCursorW(null_mut(), IDC_ARROW),
            lpszClassName: class.as_ptr(),
            ..Default::default()
        });
        CreateWindowExW(
            WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TOPMOST,
            class.as_ptr(),
            title.as_ptr(),
            WS_POPUP,
            left,
            top,
            size.0 as i32,
            size.1 as i32,
            null_mut(),
            null_mut(),
            instance,
            null(),
        )
    };
    if window.is_null() {
        return;
    }

    let mut menu = Menu {
        window,
        state,
        layout,
        fonts,
        logo,
        cover: None,
        emit,
        scale,
        left,
        top,
        grows_up,
        hover: None,
        pressed: None,
        keyboard: false,
    };
    menu.render();
    MENU.set(Some(menu));

    let current = {
        let mut shared = shared();
        let current = shared.generation == generation;
        if current {
            shared.window = window as isize;
            // Trạng thái có thể đã đổi trong lúc cửa sổ đang được tạo.
            notify(shared.window);
        }
        current
    };
    if current {
        unsafe {
            ShowWindow(window, SW_SHOW);
            SetForegroundWindow(window);
            SetTimer(window, FOCUS_TIMER, 100, None);
            FOREGROUND.set(GetForegroundWindow());
            let mut message = MSG::default();
            while GetMessageW(&mut message, null_mut(), 0, 0) > 0 {
                DispatchMessageW(&message);
            }
        }
    }
    // Lấy menu ra trước, vì đóng cửa sổ sẽ gọi lại `window_proc`.
    let menu = MENU.take();
    unsafe { DestroyWindow(window) };
    drop(menu);
}

/// Đặt menu cạnh con trỏ, nằm trọn trong vùng làm việc. Trả về góc trên trái của
/// cửa sổ (gồm bóng) và menu có mọc lên phía trên con trỏ hay không.
fn place(cursor: POINT, work: RECT, size: (u32, u32), shadow: i32) -> (i32, i32, bool) {
    let (width, height) = (size.0 as i32 - shadow * 2, size.1 as i32 - shadow * 2);
    let fit = |at: i32, length: i32, low: i32, high: i32| {
        at.min(high - SCREEN_MARGIN - length).max(low + SCREEN_MARGIN)
    };
    let grows_up = cursor.y > (work.top + work.bottom) / 2;
    let top = if grows_up { cursor.y - height } else { cursor.y };
    (
        fit(cursor.x - width / 2, width, work.left, work.right) - shadow,
        fit(top, height, work.top, work.bottom) - shadow,
        grows_up,
    )
}

impl Menu {
    fn render(&mut self) {
        let frame = Frame {
            state: &self.state,
            layout: &self.layout,
            cover: self.cover.as_ref(),
            logo: self.logo.as_ref(),
            fonts: &self.fonts,
            hover: self.hover,
            pressed: self.pressed.is_some() && self.pressed == self.hover,
            focus_ring: self.keyboard,
            scale: self.scale,
        };
        if let Some(image) = paint(&frame) {
            present(self.window, POINT { x: self.left, y: self.top }, &image);
        }
    }

    fn apply_shared(&mut self) {
        let (state, cover) = {
            let mut shared = shared();
            let cover = std::mem::take(&mut shared.cover_changed).then(|| shared.cover.take());
            (shared.state.take(), cover)
        };
        if state.is_none() && cover.is_none() {
            return;
        }
        if let Some(cover) = cover {
            self.cover = cover.as_ref().and_then(Cover::new);
        }
        if let Some(mut state) = state {
            if self.pressed == Some(Target::Volume) {
                // Đang kéo thì theo tay người dùng, không theo số báo về muộn.
                state.volume = self.state.volume;
            }
            if state != self.state {
                self.state = state;
                self.relayout();
            } else if self.cover.is_none() {
                return;
            }
        }
        self.render();
    }

    fn relayout(&mut self) {
        let before = frame_size(&self.layout, self.scale).1 as i32;
        self.layout = Layout::new(&self.state);
        if self.grows_up {
            self.top += before - frame_size(&self.layout, self.scale).1 as i32;
        }
        let exists = |target: &Target| self.layout.area(*target).is_some();
        self.hover = self.hover.filter(exists);
        self.pressed = self.pressed.filter(exists);
    }

    /// Đổi tọa độ chuột trong cửa sổ sang tọa độ của bảng.
    fn point(&self, lparam: LPARAM) -> (f32, f32) {
        let x = (lparam & 0xFFFF) as i16 as f32;
        let y = (lparam >> 16 & 0xFFFF) as i16 as f32;
        (x / self.scale - SHADOW, y / self.scale - SHADOW)
    }

    fn set_hover(&mut self, hover: Option<Target>, keyboard: bool) {
        if self.hover != hover || self.keyboard != keyboard {
            self.hover = hover;
            self.keyboard = keyboard;
            self.render();
        }
    }

    fn mouse_moved(&mut self, (x, y): (f32, f32)) {
        if self.pressed == Some(Target::Volume) {
            self.drag_volume(x);
            return;
        }
        self.set_hover(self.layout.hit(x, y), false);
    }

    fn mouse_down(&mut self, (x, y): (f32, f32)) {
        self.keyboard = false;
        self.pressed = self.layout.hit(x, y);
        self.hover = self.pressed;
        if self.pressed == Some(Target::Volume) {
            self.drag_volume(x);
        }
        self.render();
    }

    fn mouse_up(&mut self, (x, y): (f32, f32)) {
        let pressed = self.pressed.take();
        let target = self.layout.hit(x, y);
        self.hover = target;
        self.render();
        if let Some(target) = target.filter(|t| pressed == Some(*t) && *t != Target::Volume) {
            self.activate(target);
        }
    }

    fn drag_volume(&mut self, x: f32) {
        if let Some(area) = self.layout.area(Target::Volume) {
            self.set_volume(volume_at(area, x));
        }
    }

    fn set_volume(&mut self, volume: f32) {
        let volume = volume.clamp(0.0, 1.0);
        if self.state.has_track && self.state.volume != volume {
            self.state.volume = volume;
            self.send(TrayActionDto::SetVolume);
            self.render();
        }
    }

    fn activate(&self, target: Target) {
        self.send(target.action());
        if target.closes_menu() {
            unsafe { PostQuitMessage(0) };
        }
    }

    fn send(&self, action: TrayActionDto) {
        (self.emit)(TrayEventDto { action, volume: self.state.volume });
    }

    fn key(&mut self, key: u16) {
        let forward = match key {
            VK_ESCAPE => return unsafe { PostQuitMessage(0) },
            VK_RETURN | VK_SPACE => {
                match self.hover {
                    Some(Target::Volume) | None => {}
                    Some(target) => self.activate(target),
                }
                return;
            }
            VK_LEFT | VK_RIGHT if self.hover == Some(Target::Volume) => {
                let step = if key == VK_LEFT { -VOLUME_STEP } else { VOLUME_STEP };
                return self.set_volume(self.state.volume + step);
            }
            VK_DOWN | VK_RIGHT => true,
            VK_UP | VK_LEFT => false,
            VK_TAB => unsafe { GetKeyState(VK_SHIFT as i32) >= 0 },
            _ => return,
        };
        self.set_hover(Some(self.layout.step(self.hover, forward)), true);
    }

    fn is_outside(&self, (x, y): (f32, f32)) -> bool {
        let w = super::layout::PANEL_WIDTH;
        !Area { x: 0.0, y: 0.0, w, h: self.layout.height }.contains(x, y)
    }
}

unsafe extern "system" fn window_proc(
    window: HWND,
    message: u32,
    wparam: WPARAM,
    lparam: LPARAM,
) -> LRESULT {
    let handled = match message {
        WM_CLOSE => {
            unsafe { PostQuitMessage(0) };
            true
        }
        // Bấm ra ngoài menu.
        WM_ACTIVATE if wparam & 0xFFFF == WA_INACTIVE as usize => {
            unsafe { PostQuitMessage(0) };
            true
        }
        // Phòng khi Windows không cho menu nhận tiêu điểm: không có nó thì cũng
        // không có tin báo mất tiêu điểm, menu sẽ nằm lại mãi.
        WM_TIMER => {
            if clicked_elsewhere(window) {
                unsafe { PostQuitMessage(0) };
            }
            true
        }
        WM_LBUTTONUP => {
            unsafe { ReleaseCapture() };
            with_menu(|menu| menu.mouse_up(menu.point(lparam)))
        }
        WM_LBUTTONDOWN => {
            unsafe { SetCapture(window) };
            with_menu(|menu| {
                let point = menu.point(lparam);
                if menu.is_outside(point) {
                    unsafe { PostQuitMessage(0) };
                } else {
                    menu.mouse_down(point);
                }
            })
        }
        WM_MOUSEMOVE => {
            let mut track = TRACKMOUSEEVENT {
                cbSize: size_of::<TRACKMOUSEEVENT>() as u32,
                dwFlags: TME_LEAVE,
                hwndTrack: window,
                dwHoverTime: 0,
            };
            unsafe { TrackMouseEvent(&mut track) };
            with_menu(|menu| menu.mouse_moved(menu.point(lparam)))
        }
        WM_MOUSELEAVE => with_menu(|menu| {
            if !menu.keyboard && menu.pressed.is_none() {
                menu.set_hover(None, false);
            }
        }),
        WM_MOUSEWHEEL => with_menu(|menu| {
            let notches = (wparam >> 16) as u16 as i16 as f32 / WHEEL_DELTA as f32;
            menu.set_volume(menu.state.volume + notches * VOLUME_STEP);
        }),
        WM_KEYDOWN => with_menu(|menu| menu.key(wparam as u16)),
        STATE_CHANGED => with_menu(Menu::apply_shared),
        _ => false,
    };
    if handled {
        0
    } else {
        unsafe { DefWindowProcW(window, message, wparam, lparam) }
    }
}

fn clicked_elsewhere(window: HWND) -> bool {
    let opened_with = FOREGROUND.get();
    unsafe {
        if GetForegroundWindow() != opened_with {
            return true;
        }
        if opened_with == window {
            return false;
        }
        let mut cursor = POINT { x: 0, y: 0 };
        GetCursorPos(&mut cursor);
        let clicking = [VK_LBUTTON, VK_RBUTTON].iter().any(|key| GetAsyncKeyState(*key as i32) < 0);
        clicking && WindowFromPoint(cursor) != window
    }
}

/// Trả về `false` khi menu chưa sẵn sàng hoặc đang được dùng.
fn with_menu(action: impl FnOnce(&mut Menu)) -> bool {
    MENU.with(|menu| match menu.try_borrow_mut().as_deref_mut() {
        Ok(Some(menu)) => {
            action(menu);
            true
        }
        _ => false,
    })
}

/// Đưa ảnh lên cửa sổ, giữ nguyên độ trong suốt của từng điểm.
fn present(window: HWND, at: POINT, image: &Pixmap) {
    let (width, height) = (image.width() as i32, image.height() as i32);
    let info = BITMAPINFO {
        bmiHeader: BITMAPINFOHEADER {
            biSize: size_of::<BITMAPINFOHEADER>() as u32,
            biWidth: width,
            // Chiều cao âm: dòng đầu tiên nằm trên cùng.
            biHeight: -height,
            biPlanes: 1,
            biBitCount: 32,
            biCompression: BI_RGB,
            ..Default::default()
        },
        ..Default::default()
    };
    unsafe {
        let context = CreateCompatibleDC(null_mut());
        let mut bits = null_mut();
        let bitmap =
            CreateDIBSection(context, &info, DIB_RGB_COLORS, &mut bits, null_mut(), 0);
        if !bitmap.is_null() && !bits.is_null() {
            let target = std::slice::from_raw_parts_mut(bits.cast::<u8>(), image.data().len());
            for (to, from) in target.chunks_exact_mut(4).zip(image.data().chunks_exact(4)) {
                to.copy_from_slice(&[from[2], from[1], from[0], from[3]]);
            }
            let old = SelectObject(context, bitmap);
            let blend = BLENDFUNCTION {
                BlendOp: AC_SRC_OVER as u8,
                BlendFlags: 0,
                SourceConstantAlpha: 255,
                AlphaFormat: AC_SRC_ALPHA as u8,
            };
            UpdateLayeredWindow(
                window,
                null_mut(),
                &at,
                &SIZE { cx: width, cy: height },
                context,
                &POINT { x: 0, y: 0 },
                0,
                &blend,
                ULW_ALPHA,
            );
            SelectObject(context, old);
            DeleteObject(bitmap);
        }
        DeleteDC(context);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const WORK: RECT = RECT { left: 0, top: 0, right: 1920, bottom: 1040 };

    #[test]
    fn the_menu_stays_above_the_taskbar_and_on_the_screen() {
        let (left, top, grows_up) = place(POINT { x: 1900, y: 1065 }, WORK, (352, 402), 20);
        assert!(grows_up);
        assert_eq!(left + 20 + 312, 1920 - SCREEN_MARGIN);
        assert_eq!(top + 20 + 362, 1040 - SCREEN_MARGIN);
    }

    #[test]
    fn a_taskbar_at_the_top_opens_the_menu_downwards() {
        let work = RECT { top: 40, ..WORK };
        let (_, top, grows_up) = place(POINT { x: 900, y: 20 }, work, (352, 402), 20);
        assert!(!grows_up);
        assert_eq!(top + 20, 40 + SCREEN_MARGIN);
    }

    /// Mở menu thật để thử bằng tay: `cargo test live_tray_menu -- --ignored`
    #[test]
    #[ignore = "cần màn hình"]
    fn live_tray_menu() {
        let assets = std::env::current_exe().unwrap().parent().unwrap().join("data/flutter_assets");
        assert!(assets.exists(), "chép app/assets vào {}", assets.display());
        let (sender, events) = std::sync::mpsc::channel();
        open(super::super::tests::state(), move |event| sender.send(event).unwrap());
        for event in events {
            println!("{event:?}");
        }
    }
}
