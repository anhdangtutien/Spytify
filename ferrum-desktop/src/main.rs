#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

#[path = "../../src-tauri/src/models.rs"]
pub mod models;
#[path = "../../src-tauri/src/sources/mod.rs"]
pub mod sources;
#[path = "../../src-tauri/src/audio.rs"]
pub mod audio;
#[path = "../../src-tauri/src/db.rs"]
pub mod db;
#[path = "../../src-tauri/src/ferrum/mod.rs"]
pub mod ferrum;

pub mod proxy {
    pub fn get_cors_proxy_url(url: &str) -> String {
        url.to_string()
    }
}

mod icons;
mod player_state;
mod theme;

use audio::AudioPlayerManager;
use db::DatabaseManager;
use icons::{brand_logo_handle, icon, IconKind};
use iced::widget::{
    button, column, container, image, mouse_area, row, scrollable, slider, text, text_input,
    Space,
};
use iced::{window, Alignment, Color, ContentFit, Element, Length, Size, Subscription, Task, Theme};
use models::{PlaybackStatus, SearchResult, Track, TrackSource};
use player_state::{
    format_duration, search_result_to_track, source_badge_label, truncate_chars, AppView,
    NavHistory, QueueNavigator, RepeatMode, SearchSourceFilter, WindowMode,
};
use std::collections::{HashMap, HashSet};
use std::sync::Arc;
use std::time::Duration;

const FULL_WIDTH: f32 = 1200.0;
const FULL_HEIGHT: f32 = 760.0;
const MINI_WIDTH: f32 = 360.0;
const MINI_HEIGHT: f32 = 136.0;
const MAX_COVER_CACHE: usize = 120;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum PlayCollection {
    QuickPicks,
    Trending,
    Search,
    YouTube,
    SoundCloud,
    Audius,
    Favorites,
    History,
    Queue,
}

#[derive(Debug, Clone)]
enum Message {
    DragWindow,
    MinimizeWindow,
    ToggleMaximizeWindow,
    CloseWindow,
    SetWindowMode(WindowMode),
    ToggleAlwaysOnTop,
    ToggleSidebar,
    Navigate(AppView),
    NavBack,
    NavForward,
    SearchQueryChanged(String),
    SubmitSearch,
    SetSearchFilter(SearchSourceFilter),
    SearchCompleted(Result<Vec<Track>, String>),
    LoadTrending,
    TrendingLoaded(Result<Vec<Track>, String>),
    DiscoverSource(TrackSource, String),
    SourceDiscoveryLoaded(TrackSource, Result<Vec<Track>, String>),
    CoverLoaded(String, Option<Vec<u8>>),
    PlayTrackFrom(PlayCollection, usize),
    PlayMixHero,
    TogglePlayPause,
    NextTrack,
    PrevTrack,
    ToggleShuffle,
    CycleRepeat,
    ToggleFavoriteTrack(Track),
    SeekChanged(f64),
    SeekReleased,
    VolumeChanged(f32),
    ToggleMute,
    Tick,
}

struct FerrumApp {
    audio: AudioPlayerManager,
    db: Option<Arc<DatabaseManager>>,
    active_user_id: String,
    active_user_label: String,
    favorite_ids: HashSet<String>,
    favorites: Vec<Track>,
    history_tracks: Vec<Track>,
    stats_plays: u64,
    trending_audius: Vec<Track>,
    is_loading_trending: bool,
    search_query: String,
    search_filter: SearchSourceFilter,
    search_results: Vec<Track>,
    is_searching: bool,
    youtube_tracks: Vec<Track>,
    soundcloud_tracks: Vec<Track>,
    is_discovering_yt: bool,
    is_discovering_sc: bool,
    nav: NavHistory,
    sidebar_collapsed: bool,
    window_mode: WindowMode,
    always_on_top: bool,
    playback: PlaybackStatus,
    queue: QueueNavigator,
    is_muted: bool,
    volume_before_mute: f32,
    seeking_secs: Option<f64>,
    had_active_play: bool,
    status_note: String,
    cover_cache: HashMap<String, image::Handle>,
    cover_inflight: HashSet<String>,
}

impl FerrumApp {
    fn new() -> (Self, Task<Message>) {
        let audio = AudioPlayerManager::new();
        let playback = audio.get_status();

        let (db, active_user_id, active_user_label, favorites, history_tracks, stats_plays) =
            load_sqlite_library();
        let favorite_ids: HashSet<String> = favorites.iter().map(|t| t.id.clone()).collect();

        let mut initial_queue = Vec::new();
        let mut seen = HashSet::new();
        for tr in favorites.iter().chain(history_tracks.iter()) {
            if seen.insert(tr.id.clone()) {
                initial_queue.push(tr.clone());
            }
        }

        let initial_note = if initial_queue.is_empty() {
            "Pure Rust Obsidian Studio • Sẵn sàng phát YouTube / Audius 320K / SoundCloud"
                .to_string()
        } else {
            format!(
                "SQLite ({}) • {} yêu thích • {} lịch sử",
                active_user_label,
                favorites.len(),
                history_tracks.len()
            )
        };

        let mut app = Self {
            audio,
            db,
            active_user_id,
            active_user_label,
            favorite_ids,
            favorites,
            history_tracks,
            stats_plays,
            trending_audius: Vec::new(),
            is_loading_trending: true,
            search_query: String::new(),
            search_filter: SearchSourceFilter::All,
            search_results: Vec::new(),
            is_searching: false,
            youtube_tracks: Vec::new(),
            soundcloud_tracks: Vec::new(),
            is_discovering_yt: false,
            is_discovering_sc: false,
            nav: NavHistory::new(AppView::Home),
            sidebar_collapsed: false,
            window_mode: WindowMode::Full,
            always_on_top: false,
            playback,
            queue: QueueNavigator::with_tracks(initial_queue),
            is_muted: false,
            volume_before_mute: 0.8,
            seeking_secs: None,
            had_active_play: false,
            status_note: initial_note,
            cover_cache: HashMap::new(),
            cover_inflight: HashSet::new(),
        };

        let cover_urls: Vec<String> = app
            .favorites
            .iter()
            .chain(app.history_tracks.iter())
            .filter_map(|t| t.cover_art.clone())
            .take(16)
            .collect();
        let cover_task = app.enqueue_covers(cover_urls);
        let trending_task =
            Task::perform(fetch_trending_audius_native(16), Message::TrendingLoaded);

        (app, Task::batch([cover_task, trending_task]))
    }

    fn title(&self) -> String {
        if let Some(ref tr) = self.playback.current_track {
            format!("{} — {} • Spytify Ferrum", tr.title, tr.artist)
        } else {
            "Spytify Ferrum — Obsidian Studio (Pure Rust)".to_string()
        }
    }

    fn theme(&self) -> Theme {
        Theme::Dark
    }

    fn subscription(&self) -> Subscription<Message> {
        iced::time::every(Duration::from_millis(250)).map(|_| Message::Tick)
    }

    fn enqueue_covers<I>(&mut self, urls: I) -> Task<Message>
    where
        I: IntoIterator<Item = String>,
    {
        let mut tasks = Vec::new();
        for raw in urls {
            let url = raw.trim().to_string();
            if url.is_empty()
                || !(url.starts_with("http://") || url.starts_with("https://"))
                || self.cover_cache.contains_key(&url)
                || !self.cover_inflight.insert(url.clone())
            {
                continue;
            }
            tasks.push(Task::perform(fetch_cover_bytes(url), |(url, bytes)| {
                Message::CoverLoaded(url, bytes)
            }));
            if tasks.len() >= 18 {
                break;
            }
        }
        Task::batch(tasks)
    }

    fn quick_picks(&self) -> Vec<Track> {
        let mut out = Vec::new();
        let mut seen = HashSet::new();
        for tr in self
            .history_tracks
            .iter()
            .chain(self.favorites.iter())
            .chain(self.trending_audius.iter())
        {
            if seen.insert(tr.id.clone()) {
                out.push(tr.clone());
                if out.len() >= 6 {
                    break;
                }
            }
        }
        out
    }

