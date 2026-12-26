//! Vẽ menu ra một ảnh có nền trong suốt.

use super::layout::{volume_track, Area, Layout, Target, PANEL_WIDTH, SHADOW};
use super::text::{with_alpha, Fonts, Weight};
use super::{TrayCoverDto, TrayMenuStateDto};
use crate::i18n::tr;
use tiny_skia::{
    Color, FillRule, FilterQuality, IntSize, Paint, Path, PathBuilder, Pattern, Pixmap, Rect,
    SpreadMode, Stroke, Transform,
};

/// Mã icon, giống bảng icon của app trong `spy_icon_codes.dart`.
mod icon {
    pub const PREVIOUS: char = '\u{f0193}';
    pub const NEXT: char = '\u{f0192}';
    pub const PLAY: char = '\u{f00a0}';
    pub const PAUSE: char = '\u{f0056}';
    pub const LIKED: char = '\u{f738}';
    pub const LIKE: char = '\u{f737}';
    pub const VOLUME: char = '\u{f029a}';
    pub const MUTED: char = '\u{f0299}';
    pub const OPEN: char = '\u{f0032}';
    pub const PIN: char = '\u{f2d7}';
    pub const PINNED: char = '\u{f00c9}';
    pub const SLEEP: char = '\u{f5b8}';
    pub const SETTINGS: char = '\u{f36e}';
    pub const QUIT: char = '\u{f00b8}';
}

const PANEL_RADIUS: f32 = 18.0;
const COVER: Area = Area { x: 14.0, y: 14.0, w: 64.0, h: 64.0 };

/// Những gì cần để vẽ một khung hình.
pub struct Frame<'a> {
    pub state: &'a TrayMenuStateDto,
    pub layout: &'a Layout,
    pub cover: Option<&'a Cover>,
    /// Logo dạng ảnh trong suốt, hiện khi chưa phát bài nào.
    pub logo: Option<&'a Pixmap>,
    pub fonts: &'a Fonts,
    pub hover: Option<Target>,
    pub pressed: bool,
    /// Đang đi bằng bàn phím thì vẽ thêm viền quanh phần đang chọn.
    pub focus_ring: bool,
    pub scale: f32,
}

/// Ảnh bìa đã sẵn sàng để vẽ, kèm các màu rực nhất của nó.
pub struct Cover {
    image: Pixmap,
    colors: Vec<[f32; 3]>,
}

impl Cover {
    pub fn new(cover: &TrayCoverDto) -> Option<Self> {
        let mut data = cover.rgba.clone();
        for px in data.chunks_exact_mut(4) {
            let alpha = px[3] as u32;
            for channel in &mut px[..3] {
                *channel = (*channel as u32 * alpha / 255) as u8;
            }
        }
        let image = Pixmap::from_vec(data, IntSize::from_wh(cover.side, cover.side)?)?;
        Some(Self { colors: vivid_colors(&cover.rgba), image })
    }
}

/// Một phần sáu số màu rực nhất trong ảnh, rực trước. Khớp với `vividCoverColors` của app.
fn vivid_colors(rgba: &[u8]) -> Vec<[f32; 3]> {
    // Vài nghìn điểm là đủ để chọn màu.
    let step = (rgba.len() / 4 / 1024).max(1);
    let mut ranked: Vec<(f32, [f32; 3])> = rgba
        .chunks_exact(4)
        .step_by(step)
        .map(|px| {
            let rgb = [px[0], px[1], px[2]].map(|v| v as f32 / 255.0);
            let high = rgb.iter().copied().fold(0.0, f32::max);
            let low = rgb.iter().copied().fold(1.0, f32::min);
            ((high - low) * high.powf(0.3), rgb)
        })
        .collect();
    ranked.sort_by(|a, b| b.0.total_cmp(&a.0));
    ranked.truncate((ranked.len() / 6).max(1));
    ranked.into_iter().map(|(_, rgb)| rgb).collect()
}

/// Cỡ ảnh của cả menu, gồm bóng, theo điểm ảnh thật.
pub fn frame_size(layout: &Layout, scale: f32) -> (u32, u32) {
    let px = |v: f32| ((v + SHADOW * 2.0) * scale).ceil() as u32;
    (px(PANEL_WIDTH), px(layout.height))
}

