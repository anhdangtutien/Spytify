//! Đo và vẽ chữ bằng chính các phông đi kèm app.

use ab_glyph::{Font, FontVec, GlyphId, PxScale, ScaleFont};
use std::cell::RefCell;
use std::path::{Path, PathBuf};
use tiny_skia::{Pixmap, PremultipliedColorU8};
use unicode_normalization::UnicodeNormalization;

/// Phông có sẵn của Windows cho chữ mà phông của app không có, thử lần lượt:
/// Hy Lạp và Kirin, Hàn, Nhật, Trung, Thái, ký hiệu, emoji.
const SYSTEM_FONTS: [&str; 7] = [
    "segoeui.ttf",
    "malgun.ttf",
    "YuGothM.ttc",
    "msyh.ttc",
    "LeelawUI.ttf",
    "seguisym.ttf",
    "seguiemj.ttf",
];

#[derive(Clone, Copy)]
pub enum Weight {
    Medium,
    Bold,
}

struct Icons {
    main: FontVec,
    /// Lớp nền mờ của bộ hai lớp kính.
    fill: Option<FontVec>,
    pixel: bool,
}

pub struct Fonts {
    medium: FontVec,
    bold: FontVec,
    icons: Icons,
    system_dir: PathBuf,
    /// Chỉ đọc khi gặp chữ cần tới, vì các phông này nặng.
    system: RefCell<Vec<Option<FontVec>>>,
}

fn load(path: &Path) -> Option<FontVec> {
    // Tệp .ttc chứa nhiều phông, phông đầu là đủ.
    FontVec::try_from_vec_and_index(std::fs::read(path).ok()?, 0).ok()
}

impl Fonts {
    pub fn load(app_fonts: &Path, system_dir: PathBuf, icon_set: &str) -> Option<Self> {
        let font = |name: &str| load(&app_fonts.join(name));
        let icons = match icon_set {
            "glass" => Icons {
                main: font("SpyIconsGlass.ttf")?,
                fill: font("SpyIconsGlassFill.ttf"),
                pixel: false,
            },
            "pixel" => Icons {
                main: font("SpyIconsPixel.ttf")?,
                fill: None,
                pixel: true,
            },
            _ => Icons {
                main: font("SpyIconsSolid.ttf")?,
                fill: None,
                pixel: false,
            },
        };
        Some(Self {
            medium: font("BeVietnamPro-Medium.ttf")?,
            bold: font("BeVietnamPro-Bold.ttf")?,
            icons,
            system_dir,
            system: RefCell::new(Vec::new()),
        })
    }

    fn weight(&self, weight: Weight) -> &FontVec {
        match weight {
            Weight::Medium => &self.medium,
            Weight::Bold => &self.bold,
        }
    }

    /// Vẽ một dòng chữ, `y` là đường chân chữ. Dài quá `max_width` thì cắt và
    /// thêm dấu ba chấm. Mọi số đo đều là điểm ảnh thật.
    #[allow(clippy::too_many_arguments)]
    pub fn draw_text(
        &self,
        canvas: &mut Pixmap,
        text: &str,
        weight: Weight,
        size: f32,
        x: f32,
        y: f32,
        max_width: f32,
        color: u32,
    ) {
        let text = printable(text);
        let mut line = self.shape(&text, weight, size);
        if line.width > max_width {
            let dots = self.shape("…", weight, size);
            while line.width + dots.width > max_width && line.pop() {}
            line.append(dots);
        }
        for glyph in &line.glyphs {
            self.with_font(weight, glyph.font, |font| {
                let scale = em_scale(font, size);
                draw_glyph(canvas, font, glyph.id, scale, x + glyph.x, y, color);
            });
        }
    }

    pub fn text_width(&self, text: &str, weight: Weight, size: f32) -> f32 {
        self.shape(&printable(text), weight, size).width
    }

    /// Vẽ icon trong ô vuông cạnh `side` có tâm ở `(cx, cy)`.
    pub fn draw_icon(
        &self,
        canvas: &mut Pixmap,
        code: char,
        cx: f32,
        cy: f32,
        side: f32,
        color: u32,
    ) {
        const PIXEL_GRID: f32 = 12.0;
        let mut side = side;
        if self.icons.pixel {
            // Mỗi hạt chiếm số điểm ảnh nguyên thì icon mới sắc nét.
            side = (side / PIXEL_GRID).round().max(1.0) * PIXEL_GRID;
        }
        let mut layer = |font: &FontVec, color: u32| {
            let id = font.glyph_id(code);
            if id.0 == 0 {
                return;
            }
            let ascent = font.ascent_unscaled();
            let baseline = side * ascent / font.height_unscaled();
            let (left, top) = ((cx - side / 2.0).round(), (cy - side / 2.0).round());
            draw_glyph(canvas, font, id, em_scale(font, side), left, top + baseline, color);
        };
        if let Some(fill) = &self.icons.fill {
            layer(fill, with_alpha(color, 0.32));
        }
        layer(&self.icons.main, color);
    }