    fn filtered_search_refs(&self) -> Vec<&Track> {
        self.search_results
            .iter()
            .filter(|t| match self.search_filter {
                SearchSourceFilter::All => true,
                SearchSourceFilter::YouTube => t.source == TrackSource::YouTube,
                SearchSourceFilter::Audius => t.source == TrackSource::Audius,
                SearchSourceFilter::SoundCloud => t.source == TrackSource::SoundCloud,
            })
            .collect()
    }

    fn filtered_search_results(&self) -> Vec<Track> {
        self.filtered_search_refs().into_iter().cloned().collect()
    }

    fn tracks_for_collection(&self, col: PlayCollection) -> Vec<Track> {
        match col {
            PlayCollection::QuickPicks => self.quick_picks(),
            PlayCollection::Trending | PlayCollection::Audius => self.trending_audius.clone(),
            PlayCollection::Search => self.filtered_search_results(),
            PlayCollection::YouTube => self.youtube_tracks.clone(),
            PlayCollection::SoundCloud => self.soundcloud_tracks.clone(),
            PlayCollection::Favorites => self.favorites.clone(),
            PlayCollection::History => self.history_tracks.clone(),
            PlayCollection::Queue => self.queue.tracks.clone(),
        }
    }

    fn start_track(&mut self, track: Track) -> Task<Message> {
        self.had_active_play = false;
        self.seeking_secs = None;
        self.status_note = format!("Đang phát: {} — {}", track.title, track.artist);
        if let Some(ref db) = self.db {
            let _ = db.add_history(&self.active_user_id, &track);
        }

        // Prepend to in-memory history list cleanly without duplicates
        self.history_tracks.retain(|t| t.id != track.id);
        self.history_tracks.insert(0, track.clone());
        if self.history_tracks.len() > 60 {
            self.history_tracks.truncate(60);
        }
        self.stats_plays = self.stats_plays.saturating_add(1);

        let cover_task = if let Some(ref url) = track.cover_art {
            self.enqueue_covers([url.clone()])
        } else {
            Task::none()
        };

        if let Err(err) = self.audio.play(track.clone()) {
            self.status_note = format!("Lỗi phát: {err}");
        } else {
            self.playback.current_track = Some(track);
            self.playback.is_playing = true;
        }
        cover_task
    }

    fn navigate_to(&mut self, view: AppView) -> Task<Message> {
        self.nav.navigate(view);
        match view {
            AppView::YouTube if self.youtube_tracks.is_empty() && !self.is_discovering_yt => {
                self.is_discovering_yt = true;
                Task::perform(
                    discover_source_native(TrackSource::YouTube, "V-Pop Remix Trending".to_string()),
                    |(source, res)| Message::SourceDiscoveryLoaded(source, res),
                )
            }
            AppView::SoundCloud if self.soundcloud_tracks.is_empty() && !self.is_discovering_sc => {
                self.is_discovering_sc = true;
                Task::perform(
                    discover_source_native(TrackSource::SoundCloud, "Lofi Chill Vietnam".to_string()),
                    |(source, res)| Message::SourceDiscoveryLoaded(source, res),
                )
            }
            AppView::Audius if self.trending_audius.is_empty() && !self.is_loading_trending => {
                self.is_loading_trending = true;
                Task::perform(fetch_trending_audius_native(20), Message::TrendingLoaded)
            }
            _ => Task::none(),
        }
    }

