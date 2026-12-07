use iced::widget::{button, container, scrollable, slider, text_input};
use iced::{Background, Border, Color, Theme};

pub const BG_BLACK: Color = Color::from_rgb(0.0, 0.0, 0.0); // #000000
pub const BG_MAIN: Color = Color::from_rgb(0.024, 0.024, 0.031); // #060608
pub const BG_PLAYER: Color = Color::from_rgb(0.031, 0.031, 0.047); // #08080c
pub const BG_SURFACE: Color = Color::from_rgb(0.055, 0.055, 0.078); // #0e0e14
pub const BG_NAV_ACTIVE: Color = Color::from_rgb(0.078, 0.078, 0.102); // #14141a
pub const BG_HOVER: Color = Color::from_rgb(0.086, 0.086, 0.122); // #16161f
pub const BG_INPUT: Color = Color::from_rgb(0.078, 0.078, 0.110); // #14141c

pub const DIVIDER: Color = Color::from_rgb(0.078, 0.078, 0.094); // #141418
pub const BORDER_OUTER: Color = Color::from_rgb(0.094, 0.094, 0.125); // #181820
pub const BORDER_SUBTLE: Color = Color::from_rgba(1.0, 1.0, 1.0, 0.08);
pub const BORDER_STRONG: Color = Color::from_rgba(1.0, 1.0, 1.0, 0.16);

pub const TEXT_PRIMARY: Color = Color::from_rgb(0.957, 0.957, 0.965); // #f4f4f6
pub const TEXT_SECONDARY: Color = Color::from_rgb(0.631, 0.631, 0.667); // #a1a1aa
pub const TEXT_MUTED: Color = Color::from_rgb(0.443, 0.443, 0.478); // #71717a

pub const ACCENT_BRAND: Color = Color::from_rgb(1.0, 0.165, 0.333); // #ff2a55
pub const ACCENT_BRAND_HOVER: Color = Color::from_rgb(0.902, 0.122, 0.278); // #e61f47
pub const ACCENT_EMERALD: Color = Color::from_rgb(0.204, 0.827, 0.600); // #34d399

pub const SOURCE_YT: Color = Color::from_rgb(0.937, 0.267, 0.267); // #ef4444
pub const SOURCE_AUDIUS: Color = Color::from_rgb(0.894, 0.894, 0.906); // #e4e4e7
pub const SOURCE_SC: Color = Color::from_rgb(0.984, 0.573, 0.235); // #fb923c
pub const SOURCE_LOCAL: Color = ACCENT_EMERALD;

pub fn window_frame(_theme: &Theme) -> container::Style {
    container::Style {
        background: Some(Background::Color(BG_MAIN)),
        border: Border {
            color: BORDER_OUTER,
            width: 1.0,
            radius: 0.0.into(),
        },
        text_color: Some(TEXT_PRIMARY),
        ..Default::default()
    }
}

pub fn titlebar_container(_theme: &Theme) -> container::Style {
    container::Style {
        background: Some(Background::Color(BG_BLACK)),
        border: Border {
            radius: 0.0.into(),
            ..Default::default()
        },
        text_color: Some(TEXT_PRIMARY),
        ..Default::default()
    }
}

pub fn sidebar_container(_theme: &Theme) -> container::Style {
    container::Style {
        background: Some(Background::Color(BG_BLACK)),
        border: Border {
            radius: 0.0.into(),
            ..Default::default()
        },
        text_color: Some(TEXT_PRIMARY),
        ..Default::default()
    }
}

pub fn main_canvas(_theme: &Theme) -> container::Style {
    container::Style {
        background: Some(Background::Color(BG_MAIN)),
        border: Border {
            radius: 0.0.into(),
            ..Default::default()
        },
        text_color: Some(TEXT_PRIMARY),
        ..Default::default()
    }
}

pub fn playerbar_container(_theme: &Theme) -> container::Style {
    container::Style {
        background: Some(Background::Color(BG_PLAYER)),
        border: Border {
            radius: 0.0.into(),
            ..Default::default()
        },
        text_color: Some(TEXT_PRIMARY),
        ..Default::default()
    }
}

pub fn divider_box(_theme: &Theme) -> container::Style {
    container::Style {
        background: Some(Background::Color(DIVIDER)),
        ..Default::default()
    }
}

pub fn hero_banner_card(_theme: &Theme) -> container::Style {
    container::Style {
        background: Some(Background::Color(Color::from_rgb(0.059, 0.051, 0.075))),
        border: Border {
            color: Color::from_rgba(1.0, 0.165, 0.333, 0.24),
            width: 1.0,
            radius: 14.0.into(),
        },
        text_color: Some(TEXT_PRIMARY),
        ..Default::default()
    }
}