pub fn paint(frame: &Frame) -> Option<Pixmap> {
    let (width, height) = frame_size(frame.layout, frame.scale);
    let mut painter = Painter {
        canvas: Pixmap::new(width, height)?,
        frame,
        origin: (SHADOW * frame.scale).round(),
    };
    painter.panel();
    painter.header();
    if frame.state.has_track {
        painter.player();
    }
    painter.rows();
    if frame.focus_ring {
        painter.focus_ring();
    }
    Some(painter.canvas)
}

struct Painter<'a> {
    canvas: Pixmap,
    frame: &'a Frame<'a>,
    /// Góc trên trái của bảng trong ảnh, theo điểm ảnh thật.
    origin: f32,
}

impl Painter<'_> {
    fn px(&self, v: f32) -> f32 {
        self.origin + v * self.frame.scale
    }

    /// Màu phủ nhẹ lên nền theo màu chữ, để hợp cả nền đen lẫn nền trắng.
    fn tint(&self, alpha: f32) -> u32 {
        with_alpha(self.frame.state.palette.text_primary, alpha)
    }

    fn is_hot(&self, target: Target) -> bool {
        self.frame.hover == Some(target)
    }

    fn round_rect(&self, area: Area, radius: f32) -> Option<Path> {
        let s = self.frame.scale;
        rounded(self.px(area.x), self.px(area.y), area.w * s, area.h * s, radius * s)
    }

    fn fill(&mut self, path: Option<Path>, color: u32) {
        if let Some(path) = path {
            let paint = solid(color);
            self.canvas
                .fill_path(&path, &paint, FillRule::Winding, Transform::identity(), None);
        }
    }

    fn fill_rounded(&mut self, area: Area, radius: f32, color: u32) {
        self.fill(self.round_rect(area, radius), color);
    }

    fn circle(&mut self, (cx, cy): (f32, f32), radius: f32, color: u32) {
        let path = PathBuilder::from_circle(self.px(cx), self.px(cy), radius * self.frame.scale);
        self.fill(path, color);
    }

    fn icon(&mut self, code: char, (cx, cy): (f32, f32), side: f32, color: u32) {
        let (cx, cy, side) = (self.px(cx), self.px(cy), side * self.frame.scale);
        self.frame.fonts.draw_icon(&mut self.canvas, code, cx, cy, side, color);
    }

    #[allow(clippy::too_many_arguments)]
    fn text(&mut self, text: &str, weight: Weight, size: f32, x: f32, y: f32, max: f32, color: u32) {
        let s = self.frame.scale;
        let (x, y) = (self.px(x), self.px(y).round());
        self.frame
            .fonts
            .draw_text(&mut self.canvas, text, weight, size * s, x, y, max * s, color);
    }

    fn panel(&mut self) {
        let palette = &self.frame.state.palette;
        let area = Area { x: 0.0, y: 0.0, w: PANEL_WIDTH, h: self.frame.layout.height };
        // Bóng là nhiều lớp mờ chồng nhau, lan ra ngoài và hơi lệch xuống dưới.
        let strength = if palette.is_light { 0.016 } else { 0.034 };
        for step in 1..=14 {
            let spread = step as f32;
            let layer = Area {
                x: -spread,
                y: 4.0 - spread,
                w: area.w + spread * 2.0,
                h: area.h + spread * 2.0,
            };
            self.fill_rounded(layer, PANEL_RADIUS + spread, with_alpha(0xFF00_0000, strength));
        }
        self.fill_rounded(area, PANEL_RADIUS, palette.surface | 0xFF00_0000);
    }

    fn stroke(&mut self, area: Area, radius: f32, width: f32, color: u32) {
        if let Some(path) = self.round_rect(area, radius) {
            let stroke = Stroke { width: width * self.frame.scale, ..Stroke::default() };
            self.canvas
                .stroke_path(&path, &solid(color), &stroke, Transform::identity(), None);
        }
    }

    fn header(&mut self) {
        let state = self.frame.state;
        let palette = &state.palette;
        self.corner_grains();
        // Viền vẽ sau hạt để không bị hạt che.
        let height = self.frame.layout.height;
        let edge = Area { x: 0.5, y: 0.5, w: PANEL_WIDTH - 1.0, h: height - 1.0 };
        self.stroke(edge, PANEL_RADIUS - 0.5, 1.0, palette.border);
        if self.is_hot(Target::Header) {
            if let Some(area) = self.frame.layout.area(Target::Header) {
                self.fill_rounded(area, 12.0, self.tint(0.07));
            }
        }
        self.fill_rounded(COVER, 10.0, self.tint(0.1));
        match self.frame.cover.filter(|_| state.has_track) {
            Some(cover) => self.image(&cover.image, COVER, 10.0),
            None => self.logo(),
        }

        let left = COVER.x + COVER.w + 12.0;
        if !state.has_track {
            let max = PANEL_WIDTH - left - 16.0;
            self.text("Spytify", Weight::Bold, 15.0, left, 43.0, max, palette.text_primary);
            let idle = tr("Chưa phát bài nào", "Nothing playing");
            self.text(idle, Weight::Medium, 13.0, left, 62.0, max, palette.text_secondary);
            return;
        }
        let max = PANEL_WIDTH - left - 58.0;
        self.text(&state.title, Weight::Bold, 15.0, left, 43.0, max, palette.text_primary);
        self.text(&state.credit, Weight::Medium, 13.0, left, 62.0, max, palette.text_secondary);

        if let Some(area) = self.frame.layout.area(Target::Like) {
            // Đệm nền để trái tim vẫn rõ khi nằm trên hạt màu.
            self.circle(area.center(), 17.0, with_alpha(palette.surface | 0xFF00_0000, 0.8));
            if self.is_hot(Target::Like) {
                self.circle(area.center(), 17.0, self.tint(0.12));
            }
            let (code, color) = if state.liked {
                (icon::LIKED, palette.accent)
            } else {
                (icon::LIKE, palette.text_primary)
            };
            self.icon(code, area.center(), 20.0, color);
        }
    }

    /// Hạt pixel mang màu ảnh bìa, đậm ở góc phải trên và tan dần, giống trình phát ghim.
    fn corner_grains(&mut self) {
        const CELL: f32 = 4.0;
        const REACH_X: f32 = 130.0;
        const REACH_Y: f32 = 84.0;
        const BAYER: [u32; 16] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];
        let palette = &self.frame.state.palette;
        let accent = [16, 8, 0].map(|shift| (palette.accent >> shift & 0xFF) as f32 / 255.0);
        let colors: Vec<u32> = match self.frame.cover.filter(|_| self.frame.state.has_track) {
            Some(cover) => cover.colors.iter().map(|c| boost(*c, palette.is_light)).collect(),
            None => vec![boost(accent, palette.is_light)],
        };
        let s = self.frame.scale;
        let cell = (CELL * s).round().max(2.0);
        let right = self.px(PANEL_WIDTH);
        let top = self.px(0.0);
        for column in 1..(REACH_X * s / cell) as u32 {
            for row in 0..(REACH_Y * s / cell) as u32 {
                let (dx, dy) = (column as f32 * cell / s, row as f32 * cell / s);
                // Bỏ các hạt lấn ra ngoài góc bo tròn.
                let (cut_x, cut_y) = (PANEL_RADIUS - dx + CELL, PANEL_RADIUS - dy);
                if cut_x > 0.0 && cut_y > 0.0 && cut_x.hypot(cut_y) > PANEL_RADIUS - 1.0 {
                    continue;
                }
                let strength = 1.05 - (dx / REACH_X).hypot(dy / REACH_Y);
                let threshold = (BAYER[((row & 3) * 4 + (column & 3)) as usize] as f32 + 0.5) / 16.0;
                if strength <= threshold * 0.8 {
                    continue;
                }
                let hash = column.wrapping_mul(73_856_093) ^ row.wrapping_mul(19_349_663);
                let color = colors[(hash & 0x7FFF_FFFF) as usize % colors.len()];
                let side = (cell * (0.2 + strength * 0.75).min(0.78)).round().max(1.0);
                let x = right - column as f32 * cell;
                let y = top + row as f32 * cell;
                if let Some(rect) = Rect::from_xywh(x, y, side, side) {
                    let mut paint = solid(with_alpha(color, (0.25 + strength * 0.8).min(0.9)));
                    paint.anti_alias = false;
                    self.canvas.fill_rect(rect, &paint, Transform::identity(), None);
                }
            }
        }
    }

    fn image(&mut self, image: &Pixmap, area: Area, radius: f32) {
        let Some(path) = self.round_rect(area, radius) else {
            return;
        };
        let zoom = area.w * self.frame.scale / image.width() as f32;
        let place = Transform::from_scale(zoom, zoom)
            .post_translate(self.px(area.x), self.px(area.y));
        let paint = Paint {
            shader: Pattern::new(
                image.as_ref(),
                SpreadMode::Pad,
                FilterQuality::Bicubic,
                1.0,
                place,
            ),
            ..Paint::default()
        };
        self.canvas
            .fill_path(&path, &paint, FillRule::Winding, Transform::identity(), None);
    }

    fn logo(&mut self) {
        let Some(logo) = self.frame.logo else {
            return;
        };
        let mut tinted = logo.clone();
        let color = to_color(self.frame.state.palette.text_primary).premultiply().to_color_u8();
        for px in tinted.pixels_mut() {
            let shade = |v: u8| (v as u32 * px.alpha() as u32 / 255) as u8;
            let mixed = tiny_skia::PremultipliedColorU8::from_rgba(
                shade(color.red()),
                shade(color.green()),
                shade(color.blue()),
                shade(color.alpha()),
            );
            if let Some(mixed) = mixed {
                *px = mixed;
            }
        }
        let inset = 10.0;
        let area = Area {
            x: COVER.x + inset,
            y: COVER.y + inset,
            w: COVER.w - inset * 2.0,
            h: COVER.h - inset * 2.0,
        };
        self.image(&tinted, area, 0.0);
    }

    fn player(&mut self) {
        let state = self.frame.state;
        let palette = &state.palette;
        for (target, code, side) in [
            (Target::Previous, icon::PREVIOUS, 24.0),
            (Target::Next, icon::NEXT, 24.0),
            (Target::Mute, if state.volume <= 0.01 { icon::MUTED } else { icon::VOLUME }, 20.0),
        ] {
            if let Some(area) = self.frame.layout.area(target) {
                if self.is_hot(target) {
                    self.circle(area.center(), 18.0, self.tint(self.press(0.12)));
                }
                self.icon(code, area.center(), side, palette.text_primary);
            }
        }
        if let Some(area) = self.frame.layout.area(Target::Play) {
            let hot = self.is_hot(Target::Play);
            let radius = match (hot, self.frame.pressed) {
                (true, true) => 20.0,
                (true, false) => 23.0,
                _ => 22.0,
            };
            self.circle(area.center(), radius, palette.text_primary);
            let code = if state.is_playing { icon::PAUSE } else { icon::PLAY };
            self.icon(code, area.center(), 26.0, palette.surface | 0xFF00_0000);
        }
        if let Some(area) = self.frame.layout.area(Target::Volume) {
            let (start, width) = volume_track(area);
            let (_, cy) = area.center();
            let volume = state.volume.clamp(0.0, 1.0);
            let track = |w: f32| Area { x: start, y: cy - 2.0, w, h: 4.0 };
            self.fill_rounded(track(width), 2.0, self.tint(0.24));
            self.fill_rounded(track(width * volume), 2.0, palette.text_primary);
            let knob = if self.is_hot(Target::Volume) { 7.5 } else { 6.0 };
            self.circle((start + width * volume, cy), knob, palette.text_primary);
        }
    }

    fn press(&self, hover: f32) -> f32 {
        if self.frame.pressed { hover * 1.6 } else { hover }
    }

    fn rows(&mut self) {
        let state = self.frame.state;
        let palette = &state.palette;
        for y in &self.frame.layout.dividers {
            let line = Area { x: 16.0, y: y - 0.5, w: PANEL_WIDTH - 32.0, h: 1.0 };
            self.fill_rounded(line, 0.5, self.tint(0.12));
        }
        let pin = if state.mini_player { icon::PINNED } else { icon::PIN };
        let rows = [
            (Target::Open, icon::OPEN, tr("Mở Spytify", "Open Spytify")),
            (Target::MiniPlayer, pin, tr("Trình phát ghim", "Pinned player")),
            (Target::Sleep, icon::SLEEP, tr("Hẹn giờ tắt nhạc", "Sleep timer")),
            (Target::Settings, icon::SETTINGS, tr("Cài đặt", "Settings")),
            (Target::Quit, icon::QUIT, tr("Thoát Spytify", "Quit Spytify")),
        ];
        for (target, code, label) in rows {
            let Some(area) = self.frame.layout.area(target) else {
                continue;
            };
            if self.is_hot(target) {
                self.fill_rounded(area, 12.0, self.tint(self.press(0.1)));
            }
            let (_, cy) = area.center();
            let on = (target == Target::MiniPlayer && state.mini_player)
                || (target == Target::Sleep && state.sleep_on);
            let color = if on { palette.accent } else { palette.text_primary };
            self.icon(code, (area.x + 24.0, cy), 18.0, color);
            let value = match target {
                Target::Sleep => state.sleep_label.as_str(),
                Target::MiniPlayer if state.mini_player => tr("Đang bật", "On"),
                _ => "",
            };
            let right = area.x + area.w - 14.0;
            let left = area.x + 46.0;
            let mut max = right - left;
            if !value.is_empty() {
                let width = self.frame.fonts.text_width(value, Weight::Medium, 13.0 * self.frame.scale)
                    / self.frame.scale;
                let width = width.min(110.0);
                let color = if on { palette.accent } else { palette.text_muted };
                self.text(value, Weight::Medium, 13.0, right - width, cy + 4.5, width + 1.0, color);
                max -= width + 10.0;
            }
            self.text(label, Weight::Medium, 14.0, left, cy + 5.0, max, palette.text_primary);
        }
    }

    fn focus_ring(&mut self) {
        let Some((target, area)) = self
            .frame
            .hover
            .and_then(|target| Some((target, self.frame.layout.area(target)?)))
        else {
            return;
        };
        let round = matches!(
            target,
            Target::Like | Target::Previous | Target::Play | Target::Next | Target::Mute
        );
        let radius = if round { area.h / 2.0 } else { 12.0 };
        self.stroke(area, radius, 2.0, self.frame.state.palette.text_primary);
    }
}

