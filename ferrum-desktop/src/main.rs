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

mod player_state;
mod theme;

use audio::AudioPlayerManager;
use db::DatabaseManager;
use iced::widget::{
    button, column, container, mouse_area, row, scrollable, slider, text, text_input, Space,
};
use iced::{window, Alignment, Element, Length, Size, Subscription, Task, Theme};
use models::{PlaybackStatus, SearchResult, Track, TrackSource};
use player_state::{
    format_duration, search_result_to_track, source_badge_label, QueueNavigator,
};
use std::collections::HashSet;
use std::sync::Arc;
use std::time::Duration;

const MINI_WIDTH: f32 = 430.0;
const MINI_HEIGHT_COMPACT: f32 = 196.0;
const MINI_HEIGHT_EXPANDED: f32 = 540.0;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum DrawerTab {
    Library,
    Search,
    Queue,
}

#[derive(Debug, Clone)]
enum Message {
    DragWindow,
    CloseWindow,
    ToggleAlwaysOnTop,
    ToggleDrawer,
    SelectDrawerTab(DrawerTab),
    TogglePlayPause,
    NextTrack,
    PrevTrack,
    SeekChanged(f64),
    SeekReleased,
    VolumeChanged(f32),
    ToggleMute,
    SearchQueryChanged(String),
    SubmitSearch,
    SearchCompleted(Result<Vec<Track>, String>),
    PlayLibraryTrack(usize),
    PlaySearchTrack(usize),
    PlayQueueTrack(usize),
    Tick,
}

struct FerrumApp {
    audio: AudioPlayerManager,
    db: Option<Arc<DatabaseManager>>,
    active_user_id: String,
    active_user_label: String,
    playback: PlaybackStatus,
    queue: QueueNavigator,
    library_tracks: Vec<Track>,
    search_query: String,
    search_results: Vec<Track>,
    is_searching: bool,
    drawer_open: bool,
    drawer_tab: DrawerTab,
    always_on_top: bool,
    is_muted: bool,
    volume_before_mute: f32,
    seeking_secs: Option<f64>,
    had_active_play: bool,
    status_note: String,
}

impl FerrumApp {
    fn new() -> (Self, Task<Message>) {
        let audio = AudioPlayerManager::new();
        let playback = audio.get_status();

        let (db, active_user_id, active_user_label, library_tracks) = load_initial_library();
        let initial_note = if library_tracks.is_empty() {
            "Pure Rust • Sẵn sàng tìm & phát YouTube / Audius".to_string()
        } else {
            format!(
                "SQLite ({}) • {} bài đã nạp",
                active_user_label,
                library_tracks.len()
            )
        };

        let mut app = Self {
            audio,
            db,
            active_user_id,
            active_user_label,
            playback,
            queue: QueueNavigator::default(),
            library_tracks,
            search_query: String::new(),
            search_results: Vec::new(),
            is_searching: false,
            drawer_open: false,
            drawer_tab: DrawerTab::Library,
            always_on_top: true,
            is_muted: false,
            volume_before_mute: 0.8,
            seeking_secs: None,
            had_active_play: false,
            status_note: initial_note,
        };
        if !app.library_tracks.is_empty() {
            app.queue.tracks = app.library_tracks.clone();
        }
        (app, Task::none())
    }

    fn title(&self) -> String {
        if let Some(ref tr) = self.playback.current_track {
            format!("{} — {} • Spytify Ferrum", tr.title, tr.artist)
        } else {
            "Spytify Ferrum (Alpha)".to_string()
        }
    }

    fn theme(&self) -> Theme {
        Theme::Dark
    }

    fn subscription(&self) -> Subscription<Message> {
        iced::time::every(Duration::from_millis(250)).map(|_| Message::Tick)
    }

    fn start_track(&mut self, track: Track) {
        self.had_active_play = false;
        self.seeking_secs = None;
        self.status_note = format!("Đang phát: {}", track.title);
        if let Some(ref db) = self.db {
            let _ = db.add_history(&self.active_user_id, &track);
        }
        if let Err(err) = self.audio.play(track.clone()) {
            self.status_note = format!("Lỗi phát: {err}");
        } else {
            self.playback.current_track = Some(track);
            self.playback.is_playing = true;
        }
    }