pub fn accent_bar_strip(_theme: &Theme) -> container::Style {
    container::Style {
        background: Some(Background::Color(ACCENT_BRAND)),
        border: Border {
            radius: 2.0.into(),
            ..Default::default()
        },
        ..Default::default()
    }
}

pub fn playing_dot(_theme: &Theme) -> container::Style {
    container::Style {
        background: Some(Background::Color(ACCENT_EMERALD)),
        border: Border {
            radius: 4.0.into(),
            ..Default::default()
        },
        ..Default::default()
    }
}

pub fn user_pill(_theme: &Theme) -> container::Style {
    container::Style {
        background: Some(Background::Color(BG_INPUT)),
        border: Border {
            color: BORDER_SUBTLE,
            width: 1.0,
            radius: 999.0.into(),
        },
        text_color: Some(TEXT_PRIMARY),
        ..Default::default()
    }
}

pub fn cover_placeholder(radius: f32) -> impl Fn(&Theme) -> container::Style {
    move |_theme| container::Style {
        background: Some(Background::Color(BG_HOVER)),
        border: Border {
            color: BORDER_SUBTLE,
            width: 1.0,
            radius: radius.into(),
        },
        text_color: Some(TEXT_MUTED),
        ..Default::default()
    }
}

pub fn source_pill(accent: Color) -> impl Fn(&Theme) -> container::Style {
    move |_theme| container::Style {
        background: Some(Background::Color(Color::from_rgba(
            accent.r, accent.g, accent.b, 0.14,
        ))),
        border: Border {
            color: Color::from_rgba(accent.r, accent.g, accent.b, 0.32),
            width: 1.0,
            radius: 4.0.into(),
        },
        text_color: Some(accent),
        ..Default::default()
    }
}

pub fn ghost_icon_button(active: bool) -> impl Fn(&Theme, button::Status) -> button::Style {
    move |_theme, status| {
        let bg = match status {
            button::Status::Hovered | button::Status::Pressed => {
                Color::from_rgba(1.0, 1.0, 1.0, 0.08)
            }
            _ => {
                if active {
                    Color::from_rgba(1.0, 0.165, 0.333, 0.14)
                } else {
                    Color::TRANSPARENT
                }
            }
        };
        let fg = if active {
            ACCENT_BRAND
        } else {
            match status {
                button::Status::Hovered | button::Status::Pressed => TEXT_PRIMARY,
                _ => TEXT_SECONDARY,
            }
        };
        button::Style {
            background: Some(Background::Color(bg)),
            text_color: fg,
            border: Border {
                width: 0.0,
                radius: 8.0.into(),
                ..Default::default()
            },
            ..Default::default()
        }
    }
}

pub fn window_control_button(_theme: &Theme, status: button::Status) -> button::Style {
    let (bg, fg) = match status {
        button::Status::Hovered | button::Status::Pressed => {
            (Color::from_rgba(1.0, 1.0, 1.0, 0.10), TEXT_PRIMARY)
        }
        _ => (Color::TRANSPARENT, TEXT_SECONDARY),
    };
    button::Style {
        background: Some(Background::Color(bg)),
        text_color: fg,
        border: Border {
            width: 0.0,
            radius: 0.0.into(),
            ..Default::default()
        },
        ..Default::default()
    }
}

pub fn window_close_button(_theme: &Theme, status: button::Status) -> button::Style {
    let (bg, fg) = match status {
        button::Status::Hovered | button::Status::Pressed => {
            (Color::from_rgb(0.863, 0.149, 0.149), Color::WHITE) // #dc2626
        }
        _ => (Color::TRANSPARENT, TEXT_SECONDARY),
    };
    button::Style {
        background: Some(Background::Color(bg)),
        text_color: fg,
        border: Border {
            width: 0.0,
            radius: 0.0.into(),
            ..Default::default()
        },
        ..Default::default()
    }
}

pub fn sidebar_nav_button(active: bool) -> impl Fn(&Theme, button::Status) -> button::Style {
    move |_theme, status| {
        let bg = if active {
            BG_NAV_ACTIVE
        } else {
            match status {
                button::Status::Hovered | button::Status::Pressed => {
                    Color::from_rgb(0.055, 0.055, 0.071) // #0e0e12
                }
                _ => Color::TRANSPARENT,
            }
        };
        button::Style {
            background: Some(Background::Color(bg)),
            text_color: if active {
                TEXT_PRIMARY
            } else {
                match status {
                    button::Status::Hovered | button::Status::Pressed => TEXT_PRIMARY,
                    _ => TEXT_SECONDARY,
                }
            },
            border: Border {
                width: 0.0,
                radius: 8.0.into(),
                ..Default::default()
            },
            ..Default::default()
        }
    }
}