/// Tăng độ rực và độ sáng để hạt nổi trên nền.
fn boost(rgb: [f32; 3], is_light: bool) -> u32 {
    let mean = rgb.iter().sum::<f32>() / 3.0;
    let high = rgb.iter().copied().fold(0.01, f32::max);
    let gain = ((if is_light { 0.67 } else { 0.8 }) / high).max(1.0);
    rgb.iter().fold(0xFF, |color, v| {
        let lifted = ((mean + (v - mean) * 1.55) * gain).clamp(0.0, 1.0);
        color << 8 | (lifted * 255.0).round() as u32
    })
}

fn to_color(argb: u32) -> Color {
    let [a, r, g, b] = argb.to_be_bytes();
    Color::from_rgba8(r, g, b, a)
}

fn solid(argb: u32) -> Paint<'static> {
    let mut paint = Paint::default();
    paint.set_color(to_color(argb));
    paint
}

fn rounded(x: f32, y: f32, w: f32, h: f32, radius: f32) -> Option<Path> {
    let r = radius.min(w / 2.0).min(h / 2.0);
    if r <= 0.0 {
        return Rect::from_xywh(x, y, w, h).map(PathBuilder::from_rect);
    }
    // Độ dài tay kéo để đường cong bậc ba gần với cung tròn nhất.
    let k = r * 0.447_715;
    let (right, bottom) = (x + w, y + h);
    let mut path = PathBuilder::new();
    path.move_to(x + r, y);
    path.line_to(right - r, y);
    path.cubic_to(right - k, y, right, y + k, right, y + r);
    path.line_to(right, bottom - r);
    path.cubic_to(right, bottom - k, right - k, bottom, right - r, bottom);
    path.line_to(x + r, bottom);
    path.cubic_to(x + k, bottom, x, bottom - k, x, bottom - r);
    path.line_to(x, y + r);
    path.cubic_to(x, y + k, x + k, y, x + r, y);
    path.close();
    path.finish()
}