    fn update(&mut self, message: Message) -> Task<Message> {
        match message {
            Message::DragWindow => {
                return window::get_latest().and_then(window::drag);
            }
            Message::CloseWindow => {
                let _ = self.audio.stop();
                return window::get_latest().and_then(window::close);
            }
            Message::ToggleAlwaysOnTop => {
                self.always_on_top = !self.always_on_top;
                let level = if self.always_on_top {
                    window::Level::AlwaysOnTop
                } else {
                    window::Level::Normal
                };
                return window::get_latest()
                    .and_then(move |id| window::change_level(id, level));
            }
            Message::ToggleDrawer => {
                self.drawer_open = !self.drawer_open;
                let height = if self.drawer_open {
                    MINI_HEIGHT_EXPANDED
                } else {
                    MINI_HEIGHT_COMPACT
                };
                return window::get_latest().and_then(move |id| {
                    window::resize(id, Size::new(MINI_WIDTH, height))
                });
            }
            Message::SelectDrawerTab(tab) => {
                self.drawer_tab = tab;
                if !self.drawer_open {
                    self.drawer_open = true;
                    return window::get_latest().and_then(|id| {
                        window::resize(id, Size::new(MINI_WIDTH, MINI_HEIGHT_EXPANDED))
                    });
                }
            }
            Message::TogglePlayPause => {
                if self.playback.current_track.is_none() {
                    if let Some(first) = self
                        .queue
                        .next_track()
                        .or_else(|| self.library_tracks.first().cloned())
                    {
                        self.start_track(first);
                    }
                } else if self.playback.is_playing {
                    let _ = self.audio.pause();
                    self.playback.is_playing = false;
                } else {
                    let _ = self.audio.resume();
                    self.playback.is_playing = true;
                }
            }
            Message::NextTrack => {
                if let Some(next) = self.queue.next_track() {
                    self.start_track(next);
                }
            }
            Message::PrevTrack => {
                if let Some(prev) = self.queue.prev_track() {
                    self.start_track(prev);
                }
            }
            Message::SeekChanged(val) => {
                self.seeking_secs = Some(val);
            }
            Message::SeekReleased => {
                if let Some(target) = self.seeking_secs.take() {
                    let _ = self.audio.seek(target.max(0.0) as u64);
                    self.playback.current_time_secs = target;
                }
            }
            Message::VolumeChanged(vol) => {
                let normalized = (vol / 100.0).clamp(0.0, 1.0);
                self.is_muted = normalized == 0.0;
                if normalized > 0.0 {
                    self.volume_before_mute = normalized;
                }
                self.playback.volume = normalized;
                let _ = self.audio.set_volume(normalized);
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
            }
            Message::SearchQueryChanged(q) => {
                self.search_query = q;
            }
            Message::SubmitSearch => {
                let query = self.search_query.trim().to_string();
                if query.is_empty() {
                    return Task::none();
                }
                self.is_searching = true;
                self.drawer_tab = DrawerTab::Search;
                self.status_note = format!("Đang tìm \"{query}\" qua lõi Rust...");
                let expand_task = if !self.drawer_open {
                    self.drawer_open = true;
                    window::get_latest().and_then(|id| {
                        window::resize(id, Size::new(MINI_WIDTH, MINI_HEIGHT_EXPANDED))
                    })
                } else {
                    Task::none()
                };
                let search_task = Task::perform(search_tracks_native(query), Message::SearchCompleted);
                return Task::batch([expand_task, search_task]);
            }
            Message::SearchCompleted(res) => {
                self.is_searching = false;
                match res {
                    Ok(tracks) => {
                        self.status_note = format!("Tìm thấy {} bài hát từ Rust Core", tracks.len());
                        self.search_results = tracks;
                    }
                    Err(err) => {
                        self.status_note = format!("Lỗi tìm kiếm: {err}");
                    }
                }
            }
            Message::PlayLibraryTrack(idx) => {
                if let Some(track) = self.queue.set_queue_and_play(self.library_tracks.clone(), idx) {
                    self.start_track(track);
                }
            }
            Message::PlaySearchTrack(idx) => {
                if let Some(track) = self.queue.set_queue_and_play(self.search_results.clone(), idx) {
                    self.start_track(track);
                }
            }
            Message::PlayQueueTrack(idx) => {
                let tracks = self.queue.tracks.clone();
                if let Some(track) = self.queue.set_queue_and_play(tracks, idx) {
                    self.start_track(track);
                }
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
                    if let Some(next) = self.queue.next_track() {
                        self.start_track(next);
                        return Task::none();
                    }
                }
                self.playback = live;
            }
        }
        Task::none()
    }

    fn view(&self) -> Element<'_, Message> {
        let cur_track = self.playback.current_track.as_ref();
        let src_accent = match cur_track.map(|t| &t.source) {
            Some(TrackSource::YouTube) => theme::SOURCE_YT,
            Some(TrackSource::Audius) => theme::SOURCE_AUDIUS,
            Some(TrackSource::SoundCloud) => theme::SOURCE_SC,
            Some(TrackSource::Local) => theme::SOURCE_LOCAL,
            None => theme::ACCENT_BRAND,
        };
        let src_label = cur_track
            .map(|t| source_badge_label(&t.source))
            .unwrap_or("RUST");

        let drag_header = mouse_area(
            container(
                row![
                    container(text("FERRUM").size(10))
                        .padding([3, 7])
                        .style(theme::source_pill(theme::ACCENT_BRAND)),
                    text("Spytify Native Alpha").size(12).color(theme::TEXT_MUTED),
                    container(text(src_label).size(10))
                        .padding([3, 7])
                        .style(theme::source_pill(src_accent)),
                    Space::with_width(Length::Fill),
                    button(text(if self.always_on_top { "PIN" } else { "Pin" }).size(10))
                        .padding([4, 8])
                        .style(theme::subtle_icon_button(self.always_on_top))
                        .on_press(Message::ToggleAlwaysOnTop),
                    button(text(if self.drawer_open { "Thu gọn" } else { "Mở rộng" }).size(10))
                        .padding([4, 8])
                        .style(theme::subtle_icon_button(self.drawer_open))
                        .on_press(Message::ToggleDrawer),
                    button(text("×").size(14))
                        .padding([2, 8])
                        .style(theme::close_button)
                        .on_press(Message::CloseWindow),
                ]
                .spacing(6)
                .align_y(Alignment::Center),
            )
            .padding([7, 10])
            .width(Length::Fill)
            .style(theme::header_bar),
        )
        .on_press(Message::DragWindow);

        let track_title = cur_track
            .map(|t| t.title.as_str())
            .unwrap_or("Chưa phát bài hát nào");
        let track_artist = cur_track
            .map(|t| t.artist.as_str())
            .unwrap_or(self.status_note.as_str());

        let dur_secs = if self.playback.duration_secs > 0 {
            self.playback.duration_secs as f64
        } else {
            cur_track.map(|t| t.duration_secs as f64).unwrap_or(0.0)
        };
        let cur_secs = self.seeking_secs.unwrap_or(self.playback.current_time_secs);
        let slider_max = dur_secs.max(1.0);
        let slider_val = cur_secs.clamp(0.0, slider_max);

        let now_playing_row = row![
            container(text(src_label).size(12))
                .width(44)
                .height(44)
                .align_x(Alignment::Center)
                .align_y(Alignment::Center)
                .style(theme::cover_badge(src_accent)),
            column![
                text(track_title).size(14).color(theme::TEXT_PRIMARY),
                text(track_artist).size(11).color(theme::TEXT_MUTED),
            ]
            .spacing(2)
            .width(Length::Fill),
            text(format!(
                "{} / {}",
                format_duration(cur_secs),
                format_duration(dur_secs)
            ))
            .size(11)
            .color(theme::TEXT_MUTED),
        ]
        .spacing(10)
        .align_y(Alignment::Center);

        let seek_bar = slider(0.0..=slider_max, slider_val, Message::SeekChanged)
            .on_release(Message::SeekReleased)
            .style(theme::accent_slider)
            .step(1.0);

        let vol_percent = (self.playback.volume * 100.0).round().clamp(0.0, 100.0);
        let controls_row = row![
            button(text("|<").size(12))
                .padding([6, 10])
                .style(theme::subtle_icon_button(false))
                .on_press(Message::PrevTrack),
            button(text(if self.playback.is_playing { "||" } else { ">" }).size(13))
                .padding([7, 16])
                .style(theme::primary_play_button)
                .on_press(Message::TogglePlayPause),
            button(text(">|").size(12))
                .padding([6, 10])
                .style(theme::subtle_icon_button(false))
                .on_press(Message::NextTrack),
            Space::with_width(Length::Fill),
            button(text(if self.is_muted { "Mute" } else { "Vol" }).size(11))
                .padding([5, 9])
                .style(theme::subtle_icon_button(self.is_muted))
                .on_press(Message::ToggleMute),
            container(
                slider(0.0..=100.0, vol_percent, Message::VolumeChanged)
                    .style(theme::accent_slider)
                    .step(1.0_f32)
            )
            .width(92),
        ]
        .spacing(8)
        .align_y(Alignment::Center);

        let mut root_col = column![drag_header, now_playing_row, seek_bar, controls_row].spacing(10);

        if self.drawer_open {
            root_col = root_col.push(self.view_drawer());
        }

        container(root_col)
            .width(Length::Fill)
            .height(Length::Fill)
            .padding(10)
            .style(theme::frame_container)
            .into()
    }

    fn view_drawer(&self) -> Element<'_, Message> {
        let tabs = row![
            button(
                text(format!("Thư viện ({})", self.library_tracks.len())).size(11)
            )
            .padding([6, 10])
            .style(theme::tab_button(self.drawer_tab == DrawerTab::Library))
            .on_press(Message::SelectDrawerTab(DrawerTab::Library)),
            button(text("Tìm kiếm Rust").size(11))
                .padding([6, 10])
                .style(theme::tab_button(self.drawer_tab == DrawerTab::Search))
                .on_press(Message::SelectDrawerTab(DrawerTab::Search)),
            button(text(format!("Hàng đợi ({})", self.queue.tracks.len())).size(11))
                .padding([6, 10])
                .style(theme::tab_button(self.drawer_tab == DrawerTab::Queue))
                .on_press(Message::SelectDrawerTab(DrawerTab::Queue)),
            Space::with_width(Length::Fill),
            text(self.active_user_label.as_str())
                .size(10)
                .color(theme::TEXT_MUTED),
        ]
        .spacing(6)
        .align_y(Alignment::Center);

        let body: Element<'_, Message> = match self.drawer_tab {
            DrawerTab::Library => {
                if self.library_tracks.is_empty() {
                    container(
                        text("Chưa tìm thấy bài yêu thích hoặc lịch sử trong SQLite spytify.db. Chuyển sang tab Tìm kiếm để nghe ngay.")
                            .size(12)
                            .color(theme::TEXT_MUTED),
                    )
                    .padding(12)
                    .into()
                } else {
                    self.render_track_list(&self.library_tracks, DrawerTab::Library)
                }
            }
            DrawerTab::Search => {
                let search_bar = row![
                    text_input("Tìm YouTube / Audius thuần Rust...", &self.search_query)
                        .on_input(Message::SearchQueryChanged)
                        .on_submit(Message::SubmitSearch)
                        .padding([7, 10])
                        .size(12)
                        .style(theme::search_input),
                    button(text(if self.is_searching { "..." } else { "Tìm" }).size(12))
                        .padding([7, 14])
                        .style(theme::primary_play_button)
                        .on_press(Message::SubmitSearch),
                ]
                .spacing(6)
                .align_y(Alignment::Center);

                let list: Element<'_, Message> = if self.search_results.is_empty() {
                    container(
                        text(self.status_note.as_str())
                            .size(11)
                            .color(theme::TEXT_MUTED),
                    )
                    .padding(10)
                    .into()
                } else {
                    self.render_track_list(&self.search_results, DrawerTab::Search)
                };

                column![search_bar, list].spacing(8).into()
            }
            DrawerTab::Queue => {
                if self.queue.tracks.is_empty() {
                    container(text("Hàng đợi đang trống.").size(12).color(theme::TEXT_MUTED))
                        .padding(12)
                        .into()
                } else {
                    self.render_track_list(&self.queue.tracks, DrawerTab::Queue)
                }
            }
        };

        container(
            column![tabs, body]
                .spacing(8)
                .height(Length::Fill),
        )
        .padding(8)
        .width(Length::Fill)
        .height(Length::Fill)
        .style(theme::surface_card)
        .into()
    }

    fn render_track_list<'a>(
        &'a self,
        tracks: &'a [Track],
        tab: DrawerTab,
    ) -> Element<'a, Message> {
        let active_id = self.playback.current_track.as_ref().map(|t| t.id.as_str());
        let mut col = column![].spacing(5);
        for (idx, tr) in tracks.iter().take(60).enumerate() {
            let is_active = match tab {
                DrawerTab::Queue => self.queue.current_index == Some(idx),
                _ => active_id == Some(tr.id.as_str()),
            };
            let badge = source_badge_label(&tr.source);
            let msg = match tab {
                DrawerTab::Library => Message::PlayLibraryTrack(idx),
                DrawerTab::Search => Message::PlaySearchTrack(idx),
                DrawerTab::Queue => Message::PlayQueueTrack(idx),
            };
            let item = button(
                row![
                    text(badge).size(10).color(theme::ACCENT_BRAND),
                    column![
                        text(tr.title.as_str()).size(12).color(theme::TEXT_PRIMARY),
                        text(tr.artist.as_str()).size(10).color(theme::TEXT_MUTED),
                    ]
                    .spacing(1)
                    .width(Length::Fill),
                    text(format_duration(tr.duration_secs as f64))
                        .size(10)
                        .color(theme::TEXT_MUTED),
                ]
                .spacing(8)
                .align_y(Alignment::Center),
            )
            .width(Length::Fill)
            .padding([7, 10])
            .style(theme::track_row_button(is_active))
            .on_press(msg);
            col = col.push(item);
        }
        scrollable(col).height(Length::Fill).into()
    }
}