    fn update(&mut self, message: Message) -> Task<Message> {
        match message {
            Message::DragWindow => window::get_latest().and_then(window::drag),
            Message::MinimizeWindow => {
                window::get_latest().and_then(|id| window::minimize(id, true))
            }
            Message::ToggleMaximizeWindow => {
                window::get_latest().and_then(window::toggle_maximize)
            }
            Message::CloseWindow => {
                let _ = self.audio.stop();
                window::get_latest().and_then(window::close)
            }
            Message::SetWindowMode(mode) => {
                self.window_mode = mode;
                let (size, level, on_top) = match mode {
                    WindowMode::Mini => {
                        (Size::new(MINI_WIDTH, MINI_HEIGHT), window::Level::AlwaysOnTop, true)
                    }
                    WindowMode::Full => {
                        (Size::new(FULL_WIDTH, FULL_HEIGHT), window::Level::Normal, false)
                    }
                };
                self.always_on_top = on_top;
                window::get_latest().and_then(move |id| {
                    Task::batch([window::resize(id, size), window::change_level(id, level)])
                })
            }
            Message::ToggleAlwaysOnTop => {
                self.always_on_top = !self.always_on_top;
                let level = if self.always_on_top {
                    window::Level::AlwaysOnTop
                } else {
                    window::Level::Normal
                };
                window::get_latest().and_then(move |id| window::change_level(id, level))
            }
            Message::ToggleSidebar => {
                self.sidebar_collapsed = !self.sidebar_collapsed;
                Task::none()
            }
            Message::Navigate(view) => self.navigate_to(view),
            Message::NavBack => {
                if let Some(view) = self.nav.back() {
                    let _ = view;
                }
                Task::none()
            }
            Message::NavForward => {
                if let Some(view) = self.nav.forward() {
                    let _ = view;
                }
                Task::none()
            }
            Message::SearchQueryChanged(q) => {
                self.search_query = q;
                Task::none()
            }
            Message::SubmitSearch => {
                let query = self.search_query.trim().to_string();
                if query.is_empty() {
                    return Task::none();
                }
                self.is_searching = true;
                self.nav.navigate(AppView::Search);
                self.status_note = format!("Đang tìm \"{query}\" trên YouTube, Audius & SoundCloud...");
                Task::perform(search_all_native(query), Message::SearchCompleted)
            }
            Message::SetSearchFilter(filter) => {
                self.search_filter = filter;
                Task::none()
            }
            Message::SearchCompleted(res) => {
                self.is_searching = false;
                match res {
                    Ok(tracks) => {
                        self.status_note =
                            format!("Tìm thấy {} bài hát từ Rust Core", tracks.len());
                        let covers: Vec<String> =
                            tracks.iter().filter_map(|t| t.cover_art.clone()).collect();
                        self.search_results = tracks;
                        self.enqueue_covers(covers)
                    }
                    Err(err) => {
                        self.status_note = format!("Tìm kiếm: {err}");
                        Task::none()
                    }
                }
            }
            Message::LoadTrending => {
                self.is_loading_trending = true;
                Task::perform(fetch_trending_audius_native(16), Message::TrendingLoaded)
            }
            Message::TrendingLoaded(res) => {
                self.is_loading_trending = false;
                match res {
                    Ok(tracks) => {
                        if self.queue.tracks.is_empty() {
                            self.queue.tracks = tracks.clone();
                        }
                        let covers: Vec<String> =
                            tracks.iter().filter_map(|t| t.cover_art.clone()).collect();
                        self.trending_audius = tracks;
                        self.enqueue_covers(covers)
                    }
                    Err(err) => {
                        self.status_note = format!("Audius Trending: {err}");
                        Task::none()
                    }
                }
            }
            Message::DiscoverSource(source, query) => {
                match source {
                    TrackSource::YouTube => self.is_discovering_yt = true,
                    TrackSource::SoundCloud => self.is_discovering_sc = true,
                    TrackSource::Audius => self.is_loading_trending = true,
                    TrackSource::Local => {}
                }
                self.status_note = format!("Đang tải gợi ý \"{query}\"...");
                Task::perform(discover_source_native(source, query), |(source, res)| {
                    Message::SourceDiscoveryLoaded(source, res)
                })
            }
            Message::SourceDiscoveryLoaded(source, res) => {
                match source {
                    TrackSource::YouTube => self.is_discovering_yt = false,
                    TrackSource::SoundCloud => self.is_discovering_sc = false,
                    TrackSource::Audius => self.is_loading_trending = false,
                    TrackSource::Local => {}
                }
                match res {
                    Ok(tracks) => {
                        let covers: Vec<String> =
                            tracks.iter().filter_map(|t| t.cover_art.clone()).collect();
                        match source {
                            TrackSource::YouTube => self.youtube_tracks = tracks,
                            TrackSource::SoundCloud => self.soundcloud_tracks = tracks,
                            TrackSource::Audius => self.trending_audius = tracks,
                            TrackSource::Local => {}
                        }
                        self.enqueue_covers(covers)
                    }
                    Err(err) => {
                        self.status_note = format!("Không thể tải gợi ý: {err}");
                        Task::none()
                    }
                }
            }
            Message::CoverLoaded(url, maybe_bytes) => {
                self.cover_inflight.remove(&url);
                if let Some(bytes) = maybe_bytes {
                    if self.cover_cache.len() >= MAX_COVER_CACHE {
                        if let Some(evict_key) = self.cover_cache.keys().next().cloned() {
                            self.cover_cache.remove(&evict_key);
                        }
                    }
                    self.cover_cache.insert(url, image::Handle::from_bytes(bytes));
                }
                Task::none()
            }
            Message::PlayTrackFrom(col, idx) => {
                let list = self.tracks_for_collection(col);
                if let Some(track) = self.queue.set_queue_and_play(list, idx) {
                    return self.start_track(track);
                }
                Task::none()
            }
            Message::PlayMixHero => {
                let mix = if !self.favorites.is_empty() {
                    self.favorites.clone()
                } else if !self.trending_audius.is_empty() {
                    self.trending_audius.clone()
                } else {
                    self.history_tracks.clone()
                };
                if let Some(track) = self.queue.set_queue_and_play(mix, 0) {
                    return self.start_track(track);
                }
                Task::none()
            }
            Message::TogglePlayPause => {
                if self.playback.current_track.is_none() {
                    let seed = self
                        .queue
                        .next_track()
                        .or_else(|| self.quick_picks().into_iter().next());
                    if let Some(first) = seed {
                        return self.start_track(first);
                    }
                } else if self.playback.is_playing {
                    let _ = self.audio.pause();
                    self.playback.is_playing = false;
                } else {
                    let _ = self.audio.resume();
                    self.playback.is_playing = true;
                }
                Task::none()
            }
            Message::NextTrack => {
                if let Some(next) = self.queue.next_track() {
                    return self.start_track(next);
                }
                Task::none()
            }
            Message::PrevTrack => {
                if let Some(prev) = self.queue.prev_track() {
                    return self.start_track(prev);
                }
                Task::none()
            }
            Message::ToggleShuffle => {
                self.queue.is_shuffle = !self.queue.is_shuffle;
                Task::none()
            }
            Message::CycleRepeat => {
                self.queue.repeat_mode = self.queue.repeat_mode.cycle();
                Task::none()
            }
            Message::ToggleFavoriteTrack(track) => {
                if let Some(ref db) = self.db {
                    if let Ok(is_now_fav) = db.toggle_favorite(&self.active_user_id, &track) {
                        if is_now_fav {
                            self.favorite_ids.insert(track.id.clone());
                            self.favorites.retain(|t| t.id != track.id);
                            self.favorites.insert(0, track);
                        } else {
                            self.favorite_ids.remove(&track.id);
                            self.favorites.retain(|t| t.id != track.id);
                        }
                    }
                }
                Task::none()
            }
            Message::SeekChanged(val) => {
                self.seeking_secs = Some(val);
                Task::none()
            }
            Message::SeekReleased => {
                if let Some(target) = self.seeking_secs.take() {
                    let _ = self.audio.seek(target.max(0.0) as u64);
                    self.playback.current_time_secs = target;
                }
                Task::none()
            }
            Message::VolumeChanged(vol) => {
                let normalized = (vol / 100.0).clamp(0.0, 1.0);
                self.is_muted = normalized == 0.0;
                if normalized > 0.0 {
                    self.volume_before_mute = normalized;
                }
                self.playback.volume = normalized;
                let _ = self.audio.set_volume(normalized);
                Task::none()
            }
            Message::ToggleMute => {
                if self.is_muted {
                    self.is_muted = false;
                    let restored = self.volume_before_mute.max(0.2);
                    self.playback.volume = restored;
                    let _ = self.audio.set_volume(restored);
                } else {
                    self.volume_before_mute = self.playback.volume.max(0.2);
                    self.is_muted = true;
                    self.playback.volume = 0.0;
                    let _ = self.audio.set_volume(0.0);
                }
                Task::none()
            }
            Message::Tick => {
                let live = self.audio.get_status();
                if live.is_playing {
                    self.had_active_play = true;
                } else if self.had_active_play
                    && self.playback.current_track.is_some()
                    && live.duration_secs > 0
                    && live.current_time_secs + 1.0 >= live.duration_secs as f64
                {
                    self.had_active_play = false;
                    if let Some(next) = self.queue.next_track_auto() {
                        return self.start_track(next);
                    }
                }
                self.playback = live;
                Task::none()
            }
        }
    }

    fn view(&self) -> Element<'_, Message> {
        let content = match self.window_mode {
            WindowMode::Full => self.view_full_shell(),
            WindowMode::Mini => self.view_mini_player(),
        };

