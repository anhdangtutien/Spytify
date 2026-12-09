use crate::models::{SearchResult, Track, TrackSource};

pub fn format_duration(secs: f64) -> String {
    if !secs.is_finite() || secs < 0.0 {
        return "0:00".to_string();
    }
    let total = secs.floor() as u64;
    let hours = total / 3600;
    let mins = (total % 3600) / 60;
    let rem = total % 60;
    if hours > 0 {
        format!("{hours}:{mins:02}:{rem:02}")
    } else {
        format!("{mins}:{rem:02}")
    }
}

/// UTF-8 safe truncation measured in Unicode scalar values so Vietnamese text never splits mid-codepoint.
#[allow(dead_code)]
pub fn truncate_chars(text: &str, max_chars: usize) -> String {
    if max_chars == 0 {
        return String::new();
    }
    let mut iter = text.chars();
    let collected: String = iter.by_ref().take(max_chars).collect();
    if iter.next().is_some() {
        let trimmed: String = collected.chars().take(max_chars.saturating_sub(1)).collect();
        format!("{trimmed}…")
    } else {
        collected
    }
}

pub fn source_badge_label(source: &TrackSource) -> &'static str {
    match source {
        TrackSource::YouTube => "YT",
        TrackSource::Audius => "320K",
        TrackSource::SoundCloud => "SC",
        TrackSource::Local => "LOCAL",
    }
}