fn load_initial_library() -> (Option<Arc<DatabaseManager>>, String, String, Vec<Track>) {
    let Ok(db) = DatabaseManager::new() else {
        return (None, "guest".to_string(), "Guest".to_string(), Vec::new());
    };
    let db_arc = Arc::new(db);
    let users = db_arc.get_all_local_users().unwrap_or_default();
    let (user_id, label) = users
        .first()
        .map(|u| (u.id.clone(), format!("@{}", u.username)))
        .unwrap_or_else(|| ("guest".to_string(), "Local DB".to_string()));

    let mut tracks = Vec::new();
    let mut seen = HashSet::new();

    if let Ok(favs) = db_arc.get_favorites(&user_id) {
        for tr in favs {
            if seen.insert(tr.id.clone()) {
                tracks.push(tr);
            }
        }
    }
    if let Ok(hist) = db_arc.get_history(&user_id, 30) {
        for item in hist {
            if let Some(json) = item.track_json {
                if let Ok(tr) = serde_json::from_str::<Track>(&json) {
                    if seen.insert(tr.id.clone()) {
                        tracks.push(tr);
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
                if seen.insert(item.track_id.clone()) {
                    tracks.push(Track {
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

    (Some(db_arc), user_id, label, tracks)
}

async fn search_tracks_native(query: String) -> Result<Vec<Track>, String> {
    let (yt_res, aud_res) = tokio::join!(
        sources::youtube::search_youtube(&query),
        sources::audius::search_audius(&query)
    );
    let mut out: Vec<SearchResult> = Vec::new();
    if let Ok(yt) = yt_res {
        out.extend(yt.into_iter().take(12));
    }
    if let Ok(aud) = aud_res {
        out.extend(aud.into_iter().take(8));
    }
    if out.is_empty() {
        return Err("Không tìm thấy kết quả phù hợp".to_string());
    }
    Ok(out.into_iter().map(search_result_to_track).collect())
}

fn main() -> iced::Result {
    iced::application(FerrumApp::title, FerrumApp::update, FerrumApp::view)
        .subscription(FerrumApp::subscription)
        .theme(FerrumApp::theme)
        .window(window::Settings {
            size: Size::new(MINI_WIDTH, MINI_HEIGHT_COMPACT),
            decorations: false,
            resizable: false,
            level: window::Level::AlwaysOnTop,
            ..Default::default()
        })
        .run_with(FerrumApp::new)
}