pub fn circle_play_button(radius: f32) -> impl Fn(&Theme, button::Status) -> button::Style {
    move |_theme, status| {
        let bg = match status {
            button::Status::Hovered | button::Status::Pressed => ACCENT_BRAND_HOVER,
            button::Status::Disabled => Color::from_rgba(1.0, 0.165, 0.333, 0.35),
            _ => ACCENT_BRAND,
        };
        button::Style {
            background: Some(Background::Color(bg)),
            text_color: Color::WHITE,
            border: Border {
                width: 0.0,
                radius: radius.into(),
                ..Default::default()
            },
            ..Default::default()
        }
    }
}

pub fn pill_chip_button(active: bool) -> impl Fn(&Theme, button::Status) -> button::Style {
    move |_theme, status| {
        let bg = if active {
            Color::WHITE
        } else {
            match status {
                button::Status::Hovered | button::Status::Pressed => BG_HOVER,
                _ => BG_INPUT,
            }
        };
        button::Style {
            background: Some(Background::Color(bg)),
            text_color: if active { Color::BLACK } else { TEXT_SECONDARY },
            border: Border {
                color: if active { Color::WHITE } else { BORDER_SUBTLE },
                width: 1.0,
                radius: 999.0.into(),
            },
            ..Default::default()
        }
    }
}

pub fn track_row_button(is_active: bool) -> impl Fn(&Theme, button::Status) -> button::Style {
    move |_theme, status| {
        let bg = if is_active {
            Color::from_rgba(1.0, 0.165, 0.333, 0.12)
        } else {
            match status {
                button::Status::Hovered | button::Status::Pressed => {
                    Color::from_rgb(0.071, 0.071, 0.102) // #12121a
                }
                _ => Color::TRANSPARENT,
            }
        };
        button::Style {
            background: Some(Background::Color(bg)),
            text_color: TEXT_PRIMARY,
            border: Border {
                width: 0.0,
                radius: 8.0.into(),
                ..Default::default()
            },
            ..Default::default()
        }
    }
}

pub fn card_button(is_active: bool) -> impl Fn(&Theme, button::Status) -> button::Style {
    move |_theme, status| {
        let hovered = matches!(status, button::Status::Hovered | button::Status::Pressed);
        let bg = if is_active {
            Color::from_rgba(1.0, 0.165, 0.333, 0.13)
        } else if hovered {
            BG_HOVER
        } else {
            BG_SURFACE
        };
        let (border_width, border_color) = if is_active {
            (1.0, Color::from_rgba(1.0, 0.165, 0.333, 0.45))
        } else if hovered {
            (1.0, BORDER_STRONG)
        } else {
            (0.0, Color::TRANSPARENT)
        };
        button::Style {
            background: Some(Background::Color(bg)),
            text_color: TEXT_PRIMARY,
            border: Border {
                color: border_color,
                width: border_width,
                radius: 10.0.into(),
            },
            ..Default::default()
        }
    }
}

pub fn search_pill_input(_theme: &Theme, status: text_input::Status) -> text_input::Style {
    let border = match status {
        text_input::Status::Focused => ACCENT_BRAND,
        text_input::Status::Hovered => BORDER_STRONG,
        _ => BORDER_SUBTLE,
    };
    text_input::Style {
        background: Background::Color(BG_INPUT),
        border: Border {
            color: border,
            width: 1.0,
            radius: 18.0.into(),
        },
        icon: TEXT_MUTED,
        placeholder: TEXT_MUTED,
        value: TEXT_PRIMARY,
        selection: Color::from_rgba(1.0, 0.165, 0.333, 0.35),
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
                Background::Color(Color::from_rgba(1.0, 1.0, 1.0, 0.12)),
            ),
            width: 3.0,
            border: Border {
                radius: 2.0.into(),
                ..Default::default()
            },
        },
        handle: slider::Handle {
            shape: slider::HandleShape::Circle { radius: 5.0 },
            background: Background::Color(handle_color),
            border_width: 0.0,
            border_color: Color::TRANSPARENT,
        },
    }
}

pub fn subtle_scrollable(_theme: &Theme, status: scrollable::Status) -> scrollable::Style {
    let thumb_alpha = match status {
        scrollable::Status::Hovered { .. } | scrollable::Status::Dragged { .. } => 0.35,
        _ => 0.14,
    };
    let rail = scrollable::Rail {
        background: None,
        border: Border::default(),
        scroller: scrollable::Scroller {
            color: Color::from_rgba(1.0, 1.0, 1.0, thumb_alpha),
            border: Border {
                radius: 4.0.into(),
                ..Default::default()
            },
        },
    };
    scrollable::Style {
        container: container::Style::default(),
        vertical_rail: rail,
        horizontal_rail: rail,
        gap: None,
    }
}
