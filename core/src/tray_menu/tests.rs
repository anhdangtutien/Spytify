use super::layout::{volume_at, Layout, Target, PANEL_WIDTH};
use super::paint::{frame_size, paint, Cover, Frame};
use super::text::Fonts;
use super::*;
use std::path::{Path, PathBuf};
use tiny_skia::Pixmap;

const ASSETS: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/../app/assets");

pub(super) fn state() -> TrayMenuStateDto {
    TrayMenuStateDto {
        palette: TrayPaletteDto {
            surface: 0xFF10_1010,
            border: 0x33FF_FFFF,
            text_primary: 0xFFFF_FFFF,
            text_secondary: 0xFFB8_B8B8,
            text_muted: 0xFF96_9696,
            accent: 0xFFFF_4163,
            is_light: false,
        },
        icon_set: "solid".into(),
        has_track: true,
        title: "Die With A Smile".into(),
        credit: "Lady Gaga & Bruno Mars".into(),
        is_playing: true,
        liked: true,
        volume: 0.7,
        mini_player: false,
        sleep_label: "Tắt".into(),
        sleep_on: false,
    }
}

fn fonts(icon_set: &str) -> Fonts {
    let dir = Path::new(ASSETS).join("fonts");
    Fonts::load(&dir, PathBuf::new(), icon_set).expect("phông của app")
}

fn draw(state: &TrayMenuStateDto, cover: Option<&Cover>, hover: Option<Target>, scale: f32) -> Pixmap {
    let logo = Pixmap::load_png(Path::new(ASSETS).join("icons/spytify_mark.png")).unwrap();
    paint(&Frame {
        state,
        layout: &Layout::new(state),
        cover,
        logo: Some(&logo),
        fonts: &fonts(&state.icon_set),
        hover,
        pressed: false,
        focus_ring: false,
        scale,
    })
    .unwrap()
}

#[test]
fn every_part_can_be_clicked_and_stays_inside_the_panel() {
    for has_track in [true, false] {
        let layout = Layout::new(&TrayMenuStateDto { has_track, ..state() });
        for (target, area) in &layout.targets {
            let (x, y) = area.center();
            assert_eq!(layout.hit(x, y), Some(*target));
            assert!(area.x >= 0.0 && area.x + area.w <= PANEL_WIDTH);
            assert!(area.y >= 0.0 && area.y + area.h <= layout.height);
        }
    }
}

#[test]
fn player_buttons_are_only_there_when_a_song_is_loaded() {
    let idle = Layout::new(&TrayMenuStateDto { has_track: false, ..state() });
    assert!(idle.area(Target::Play).is_none());
    assert!(idle.area(Target::Quit).is_some());
    assert!(idle.height < Layout::new(&state()).height);
}

#[test]
fn the_keyboard_walks_through_every_part_and_wraps_around() {
    let layout = Layout::new(&state());
    let mut at = layout.step(None, true);
    let first = at;
    for _ in 0..layout.targets.len() {
        assert_eq!(layout.step(Some(layout.step(Some(at), true)), false), at);
        at = layout.step(Some(at), true);
    }
    assert_eq!(at, first);
    assert_eq!(layout.step(None, false), Target::Quit);
}

#[test]
fn dragging_past_the_ends_of_the_volume_bar_stops_at_the_limits() {
    let area = Layout::new(&state()).area(Target::Volume).unwrap();
    assert_eq!(volume_at(area, area.x - 50.0), 0.0);
    assert_eq!(volume_at(area, area.x + area.w + 50.0), 1.0);
    assert!((volume_at(area, area.center().0) - 0.5).abs() < 0.01);
}

#[test]
fn a_long_title_is_cut_before_the_like_button() {
    let long = TrayMenuStateDto { title: "Một tên bài rất dài ".repeat(9), ..state() };
    let short = TrayMenuStateDto { title: String::new(), ..state() };
    let (long, short) = (draw(&long, None, None, 1.0), draw(&short, None, None, 1.0));
    let area = Layout::new(&state()).area(Target::Like).unwrap();
    let from = (area.x + super::layout::SHADOW) as u32;
    for y in 0..long.height() {
        for x in from..long.width() {
            assert_eq!(long.pixel(x, y), short.pixel(x, y), "chữ lấn tới ({x}, {y})");
        }
    }
}

#[test]
fn a_separate_vietnamese_accent_draws_the_same_as_the_joined_letter() {
    let joined = TrayMenuStateDto { title: "Tiếng Việt".into(), ..state() };
    let apart = TrayMenuStateDto {
        title: "Tie\u{302}\u{301}ng Vie\u{323}\u{302}t".into(),
        ..state()
    };
    assert_eq!(draw(&joined, None, None, 1.0), draw(&apart, None, None, 1.0));
}

#[test]
fn a_cover_with_the_wrong_size_is_refused() {
    assert!(Cover::new(&TrayCoverDto { side: 4, rgba: vec![0; 10] }).is_none());
    assert!(Cover::new(&TrayCoverDto { side: 0, rgba: vec![] }).is_none());
}

#[test]
fn the_frame_grows_with_the_display_scale() {
    let layout = Layout::new(&state());
    let (w, h) = frame_size(&layout, 1.0);
    assert_eq!(frame_size(&layout, 2.0), (w * 2, h * 2));
}

/// Lưu ảnh menu để xem bằng mắt:
/// `TRAY_SHOTS=thư_mục TRAY_COVER=ảnh_rgba_256 cargo test tray_shots -- --ignored`
#[test]
#[ignore = "chỉ để chụp ảnh"]
fn tray_shots() {
    let out = PathBuf::from(std::env::var("TRAY_SHOTS").expect("TRAY_SHOTS"));
    let cover = std::env::var("TRAY_COVER").ok().and_then(|path| {
        Cover::new(&TrayCoverDto { side: 256, rgba: std::fs::read(path).ok()? })
    });
    crate::i18n::set_locale("vi");
    let light = TrayPaletteDto {
        surface: 0xFFFF_FFFF,
        border: 0x3300_0000,
        text_primary: 0xFF0A_0A0A,
        text_secondary: 0xFF44_4444,
        text_muted: 0xFF5C_5C5C,
        is_light: true,
        ..state().palette
    };
    let idle = TrayMenuStateDto { has_track: false, ..state() };
    let busy = TrayMenuStateDto {
        mini_player: true,
        sleep_on: true,
        sleep_label: "Còn 30 phút".into(),
        ..state()
    };
    let shots = [
        ("den", state(), Some(Target::MiniPlayer)),
        ("trang", TrayMenuStateDto { palette: light, ..state() }, Some(Target::Open)),
        ("dang-bat", busy, None),
        ("chua-phat", idle, None),
        ("hai-lop-kinh", TrayMenuStateDto { icon_set: "glass".into(), ..state() }, None),
        ("hat-pixel", TrayMenuStateDto { icon_set: "pixel".into(), ..state() }, None),
    ];
    for (name, state, hover) in shots {
        let shot = draw(&state, cover.as_ref(), hover, 2.0);
        shot.save_png(out.join(format!("{name}.png"))).unwrap();
    }
    crate::i18n::set_locale("en");
}
