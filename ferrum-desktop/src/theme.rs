use iced::widget::{button, container, slider, text_input};
use iced::{Background, Border, Color, Theme};

pub const BG_BASE: Color = Color::from_rgb(0.024, 0.024, 0.039); // #06060a
pub const BG_SURFACE: Color = Color::from_rgb(0.059, 0.059, 0.082); // #0f0f15
pub const BG_ELEVATED: Color = Color::from_rgb(0.086, 0.086, 0.122); // #16161f
pub const BG_HOVER: Color = Color::from_rgb(0.118, 0.118, 0.165); // #1e1e2a
pub const BORDER_SUBTLE: Color = Color::from_rgba(1.0, 1.0, 1.0, 0.09);
pub const BORDER_STRONG: Color = Color::from_rgba(1.0, 1.0, 1.0, 0.18);
pub const TEXT_PRIMARY: Color = Color::from_rgb(0.96, 0.96, 0.98);
pub const TEXT_MUTED: Color = Color::from_rgb(0.60, 0.62, 0.68);
pub const ACCENT_BRAND: Color = Color::from_rgb(1.0, 0.165, 0.333); // #ff2a55
pub const ACCENT_BRAND_HOVER: Color = Color::from_rgb(0.88, 0.12, 0.27);
pub const SOURCE_YT: Color = Color::from_rgb(0.94, 0.27, 0.27);
pub const SOURCE_AUDIUS: Color = Color::from_rgb(0.75, 0.52, 0.99);
pub const SOURCE_SC: Color = Color::from_rgb(0.98, 0.55, 0.18);
pub const SOURCE_LOCAL: Color = Color::from_rgb(0.20, 0.83, 0.60);

pub fn frame_container(_theme: &Theme) -> container::Style {
    container::Style {
        background: Some(Background::Color(BG_BASE)),
        border: Border {
            color: BORDER_SUBTLE,
            width: 1.0,
            radius: 12.0.into(),
        },
        text_color: Some(TEXT_PRIMARY),
        ..Default::default()
    }
}

pub fn header_bar(_theme: &Theme) -> container::Style {
    container::Style {
        background: Some(Background::Color(BG_SURFACE)),
        border: Border {
            color: BORDER_SUBTLE,
            width: 1.0,
            radius: 10.0.into(),
        },
        text_color: Some(TEXT_PRIMARY),
        ..Default::default()
    }
}

pub fn surface_card(_theme: &Theme) -> container::Style {
    container::Style {
        background: Some(Background::Color(BG_SURFACE)),
        border: Border {
            color: BORDER_SUBTLE,
            width: 1.0,
            radius: 10.0.into(),
        },
        text_color: Some(TEXT_PRIMARY),
        ..Default::default()
    }
}

pub fn cover_badge(accent: Color) -> impl Fn(&Theme) -> container::Style {
    move |_theme| container::Style {
        background: Some(Background::Color(Color::from_rgba(
            accent.r, accent.g, accent.b, 0.16,
        ))),
        border: Border {
            color: Color::from_rgba(accent.r, accent.g, accent.b, 0.45),
            width: 1.0,
            radius: 10.0.into(),
        },
        text_color: Some(accent),
        ..Default::default()
    }
}

pub fn source_pill(accent: Color) -> impl Fn(&Theme) -> container::Style {
    move |_theme| container::Style {
        background: Some(Background::Color(Color::from_rgba(
            accent.r, accent.g, accent.b, 0.15,
        ))),
        border: Border {
            color: Color::from_rgba(accent.r, accent.g, accent.b, 0.40),
            width: 1.0,
            radius: 6.0.into(),
        },
        text_color: Some(accent),
        ..Default::default()
    }
}

pub fn primary_play_button(_theme: &Theme, status: button::Status) -> button::Style {
    let bg = match status {
        button::Status::Hovered | button::Status::Pressed => ACCENT_BRAND_HOVER,
        _ => ACCENT_BRAND,
    };
    button::Style {
        background: Some(Background::Color(bg)),
        text_color: Color::WHITE,
        border: Border {
            color: Color::from_rgba(1.0, 1.0, 1.0, 0.16),
            width: 1.0,
            radius: 18.0.into(),
        },
        ..Default::default()
    }
}