pub fn search_result_to_track(res: SearchResult) -> Track {
    let prefix = match res.source {
        TrackSource::YouTube => "yt",
        TrackSource::Audius => "aud",
        TrackSource::SoundCloud => "sc",
        TrackSource::Local => "loc",
    };
    Track {
        id: format!("{prefix}_{}", res.url_or_id),
        title: res.title,
        artist: res.artist,
        album: res.album,
        duration_secs: res.duration_secs,
        path_or_url: res.url_or_id,
        cover_art: res.thumbnail,
        source: res.source,
        file_size_bytes: None,
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AppView {
    Home,
    Search,
    SpyJam,
    Albums,
    Local,
    YouTube,
    SoundCloud,
    Audius,
    Favorites,
    #[allow(dead_code)]
    History,
    #[allow(dead_code)]
    Queue,
    Profile,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SearchSourceFilter {
    All,
    YouTube,
    Audius,
    SoundCloud,
    Local,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum TrackSortMode {
    #[default]
    Default,
    TitleAsc,
    ArtistAsc,
    DurationDesc,
}

impl TrackSortMode {
    pub fn cycle(self) -> Self {
        match self {
            TrackSortMode::Default => TrackSortMode::TitleAsc,
            TrackSortMode::TitleAsc => TrackSortMode::ArtistAsc,
            TrackSortMode::ArtistAsc => TrackSortMode::DurationDesc,
            TrackSortMode::DurationDesc => TrackSortMode::Default,
        }
    }

    pub fn label(self, vi: bool) -> &'static str {
        match (self, vi) {
            (TrackSortMode::Default, true) => "Mặc định",
            (TrackSortMode::Default, false) => "Default",
            (TrackSortMode::TitleAsc, true) => "Tên A-Z",
            (TrackSortMode::TitleAsc, false) => "Title A-Z",
            (TrackSortMode::ArtistAsc, true) => "Nghệ sĩ",
            (TrackSortMode::ArtistAsc, false) => "Artist",
            (TrackSortMode::DurationDesc, true) => "Thời lượng",
            (TrackSortMode::DurationDesc, false) => "Duration",
        }
    }
}

pub fn filter_and_sort_tracks(
    tracks: &[Track],
    filter_text: &str,
    sort: TrackSortMode,
) -> Vec<Track> {
    let needle = filter_text.trim().to_lowercase();
    let mut out: Vec<Track> = if needle.is_empty() {
        tracks.to_vec()
    } else {
        tracks
            .iter()
            .filter(|t| {
                t.title.to_lowercase().contains(&needle)
                    || t.artist.to_lowercase().contains(&needle)
            })
            .cloned()
            .collect()
    };
    match sort {
        TrackSortMode::Default => {}
        TrackSortMode::TitleAsc => {
            out.sort_by(|a, b| a.title.to_lowercase().cmp(&b.title.to_lowercase()));
        }
        TrackSortMode::ArtistAsc => {
            out.sort_by(|a, b| a.artist.to_lowercase().cmp(&b.artist.to_lowercase()));
        }
        TrackSortMode::DurationDesc => {
            out.sort_by(|a, b| b.duration_secs.cmp(&a.duration_secs));
        }
    }
    out
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WindowMode {
    Full,
    Mini,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum RepeatMode {
    #[default]
    All,
    One,
    Off,
}

impl RepeatMode {
    pub fn cycle(self) -> Self {
        match self {
            RepeatMode::All => RepeatMode::One,
            RepeatMode::One => RepeatMode::Off,
            RepeatMode::Off => RepeatMode::All,
        }
    }
}

#[derive(Debug, Clone)]
pub struct NavHistory {
    entries: Vec<AppView>,
    cursor: usize,
}

impl NavHistory {
    pub fn new(initial: AppView) -> Self {
        Self {
            entries: vec![initial],
            cursor: 0,
        }
    }

    pub fn current(&self) -> AppView {
        self.entries[self.cursor]
    }

    pub fn navigate(&mut self, view: AppView) {
        if self.current() == view {
            return;
        }
        self.entries.truncate(self.cursor + 1);
        self.entries.push(view);
        self.cursor = self.entries.len() - 1;
    }

    pub fn can_back(&self) -> bool {
        self.cursor > 0
    }

    pub fn can_forward(&self) -> bool {
        self.cursor + 1 < self.entries.len()
    }

    pub fn back(&mut self) -> Option<AppView> {
        if !self.can_back() {
            return None;
        }
        self.cursor -= 1;
        Some(self.current())
    }

    pub fn forward(&mut self) -> Option<AppView> {
        if !self.can_forward() {
            return None;
        }
        self.cursor += 1;
        Some(self.current())
    }
}

#[derive(Debug, Clone)]
pub struct QueueNavigator {
    pub tracks: Vec<Track>,
    pub current_index: Option<usize>,
    pub is_shuffle: bool,
    pub repeat_mode: RepeatMode,
    rng_state: u64,
}

impl Default for QueueNavigator {
    fn default() -> Self {
        Self {
            tracks: Vec::new(),
            current_index: None,
            is_shuffle: false,
            repeat_mode: RepeatMode::All,
            rng_state: 0x9E37_79B9_7F4A_7C15,
        }
    }
}

impl QueueNavigator {
    pub fn with_tracks(tracks: Vec<Track>) -> Self {
        Self {
            tracks,
            ..Default::default()
        }
    }

    pub fn set_queue_and_play(&mut self, tracks: Vec<Track>, index: usize) -> Option<Track> {
        if index >= tracks.len() {
            return None;
        }
        self.tracks = tracks;
        self.current_index = Some(index);
        self.tracks.get(index).cloned()
    }

    fn next_random_index(&mut self, len: usize, current: Option<usize>) -> usize {
        if len <= 1 {
            return 0;
        }
        // Xorshift64* PRNG avoids external rand dependency.
        let mut x = self.rng_state;
        x ^= x >> 12;
        x ^= x << 25;
        x ^= x >> 27;
        self.rng_state = x.max(1);
        let mut idx = ((x.wrapping_mul(0x2545_F491_4F6C_DD1D)) as usize) % len;
        if Some(idx) == current {
            idx = (idx + 1) % len;
        }
        idx
    }

    /// Manual skip: always moves to another track (respecting shuffle when enabled).
    pub fn next_track(&mut self) -> Option<Track> {
        let len = self.tracks.len();
        if len == 0 {
            return None;
        }
        let next_idx = if self.is_shuffle {
            self.next_random_index(len, self.current_index)
        } else {
            match self.current_index {
                Some(idx) => (idx + 1) % len,
                None => 0,
            }
        };
        self.current_index = Some(next_idx);
        self.tracks.get(next_idx).cloned()
    }

    /// Auto-advance on track completion: respects RepeatMode::One / Off / All and shuffle.
    pub fn next_track_auto(&mut self) -> Option<Track> {
        let len = self.tracks.len();
        if len == 0 {
            return None;
        }
        match self.repeat_mode {
            RepeatMode::One => {
                let idx = self.current_index.unwrap_or(0).min(len - 1);
                self.current_index = Some(idx);
                self.tracks.get(idx).cloned()
            }
            RepeatMode::Off => {
                if self.is_shuffle {
                    let idx = self.next_random_index(len, self.current_index);
                    self.current_index = Some(idx);
                    self.tracks.get(idx).cloned()
                } else {
                    match self.current_index {
                        Some(idx) if idx + 1 < len => {
                            let next = idx + 1;
                            self.current_index = Some(next);
                            self.tracks.get(next).cloned()
                        }
                        Some(_) => None,
                        None => {
                            self.current_index = Some(0);
                            self.tracks.first().cloned()
                        }
                    }
                }
            }
            RepeatMode::All => self.next_track(),
        }
    }

    pub fn prev_track(&mut self) -> Option<Track> {
        if self.tracks.is_empty() {
            return None;
        }
        let prev_idx = match self.current_index {
            Some(0) | None => self.tracks.len().saturating_sub(1),
            Some(idx) => idx - 1,
        };
        self.current_index = Some(prev_idx);
        self.tracks.get(prev_idx).cloned()
    }

    /// Peek previous track without mutating current_index (for PlayerBar hover preview card).
    pub fn peek_prev(&self) -> Option<Track> {
        if self.tracks.len() <= 1 {
            return None;
        }
        let prev_idx = match self.current_index {
            Some(0) | None => self.tracks.len().saturating_sub(1),
            Some(idx) => idx - 1,
        };
        self.tracks.get(prev_idx).cloned()
    }

    /// Peek next track without mutating current_index (for PlayerBar hover preview card).
    pub fn peek_next(&self) -> Option<Track> {
        if self.tracks.len() <= 1 {
            return None;
        }
        let next_idx = match self.current_index {
            Some(idx) => (idx + 1) % self.tracks.len(),
            None => 0,
        };
        self.tracks.get(next_idx).cloned()
    }

    pub fn remove_at(&mut self, index: usize) {
        if index >= self.tracks.len() {
            return;
        }
        self.tracks.remove(index);
        if self.tracks.is_empty() {
            self.current_index = None;
            return;
        }
        if let Some(cur) = self.current_index {
            if index < cur {
                self.current_index = Some(cur - 1);
            } else if index == cur {
                if cur >= self.tracks.len() {
                    self.current_index = Some(self.tracks.len() - 1);
                }
            }
        }
    }

    pub fn clear(&mut self) {
        self.tracks.clear();
        self.current_index = None;
    }

    pub fn enqueue(&mut self, track: Track) -> bool {
        if self.tracks.iter().any(|t| t.id == track.id) {
            return false;
        }
        self.tracks.push(track);
        true
    }

    pub fn move_track(&mut self, from: usize, to: usize) -> bool {
        if !reorder_vec(&mut self.tracks, from, to) {
            return false;
        }
        if let Some(cur) = self.current_index {
            self.current_index = Some(if cur == from {
                to
            } else if from < cur && cur <= to {
                cur - 1
            } else if to <= cur && cur < from {
                cur + 1
            } else {
                cur
            });
        }
        true
    }
}

pub fn reorder_vec<T>(items: &mut Vec<T>, from: usize, to: usize) -> bool {
    if from == to || from >= items.len() || to >= items.len() {
        return false;
    }
    let item = items.remove(from);
    items.insert(to, item);
    true
}

pub fn compute_effective_crossfade_secs(configured_secs: u32, track_duration_secs: f64) -> f64 {
    if configured_secs == 0 {
        return 0.0;
    }
    let cfg = configured_secs as f64;
    if track_duration_secs.is_finite() && track_duration_secs > 10.0 {
        cfg.min((track_duration_secs * 0.45).max(1.5))
    } else {
        0.0
    }
}

pub fn should_crossfade_repeat_one(
    is_manual_skip: bool,
    repeat_mode: RepeatMode,
    effective_cf_secs: f64,
) -> bool {
    !is_manual_skip && repeat_mode == RepeatMode::One && effective_cf_secs > 0.0
}

pub fn compute_crossfade_out_gain(remaining_secs: f64, effective_cf_secs: f64) -> f32 {
    if effective_cf_secs <= 0.0 || remaining_secs >= effective_cf_secs {
        return 1.0;
    }
    if remaining_secs <= 0.0 {
        return 0.08;
    }
    let t = (remaining_secs / effective_cf_secs).clamp(0.0, 1.0);
    ((t * std::f64::consts::FRAC_PI_2).sin() as f32).clamp(0.08, 1.0)
}

pub fn compute_crossfade_in_gain(elapsed_secs: f64, fade_in_secs: f64) -> f32 {
    if fade_in_secs <= 0.0 || elapsed_secs >= fade_in_secs {
        return 1.0;
    }
    if elapsed_secs <= 0.0 {
        return 0.12;
    }
    let t = (elapsed_secs / fade_in_secs).clamp(0.0, 1.0);
    ((t * std::f64::consts::FRAC_PI_2).sin() as f32).clamp(0.12, 1.0)
}

/// Computes `--accent`, `--accent-fg` (text inside filled accent buttons), and `--accent-ink` (text/icons on light paper).
pub fn compute_accent_css_vars(accent_hex: &str, is_light: bool) -> String {
    let raw = accent_hex.trim();
    let hex = raw.strip_prefix('#').unwrap_or(raw);
    let (r, g, b) = if hex.len() == 6 {
        let rr = u8::from_str_radix(&hex[0..2], 16).unwrap_or(255);
        let gg = u8::from_str_radix(&hex[2..4], 16).unwrap_or(42);
        let bb = u8::from_str_radix(&hex[4..6], 16).unwrap_or(85);
        (rr as f64, gg as f64, bb as f64)
    } else if hex.len() == 3 {
        let rr = u8::from_str_radix(&hex[0..1].repeat(2), 16).unwrap_or(255);
        let gg = u8::from_str_radix(&hex[1..2].repeat(2), 16).unwrap_or(42);
        let bb = u8::from_str_radix(&hex[2..3].repeat(2), 16).unwrap_or(85);
        (rr as f64, gg as f64, bb as f64)
    } else {
        (255.0, 42.0, 85.0)
    };
    let lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0;
    let accent_fg = if lum > 0.62 { "#09090b" } else { "#ffffff" };
    let accent_ink = if is_light && lum > 0.66 { "#1f242d" } else { accent_hex };
    format!("--accent:{accent_hex};--accent-fg:{accent_fg};--accent-ink:{accent_ink};")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_track(id: &str) -> Track {
        Track {
            id: id.to_string(),
            title: format!("Title {id}"),
            artist: "Ferrum".to_string(),
            album: "Alpha".to_string(),
            duration_secs: 200,
            path_or_url: "dQw4w9WgXcQ".to_string(),
            cover_art: None,
            source: TrackSource::YouTube,
            file_size_bytes: None,
        }
    }

    #[test]
    fn formats_standard_and_long_durations() {
        assert_eq!(format_duration(-5.0), "0:00");
        assert_eq!(format_duration(65.9), "1:05");
        assert_eq!(format_duration(3661.0), "1:01:01");
        assert_eq!(format_duration(36000.0), "10:00:00");
    }

    #[test]
    fn truncates_ascii_and_vietnamese_safely() {
        assert_eq!(truncate_chars("Hello", 10), "Hello");
        assert_eq!(truncate_chars("Chào mừng trở lại Spytify", 12), "Chào mừng t…");
        assert_eq!(truncate_chars("Âm nhạc", 0), "");
    }

    #[test]
    fn nav_history_tracks_back_forward_and_truncates_branch() {
        let mut nav = NavHistory::new(AppView::Home);
        assert!(!nav.can_back());
        assert!(!nav.can_forward());

        nav.navigate(AppView::Home);
        assert!(!nav.can_back());

        nav.navigate(AppView::Search);
        nav.navigate(AppView::Favorites);
        assert_eq!(nav.current(), AppView::Favorites);
        assert!(nav.can_back());

        assert_eq!(nav.back(), Some(AppView::Search));
        assert!(nav.can_forward());

        nav.navigate(AppView::Audius);
        assert!(!nav.can_forward());
        assert_eq!(nav.back(), Some(AppView::Search));
        assert_eq!(nav.forward(), Some(AppView::Audius));
    }

    #[test]
    fn repeat_mode_cycles_in_order() {
        assert_eq!(RepeatMode::All.cycle(), RepeatMode::One);
        assert_eq!(RepeatMode::One.cycle(), RepeatMode::Off);
        assert_eq!(RepeatMode::Off.cycle(), RepeatMode::All);
    }

    #[test]
    fn queue_navigator_advances_wraps_and_respects_repeat_modes() {
        let mut nav = QueueNavigator::default();
        let t1 = sample_track("1");
        let t2 = sample_track("2");
        let picked = nav.set_queue_and_play(vec![t1.clone(), t2.clone()], 0);
        assert_eq!(picked.unwrap().id, "1");
        assert_eq!(nav.next_track().unwrap().id, "2");
        assert_eq!(nav.next_track().unwrap().id, "1");
        assert_eq!(nav.prev_track().unwrap().id, "2");

        nav.repeat_mode = RepeatMode::One;
        assert_eq!(nav.next_track_auto().unwrap().id, "2");

        nav.repeat_mode = RepeatMode::Off;
        assert!(nav.next_track_auto().is_none());

        nav.current_index = Some(0);
        nav.is_shuffle = true;
        assert_eq!(nav.next_track_auto().unwrap().id, "2");
    }

    #[test]
    fn peeks_prev_and_next_tracks_without_mutating() {
        let mut nav = QueueNavigator::default();
        let t1 = sample_track("1");
        let t2 = sample_track("2");
        let t3 = sample_track("3");
        nav.set_queue_and_play(vec![t1, t2, t3], 1);
        assert_eq!(nav.peek_prev().unwrap().id, "1");
        assert_eq!(nav.peek_next().unwrap().id, "3");
        assert_eq!(nav.current_index, Some(1));
    }

    #[test]
    fn converts_search_result_to_playable_track() {
        let sr = SearchResult {
            title: "Nightcall".to_string(),
            artist: "Kavinsky".to_string(),
            album: "OutRun".to_string(),
            duration_secs: 256,
            source: TrackSource::YouTube,
            url_or_id: "MV_3Dpw-BRY".to_string(),
            thumbnail: None,
        };
        let track = search_result_to_track(sr);
        assert_eq!(track.id, "yt_MV_3Dpw-BRY");
        assert_eq!(track.path_or_url, "MV_3Dpw-BRY");
        assert_eq!(source_badge_label(&track.source), "YT");
    }

    #[test]
    fn test_filter_and_sort_tracks() {
        let mut a = sample_track("a");
        a.title = "Zebra Song".to_string();
        a.artist = "Bruno".to_string();
        a.duration_secs = 120;

        let mut b = sample_track("b");
        b.title = "Alpha Beat".to_string();
        b.artist = "Alan".to_string();
        b.duration_secs = 310;

        let mut c = sample_track("c");
        c.title = "Moonlight".to_string();
        c.artist = "Camila".to_string();
        c.duration_secs = 240;

        let all = vec![a.clone(), b.clone(), c.clone()];
        let filtered = filter_and_sort_tracks(&all, "alan", TrackSortMode::Default);
        assert_eq!(filtered.len(), 1);
        assert_eq!(filtered[0].id, "b");

        let by_title = filter_and_sort_tracks(&all, "", TrackSortMode::TitleAsc);
        assert_eq!(
            by_title.iter().map(|t| t.id.as_str()).collect::<Vec<_>>(),
            vec!["b", "c", "a"]
        );

        let by_dur = filter_and_sort_tracks(&all, "", TrackSortMode::DurationDesc);
        assert_eq!(
            by_dur.iter().map(|t| t.id.as_str()).collect::<Vec<_>>(),
            vec!["b", "c", "a"]
        );
        assert_eq!(TrackSortMode::Default.cycle(), TrackSortMode::TitleAsc);
    }

    #[test]
    fn test_queue_remove_and_clear() {
        let mut nav = QueueNavigator::with_tracks(vec![
            sample_track("1"),
            sample_track("2"),
            sample_track("3"),
        ]);
        nav.current_index = Some(2);
        nav.remove_at(0);
        assert_eq!(nav.tracks.len(), 2);
        assert_eq!(nav.current_index, Some(1));

        nav.remove_at(1);
        assert_eq!(nav.tracks.len(), 1);
        assert_eq!(nav.current_index, Some(0));

        nav.clear();
        assert!(nav.tracks.is_empty());
        assert_eq!(nav.current_index, None);
    }

    #[test]
    fn reorders_tracks_and_preserves_current_index() {
        let mut q = QueueNavigator::with_tracks(vec![
            sample_track("a"),
            sample_track("b"),
            sample_track("c"),
            sample_track("d"),
        ]);
        q.current_index = Some(1);
        assert!(!q.move_track(2, 2));
        assert!(!q.move_track(0, 9));

        assert!(q.move_track(0, 2));
        assert_eq!(q.current_index, Some(0));
        assert_eq!(q.tracks[0].id, "b");

        assert!(q.move_track(0, 3));
        assert_eq!(q.current_index, Some(3));
        assert_eq!(q.tracks[3].id, "b");

        assert!(q.move_track(3, 1));
        assert_eq!(q.current_index, Some(1));
        assert!(q.move_track(3, 0));
        assert_eq!(q.current_index, Some(2));
        assert_eq!(q.tracks[2].id, "b");
    }

    #[test]
    fn computes_clamped_crossfade_and_repeat_one_flag() {
        assert_eq!(compute_effective_crossfade_secs(0, 180.0), 0.0);
        assert_eq!(compute_effective_crossfade_secs(8, 0.0), 0.0);
        assert_eq!(compute_effective_crossfade_secs(8, 200.0), 8.0);
        assert!((compute_effective_crossfade_secs(12, 20.0) - 9.0).abs() < 0.01);

        assert!(should_crossfade_repeat_one(false, RepeatMode::One, 5.0));
        assert!(!should_crossfade_repeat_one(true, RepeatMode::One, 5.0));
        assert!(!should_crossfade_repeat_one(false, RepeatMode::All, 5.0));
    }

    #[test]
    fn equal_power_crossfade_gains_are_monotonic_and_bounded() {
        assert_eq!(compute_crossfade_out_gain(10.0, 8.0), 1.0);
        assert_eq!(compute_crossfade_out_gain(0.0, 8.0), 0.08);
        let mid_out = compute_crossfade_out_gain(4.0, 8.0);
        assert!(mid_out > 0.65 && mid_out < 0.80);

        assert_eq!(compute_crossfade_in_gain(0.0, 2.5), 0.12);
        assert_eq!(compute_crossfade_in_gain(2.5, 2.5), 1.0);
        let mid_in = compute_crossfade_in_gain(1.25, 2.5);
        assert!(mid_in > 0.65 && mid_in < 0.80);
    }

    #[test]
    fn computes_accessible_contrast_and_light_mode_accent() {
        let light_white = compute_accent_css_vars("#ffffff", true);
        assert!(light_white.contains("--accent:#ffffff;"));
        assert!(light_white.contains("--accent-fg:#09090b;"));
        assert!(light_white.contains("--accent-ink:#1f242d;"));

        let light_rose = compute_accent_css_vars("#ff2a55", true);
        assert!(light_rose.contains("--accent-fg:#ffffff;"));
        assert!(light_rose.contains("--accent-ink:#ff2a55;"));

        let dark_white = compute_accent_css_vars("#ffffff", false);
        assert!(dark_white.contains("--accent-fg:#09090b;"));
        assert!(dark_white.contains("--accent-ink:#ffffff;"));
    }
}