        container(content)
            .width(Length::Fill)
            .height(Length::Fill)
            .style(theme::window_frame)
            .into()
    }

    fn cover_art_box<'a>(&'a self, cover_url: Option<&str>, size: f32) -> Element<'a, Message> {
        if let Some(url) = cover_url {
            if let Some(handle) = self.cover_cache.get(url) {
                return container(
                    image(handle.clone())
                        .width(size)
                        .height(size)
                        .content_fit(ContentFit::Cover),
                )
                .width(size)
                .height(size)
                .clip(true)
                .style(theme::cover_placeholder(8.0))
                .into();
            }
        }
        container(icon(IconKind::Music, size * 0.44, theme::TEXT_MUTED))
            .width(size)
            .height(size)
            .align_x(Alignment::Center)
            .align_y(Alignment::Center)
            .style(theme::cover_placeholder(8.0))
            .into()
    }

    fn h_divider<'a>(&self) -> Element<'a, Message> {
        container(Space::new(Length::Fill, 1))
            .width(Length::Fill)
            .height(1)
            .style(theme::divider_box)
            .into()
    }

    fn v_divider<'a>(&self) -> Element<'a, Message> {
        container(Space::new(1, Length::Fill))
            .width(1)
            .height(Length::Fill)
            .style(theme::divider_box)
            .into()
    }

    fn view_full_shell(&self) -> Element<'_, Message> {
        let body = row![
            self.view_sidebar(),
            self.v_divider(),
            self.view_main_content(),
        ]
        .height(Length::Fill);

        column![
            self.view_titlebar(),
            self.h_divider(),
            body,
            self.h_divider(),
            self.view_playerbar(),
        ]
        .width(Length::Fill)
        .height(Length::Fill)
        .into()
    }

    fn view_titlebar(&self) -> Element<'_, Message> {
        let back_btn = button(icon(
            IconKind::ChevronLeft,
            16.0,
            if self.nav.can_back() {
                theme::TEXT_PRIMARY
            } else {
                theme::TEXT_MUTED
            },
        ))
        .padding([6, 8])
        .style(theme::ghost_icon_button(false))
        .on_press_maybe(self.nav.can_back().then_some(Message::NavBack));

        let fwd_btn = button(icon(
            IconKind::ChevronRight,
            16.0,
            if self.nav.can_forward() {
                theme::TEXT_PRIMARY
            } else {
                theme::TEXT_MUTED
            },
        ))
        .padding([6, 8])
        .style(theme::ghost_icon_button(false))
        .on_press_maybe(self.nav.can_forward().then_some(Message::NavForward));

        let home_btn = button(icon(
            IconKind::Home,
            15.0,
            if self.nav.current() == AppView::Home {
                theme::ACCENT_BRAND
            } else {
                theme::TEXT_SECONDARY
            },
        ))
        .padding([7, 9])
        .style(theme::ghost_icon_button(self.nav.current() == AppView::Home))
        .on_press(Message::Navigate(AppView::Home));

        let search_input = text_input(
            "Tìm bài hát, nghệ sĩ, URL YouTube / Audius / SoundCloud...",
            &self.search_query,
        )
        .on_input(Message::SearchQueryChanged)
        .on_submit(Message::SubmitSearch)
        .padding([7, 14])
        .size(12)
        .width(Length::Fixed(370.0))
        .style(theme::search_pill_input);

        let drag_space = mouse_area(container(Space::new(Length::Fill, 48.0)).width(Length::Fill))
            .on_press(Message::DragWindow);

        let user_badge = container(
            row![
                icon(IconKind::User, 13.0, theme::ACCENT_BRAND),
                text(self.active_user_label.as_str())
                    .size(11)
                    .color(theme::TEXT_PRIMARY),
            ]
            .spacing(6)
            .align_y(Alignment::Center),
        )
        .padding([5, 11])
        .style(theme::user_pill);

        let mini_btn = button(icon(IconKind::MiniPlayer, 15.0, theme::TEXT_SECONDARY))
            .padding([7, 9])
            .style(theme::ghost_icon_button(false))
            .on_press(Message::SetWindowMode(WindowMode::Mini));

        let min_btn = button(icon(IconKind::Minus, 14.0, theme::TEXT_SECONDARY))
            .width(42)
            .height(48)
            .padding([16, 14])
            .style(theme::window_control_button)
            .on_press(Message::MinimizeWindow);

        let max_btn = button(icon(IconKind::Square, 12.0, theme::TEXT_SECONDARY))
            .width(42)
            .height(48)
            .padding([17, 14])
            .style(theme::window_control_button)
            .on_press(Message::ToggleMaximizeWindow);

        let close_btn = button(icon(IconKind::Close, 14.0, theme::TEXT_SECONDARY))
            .width(44)
            .height(48)
            .padding([16, 15])
            .style(theme::window_close_button)
            .on_press(Message::CloseWindow);

        let bar = row![
            Space::with_width(8),
            back_btn,
            fwd_btn,
            Space::with_width(6),
            home_btn,
            search_input,
            drag_space,
            user_badge,
            mini_btn,
            Space::with_width(4),
            min_btn,
            max_btn,
            close_btn,
        ]
        .spacing(4)
        .align_y(Alignment::Center)
        .height(48);

        container(bar)
            .width(Length::Fill)
            .height(48)
            .style(theme::titlebar_container)
            .into()
    }

    fn sidebar_item<'a>(
        &'a self,
        view: AppView,
        label: &str,
        kind: IconKind,
        icon_color: Option<Color>,
        badge: Option<(String, Color)>,
    ) -> Element<'a, Message> {
        let active = self.nav.current() == view;
        let fg = icon_color.unwrap_or(if active {
            theme::ACCENT_BRAND
        } else {
            theme::TEXT_MUTED
        });

        if self.sidebar_collapsed {
            return button(
                container(icon(kind, 16.0, fg))
                    .width(Length::Fill)
                    .align_x(Alignment::Center),
            )
            .width(Length::Fill)
            .padding([9, 6])
            .style(theme::sidebar_nav_button(active))
            .on_press(Message::Navigate(view))
            .into();
        }

        let strip: Element<'a, Message> = if active {
            container(Space::new(3, 16))
                .width(3)
                .height(16)
                .style(theme::accent_bar_strip)
                .into()
        } else {
            Space::new(3, 16).into()
        };

        let mut content = row![
            strip,
            icon(kind, 15.0, fg),
            text(label.to_string()).size(12).color(if active {
                theme::TEXT_PRIMARY
            } else {
                theme::TEXT_SECONDARY
            }),
            Space::with_width(Length::Fill),
        ]
        .spacing(9)
        .align_y(Alignment::Center);

        if let Some((badge_text, badge_color)) = badge {
            content = content.push(
                container(text(badge_text).size(9).color(badge_color))
                    .padding([2, 6])
                    .style(theme::source_pill(badge_color)),
            );
        }

        button(content)
            .width(Length::Fill)
            .padding([8, 10])
            .style(theme::sidebar_nav_button(active))
            .on_press(Message::Navigate(view))
            .into()
    }

    fn view_sidebar(&self) -> Element<'_, Message> {
        let width = if self.sidebar_collapsed { 64.0 } else { 222.0 };

        let brand_header: Element<'_, Message> = if self.sidebar_collapsed {
            container(
                column![
                    image(brand_logo_handle())
                        .width(34)
                        .height(34)
                        .content_fit(ContentFit::Contain),
                    button(icon(IconKind::PanelLeftOpen, 14.0, theme::TEXT_MUTED))
                        .padding(5)
                        .style(theme::ghost_icon_button(false))
                        .on_press(Message::ToggleSidebar),
                ]
                .spacing(6)
                .align_x(Alignment::Center),
            )
            .padding([12, 8])
            .width(Length::Fill)
            .align_x(Alignment::Center)
            .into()
        } else {
            container(
                row![
                    image(brand_logo_handle())
                        .width(34)
                        .height(34)
                        .content_fit(ContentFit::Contain),
                    column![
                        text("Spytify").size(14).color(theme::TEXT_PRIMARY),
                        text("SPY MUSIC • RUST").size(9).color(theme::ACCENT_BRAND),
                    ]
                    .spacing(1)
                    .width(Length::Fill),
                    button(icon(IconKind::PanelLeftClose, 15.0, theme::TEXT_MUTED))
                        .padding(6)
                        .style(theme::ghost_icon_button(false))
                        .on_press(Message::ToggleSidebar),
                ]
                .spacing(10)
                .align_y(Alignment::Center),
            )
            .padding([14, 14])
            .into()
        };

        let main_nav = column![
            self.sidebar_item(
                AppView::Home,
                "Trang chủ & Smart DJ",
                IconKind::AudioLines,
                None,
                None,
            ),
            self.sidebar_item(AppView::Search, "Tìm kiếm", IconKind::Search, None, None),
            self.sidebar_item(
                AppView::Queue,
                "Hàng đợi phát",
                IconKind::ListMusic,
                None,
                Some((self.queue.tracks.len().to_string(), theme::TEXT_SECONDARY)),
            ),
        ]
        .spacing(3)
        .padding([8, 8]);

        let lib_heading: Element<'_, Message> = if self.sidebar_collapsed {
            self.h_divider()
        } else {
            container(text("THƯ VIỆN").size(10).color(theme::TEXT_MUTED))
                .padding([10, 16])
                .into()
        };

        let library_nav = scrollable(
            column![
                self.sidebar_item(
                    AppView::YouTube,
                    "YouTube",
                    IconKind::YouTube,
                    Some(theme::SOURCE_YT),
                    Some(("YT".to_string(), theme::SOURCE_YT)),
                ),
                self.sidebar_item(
                    AppView::SoundCloud,
                    "SoundCloud",
                    IconKind::SoundCloud,
                    Some(theme::SOURCE_SC),
                    Some(("SC".to_string(), theme::SOURCE_SC)),
                ),
                self.sidebar_item(
                    AppView::Audius,
                    "Audius (320k)",
                    IconKind::Audius,
                    Some(theme::TEXT_PRIMARY),
                    Some(("320K".to_string(), theme::SOURCE_AUDIUS)),
                ),
                self.sidebar_item(
                    AppView::Favorites,
                    "Yêu thích",
                    IconKind::Heart,
                    Some(theme::ACCENT_BRAND),
                    Some((self.favorites.len().to_string(), theme::ACCENT_BRAND)),
                ),
                self.sidebar_item(
                    AppView::History,
                    "Lịch sử nghe",
                    IconKind::History,
                    None,
                    Some((self.history_tracks.len().to_string(), theme::TEXT_SECONDARY)),
                ),
            ]
            .spacing(3)
            .padding([2, 8]),
        )
        .height(Length::Fill)
        .style(theme::subtle_scrollable);

        let footer: Element<'_, Message> = if self.sidebar_collapsed {
            container(text("v0.1").size(9).color(theme::TEXT_MUTED))
                .padding([8, 4])
                .width(Length::Fill)
                .align_x(Alignment::Center)
                .into()
        } else {
            container(
                row![
                    text("Spytify Ferrum").size(10).color(theme::TEXT_MUTED),
                    Space::with_width(Length::Fill),
                    container(text("v0.1-alpha").size(9).color(theme::TEXT_SECONDARY))
                        .padding([2, 6])
                        .style(theme::source_pill(theme::TEXT_MUTED)),
                ]
                .align_y(Alignment::Center),
            )
            .padding([10, 14])
            .into()
        };

        container(
            column![
                brand_header,
                self.h_divider(),
                main_nav,
                lib_heading,
                library_nav,
                self.h_divider(),
                footer,
            ]
            .height(Length::Fill),
        )
        .width(width)
        .height(Length::Fill)
        .style(theme::sidebar_container)
        .into()
    }

    fn view_main_content(&self) -> Element<'_, Message> {
        let body: Element<'_, Message> = match self.nav.current() {
            AppView::Home => self.view_home(),
            AppView::Search => self.view_search(),
            AppView::YouTube => self.view_source_discovery(
                TrackSource::YouTube,
                "YouTube Music Core",
                "Truy xuất stream & tìm kiếm trực tiếp bằng Rust",
                &self.youtube_tracks,
                self.is_discovering_yt,
                PlayCollection::YouTube,
            ),
            AppView::SoundCloud => self.view_source_discovery(
                TrackSource::SoundCloud,
                "SoundCloud Pure Rust",
                "Khám phá indie, remix & track độc quyền",
                &self.soundcloud_tracks,
                self.is_discovering_sc,
                PlayCollection::SoundCloud,
            ),
            AppView::Audius => self.view_source_discovery(
                TrackSource::Audius,
                "Audius Studio (320K)",
                "Bảng xếp hạng & stream MP3 320kbps không quảng cáo",
                &self.trending_audius,
                self.is_loading_trending,
                PlayCollection::Audius,
            ),
            AppView::Favorites => self.view_track_collection(
                "Bài hát yêu thích",
                "Đồng bộ trực tiếp với SQLite spytify.db",
                &self.favorites,
                PlayCollection::Favorites,
            ),
            AppView::History => self.view_track_collection(
                "Lịch sử nghe gần đây",
                "Lưu tự động sau mỗi lượt phát trên lõi Rust",
                &self.history_tracks,
                PlayCollection::History,
            ),
            AppView::Queue => self.view_track_collection(
                "Hàng đợi phát",
                "Danh sách bài tiếp theo",
                &self.queue.tracks,
                PlayCollection::Queue,
            ),
        };

        container(scrollable(body).height(Length::Fill).style(theme::subtle_scrollable))
            .width(Length::Fill)
            .height(Length::Fill)
            .style(theme::main_canvas)
            .into()
    }

    fn view_home(&self) -> Element<'_, Message> {
        let greeting = format!("Chào mừng trở lại, {}", self.active_user_label);
        let subtitle = format!(
            "{} lượt phát • {} bài yêu thích • Pure Rust Zero-WebView2",
            self.stats_plays,
            self.favorites.len()
        );

        let hero = container(
            row![
                column![
                    container(text("OBSIDIAN STUDIO • FERRUM ALPHA").size(9).color(theme::ACCENT_BRAND))
                        .padding([3, 8])
                        .style(theme::source_pill(theme::ACCENT_BRAND)),
                    text(greeting).size(22).color(theme::TEXT_PRIMARY),
                    text(subtitle).size(12).color(theme::TEXT_SECONDARY),
                ]
                .spacing(6)
                .width(Length::Fill),
                row![
                    button(
                        row![
                            icon(IconKind::Play, 14.0, Color::WHITE),
                            text("Phát Mix").size(12).color(Color::WHITE),
                        ]
                        .spacing(7)
                        .align_y(Alignment::Center),
                    )
                    .padding([10, 18])
                    .style(theme::circle_play_button(20.0))
                    .on_press(Message::PlayMixHero),
                    button(icon(IconKind::Refresh, 15.0, theme::TEXT_SECONDARY))
                        .padding([10, 12])
                        .style(theme::pill_chip_button(false))
                        .on_press(Message::LoadTrending),
                ]
                .spacing(8)
                .align_y(Alignment::Center),
            ]
            .align_y(Alignment::Center),
        )
        .padding([20, 22])
        .width(Length::Fill)
        .style(theme::hero_banner_card);

        let picks = self.quick_picks();
        let quick_section: Element<'_, Message> = if picks.is_empty() {
            Space::with_height(0).into()
        } else {
            let mut rows_col = column![].spacing(10);
            for chunk in picks.chunks(2) {
                let mut r = row![].spacing(10).width(Length::Fill);
                for (offset, tr) in chunk.iter().enumerate() {
                    let idx = chunk.as_ptr() as usize - picks.as_ptr() as usize;
                    let base_idx = idx / std::mem::size_of::<Track>();
                    let real_idx = base_idx + offset;
                    let is_active = self
                        .playback
                        .current_track
                        .as_ref()
                        .map(|c| c.id == tr.id)
                        .unwrap_or(false);
                    let src_color = source_color(&tr.source);
                    let card = button(
                        row![
                            self.cover_art_box(tr.cover_art.as_deref(), 48.0),
                            column![
                                text(truncate_chars(&tr.title, 34))
                                    .size(13)
                                    .color(if is_active {
                                        theme::ACCENT_BRAND
                                    } else {
                                        theme::TEXT_PRIMARY
                                    }),
                                text(truncate_chars(&tr.artist, 30))
                                    .size(11)
                                    .color(theme::TEXT_MUTED),
                            ]
                            .spacing(3)
                            .width(Length::Fill),
                            container(
                                text(source_badge_label(&tr.source)).size(9).color(src_color),
                            )
                            .padding([2, 6])
                            .style(theme::source_pill(src_color)),
                        ]
                        .spacing(12)
                        .align_y(Alignment::Center),
                    )
                    .width(Length::FillPortion(1))
                    .padding(8)
                    .style(theme::card_button(is_active))
                    .on_press(Message::PlayTrackFrom(PlayCollection::QuickPicks, real_idx));
                    r = r.push(card);
                }
                if chunk.len() == 1 {
                    r = r.push(Space::new(Length::FillPortion(1), 1));
                }
                rows_col = rows_col.push(r);
            }

            column![
                text("Nghe nhanh & Yêu thích").size(16).color(theme::TEXT_PRIMARY),
                rows_col,
            ]
            .spacing(12)
            .into()
        };

        let trending_section: Element<'_, Message> = if self.is_loading_trending
            && self.trending_audius.is_empty()
        {
            container(
                text("Đang tải bảng xếp hạng Audius 320K từ Rust Core...")
                    .size(12)
                    .color(theme::TEXT_MUTED),
            )
            .padding(16)
            .into()
        } else if self.trending_audius.is_empty() {
            Space::with_height(0).into()
        } else {
            let mut grid = column![].spacing(12);
            for (row_idx, chunk) in self.trending_audius.chunks(4).enumerate() {
                let mut r = row![].spacing(12).width(Length::Fill);
                for (col_idx, tr) in chunk.iter().enumerate() {
                    let real_idx = row_idx * 4 + col_idx;
                    let is_active = self
                        .playback
                        .current_track
                        .as_ref()
                        .map(|c| c.id == tr.id)
                        .unwrap_or(false);
                    let card = button(
                        column![
                            container(self.cover_art_box(tr.cover_art.as_deref(), 156.0))
                                .width(Length::Fill)
                                .align_x(Alignment::Center),
                            text(truncate_chars(&tr.title, 22))
                                .size(13)
                                .color(if is_active {
                                    theme::ACCENT_BRAND
                                } else {
                                    theme::TEXT_PRIMARY
                                }),
                            row![
                                text(truncate_chars(&tr.artist, 18))
                                    .size(11)
                                    .color(theme::TEXT_MUTED)
                                    .width(Length::Fill),
                                text(format_duration(tr.duration_secs as f64))
                                    .size(10)
                                    .color(theme::TEXT_MUTED),
                            ]
                            .align_y(Alignment::Center),
                        ]
                        .spacing(6),
                    )
                    .width(Length::FillPortion(1))
                    .padding(10)
                    .style(theme::card_button(is_active))
                    .on_press(Message::PlayTrackFrom(PlayCollection::Trending, real_idx));
                    r = r.push(card);
                }
                for _ in chunk.len()..4 {
                    r = r.push(Space::new(Length::FillPortion(1), 1));
                }
                grid = grid.push(r);
            }

            column![
                row![
                    text("Audius 320K Thịnh hành").size(16).color(theme::TEXT_PRIMARY),
                    Space::with_width(Length::Fill),
                    button(text("Xem tất cả").size(11).color(theme::TEXT_SECONDARY))
                        .padding([4, 10])
                        .style(theme::pill_chip_button(false))
                        .on_press(Message::Navigate(AppView::Audius)),
                ]
                .align_y(Alignment::Center),
                grid,
            ]
            .spacing(12)
            .into()
        };

        column![hero, quick_section, trending_section]
            .spacing(22)
            .padding(24)
            .into()
    }

    fn view_search(&self) -> Element<'_, Message> {
        let filters = row![
            button(text("Tất cả").size(11))
                .padding([6, 14])
                .style(theme::pill_chip_button(self.search_filter == SearchSourceFilter::All))
                .on_press(Message::SetSearchFilter(SearchSourceFilter::All)),
            button(text("YouTube").size(11))
                .padding([6, 14])
                .style(theme::pill_chip_button(
                    self.search_filter == SearchSourceFilter::YouTube
                ))
                .on_press(Message::SetSearchFilter(SearchSourceFilter::YouTube)),
            button(text("Audius 320K").size(11))
                .padding([6, 14])
                .style(theme::pill_chip_button(
                    self.search_filter == SearchSourceFilter::Audius
                ))
                .on_press(Message::SetSearchFilter(SearchSourceFilter::Audius)),
            button(text("SoundCloud").size(11))
                .padding([6, 14])
                .style(theme::pill_chip_button(
                    self.search_filter == SearchSourceFilter::SoundCloud
                ))
                .on_press(Message::SetSearchFilter(SearchSourceFilter::SoundCloud)),
        ]
        .spacing(8);

        let filtered = self.filtered_search_refs();
        let list_view: Element<'_, Message> = if self.is_searching {
            container(text(self.status_note.as_str()).size(13).color(theme::TEXT_MUTED))
                .padding(16)
                .into()
        } else if filtered.is_empty() {
            container(
                text("Nhập tên bài hát, nghệ sĩ hoặc URL lên thanh tìm kiếm phía trên rồi nhấn Enter.")
                    .size(13)
                    .color(theme::TEXT_MUTED),
            )
            .padding(16)
            .into()
        } else {
            self.view_track_table(filtered, PlayCollection::Search)
        };

        column![
            text("Tìm kiếm đa nguồn (Pure Rust)").size(20).color(theme::TEXT_PRIMARY),
            text(self.status_note.as_str()).size(12).color(theme::TEXT_MUTED),
            filters,
            list_view,
        ]
        .spacing(14)
        .padding(24)
        .into()
    }

    fn view_source_discovery<'a>(
        &'a self,
        source: TrackSource,
        heading: &'a str,
        subtitle: &'a str,
        tracks: &'a [Track],
        loading: bool,
        col: PlayCollection,
    ) -> Element<'a, Message> {
        let moods = ["V-Pop Remix", "Lofi Chill", "Acoustic", "EDM"];
        let mut mood_row = row![].spacing(8);
        for mood in moods {
            mood_row = mood_row.push(
                button(text(mood).size(11))
                    .padding([6, 14])
                    .style(theme::pill_chip_button(false))
                    .on_press(Message::DiscoverSource(source.clone(), mood.to_string())),
            );
        }

        let body: Element<'_, Message> = if loading && tracks.is_empty() {
            container(text("Đang truy xuất dữ liệu bằng Rust Core...").size(13).color(theme::TEXT_MUTED))
                .padding(16)
                .into()
        } else if tracks.is_empty() {
            container(text("Chọn một thể loại ở trên để bắt đầu khám phá.").size(13).color(theme::TEXT_MUTED))
                .padding(16)
                .into()
        } else {
            self.view_track_table(tracks, col)
        };

        column![
            text(heading).size(20).color(theme::TEXT_PRIMARY),
            text(subtitle).size(12).color(theme::TEXT_MUTED),
            mood_row,
            body,
        ]
        .spacing(14)
        .padding(24)
        .into()
    }

    fn view_track_collection<'a>(
        &'a self,
        heading: &'a str,
        subtitle: &'a str,
        tracks: &'a [Track],
        col: PlayCollection,
    ) -> Element<'a, Message> {
        let header = row![
            column![
                text(heading).size(20).color(theme::TEXT_PRIMARY),
                text(format!("{subtitle} • {} bài hát", tracks.len()))
                    .size(12)
                    .color(theme::TEXT_MUTED),
            ]
            .spacing(4)
            .width(Length::Fill),
            button(
                row![
                    icon(IconKind::Play, 13.0, Color::WHITE),
                    text("Phát tất cả").size(12).color(Color::WHITE),
                ]
                .spacing(6)
                .align_y(Alignment::Center),
            )
            .padding([8, 16])
            .style(theme::circle_play_button(18.0))
            .on_press_maybe((!tracks.is_empty()).then_some(Message::PlayTrackFrom(col, 0))),
        ]
        .align_y(Alignment::Center);

        let body: Element<'_, Message> = if tracks.is_empty() {
            container(text("Danh sách hiện đang trống.").size(13).color(theme::TEXT_MUTED))
                .padding(16)
                .into()
        } else {
            self.view_track_table(tracks, col)
        };

        column![header, body].spacing(14).padding(24).into()
    }

    fn view_track_table<'a, I>(&'a self, tracks: I, col: PlayCollection) -> Element<'a, Message>
    where
        I: IntoIterator<Item = &'a Track>,
    {
        let active_id = self.playback.current_track.as_ref().map(|t| t.id.as_str());
        let mut rows = column![].spacing(4);

        for (idx, tr) in tracks.into_iter().take(80).enumerate() {
            let is_active = match col {
                PlayCollection::Queue => self.queue.current_index == Some(idx),
                _ => active_id == Some(tr.id.as_str()),
            };
            let is_fav = self.favorite_ids.contains(&tr.id);
            let src_color = source_color(&tr.source);

            let play_row = button(
                row![
                    text(format!("{:>2}", idx + 1))
                        .size(11)
                        .color(if is_active {
                            theme::ACCENT_BRAND
                        } else {
                            theme::TEXT_MUTED
                        })
                        .width(22),
                    self.cover_art_box(tr.cover_art.as_deref(), 40.0),
                    column![
                        text(truncate_chars(&tr.title, 48))
                            .size(13)
                            .color(if is_active {
                                theme::ACCENT_BRAND
                            } else {
                                theme::TEXT_PRIMARY
                            }),
                        text(truncate_chars(&tr.artist, 42))
                            .size(11)
                            .color(theme::TEXT_MUTED),
                    ]
                    .spacing(2)
                    .width(Length::Fill),
                    container(text(source_badge_label(&tr.source)).size(9).color(src_color))
                        .padding([2, 6])
                        .style(theme::source_pill(src_color)),
                ]
                .spacing(12)
                .align_y(Alignment::Center),
            )
            .width(Length::Fill)
            .padding([6, 8])
            .style(theme::track_row_button(is_active))
            .on_press(Message::PlayTrackFrom(col, idx));

            let fav_btn = button(icon(
                if is_fav {
                    IconKind::HeartFilled
                } else {
                    IconKind::Heart
                },
                14.0,
                if is_fav {
                    theme::ACCENT_BRAND
                } else {
                    theme::TEXT_MUTED
                },
            ))
            .padding(6)
            .style(theme::ghost_icon_button(false))
            .on_press(Message::ToggleFavoriteTrack(tr.clone()));

            let dur_txt = text(format_duration(tr.duration_secs as f64))
                .size(11)
                .color(theme::TEXT_MUTED)
                .width(44);

            rows = rows.push(
                row![play_row, fav_btn, dur_txt]
                    .spacing(6)
                    .align_y(Alignment::Center),
            );
        }

        rows.into()
    }

    fn view_playerbar(&self) -> Element<'_, Message> {
        let cur_track = self.playback.current_track.as_ref();
        let is_fav = cur_track
            .map(|t| self.favorite_ids.contains(&t.id))
            .unwrap_or(false);

        let left_info = {
            let art = self.cover_art_box(
                cur_track.and_then(|t| t.cover_art.as_deref()),
                52.0,
            );
            let title_str = cur_track
                .map(|t| truncate_chars(&t.title, 26))
                .unwrap_or_else(|| "Chưa phát bài hát".to_string());
            let artist_str = cur_track
                .map(|t| truncate_chars(&t.artist, 28))
                .unwrap_or_else(|| "Spytify Ferrum Alpha".to_string());

            let fav_btn: Element<'_, Message> = if let Some(track) = cur_track {
                button(icon(
                    if is_fav {
                        IconKind::HeartFilled
                    } else {
                        IconKind::Heart
                    },
                    15.0,
                    if is_fav {
                        theme::ACCENT_BRAND
                    } else {
                        theme::TEXT_MUTED
                    },
                ))
                .padding(6)
                .style(theme::ghost_icon_button(false))
                .on_press(Message::ToggleFavoriteTrack(track.clone()))
                .into()
            } else {
                Space::with_width(0).into()
            };

            let src_pill: Element<'_, Message> = if let Some(track) = cur_track {
                let sc = source_color(&track.source);
                container(text(source_badge_label(&track.source)).size(9).color(sc))
                    .padding([2, 6])
                    .style(theme::source_pill(sc))
                    .into()
            } else {
                Space::with_width(0).into()
            };

            row![
                art,
                column![
                    text(title_str).size(13).color(theme::TEXT_PRIMARY),
                    row![text(artist_str).size(11).color(theme::TEXT_MUTED), src_pill]
                        .spacing(6)
                        .align_y(Alignment::Center),
                ]
                .spacing(3)
                .width(Length::Fill),
                fav_btn,
            ]
            .spacing(12)
            .align_y(Alignment::Center)
            .width(Length::FillPortion(3))
        };

        let dur_secs = if self.playback.duration_secs > 0 {
            self.playback.duration_secs as f64
        } else {
            cur_track.map(|t| t.duration_secs as f64).unwrap_or(0.0)
        };
        let cur_secs = self.seeking_secs.unwrap_or(self.playback.current_time_secs);
        let slider_max = dur_secs.max(1.0);
        let slider_val = cur_secs.clamp(0.0, slider_max);

        let repeat_kind = match self.queue.repeat_mode {
            RepeatMode::One => IconKind::RepeatOne,
            _ => IconKind::Repeat,
        };
        let repeat_active = self.queue.repeat_mode != RepeatMode::Off;

        let transport_buttons = row![
            button(icon(
                IconKind::Shuffle,
                15.0,
                if self.queue.is_shuffle {
                    theme::ACCENT_BRAND
                } else {
                    theme::TEXT_MUTED
                },
            ))
            .padding(7)
            .style(theme::ghost_icon_button(false))
            .on_press(Message::ToggleShuffle),
            button(icon(IconKind::SkipBack, 16.0, theme::TEXT_PRIMARY))
                .padding(7)
                .style(theme::ghost_icon_button(false))
                .on_press(Message::PrevTrack),
            button(
                container(icon(
                    if self.playback.is_playing {
                        IconKind::Pause
                    } else {
                        IconKind::Play
                    },
                    16.0,
                    Color::WHITE,
                ))
                .width(36)
                .height(36)
                .align_x(Alignment::Center)
                .align_y(Alignment::Center),
            )
            .padding(0)
            .style(theme::circle_play_button(18.0))
            .on_press(Message::TogglePlayPause),
            button(icon(IconKind::SkipForward, 16.0, theme::TEXT_PRIMARY))
                .padding(7)
                .style(theme::ghost_icon_button(false))
                .on_press(Message::NextTrack),
            button(icon(
                repeat_kind,
                15.0,
                if repeat_active {
                    theme::ACCENT_BRAND
                } else {
                    theme::TEXT_MUTED
                },
            ))
            .padding(7)
            .style(theme::ghost_icon_button(false))
            .on_press(Message::CycleRepeat),
        ]
        .spacing(10)
        .align_y(Alignment::Center);

        let seek_row = row![
            text(format_duration(cur_secs))
                .size(10)
                .color(theme::TEXT_MUTED)
                .width(36),
            slider(0.0..=slider_max, slider_val, Message::SeekChanged)
                .on_release(Message::SeekReleased)
                .style(theme::accent_slider)
                .step(1.0),
            text(format_duration(dur_secs))
                .size(10)
                .color(theme::TEXT_MUTED)
                .width(36),
        ]
        .spacing(10)
        .align_y(Alignment::Center)
        .width(Length::Fill);

        let center_controls = column![transport_buttons, seek_row]
            .spacing(4)
            .align_x(Alignment::Center)
            .width(Length::FillPortion(5));

        let vol_percent = (self.playback.volume * 100.0).round().clamp(0.0, 100.0);
        let right_controls = row![
            Space::with_width(Length::Fill),
            button(icon(
                IconKind::ListMusic,
                15.0,
                if self.nav.current() == AppView::Queue {
                    theme::ACCENT_BRAND
                } else {
                    theme::TEXT_SECONDARY
                },
            ))
            .padding(7)
            .style(theme::ghost_icon_button(self.nav.current() == AppView::Queue))
            .on_press(Message::Navigate(AppView::Queue)),
            button(icon(IconKind::MiniPlayer, 15.0, theme::TEXT_SECONDARY))
                .padding(7)
                .style(theme::ghost_icon_button(false))
                .on_press(Message::SetWindowMode(WindowMode::Mini)),
            button(icon(
                if self.is_muted {
                    IconKind::VolumeX
                } else {
                    IconKind::Volume2
                },
                15.0,
                theme::TEXT_SECONDARY,
            ))
            .padding(7)
            .style(theme::ghost_icon_button(false))
            .on_press(Message::ToggleMute),
            container(
                slider(0.0..=100.0, vol_percent, Message::VolumeChanged)
                    .style(theme::accent_slider)
                    .step(1.0_f32),
            )
            .width(96),
        ]
        .spacing(6)
        .align_y(Alignment::Center)
        .width(Length::FillPortion(3));

        container(
            row![left_info, center_controls, right_controls]
                .spacing(16)
                .align_y(Alignment::Center),
        )
        .padding([10, 16])
        .width(Length::Fill)
        .height(84)
        .style(theme::playerbar_container)
        .into()
    }

    fn view_mini_player(&self) -> Element<'_, Message> {
        let cur_track = self.playback.current_track.as_ref();

        let live_dot: Element<'_, Message> = if self.playback.is_playing {
            container(Space::new(6, 6))
                .width(6)
                .height(6)
                .style(theme::playing_dot)
                .into()
        } else {
            Space::with_width(0).into()
        };

        let header = mouse_area(
            row![
                button(icon(
                    IconKind::Pin,
                    12.0,
                    if self.always_on_top {
                        theme::ACCENT_EMERALD
                    } else {
                        theme::TEXT_MUTED
                    },
                ))
                .padding(3)
                .style(theme::ghost_icon_button(false))
                .on_press(Message::ToggleAlwaysOnTop),
                text("SPYTIFY MINI").size(10).color(theme::TEXT_SECONDARY),
                live_dot,
                Space::with_width(Length::Fill),
                button(icon(IconKind::Maximize2, 12.0, theme::TEXT_SECONDARY))
                    .padding(4)
                    .style(theme::ghost_icon_button(false))
                    .on_press(Message::SetWindowMode(WindowMode::Full)),
                button(icon(IconKind::Close, 13.0, theme::TEXT_SECONDARY))
                    .padding(4)
                    .style(theme::ghost_icon_button(false))
                    .on_press(Message::CloseWindow),
            ]
            .spacing(6)
            .align_y(Alignment::Center),
        )
        .on_press(Message::DragWindow);

        let track_title = cur_track
            .map(|t| truncate_chars(&t.title, 22))
            .unwrap_or_else(|| "Chưa chọn bài hát".to_string());
        let track_artist = cur_track
            .map(|t| truncate_chars(&t.artist, 24))
            .unwrap_or_else(|| "—".to_string());

        let center_row = row![
            self.cover_art_box(cur_track.and_then(|t| t.cover_art.as_deref()), 44.0),
            column![
                text(track_title).size(12).color(theme::TEXT_PRIMARY),
                text(track_artist).size(10).color(theme::TEXT_MUTED),
            ]
            .spacing(2)
            .width(Length::Fill),
            row![
                button(icon(IconKind::SkipBack, 14.0, theme::TEXT_SECONDARY))
                    .padding(5)
                    .style(theme::ghost_icon_button(false))
                    .on_press(Message::PrevTrack),
                button(
                    container(icon(
                        if self.playback.is_playing {
                            IconKind::Pause
                        } else {
                            IconKind::Play
                        },
                        14.0,
                        Color::WHITE,
                    ))
                    .width(32)
                    .height(32)
                    .align_x(Alignment::Center)
                    .align_y(Alignment::Center),
                )
                .padding(0)
                .style(theme::circle_play_button(16.0))
                .on_press(Message::TogglePlayPause),
                button(icon(IconKind::SkipForward, 14.0, theme::TEXT_SECONDARY))
                    .padding(5)
                    .style(theme::ghost_icon_button(false))
                    .on_press(Message::NextTrack),
            ]
            .spacing(2)
            .align_y(Alignment::Center),
        ]
        .spacing(10)
        .align_y(Alignment::Center);

        let dur_secs = if self.playback.duration_secs > 0 {
            self.playback.duration_secs as f64
        } else {
            cur_track.map(|t| t.duration_secs as f64).unwrap_or(0.0)
        };
        let cur_secs = self.seeking_secs.unwrap_or(self.playback.current_time_secs);
        let slider_max = dur_secs.max(1.0);
        let slider_val = cur_secs.clamp(0.0, slider_max);

        let bottom_progress = column![
            slider(0.0..=slider_max, slider_val, Message::SeekChanged)
                .on_release(Message::SeekReleased)
                .style(theme::accent_slider)
                .step(1.0),
            row![
                text(format_duration(cur_secs)).size(9).color(theme::TEXT_MUTED),
                Space::with_width(Length::Fill),
                text(format_duration(dur_secs)).size(9).color(theme::TEXT_MUTED),
            ],
        ]
        .spacing(2);

        container(column![header, center_row, bottom_progress].spacing(8))
            .padding(10)
            .width(Length::Fill)
            .height(Length::Fill)
            .style(theme::main_canvas)
            .into()
    }
}