pub fn subtle_icon_button(active: bool) -> impl Fn(&Theme, button::Status) -> button::Style {
    move |_theme, status| {
        let bg = if active {
            Color::from_rgba(1.0, 0.165, 0.333, 0.18)
        } else {
            match status {
                button::Status::Hovered | button::Status::Pressed => BG_HOVER,
                _ => BG_ELEVATED,
            }
        };
        let border_color = if active {
            Color::from_rgba(1.0, 0.165, 0.333, 0.55)
        } else {
            BORDER_SUBTLE
        };
        button::Style {
            background: Some(Background::Color(bg)),
            text_color: if active { ACCENT_BRAND } else { TEXT_PRIMARY },
            border: Border {
                color: border_color,
                width: 1.0,
                radius: 8.0.into(),
            },
            ..Default::default()
        }
    }
}

pub fn close_button(_theme: &Theme, status: button::Status) -> button::Style {
    let (bg, fg) = match status {
        button::Status::Hovered | button::Status::Pressed => (
            Color::from_rgba(0.94, 0.27, 0.27, 0.25),
            Color::from_rgb(0.99, 0.50, 0.50),
        ),
        _ => (BG_ELEVATED, TEXT_MUTED),
    };
    button::Style {
        background: Some(Background::Color(bg)),
        text_color: fg,
        border: Border {
            color: BORDER_SUBTLE,
            width: 1.0,
            radius: 8.0.into(),
        },
        ..Default::default()
    }
}

pub fn tab_button(active: bool) -> impl Fn(&Theme, button::Status) -> button::Style {
    move |_theme, status| {
        let bg = if active {
            Color::WHITE
        } else {
            match status {
                button::Status::Hovered => BG_HOVER,
                _ => BG_ELEVATED,
            }
        };
        button::Style {
            background: Some(Background::Color(bg)),
            text_color: if active { Color::BLACK } else { TEXT_MUTED },
            border: Border {
                color: if active { Color::WHITE } else { BORDER_SUBTLE },
                width: 1.0,
                radius: 8.0.into(),
            },
            ..Default::default()
        }
    }
}

pub fn track_row_button(is_active: bool) -> impl Fn(&Theme, button::Status) -> button::Style {
    move |_theme, status| {
        let bg = if is_active {
            Color::from_rgba(1.0, 0.165, 0.333, 0.14)
        } else {
            match status {
                button::Status::Hovered | button::Status::Pressed => BG_HOVER,
                _ => BG_SURFACE,
            }
        };
        let border_color = if is_active {
            Color::from_rgba(1.0, 0.165, 0.333, 0.45)
        } else {
            BORDER_SUBTLE
        };
        button::Style {
            background: Some(Background::Color(bg)),
            text_color: TEXT_PRIMARY,
            border: Border {
                color: border_color,
                width: 1.0,
                radius: 8.0.into(),
            },
            ..Default::default()
        }
    }
}

pub fn accent_slider(_theme: &Theme, status: slider::Status) -> slider::Style {
    let handle_color = match status {
        slider::Status::Hovered | slider::Status::Dragged => Color::WHITE,
        _ => ACCENT_BRAND,
    };
    slider::Style {
        rail: slider::Rail {
            backgrounds: (
                Background::Color(ACCENT_BRAND),
                Background::Color(Color::from_rgba(1.0, 1.0, 1.0, 0.14)),
            ),
            width: 4.0,
            border: Border {
                radius: 2.0.into(),
                ..Default::default()
            },
        },
        handle: slider::Handle {
            shape: slider::HandleShape::Circle { radius: 6.0 },
            background: Background::Color(handle_color),
            border_width: 1.5,
            border_color: BG_BASE,
        },
    }
}

pub fn search_input(_theme: &Theme, status: text_input::Status) -> text_input::Style {
    let border = match status {
        text_input::Status::Focused => ACCENT_BRAND,
        text_input::Status::Hovered => BORDER_STRONG,
        _ => BORDER_SUBTLE,
    };
    text_input::Style {
        background: Background::Color(BG_ELEVATED),
        border: Border {
            color: border,
            width: 1.0,
            radius: 8.0.into(),
        },
        icon: TEXT_MUTED,
        placeholder: TEXT_MUTED,
        value: TEXT_PRIMARY,
        selection: Color::from_rgba(1.0, 0.165, 0.333, 0.35),
    }
}