    fn shape(&self, text: &str, weight: Weight, size: f32) -> Line {
        let mut line = Line::default();
        let mut previous: Option<(usize, GlyphId)> = None;
        for c in text.chars() {
            let index = self.font_for(weight, c);
            self.with_font(weight, index, |font| {
                let scaled = font.as_scaled(em_scale(font, size));
                let id = scaled.glyph_id(c);
                if let Some((_, last)) = previous.filter(|(last_font, _)| *last_font == index) {
                    line.width += scaled.kern(last, id);
                }
                line.glyphs.push(Placed { id, font: index, x: line.width });
                line.width += scaled.h_advance(id);
                previous = Some((index, id));
            });
        }
        line
    }

    /// Số thứ tự phông có chữ `c`: 0 là phông của app, còn lại là phông hệ thống.
    fn font_for(&self, weight: Weight, c: char) -> usize {
        let has = |font: &FontVec| font.glyph_id(c).0 != 0;
        if has(self.weight(weight)) {
            return 0;
        }
        let mut system = self.system.borrow_mut();
        for (i, name) in SYSTEM_FONTS.iter().enumerate() {
            if system.len() == i {
                system.push(load(&self.system_dir.join(name)));
            }
            if system[i].as_ref().is_some_and(has) {
                return i + 1;
            }
        }
        0
    }

    fn with_font(&self, weight: Weight, index: usize, mut use_font: impl FnMut(&FontVec)) {
        if index == 0 {
            use_font(self.weight(weight));
        } else if let Some(Some(font)) = self.system.borrow().get(index - 1) {
            use_font(font);
        }
    }
}

struct Placed {
    id: GlyphId,
    font: usize,
    x: f32,
}

#[derive(Default)]
struct Line {
    glyphs: Vec<Placed>,
    width: f32,
}

impl Line {
    /// Bỏ chữ cuối, trả về `false` khi dòng đã trống.
    fn pop(&mut self) -> bool {
        match self.glyphs.pop() {
            Some(last) => {
                self.width = last.x;
                true
            }
            None => false,
        }
    }

    fn append(&mut self, tail: Line) {
        let start = self.width;
        self.glyphs.extend(tail.glyphs.into_iter().map(|g| Placed { x: g.x + start, ..g }));
        self.width += tail.width;
    }
}

/// Gộp dấu tiếng Việt rời vào chữ, bỏ ký tự điều khiển và ký tự nối vô hình.
fn printable(text: &str) -> String {
    text.nfc()
        .filter(|c| !c.is_control() && !matches!(c, '\u{200B}'..='\u{200F}' | '\u{FE00}'..='\u{FE0F}' | '\u{FEFF}'))
        .collect()
}

/// Đổi cỡ chữ tính theo em sang thang đo của ab_glyph, vốn tính theo chiều cao phông.
fn em_scale(font: &FontVec, size: f32) -> PxScale {
    let units = font.units_per_em().unwrap_or(1000.0);
    PxScale::from(size * font.height_unscaled() / units)
}

pub fn with_alpha(color: u32, factor: f32) -> u32 {
    let alpha = ((color >> 24) as f32 * factor).round() as u32;
    (alpha << 24) | (color & 0x00FF_FFFF)
}

fn draw_glyph(
    canvas: &mut Pixmap,
    font: &FontVec,
    id: GlyphId,
    scale: PxScale,
    x: f32,
    y: f32,
    color: u32,
) {
    let glyph = id.with_scale_and_position(scale, ab_glyph::point(x, y));
    let Some(outline) = font.outline_glyph(glyph) else {
        return;
    };
    let bounds = outline.px_bounds();
    let (width, height) = (canvas.width() as i32, canvas.height() as i32);
    let pixels = canvas.pixels_mut();
    outline.draw(|gx, gy, coverage| {
        let (px, py) = (bounds.min.x as i32 + gx as i32, bounds.min.y as i32 + gy as i32);
        if px < 0 || py < 0 || px >= width || py >= height {
            return;
        }
        let pixel = &mut pixels[(py * width + px) as usize];
        *pixel = blend(*pixel, color, coverage.clamp(0.0, 1.0));
    });
}

fn blend(under: PremultipliedColorU8, color: u32, coverage: f32) -> PremultipliedColorU8 {
    let alpha = (color >> 24) as f32 / 255.0 * coverage;
    let mix = |under: u8, over: u32| {
        (under as f32 * (1.0 - alpha) + (over & 0xFF) as f32 * alpha).round() as u8
    };
    let a = mix(under.alpha(), 0xFF);
    let channel = |under: u8, shift: u32| mix(under, color >> shift).min(a);
    PremultipliedColorU8::from_rgba(
        channel(under.red(), 16),
        channel(under.green(), 8),
        channel(under.blue(), 0),
        a,
    )
    .unwrap_or(under)
}
