use crate::player_state::AppView;
use crate::ui_icons::*;
use serde::Deserialize;

#[derive(Debug, Clone)]
pub struct TourStepDef {
    pub id: &'static str,
    pub target: Option<&'static str>,
    pub fallback_target: Option<&'static str>,
    pub required_view: Option<AppView>,
    pub requires_queue_open: bool,
    pub max_spotlight_height: Option<f64>,
    pub icon_svg: &'static str,
    pub badge_vi: &'static str,
    pub badge_en: &'static str,
    pub title_vi: &'static str,
    pub title_en: &'static str,
    pub desc_vi: &'static str,
    pub desc_en: &'static str,
    pub tip_vi: Option<&'static str>,
    pub tip_en: Option<&'static str>,
}

#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
pub struct TourSpotlightRect {
    pub top: f64,
    pub left: f64,
    pub width: f64,
    pub height: f64,
    pub vw: f64,
    pub vh: f64,
}

pub fn tour_steps() -> Vec<TourStepDef> {
    vec![
        TourStepDef {
            id: "welcome",
            target: None,
            fallback_target: None,
            required_view: None,
            requires_queue_open: false,
            max_spotlight_height: None,
            icon_svg: ICON_SPARKLES,
            badge_vi: "CHÀO MỪNG",
            badge_en: "WELCOME",
            title_vi: "Chào mừng đến với Spytify!",
            title_en: "Welcome to Spytify!",
            desc_vi: "Ứng dụng gồm 2 không gian chính: Trình phát nhạc Spytify (tìm nhạc đa nguồn, Smart DJ AI, bảng TrackTable, tải Offline, Album đĩa than) và Cộng đồng Spy Jam (phòng thoại, chat, Nghe cùng bạn bè).",
            desc_en: "Spytify combines two workspaces: the Spytify Music Player (multi-source search, Smart DJ AI, TrackTable, Offline downloads, Vinyl Albums) and Spy Jam Community (voice rooms, chat, Listen Along).",
            tip_vi: Some("Mẹo: Bạn có thể bấm phím ← / → hoặc click thẳng các chấm bên dưới để chuyển bước."),
            tip_en: Some("Tip: Use ← / → keys or click the step dots below to jump between steps."),
        },
        TourStepDef {
            id: "home-smartdj",
            target: Some(r#"[data-tour="home-smartdj"]"#),
            fallback_target: None,
            required_view: Some(AppView::Home),
            requires_queue_open: false,
            max_spotlight_height: Some(330.0),
            icon_svg: ICON_AUDIO_LINES,
            badge_vi: "TRANG CHỦ & SMART DJ",
            badge_en: "HOME & SMART DJ",
            title_vi: "Trang chủ & Khám phá âm nhạc cùng Smart DJ",
            title_en: "Home & Smart DJ Music Discovery",
            desc_vi: "Màn hình chính tổng hợp Hero Showcase, nghệ sĩ nghe gần đây và bảng xếp hạng Trending TOP 10. Bấm vào bất kỳ bài hát hoặc nghệ sĩ nào để phát ngay.",
            desc_en: "Explore the Hero Showcase, recently listened artists, and Trending TOP 10 chart. Click any track or artist to start listening immediately.",
            tip_vi: None,
            tip_en: None,
        },
        TourStepDef {
            id: "search",
            target: Some(r#"[data-tour="titlebar-search"]"#),
            fallback_target: None,
            required_view: None,
            requires_queue_open: false,
            max_spotlight_height: None,
            icon_svg: ICON_SEARCH,
            badge_vi: "TÌM KIẾM ĐA NGUỒN",
            badge_en: "MULTI-SOURCE SEARCH",
            title_vi: "Tìm kiếm toàn cục & đưa thẳng vào Hàng chờ",
            title_en: "Global Search & Instant Queue Actions",
            desc_vi: "Gõ tên bài hát, nghệ sĩ hoặc dán link YouTube, SoundCloud, Audius để tìm song song đa nguồn. Nhấn Ctrl+K hoặc / ở bất kỳ đâu để mở nhanh thanh tìm kiếm.",
            desc_en: "Type any song, artist, or paste YouTube/SoundCloud/Audius URLs for multi-source search. Press Ctrl+K or / anywhere to focus.",
            tip_vi: None,
            tip_en: None,
        },
        TourStepDef {
            id: "sidebar",
            target: Some(r#"[data-tour="sidebar-nav"]"#),
            fallback_target: None,
            required_view: None,
            requires_queue_open: false,
            max_spotlight_height: None,
            icon_svg: ICON_COMPASS,
            badge_vi: "ĐIỀU HƯỚNG & THƯ VIỆN",
            badge_en: "NAVIGATION & LIBRARY",
            title_vi: "Chuyển đổi nguồn nhạc & chọn thư mục máy",
            title_en: "Switch Music Sources & Local Folder",
            desc_vi: "Thanh bên trái giúp chuyển nhanh giữa Trang chủ, Spy Jam, Album của tôi, Nhạc máy tính, YouTube, SoundCloud, Audius 320K và Yêu thích (bấm + để chọn thư mục máy).",
            desc_en: "Quickly switch between Home, Spy Jam, My Albums, Local Music, YouTube, SoundCloud, Audius 320K, and Favorites (click + to pick a local music folder).",
            tip_vi: None,
            tip_en: None,
        },
        TourStepDef {
            id: "tracktable-toolbar",
            target: Some(r#"[data-tour="tracktable-toolbar"]"#),
            fallback_target: Some(r#"[data-tour="tracktable-list"]"#),
            required_view: Some(AppView::YouTube),
            requires_queue_open: false,
            max_spotlight_height: None,
            icon_svg: ICON_ARROW_UP_DOWN,
            badge_vi: "TRACKTABLE (1/2) • LỌC & SẮP XẾP",
            badge_en: "TRACKTABLE (1/2) • FILTER & SORT",
            title_vi: "Lọc nhanh & Sắp xếp bảng bài hát bằng Rust",
            title_en: "Quick Filter & Instant TrackTable Sorting",
            desc_vi: "Thanh công cụ ngay trên bảng bài hát cho phép gõ lọc tức thì theo tên bài/nghệ sĩ và đổi chế độ sắp xếp (Mặc định, Tên A-Z, Nghệ sĩ, Thời lượng).",
            desc_en: "Filter tracks instantaneously by title or artist and sort by Default, Title A-Z, Artist, or Duration.",
            tip_vi: None,
            tip_en: None,
        },
        TourStepDef {
            id: "tracktable-rows",
            target: Some(r#"[data-tour="tracktable-list"]"#),
            fallback_target: None,
            required_view: Some(AppView::YouTube),
            requires_queue_open: false,
            max_spotlight_height: Some(360.0),
            icon_svg: ICON_PLAY,
            badge_vi: "TRACKTABLE (2/2) • THAO TÁC TỪNG BÀI",
            badge_en: "TRACKTABLE (2/2) • ROW ACTIONS",
            title_vi: "Tương tác trực tiếp trên từng dòng TrackTable",
            title_en: "Direct TrackTable Row Controls",
            desc_vi: "Bấm trực tiếp một dòng để phát ngay; các nút bên phải từng bài cho phép Tải về máy (Offline), Thêm vào Album (+) và Yêu thích (Tim).",
            desc_en: "Click any row to play immediately; action buttons on the right let you Download Offline, Add to Album (+), and Favorite (Heart).",
            tip_vi: None,
            tip_en: None,
        },
        TourStepDef {
            id: "queue-smartdj",
            target: Some(r#"[data-tour="queue-drawer"]"#),
            fallback_target: None,
            required_view: None,
            requires_queue_open: true,
            max_spotlight_height: Some(460.0),
            icon_svg: ICON_QUEUE,
            badge_vi: "HÀNG ĐỢI & CHẾ ĐỘ SMART DJ",
            badge_en: "QUEUE & SMART DJ",
            title_vi: "Danh sách phát Hàng đợi & Smart DJ AI gợi ý tiếp",
            title_en: "Play Queue & Smart DJ Next Pick",
            desc_vi: "Ngăn Hàng đợi bên phải cho phép Trộn bài, Lặp lại, đổi chế độ Smart DJ (FRESH / MIX / Tắt), làm mới danh sách 'Smart DJ gợi ý bài tiếp theo' và thêm nhanh vào hàng đợi.",
            desc_en: "Control Shuffle, Repeat, cycle Smart DJ mode (FRESH / MIX / Off), refresh 'Smart DJ Up Next' recommendations, and queue tracks in one click.",
            tip_vi: None,
            tip_en: None,
        },
        TourStepDef {
            id: "albums",
            target: Some(r#"[data-tour="albums-view"]"#),
            fallback_target: None,
            required_view: Some(AppView::Albums),
            requires_queue_open: false,
            max_spotlight_height: Some(360.0),
            icon_svg: ICON_DISC,
            badge_vi: "ALBUM HỘP ĐĨA THAN",
            badge_en: "VINYL ALBUMS",
            title_vi: "Tạo Album, Nhập từ Link & Đĩa than xoay",
            title_en: "Create Albums, Import from Link & Spinning Vinyl",
            desc_vi: "Di chuột qua bìa Album để thấy chồng 3 lớp bìa và đĩa than xoay tròn! Bạn có thể bấm 'Nhập từ Link' để sao chép nguyên playlist từ YouTube, Spotify hoặc SoundCloud vào Album.",
            desc_en: "Hover any album cover to reveal the 3-layer vinyl stack and spinning disc! Click 'Import Link' to clone YouTube, Spotify, or SoundCloud playlists straight into an album.",
            tip_vi: None,
            tip_en: None,
        },
        TourStepDef {
            id: "playerbar",
            target: Some(r#"[data-tour="playerbar"]"#),
            fallback_target: None,
            required_view: None,
            requires_queue_open: false,
            max_spotlight_height: None,
            icon_svg: ICON_SLIDERS,
            badge_vi: "THANH PHÁT NHẠC & TIỆN ÍCH",
            badge_en: "PLAYER BAR & AUDIO FX",
            title_vi: "Equalizer, Karaoke, MV YouTube & Mini Player",
            title_en: "Equalizer, Karaoke, YouTube MV & Mini Player",
            desc_vi: "Thanh phát nhạc tích hợp Timeline trên đỉnh, nút Tải Offline, Equalizer 10 băng tần, Karaoke toàn màn hình, ghim MV YouTube PiP 4 góc và thu gọn PlayerBar / Mini Player.",
            desc_en: "Top-edge timeline, Offline Download, 10-band Equalizer, Fullscreen Karaoke, 4-corner YouTube MV PiP, and Mini Player mode.",
            tip_vi: Some("Mẹo: Dùng phím Space (Phát/Tạm dừng), Ctrl+←/→ (Chuyển bài), Ctrl+↑/↓ (Âm lượng), M (Mute)."),
            tip_en: Some("Tip: Use Space (Play/Pause), Ctrl+←/→ (Prev/Next), Ctrl+↑/↓ (Volume), M (Mute)."),
        },
        TourStepDef {
            id: "spyjam-rail",
            target: Some(r#"[data-tour="spyjam-rail"]"#),
            fallback_target: None,
            required_view: Some(AppView::SpyJam),
            requires_queue_open: false,
            max_spotlight_height: None,
            icon_svg: ICON_RADIO,
            badge_vi: "SPY JAM (1/3) • MÁY CHỦ & BẠN BÈ",
            badge_en: "SPY JAM (1/3) • SERVERS & DMS",
            title_vi: "Spy Jam: Thanh Máy chủ & Tin nhắn trực tiếp (DM)",
            title_en: "Spy Jam: Server Rail & Direct Messages",
            desc_vi: "Chuyển qua lại giữa Tin nhắn riêng 1-1 / Bạn bè và các Máy chủ cộng đồng của bạn hoặc bấm + để tạo máy chủ âm nhạc mới.",
            desc_en: "Switch between 1-1 Direct Messages / Friends and your Community Servers, or click + to create a new music server.",
            tip_vi: None,
            tip_en: None,
        },
        TourStepDef {
            id: "spyjam-channels",
            target: Some(r#"[data-tour="spyjam-channels"]"#),
            fallback_target: None,
            required_view: Some(AppView::SpyJam),
            requires_queue_open: false,
            max_spotlight_height: None,
            icon_svg: ICON_HEADPHONES,
            badge_vi: "SPY JAM (2/3) • KÊNH CHAT & PHÒNG THOẠI",
            badge_en: "SPY JAM (2/3) • CHAT & VOICE",
            title_vi: "Kênh thoại WebRTC, Gọi 1-1 & Bot /play",
            title_en: "WebRTC Voice Rooms, 1-1 Calls & Bot /play",
            desc_vi: "Tham gia kênh chat #general (gõ /play <tên bài> để gọi nhạc), vào phòng thoại nhiều người hoặc gọi trực tiếp 1-1 kèm Watch Party MV cùng bạn bè.",
            desc_en: "Chat with /play track commands, join WebRTC voice channels, start 1-1 DM calls, or watch synchronized MV Watch Parties.",
            tip_vi: None,
            tip_en: None,
        },
        TourStepDef {
            id: "spyjam-active",
            target: Some(r#"[data-tour="spyjam-active"]"#),
            fallback_target: None,
            required_view: Some(AppView::SpyJam),
            requires_queue_open: false,
            max_spotlight_height: None,
            icon_svg: ICON_USERS,
            badge_vi: "SPY JAM (3/3) • ĐANG HOẠT ĐỘNG & NGHE CÙNG",
            badge_en: "SPY JAM (3/3) • ONLINE & LISTEN ALONG",
            title_vi: "Xem thành viên online & Nghe cùng bạn bè",
            title_en: "Active Peers & Listen Along",
            desc_vi: "Theo dõi bạn bè đang online, xem bài hát họ đang phát theo thời gian thực và bật Nghe cùng để đồng bộ nhạc chung nhịp.",
            desc_en: "See online members, view what track they are listening to live, and toggle Listen Along to sync playback.",
            tip_vi: None,
            tip_en: None,
        },
    ]
}

pub fn compute_tour_card_position(
    rect: Option<&TourSpotlightRect>,
    card_w: f64,
    card_h: f64,
) -> (f64, f64) {
    let vw = rect.map(|r| r.vw).filter(|&v| v > 100.0).unwrap_or(1240.0);
    let vh = rect.map(|r| r.vh).filter(|&v| v > 100.0).unwrap_or(780.0);
    let pad = 16.0;
    let max_left = (vw - card_w - pad).max(pad);
    let max_top = (vh - card_h - pad).max(56.0);

    let Some(r) = rect else {
        let cx = ((vw - card_w) * 0.5).clamp(pad, max_left);
        let cy = ((vh - card_h) * 0.5).clamp(56.0, max_top);
        return (cx, cy);
    };

    let gap = 14.0;
    let right_space = vw - (r.left + r.width);
    let left_space = r.left;
    let bottom_space = vh - (r.top + r.height);
    let top_space = r.top;

    let (raw_left, raw_top) = if bottom_space >= card_h + gap + 12.0 {
        (r.left, r.top + r.height + gap)
    } else if top_space >= card_h + gap + 50.0 {
        (r.left, r.top - card_h - gap)
    } else if right_space >= card_w + gap + 12.0 {
        (r.left + r.width + gap, r.top)
    } else if left_space >= card_w + gap + 12.0 {
        (r.left - card_w - gap, r.top)
    } else {
        ((vw - card_w) * 0.5, (vh - card_h) * 0.5)
    };

    (raw_left.clamp(pad, max_left), raw_top.clamp(56.0, max_top))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn computes_clamped_tour_card_positions() {
        let (cx, cy) = compute_tour_card_position(None, 372.0, 260.0);
        assert!((cx - 434.0).abs() < 0.5);
        assert!((cy - 260.0).abs() < 0.5);

        let top_left = TourSpotlightRect {
            top: 48.0,
            left: 16.0,
            width: 220.0,
            height: 200.0,
            vw: 1240.0,
            vh: 780.0,
        };
        let (bx, by) = compute_tour_card_position(Some(&top_left), 372.0, 260.0);
        assert!((bx - 16.0).abs() < 0.5);
        assert!((by - 262.0).abs() < 0.5);

        let tight = TourSpotlightRect {
            top: 700.0,
            left: 1050.0,
            width: 180.0,
            height: 70.0,
            vw: 1240.0,
            vh: 780.0,
        };
        let (tx, ty) = compute_tour_card_position(Some(&tight), 372.0, 260.0);
        assert!(tx >= 16.0 && tx <= 1240.0 - 372.0 - 16.0);
        assert!(ty >= 56.0 && ty <= 780.0 - 260.0 - 16.0);
    }
}
