//! Vị trí từng phần của menu, tính bằng điểm ảnh ở tỉ lệ 100%.

use super::{TrayActionDto, TrayMenuStateDto};

/// Khoảng trống quanh bảng để vẽ bóng.
pub const SHADOW: f32 = 20.0;
pub const PANEL_WIDTH: f32 = 312.0;
const PADDING: f32 = 8.0;
const ROW: f32 = 38.0;
const HEADER: f32 = 76.0;
const PLAYER: f32 = 54.0;
/// Khoảng chừa cho một đường kẻ ngang.
const DIVIDER: f32 = 13.0;

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Area {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
}

impl Area {
    const fn new(x: f32, y: f32, w: f32, h: f32) -> Self {
        Self { x, y, w, h }
    }

    pub fn contains(&self, x: f32, y: f32) -> bool {
        x >= self.x && x < self.x + self.w && y >= self.y && y < self.y + self.h
    }

    pub fn center(&self) -> (f32, f32) {
        (self.x + self.w / 2.0, self.y + self.h / 2.0)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Target {
    /// Ảnh bìa và tên bài, bấm vào thì mở app.
    Header,
    Like,
    Previous,
    Play,
    Next,
    Mute,
    Volume,
    Open,
    MiniPlayer,
    Sleep,
    Settings,
    Quit,
}

impl Target {
    pub fn action(self) -> TrayActionDto {
        match self {
            Self::Header | Self::Open => TrayActionDto::Open,
            Self::Like => TrayActionDto::ToggleLike,
            Self::Previous => TrayActionDto::Previous,
            Self::Play => TrayActionDto::TogglePause,
            Self::Next => TrayActionDto::Next,
            Self::Mute => TrayActionDto::ToggleMute,
            Self::Volume => TrayActionDto::SetVolume,
            Self::MiniPlayer => TrayActionDto::ToggleMiniPlayer,
            Self::Sleep => TrayActionDto::CycleSleep,
            Self::Settings => TrayActionDto::Settings,
            Self::Quit => TrayActionDto::Quit,
        }
    }

    /// Nút điều khiển nhạc và hẹn giờ giữ menu mở để bấm tiếp được.
    pub fn closes_menu(self) -> bool {
        matches!(
            self,
            Self::Header | Self::Open | Self::MiniPlayer | Self::Settings | Self::Quit
        )
    }
}

pub struct Layout {
    /// Cỡ bảng, chưa tính bóng.
    pub height: f32,
    pub targets: Vec<(Target, Area)>,
    pub dividers: Vec<f32>,
}

impl Layout {
    pub fn new(state: &TrayMenuStateDto) -> Self {
        let mut targets = vec![(
            Target::Header,
            Area::new(PADDING, PADDING, PANEL_WIDTH - PADDING * 2.0, HEADER),
        )];
        let mut dividers = Vec::new();
        let mut y = PADDING + HEADER;
        if state.has_track {
            // Nằm trên phần đầu nên phải đứng sau để được ưu tiên khi bấm.
            targets.push((Target::Like, Area::new(PANEL_WIDTH - 52.0, 26.0, 40.0, 40.0)));
            let button = |x: f32| Area::new(x, y + 7.0, 40.0, 40.0);
            targets.push((Target::Previous, button(12.0)));
            targets.push((Target::Play, Area::new(56.0, y + 5.0, 44.0, 44.0)));
            targets.push((Target::Next, button(104.0)));
            targets.push((Target::Mute, button(152.0)));
            targets.push((Target::Volume, Area::new(194.0, y + 7.0, 104.0, 40.0)));
            y += PLAYER;
        }
        let mut divide = |y: &mut f32| {
            dividers.push(*y + DIVIDER / 2.0);
            *y += DIVIDER;
        };
        divide(&mut y);
        for target in [Target::Open, Target::MiniPlayer, Target::Sleep, Target::Settings] {
            targets.push((target, Area::new(PADDING, y, PANEL_WIDTH - PADDING * 2.0, ROW)));
            y += ROW;
        }
        divide(&mut y);
        targets.push((Target::Quit, Area::new(PADDING, y, PANEL_WIDTH - PADDING * 2.0, ROW)));
        Self {
            height: y + ROW + PADDING,
            targets,
            dividers,
        }
    }

    pub fn hit(&self, x: f32, y: f32) -> Option<Target> {
        let hit = |(_, area): &&(Target, Area)| area.contains(x, y);
        self.targets.iter().rev().find(hit).map(|(target, _)| *target)
    }

    pub fn area(&self, target: Target) -> Option<Area> {
        self.targets.iter().find(|(t, _)| *t == target).map(|(_, area)| *area)
    }

    /// Phần kế tiếp khi đi bằng bàn phím, vòng lại khi hết.
    pub fn step(&self, from: Option<Target>, forward: bool) -> Target {
        let len = self.targets.len();
        let at = from.and_then(|from| self.targets.iter().position(|(t, _)| *t == from));
        let next = match (at, forward) {
            (Some(i), true) => (i + 1) % len,
            (Some(i), false) => (i + len - 1) % len,
            (None, true) => 0,
            (None, false) => len - 1,
        };
        self.targets[next].0
    }
}

/// Mức âm lượng ứng với vị trí ngang `x` trên thanh kéo.
pub fn volume_at(area: Area, x: f32) -> f32 {
    let (start, width) = volume_track(area);
    ((x - start) / width).clamp(0.0, 1.0)
}

/// Điểm đầu và chiều dài của rãnh âm lượng, chừa chỗ cho núm kéo ở hai đầu.
pub fn volume_track(area: Area) -> (f32, f32) {
    (area.x + 6.0, area.w - 12.0)
}