fn source_color(source: &TrackSource) -> Color {
    match source {
        TrackSource::YouTube => theme::SOURCE_YT,
        TrackSource::Audius => theme::SOURCE_AUDIUS,
        TrackSource::SoundCloud => theme::SOURCE_SC,
        TrackSource::Local => theme::SOURCE_LOCAL,
    }
}

fn load_sqlite_library() -> (
    Option<Arc<DatabaseManager>>,
    String,
    String,
    Vec<Track>,
    Vec<Track>,
    u64,
) {
    let Ok(db) = DatabaseManager::new() else {
        return (
            None,
            "guest".to_string(),
            "@guest".to_string(),
            Vec::new(),
            Vec::new(),
            0,
        );
    };
    let db_arc = Arc::new(db);
    let users = db_arc.get_all_local_users().unwrap_or_default();
    let (user_id, label) = users
        .first()
        .map(|u| (u.id.clone(), format!("@{}", u.username)))
        .unwrap_or_else(|| ("guest".to_string(), "@guest".to_string()));

    let favorites = db_arc.get_favorites(&user_id).unwrap_or_default();
    let stats_plays = db_arc
        .get_stats(&user_id)
        .map(|s| s.total_played)
        .unwrap_or(0);

    let mut history_tracks = Vec::new();
    let mut seen_hist = HashSet::new();
    if let Ok(hist) = db_arc.get_history(&user_id, 40) {
        for item in hist {
            if let Some(json) = item.track_json {
                if let Ok(tr) = serde_json::from_str::<Track>(&json) {
                    if seen_hist.insert(tr.id.clone()) {
                        history_tracks.push(tr);
                    }
                    continue;
                }
            }
            if let Some(url) = item.path_or_url {
                let src = match item.source.as_str() {
                    "youtube" => TrackSource::YouTube,
                    "audius" => TrackSource::Audius,
                    "soundcloud" => TrackSource::SoundCloud,
                    _ => TrackSource::Local,
                };
                if seen_hist.insert(item.track_id.clone()) {
                    history_tracks.push(Track {
                        id: item.track_id,
                        title: item.track_title,
                        artist: item.artist,
                        album: "Lịch sử nghe".to_string(),
                        duration_secs: item.duration_secs,
                        path_or_url: url,
                        cover_art: None,
                        source: src,
                        file_size_bytes: None,
                    });
                }
            }
        }
    }

    (
        Some(db_arc),
        user_id,
        label,
        favorites,
        history_tracks,
        stats_plays,
    )
}

async fn search_all_native(query: String) -> Result<Vec<Track>, String> {
    let (yt_res, aud_res, sc_res) = tokio::join!(
        sources::youtube::search_youtube(&query),
        sources::audius::search_audius(&query),
        sources::soundcloud::search_soundcloud(&query)
    );
    let mut out: Vec<SearchResult> = Vec::new();
    if let Ok(yt) = yt_res {
        out.extend(yt.into_iter().take(12));
    }
    if let Ok(aud) = aud_res {
        out.extend(aud.into_iter().take(8));
    }
    if let Ok(sc) = sc_res {
        out.extend(sc.into_iter().take(8));
    }
    if out.is_empty() {
        return Err("Không tìm thấy kết quả phù hợp".to_string());
    }
    Ok(out.into_iter().map(search_result_to_track).collect())
}

async fn fetch_trending_audius_native(limit: usize) -> Result<Vec<Track>, String> {
    let res = sources::audius::get_trending_audius(limit).await?;
    Ok(res.into_iter().map(search_result_to_track).collect())
}

async fn discover_source_native(
    source: TrackSource,
    query: String,
) -> (TrackSource, Result<Vec<Track>, String>) {
    let res = match source {
        TrackSource::YouTube => sources::youtube::search_youtube(&query).await,
        TrackSource::SoundCloud => sources::soundcloud::search_soundcloud(&query).await,
        TrackSource::Audius => sources::audius::search_audius(&query).await,
        TrackSource::Local => Ok(Vec::new()),
    };
    (
        source,
        res.map(|items| items.into_iter().take(24).map(search_result_to_track).collect()),
    )
}

async fn fetch_cover_bytes(url: String) -> (String, Option<Vec<u8>>) {
    let Ok(client) = reqwest::Client::builder()
        .timeout(Duration::from_secs(6))
        .build()
    else {
        return (url, None);
    };
    let Ok(resp) = client.get(&url).send().await else {
        return (url, None);
    };
    if !resp.status().is_success() {
        return (url, None);
    }
    let Ok(bytes) = resp.bytes().await else {
        return (url, None);
    };
    if bytes.len() > 2 * 1024 * 1024 {
        return (url, None);
    }
    (url, Some(bytes.to_vec()))
}

fn main() -> iced::Result {
    iced::application(FerrumApp::title, FerrumApp::update, FerrumApp::view)
        .subscription(FerrumApp::subscription)
        .theme(FerrumApp::theme)
        .window(window::Settings {
            size: Size::new(FULL_WIDTH, FULL_HEIGHT),
            min_size: Some(Size::new(340.0, 128.0)),
            decorations: false,
            resizable: true,
            level: window::Level::Normal,
            ..Default::default()
        })
        .run_with(FerrumApp::new)
}
