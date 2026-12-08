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

mod env_config;
mod livekit_auth;
mod media_bridge;
mod media_cache;
mod player_state;
mod spyjam_rt;
mod styles;
mod ui_icons;

use audio::AudioPlayerManager;
use db::DatabaseManager;
use dioxus::desktop::tao::window::Icon;
use dioxus::desktop::wry::http::Response as HttpResponse;
use dioxus::desktop::{use_window, Config, LogicalSize, WindowBuilder};
use dioxus::prelude::*;
use env_config::FerrumCloudConfig;
use livekit_auth::{create_livekit_token, validate_livekit_session};
use media_bridge::{
    default_featured_tracks, fetch_lyrics_native, interleave_search_tracks, scan_local_audio_dir,
    LyricLine, EQ_BAND_LABELS, EQ_PRESETS, GENRE_CATEGORIES, PLAYER_JS, POPULAR_SEARCHES,
    SPY_PRESET_AVATARS, THEME_PALETTE,
};
use media_cache::{decode_data_url_image, format_bytes, DiskMediaCache, MediaKind};
use models::{Track, TrackSource};
use player_state::{
    filter_and_sort_tracks, format_duration, search_result_to_track, source_badge_label, AppView,
    NavHistory, QueueNavigator, RepeatMode, SearchSourceFilter, TrackSortMode, WindowMode,
};
use serde::{Deserialize, Serialize};
use spyjam_rt::{
    create_cloud_server, fetch_channel_messages, fetch_cloud_servers, now_millis,
    post_channel_message, prune_stale_peers, prune_stale_voice_peers, OnlinePeer, RtEvent,
    SpyJamMessage, SpyJamRtHandle, SpyJamServer, VoicePeer,
};
use std::borrow::Cow;
use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::sync::Arc;
use std::time::Duration;
use ui_icons::*;
use uuid::Uuid;

const FULL_WIDTH: f64 = 1240.0;
const FULL_HEIGHT: f64 = 780.0;
const MINI_WIDTH: f64 = 360.0;
const MINI_HEIGHT: f64 = 136.0;
const BRAND_LOGO_PNG: &[u8] = include_bytes!("../../src-tauri/icons/128x128.png");

#[derive(Debug, Clone, Serialize, Deserialize)]
struct FerrumAlbum {
    id: String,
    title: String,
    tracks: Vec<Track>,
}

fn persist_albums(db_opt: &Option<Arc<DatabaseManager>>, user_id: &str, albs: &[FerrumAlbum]) {
    if let Some(ref db) = db_opt {
        if let Ok(json) = serde_json::to_string(albs) {
            let _ = db.kv_set("ferrum_albums", user_id, &json);
        }
    }
}

#[derive(Debug, Clone)]
struct RecentArtistCard {
    artist: String,
    avatar: String,
    count: usize,
    top_track: Track,
}

fn protocol_origin() -> &'static str {
    #[cfg(target_os = "windows")]
    {
        "http://spytify.localhost"
    }
    #[cfg(not(target_os = "windows"))]
    {
        "spytify://localhost"
    }
}

#[derive(Clone)]
struct AppServices {
    audio: AudioPlayerManager,
    db: Option<Arc<DatabaseManager>>,
    disk_cache: Option<Arc<DiskMediaCache>>,
    cloud_cfg: FerrumCloudConfig,
    rt_handle: Option<SpyJamRtHandle>,
    user_id: String,
    username: String,
    display_name: String,
    user_label: String,
    has_avatar: bool,
    initial_favorites: Vec<Track>,
    initial_history: Vec<Track>,
    initial_plays: u64,
    initial_accent: String,
    initial_theme: String,
    initial_lang: String,
    initial_albums: Vec<FerrumAlbum>,
    initial_local_dir: String,
    initial_bio: String,
    initial_avatar_preset: String,
    initial_search_history: Vec<String>,
    initial_visualizer: bool,
}

fn load_window_icon() -> Option<Icon> {
    let img = image::load_from_memory(BRAND_LOGO_PNG).ok()?.into_rgba8();
    let (w, h) = img.dimensions();
    Icon::from_rgba(img.into_raw(), w, h).ok()
}

fn webview_data_dir() -> PathBuf {
    let dir = std::env::var("LOCALAPPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(|_| std::env::temp_dir())
        .join("Spytify")
        .join("ferrum_webview");
    let _ = std::fs::create_dir_all(&dir);
    dir
}

fn default_music_dir() -> String {
    if let Ok(profile) = std::env::var("USERPROFILE") {
        let p = PathBuf::from(profile).join("Music");
        if p.exists() {
            return p.to_string_lossy().to_string();
        }
    }
    std::env::var("USERPROFILE").unwrap_or_else(|_| "C:\\".to_string())
}

fn init_services() -> (AppServices, Option<Vec<u8>>) {
    let audio = AudioPlayerManager::new();
    let disk_cache = DiskMediaCache::default_location().ok().map(Arc::new);
    let db = DatabaseManager::new().ok().map(Arc::new);

    let (
        user_id,
        username,
        display_name,
        user_label,
        raw_avatar,
        favorites,
        history,
        plays,
        accent,
        theme,
        lang,
        albums,
        local_dir,
        profile_bio,
        avatar_preset,
        search_hist,
        vis_enabled,
    ) = if let Some(ref db_arc) = db {
        let users = db_arc.get_all_local_users().unwrap_or_default();
        let (uid, uname, mut dname, lbl, av) = users
            .first()
            .map(|u| {
                let disp = if u.display_name.trim().is_empty() {
                    u.username.clone()
                } else {
                    u.display_name.clone()
                };
                (
                    u.id.clone(),
                    u.username.clone(),
                    disp,
                    format!("@{}", u.username),
                    u.avatar.clone(),
                )
            })
            .unwrap_or_else(|| {
                (
                    "guest".to_string(),
                    "guest".to_string(),
                    "Spytify Listener".to_string(),
                    "@guest".to_string(),
                    None,
                )
            });
        if let Some(custom_name) = db_arc
            .kv_get("ferrum_prefs", "ferrum_profile_name")
            .ok()
            .flatten()
            .filter(|s| !s.trim().is_empty())
        {
            dname = custom_name;
        }
        let bio = db_arc
            .kv_get("ferrum_prefs", "ferrum_profile_bio")
            .ok()
            .flatten()
            .unwrap_or_else(|| "Obsidian Studio Agent • Spytify Ferrum".to_string());
        let av_preset = db_arc
            .kv_get("ferrum_prefs", "ferrum_profile_avatar_preset")
            .ok()
            .flatten()
            .unwrap_or_default();
        let s_hist: Vec<String> = db_arc
            .kv_get("ferrum_prefs", "ferrum_search_history")
            .ok()
            .flatten()
            .and_then(|s| serde_json::from_str(&s).ok())
            .unwrap_or_default();
        let vis_on = db_arc
            .kv_get("ferrum_prefs", "ferrum_visualizer")
            .ok()
            .flatten()
            .map(|v| v != "0")
            .unwrap_or(true);
        let favs = db_arc.get_favorites(&uid).unwrap_or_default();
        let plays = db_arc.get_stats(&uid).map(|s| s.total_played).unwrap_or(0);
        let mut hist_tracks = Vec::new();
        let mut seen = HashSet::new();
        if let Ok(rows) = db_arc.get_history(&uid, 40) {
            for item in rows {
                if let Some(json) = item.track_json {
                    if let Ok(tr) = serde_json::from_str::<Track>(&json) {
                        if seen.insert(tr.id.clone()) {
                            hist_tracks.push(tr);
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
                        hist_tracks.push(Track {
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

        let acc = db_arc
            .kv_get("ferrum_prefs", "accent_color")
            .ok()
            .flatten()
            .unwrap_or_else(|| "#ff2a55".to_string());
        let thm = db_arc
            .kv_get("ferrum_prefs", "theme_mode")
            .ok()
            .flatten()
            .unwrap_or_else(|| "dark".to_string());
        let lng = db_arc
            .kv_get("ferrum_prefs", "language")
            .ok()
            .flatten()
            .unwrap_or_else(|| "vi".to_string());
        let ldir = db_arc
            .kv_get("ferrum_prefs", "local_dir")
            .ok()
            .flatten()
            .unwrap_or_else(default_music_dir);
        let albs: Vec<FerrumAlbum> = db_arc
            .kv_get("ferrum_albums", &uid)
            .ok()
            .flatten()
            .and_then(|s| serde_json::from_str(&s).ok())
            .unwrap_or_default();

        (
            uid,
            uname,
            dname,
            lbl,
            av,
            favs,
            hist_tracks,
            plays,
            acc,
            thm,
            lng,
            albs,
            ldir,
            bio,
            av_preset,
            s_hist,
            vis_on,
        )
    } else {
        (
            "guest".to_string(),
            "guest".to_string(),
            "Spytify Listener".to_string(),
            "@guest".to_string(),
            None,
            Vec::new(),
            Vec::new(),
            0,
            "#ff2a55".to_string(),
            "dark".to_string(),
            "vi".to_string(),
            Vec::new(),
            default_music_dir(),
            "Obsidian Studio Agent • Spytify Ferrum".to_string(),
            String::new(),
            Vec::new(),
            true,
        )
    };

    let mut avatar_bytes: Option<Vec<u8>> = None;
    if let Some(raw_av) = raw_avatar {
        let trimmed = raw_av.trim();
        let cache_key = format!("{user_id}::{trimmed}");
        if let Some(ref dc) = disk_cache {
            if let Some(hit) = dc.get(MediaKind::Avatar, &cache_key) {
                avatar_bytes = Some(hit);
            } else if trimmed.starts_with("data:image/") {
                if let Some(decoded) = decode_data_url_image(trimmed) {
                    avatar_bytes = dc
                        .put_compressed(MediaKind::Avatar, &cache_key, &decoded)
                        .ok();
                }
            }
        } else if trimmed.starts_with("data:image/") {
            avatar_bytes = decode_data_url_image(trimmed);
        }
    }

    let cloud_cfg = FerrumCloudConfig::load();
    let rt_handle = if cloud_cfg.is_supabase_ready() {
        Some(SpyJamRtHandle::start(
            cloud_cfg.clone(),
            user_id.clone(),
            username.clone(),
            display_name.clone(),
        ))
    } else {
        None
    };

    let services = AppServices {
        audio,
        db,
        disk_cache,
        cloud_cfg,
        rt_handle,
        user_id,
        username,
        display_name,
        user_label,
        has_avatar: avatar_bytes.is_some(),
        initial_favorites: favorites,
        initial_history: history,
        initial_plays: plays,
        initial_accent: accent,
        initial_theme: theme,
        initial_lang: lang,
        initial_albums: albums,
        initial_local_dir: local_dir,
        initial_bio: profile_bio,
        initial_avatar_preset: avatar_preset,
        initial_search_history: search_hist,
        initial_visualizer: vis_enabled,
    };

    (services, avatar_bytes)
}

fn source_str(src: &TrackSource) -> &'static str {
    match src {
        TrackSource::YouTube => "youtube",
        TrackSource::Audius => "audius",
        TrackSource::SoundCloud => "soundcloud",
        TrackSource::Local => "local",
    }
}

fn source_badge_class(src: &TrackSource) -> &'static str {
    match src {
        TrackSource::YouTube => "badge-pill badge-yt",
        TrackSource::Audius => "badge-pill badge-aud",
        TrackSource::SoundCloud => "badge-pill badge-sc",
        TrackSource::Local => "badge-pill badge-emerald",
    }
}

fn build_recent_artists(
    history: &[Track],
    favorites: &[Track],
    trending: &[Track],
) -> Vec<RecentArtistCard> {
    let mut cards: Vec<RecentArtistCard> = Vec::new();
    let mut index_by_artist: HashMap<String, usize> = HashMap::new();

    for tr in history.iter().chain(favorites.iter()).chain(trending.iter()) {
        let key = tr.artist.trim().to_lowercase();
        if key.is_empty() {
            continue;
        }
        if let Some(&idx) = index_by_artist.get(&key) {
            cards[idx].count += 1;
            if cards[idx].avatar.is_empty() {
                if let Some(ref c) = tr.cover_art {
                    cards[idx].avatar = c.clone();
                }
            }
        } else if cards.len() < 12 {
            let av = tr.cover_art.clone().unwrap_or_default();
            index_by_artist.insert(key, cards.len());
            cards.push(RecentArtistCard {
                artist: tr.artist.clone(),
                avatar: av,
                count: if history.iter().any(|h| h.id == tr.id) {
                    1
                } else {
                    0
                },
                top_track: tr.clone(),
            });
        }
    }
    cards
}

fn main() {
    let (services, avatar_bytes) = init_services();
    let avatar_arc = Arc::new(avatar_bytes);

    let head = format!(
        "<title>Spytify</title><style>{}</style><script>{}</script>",
        styles::APP_CSS,
        PLAYER_JS
    );

    let mut wb = WindowBuilder::new()
        .with_title("Spytify")
        .with_inner_size(LogicalSize::new(FULL_WIDTH, FULL_HEIGHT))
        .with_min_inner_size(LogicalSize::new(340.0, 130.0))
        .with_decorations(false)
        .with_resizable(true);

    if let Some(ico) = load_window_icon() {
        wb = wb.with_window_icon(Some(ico));
    }

    let mut cfg = Config::new()
        .with_window(wb)
        .with_menu(None)
        .with_data_directory(webview_data_dir())
        .with_background_color((6, 6, 8, 255))
        .with_custom_head(head)
        .with_custom_protocol("spytify", move |request| {
            let path = request.uri().path();
            if path == "/logo" {
                return HttpResponse::builder()
                    .header("Content-Type", "image/png")
                    .body(Cow::Borrowed(BRAND_LOGO_PNG))
                    .unwrap();
            }
            if path == "/avatar" {
                if let Some(ref bytes) = *avatar_arc {
                    return HttpResponse::builder()
                        .header("Content-Type", "image/jpeg")
                        .body(Cow::Owned(bytes.clone()))
                        .unwrap();
                }
            }
            HttpResponse::builder()
                .status(404)
                .body(Cow::Borrowed(&[] as &[u8]))
                .unwrap()
        });

    if let Some(ico) = load_window_icon() {
        cfg = cfg.with_icon(ico);
    }

    dioxus::LaunchBuilder::desktop()
        .with_context(services)
        .with_cfg(cfg)
        .launch(app_root);
}

#[allow(non_snake_case)]
fn app_root() -> Element {
    let svc = use_context::<AppServices>();
    let win = use_window();

    let mut nav = use_signal(|| NavHistory::new(AppView::Home));
    let mut sidebar_collapsed = use_signal(|| false);
    let mut window_mode = use_signal(|| WindowMode::Full);
    let mut always_on_top = use_signal(|| false);

    let mut accent_color = use_signal(|| svc.initial_accent.clone());
    let mut theme_mode = use_signal(|| svc.initial_theme.clone());
    let mut language = use_signal(|| svc.initial_lang.clone());

    let mut is_menu_open = use_signal(|| false);
    let mut is_lang_menu_open = use_signal(|| false);
    let mut is_search_expanded = use_signal(|| false);
    let mut is_genre_menu_open = use_signal(|| false);
    let mut is_hero_paused = use_signal(|| false);

    let mut show_queue_drawer = use_signal(|| false);
    let mut show_lyrics_drawer = use_signal(|| false);
    let mut show_eq_modal = use_signal(|| false);
    let mut show_mv_pip = use_signal(|| false);
    let mut mv_corner = use_signal(|| "br");
    let mut lyric_offset = use_signal(|| 0.0f64);
    let mut show_whats_new = use_signal(|| false);
    let mut show_create_album_modal = use_signal(|| false);
    let mut is_player_minimized = use_signal(|| false);
    let mut artist_mix_modal = use_signal(|| Option::<(String, String)>::None);
    let mut artist_mix_tracks = use_signal(Vec::<Track>::new);
    let mut is_loading_artist_mix = use_signal(|| false);
    let mut eq_preset = use_signal(|| "flat".to_string());
    let mut eq_gains = use_signal(|| [0.0f32; 5]);
    let mut playback_rate = use_signal(|| 1.0f32);
    let mut show_visualizer = use_signal(|| svc.initial_visualizer);
    let mut lyrics_lines = use_signal(Vec::<LyricLine>::new);
    let mut lyrics_status = use_signal(String::new);
    let mut is_loading_lyrics = use_signal(|| false);
    let mut sleep_timer_end_ms = use_signal(|| Option::<u64>::None);
    let mut profile_name = use_signal(|| svc.display_name.clone());
    let mut profile_bio = use_signal(|| svc.initial_bio.clone());
    let mut avatar_preset = use_signal(|| svc.initial_avatar_preset.clone());
    let mut table_filter = use_signal(String::new);
    let table_sort = use_signal(|| TrackSortMode::Default);

    let mut favorites = use_signal(|| svc.initial_favorites.clone());
    let mut favorite_ids = use_signal(|| {
        svc.initial_favorites
            .iter()
            .map(|t| t.id.clone())
            .collect::<HashSet<String>>()
    });
    let mut history_tracks = use_signal(|| svc.initial_history.clone());
    let mut stats_plays = use_signal(|| svc.initial_plays);

    let mut albums = use_signal(|| svc.initial_albums.clone());
    let mut selected_album_id = use_signal(|| Option::<String>::None);
    let mut new_album_title = use_signal(String::new);
    let mut album_modal_track = use_signal(|| Option::<Track>::None);
    let mut album_modal_new_name = use_signal(String::new);
    let mut renaming_album_title = use_signal(String::new);
    let mut is_renaming_album = use_signal(|| false);

    let mut local_folder_input = use_signal(|| svc.initial_local_dir.clone());
    let mut local_tracks = use_signal(|| {
        let p = PathBuf::from(&svc.initial_local_dir);
        if p.exists() {
            scan_local_audio_dir(&p)
        } else {
            Vec::new()
        }
    });

    let mut trending_tracks = use_signal(default_featured_tracks);
    let mut active_genre = use_signal(|| "all".to_string());
    let mut hero_index = use_signal(|| 0usize);
    let mut is_loading_trending = use_signal(|| true);

    let mut search_query = use_signal(String::new);
    let mut search_filter = use_signal(|| SearchSourceFilter::All);
    let mut search_results = use_signal(Vec::<Track>::new);
    let mut search_history = use_signal(|| svc.initial_search_history.clone());
    let mut is_searching = use_signal(|| false);

    let mut youtube_tracks = use_signal(default_featured_tracks);
    let mut soundcloud_tracks = use_signal(Vec::<Track>::new);
    let mut audius_tracks = use_signal(Vec::<Track>::new);
    let mut is_discovering = use_signal(|| false);

    let mut current_track = use_signal(|| Option::<Track>::None);
    let mut is_playing = use_signal(|| false);
    let mut current_time = use_signal(|| 0.0f64);
    let mut duration = use_signal(|| 0.0f64);
    let mut volume = use_signal(|| 0.8f32);
    let mut is_muted = use_signal(|| false);
    let mut vol_before_mute = use_signal(|| 0.8f32);
    let mut status_note =
        use_signal(|| "Sẵn sàng phát YouTube / Audius 320K / SoundCloud".to_string());

    let mut queue = use_signal(|| {
        let mut seed = Vec::new();
        let mut seen = HashSet::new();
        for tr in svc
            .initial_favorites
            .iter()
            .chain(svc.initial_history.iter())
        {
            if seen.insert(tr.id.clone()) {
                seed.push(tr.clone());
            }
        }
        if seed.is_empty() {
            seed = default_featured_tracks();
        }
        QueueNavigator::with_tracks(seed)
    });
    let mut last_ended_seq = use_signal(|| 0u64);
    let mut had_local_play = use_signal(|| false);

    let mut disk_cache_stats = use_signal(|| {
        svc.disk_cache
            .as_ref()
            .map(|c| c.stats())
            .unwrap_or_default()
    });

    let mut rt_connected = use_signal(|| false);
    let mut rt_status = use_signal(|| {
        if svc.cloud_cfg.is_supabase_ready() {
            format!("Đang kết nối {}...", svc.cloud_cfg.supabase_host_label())
        } else {
            "Chưa cấu hình .env Supabase".to_string()
        }
    });
    let mut spyjam_servers = use_signal(Vec::<SpyJamServer>::new);
    let mut selected_server_id = use_signal(|| Option::<String>::None);
    let mut selected_channel_id = use_signal(|| Option::<String>::None);
    let mut spyjam_messages = use_signal(Vec::<SpyJamMessage>::new);
    let mut spyjam_draft = use_signal(String::new);
    let mut new_server_name = use_signal(String::new);
    let mut show_create_server_input = use_signal(|| false);
    let mut spyjam_notice = use_signal(String::new);
    let mut online_peers = use_signal(HashMap::<String, OnlinePeer>::new);
    let mut voice_peers = use_signal(HashMap::<String, VoicePeer>::new);
    let mut active_voice = use_signal(|| Option::<(String, String, String)>::None);
    let mut voice_muted = use_signal(|| false);
    let mut livekit_status = use_signal(|| {
        if svc.cloud_cfg.is_livekit_ready() {
            format!("LiveKit Ready ({})", svc.cloud_cfg.livekit_host_label())
        } else {
            "Chưa cấu hình LiveKit".to_string()
        }
    });

    // Startup fetches: Top Hits (YouTube) + Cloud Servers
    let svc_boot = svc.clone();
    use_effect(move || {
        let svc_t = svc_boot.clone();
        spawn(async move {
            if let Ok(items) = sources::youtube::search_youtube("Top Hits 2025 official music").await
            {
                let tracks: Vec<Track> =
                    items.into_iter().take(12).map(search_result_to_track).collect();
                if !tracks.is_empty() {
                    trending_tracks.set(tracks.clone());
                    let mut q = queue.write();
                    if q.tracks.len() <= 4 {
                        q.tracks = tracks;
                    }
                }
            }
            is_loading_trending.set(false);

            if svc_t.cloud_cfg.is_supabase_ready() {
                if let Ok(servers) = fetch_cloud_servers(svc_t.cloud_cfg.clone()).await {
                    let first_id = servers.first().map(|s| s.id.clone());
                    let first_ch = servers
                        .first()
                        .and_then(|s| s.channels.iter().find(|c| c.kind != "voice"))
                        .map(|c| c.id.clone());
                    spyjam_servers.set(servers);
                    if let (Some(sid), Some(cid)) = (first_id, first_ch) {
                        selected_server_id.set(Some(sid.clone()));
                        selected_channel_id.set(Some(cid.clone()));
                        if let Some(ref rt) = svc_t.rt_handle {
                            rt.set_active_server(sid.clone());
                        }
                        if let Ok((_, _, msgs)) =
                            fetch_channel_messages(svc_t.cloud_cfg.clone(), sid, cid, 50).await
                        {
                            spyjam_messages.set(msgs);
                        }
                    }
                }
            }
        });
    });

    let svc_play_helper = svc.clone();
    let play_track_now = move |track: Track| {
        let svc_p = svc_play_helper.clone();
        if let Some(ref db) = svc_p.db {
            let _ = db.add_history(&svc_p.user_id, &track);
        }
        {
            let mut hist = history_tracks.write();
            hist.retain(|t| t.id != track.id);
            hist.insert(0, track.clone());
            if hist.len() > 60 {
                hist.truncate(60);
            }
        }
        stats_plays.set(stats_plays() + 1);
        if let Some(ref rt) = svc_p.rt_handle {
            rt.set_listening(Some(format!("{} — {}", track.title, track.artist)));
        }

        let src_kind = source_str(&track.source);
        status_note.set(format!("Đang phát: {} — {}", track.title, track.artist));
        current_time.set(0.0);
        duration.set(track.duration_secs as f64);

        if show_lyrics_drawer() {
            let t_name = track.title.clone();
            let a_name = track.artist.clone();
            is_loading_lyrics.set(true);
            lyrics_lines.set(Vec::new());
            spawn(async move {
                match fetch_lyrics_native(&t_name, &a_name).await {
                    Ok(lines) => {
                        lyrics_status.set(String::new());
                        lyrics_lines.set(lines);
                    }
                    Err(e) => lyrics_status.set(e),
                }
                is_loading_lyrics.set(false);
            });
        }

        if track.source != TrackSource::YouTube && show_mv_pip() {
            show_mv_pip.set(false);
            let _ = document::eval(
                "window.__spytifyPlayer && window.__spytifyPlayer.setMvVisible(false);",
            );
        }

        if track.source == TrackSource::Local {
            had_local_play.set(false);
            let _ = document::eval("window.__spytifyPlayer && window.__spytifyPlayer.stop();");
            if let Err(err) = svc_p.audio.play(track.clone()) {
                status_note.set(format!("Lỗi phát Local: {err}"));
            } else {
                current_track.set(Some(track));
                is_playing.set(true);
            }
        } else {
            let _ = svc_p.audio.stop();
            let id_json = serde_json::to_string(&track.path_or_url).unwrap_or_default();
            let vol_val = volume();
            current_track.set(Some(track));
            is_playing.set(true);
            let js = format!(
                "window.__spytifyPlayer && window.__spytifyPlayer.play(\"{src_kind}\", {id_json}, {vol_val});"
            );
            let _ = document::eval(&js);
        }
    };

    // 250ms loop: Playback sync + Spy Jam events + Hero auto-rotate + Sleep Timer
    let svc_poll = svc.clone();
    let play_for_auto = play_track_now.clone();
    use_future(move || {
        let svc_tick = svc_poll.clone();
        let mut play_auto = play_for_auto.clone();
        async move {
            let mut hero_tick_counter: u32 = 0;
            loop {
                tokio::time::sleep(Duration::from_millis(250)).await;

                // Auto rotate Hero Showcase every 8s when not hovered
                hero_tick_counter += 1;
                if hero_tick_counter >= 32 {
                    hero_tick_counter = 0;
                    if !is_hero_paused() {
                        hero_index.set(hero_index().wrapping_add(1));
                    }
                }

                // Sleep timer check
                if let Some(end_ms) = sleep_timer_end_ms() {
                    if now_millis() >= end_ms {
                        sleep_timer_end_ms.set(None);
                        if is_playing() {
                            let _ = svc_tick.audio.pause();
                            let _ = document::eval(
                                "window.__spytifyPlayer && window.__spytifyPlayer.pause();",
                            );
                            is_playing.set(false);
                            status_note.set("Hẹn giờ tắt nhạc đã kích hoạt.".to_string());
                        }
                    }
                }

                if let Some(ref rt) = svc_tick.rt_handle {
                    for ev in rt.drain_events() {
                        match ev {
                            RtEvent::ConnectionState(conn, label) => {
                                rt_connected.set(conn);
                                rt_status.set(label);
                            }
                            RtEvent::PeerPresence(peer) => {
                                if peer.id != svc_tick.user_id {
                                    let mut map = online_peers.write();
                                    if peer.status == "offline" {
                                        map.remove(&peer.id);
                                    } else {
                                        map.insert(peer.id.clone(), peer);
                                    }
                                }
                            }
                            RtEvent::IncomingMessage(msg) => {
                                if let Some(ref db) = svc_tick.db {
                                    if let Ok(j) = serde_json::to_string(&msg) {
                                        let _ = db.save_server_chat_message(
                                            &msg.id,
                                            &msg.server_id,
                                            &msg.channel_id,
                                            now_millis() as i64,
                                            &j,
                                            500,
                                        );
                                    }
                                }
                                let matches = selected_server_id().as_deref()
                                    == Some(msg.server_id.as_str())
                                    && selected_channel_id().as_deref()
                                        == Some(msg.channel_id.as_str());
                                if matches {
                                    let mut msgs = spyjam_messages.write();
                                    if !msgs.iter().any(|m| m.id == msg.id) {
                                        msgs.push(msg);
                                    }
                                }
                            }
                            RtEvent::MemberLeft {
                                server_id,
                                member_id,
                            } => {
                                let mut srvs = spyjam_servers.write();
                                if let Some(s) = srvs.iter_mut().find(|s| s.id == server_id) {
                                    s.member_ids.retain(|id| id != &member_id);
                                }
                                voice_peers.write().remove(&member_id);
                            }
                            RtEvent::VoicePeerUpdate(vp) => {
                                if vp.id != svc_tick.user_id {
                                    voice_peers.write().insert(vp.id.clone(), vp);
                                }
                            }
                            RtEvent::VoicePeerLeft { user_id } => {
                                voice_peers.write().remove(&user_id);
                            }
                        }
                    }
                    let now = now_millis();
                    prune_stale_peers(&mut online_peers.write(), now, 45_000);
                    prune_stale_voice_peers(&mut voice_peers.write(), now, 30_000);
                }

                if let Some(tr) = current_track() {
                    if tr.source == TrackSource::Local {
                        let st = svc_tick.audio.get_status();
                        is_playing.set(st.is_playing);
                        current_time.set(st.current_time_secs);
                        if st.duration_secs > 0 {
                            duration.set(st.duration_secs as f64);
                        }
                        if st.is_playing {
                            had_local_play.set(true);
                        } else if had_local_play()
                            && st.duration_secs > 0
                            && st.current_time_secs + 1.0 >= st.duration_secs as f64
                        {
                            had_local_play.set(false);
                            if let Some(next) = queue.write().next_track_auto() {
                                play_auto(next);
                            }
                        }
                    } else if let Ok(val) = document::eval(
                        "return window.__spytifyPlayer ? window.__spytifyPlayer.getState() : null;",
                    )
                    .join::<serde_json::Value>()
                    .await
                    {
                        if let Some(obj) = val.as_object() {
                            if let Some(p) = obj.get("isPlaying").and_then(|v| v.as_bool()) {
                                is_playing.set(p);
                            }
                            if let Some(ct) = obj.get("currentTime").and_then(|v| v.as_f64()) {
                                current_time.set(ct);
                            }
                            if let Some(d) = obj.get("duration").and_then(|v| v.as_f64()) {
                                if d > 0.0 {
                                    duration.set(d);
                                }
                            }
                            if let Some(err) = obj.get("error").and_then(|v| v.as_str()) {
                                if !err.is_empty() {
                                    status_note.set(format!("Lỗi phát: {err}"));
                                }
                            }
                            if let Some(seq) = obj.get("endedSeq").and_then(|v| v.as_u64()) {
                                if seq > last_ended_seq() {
                                    last_ended_seq.set(seq);
                                    if let Some(next) = queue.write().next_track_auto() {
                                        play_auto(next);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    });

    // Actions
    let svc_fav = svc.clone();
    let toggle_favorite = move |track: Track| {
        if let Some(ref db) = svc_fav.db {
            if let Ok(now_fav) = db.toggle_favorite(&svc_fav.user_id, &track) {
                if now_fav {
                    favorite_ids.write().insert(track.id.clone());
                    let mut list = favorites.write();
                    list.retain(|t| t.id != track.id);
                    list.insert(0, track);
                } else {
                    favorite_ids.write().remove(&track.id);
                    favorites.write().retain(|t| t.id != track.id);
                }
            }
        }
    };

    let open_add_to_album = move |track: Track| {
        album_modal_track.set(Some(track));
    };

    let open_artist_mix = move |artist: String, avatar: String| {
        let trimmed = artist.trim().to_string();
        if trimmed.is_empty() {
            return;
        }
        artist_mix_modal.set(Some((trimmed.clone(), avatar)));
        is_loading_artist_mix.set(true);
        artist_mix_tracks.set(Vec::new());
        spawn(async move {
            let q = format!("{trimmed} top songs");
            if let Ok(items) = sources::youtube::search_youtube(&q).await {
                artist_mix_tracks.set(
                    items
                        .into_iter()
                        .take(15)
                        .map(search_result_to_track)
                        .collect(),
                );
            }
            is_loading_artist_mix.set(false);
        });
    };

    let svc_play_btn = svc.clone();
    let mut play_on_toggle = play_track_now.clone();
    let handle_toggle_play = move |_| {
        let cur = current_track();
        if let Some(tr) = cur {
            let playing_now = is_playing();
            if tr.source == TrackSource::Local {
                if playing_now {
                    let _ = svc_play_btn.audio.pause();
                } else {
                    let _ = svc_play_btn.audio.resume();
                }
            } else if playing_now {
                let _ =
                    document::eval("window.__spytifyPlayer && window.__spytifyPlayer.pause();");
            } else {
                let _ =
                    document::eval("window.__spytifyPlayer && window.__spytifyPlayer.resume();");
            }
            is_playing.set(!playing_now);
        } else if let Some(first) = queue.write().next_track() {
            play_on_toggle(first);
        }
    };

    let mut play_next_cb = play_track_now.clone();
    let handle_next = move |_| {
        if let Some(next) = queue.write().next_track() {
            play_next_cb(next);
        }
    };

    let mut play_prev_cb = play_track_now.clone();
    let handle_prev = move |_| {
        if let Some(prev) = queue.write().prev_track() {
            play_prev_cb(prev);
        }
    };

    let svc_seek = svc.clone();
    let handle_seek = move |evt: FormEvent| {
        if let Ok(sec) = evt.value().parse::<f64>() {
            current_time.set(sec);
            if current_track()
                .map(|t| t.source == TrackSource::Local)
                .unwrap_or(false)
            {
                let _ = svc_seek.audio.seek(sec.max(0.0) as u64);
            } else {
                let _ = document::eval(&format!(
                    "window.__spytifyPlayer && window.__spytifyPlayer.seek({sec});"
                ));
            }
        }
    };

    let svc_vol = svc.clone();
    let mut apply_volume = move |norm: f32| {
        let v = norm.clamp(0.0, 1.0);
        volume.set(v);
        is_muted.set(v == 0.0);
        if v > 0.0 {
            vol_before_mute.set(v);
        }
        let _ = svc_vol.audio.set_volume(v);
        let _ = document::eval(&format!(
            "window.__spytifyPlayer && window.__spytifyPlayer.setVolume({v});"
        ));
    };

    let mut apply_vol_mute = apply_volume.clone();
    let handle_mute = move |_| {
        if is_muted() {
            let restored = vol_before_mute().max(0.2);
            apply_vol_mute(restored);
        } else {
            vol_before_mute.set(volume().max(0.2));
            apply_vol_mute(0.0);
        }
    };

    let svc_search = svc.clone();
    let run_multi_search = move |raw_query: String| {
        let q = raw_query.trim().to_string();
        if q.is_empty() {
            return;
        }
        search_query.set(q.clone());
        {
            let mut hist = search_history.write();
            hist.retain(|item| !item.eq_ignore_ascii_case(&q));
            hist.insert(0, q.clone());
            if hist.len() > 8 {
                hist.truncate(8);
            }
            if let Some(ref db) = svc_search.db {
                if let Ok(json) = serde_json::to_string(&*hist) {
                    let _ = db.kv_set("ferrum_prefs", "ferrum_search_history", &json);
                }
            }
        }
        is_searching.set(true);
        nav.write().navigate(AppView::Search);
        status_note.set(format!("Đang tìm \"{q}\" trên YouTube, Audius & SoundCloud..."));
        spawn(async move {
            let (yt, aud, sc) = tokio::join!(
                sources::youtube::search_youtube(&q),
                sources::audius::search_audius(&q),
                sources::soundcloud::search_soundcloud(&q)
            );
            let yt_tracks: Vec<Track> = yt
                .map(|v| v.into_iter().take(12).map(search_result_to_track).collect())
                .unwrap_or_default();
            let aud_tracks: Vec<Track> = aud
                .map(|v| v.into_iter().take(8).map(search_result_to_track).collect())
                .unwrap_or_default();
            let sc_tracks: Vec<Track> = sc
                .map(|v| v.into_iter().take(8).map(search_result_to_track).collect())
                .unwrap_or_default();
            let tracks = interleave_search_tracks(yt_tracks, sc_tracks, aud_tracks);
            status_note.set(format!("Tìm thấy {} bài hát", tracks.len()));
            search_results.set(tracks);
            is_searching.set(false);
        });
    };

    let mut run_search_enter = run_multi_search.clone();
    let handle_search_submit = move || {
        let q = search_query();
        run_search_enter(q);
    };

    let navigate_view = move |target: AppView| {
        is_menu_open.set(false);
        is_lang_menu_open.set(false);
        is_genre_menu_open.set(false);
        table_filter.set(String::new());
        if target != AppView::Search && search_query().trim().is_empty() {
            is_search_expanded.set(false);
        }
        nav.write().navigate(target);
        match target {
            AppView::YouTube if youtube_tracks().len() <= 4 && !is_discovering() => {
                is_discovering.set(true);
                spawn(async move {
                    if let Ok(items) = sources::youtube::search_youtube("V-Pop Remix Hot").await {
                        youtube_tracks
                            .set(items.into_iter().take(20).map(search_result_to_track).collect());
                    }
                    is_discovering.set(false);
                });
            }
            AppView::SoundCloud if soundcloud_tracks().is_empty() && !is_discovering() => {
                is_discovering.set(true);
                spawn(async move {
                    if let Ok(items) =
                        sources::soundcloud::search_soundcloud("Lofi Chill Vietnam").await
                    {
                        soundcloud_tracks
                            .set(items.into_iter().take(20).map(search_result_to_track).collect());
                    }
                    is_discovering.set(false);
                });
            }
            AppView::Audius if audius_tracks().is_empty() && !is_discovering() => {
                is_discovering.set(true);
                spawn(async move {
                    if let Ok(items) = sources::audius::get_trending_audius(20).await {
                        audius_tracks
                            .set(items.into_iter().take(20).map(search_result_to_track).collect());
                    }
                    is_discovering.set(false);
                });
            }
            _ => {}
        }
    };

    let win_mode_switch = win.clone();
    let switch_window_mode = move |mode: WindowMode| {
        window_mode.set(mode);
        match mode {
            WindowMode::Mini => {
                always_on_top.set(true);
                show_mv_pip.set(false);
                let _ = document::eval(
                    "window.__spytifyPlayer && window.__spytifyPlayer.setMvVisible(false);",
                );
                win_mode_switch.window.set_always_on_top(true);
                win_mode_switch
                    .window
                    .set_inner_size(LogicalSize::new(MINI_WIDTH, MINI_HEIGHT));
            }
            WindowMode::Full => {
                always_on_top.set(false);
                win_mode_switch.window.set_always_on_top(false);
                win_mode_switch
                    .window
                    .set_inner_size(LogicalSize::new(FULL_WIDTH, FULL_HEIGHT));
            }
        }
    };

    let svc_close = svc.clone();
    let win_close = win.clone();
    let handle_close = move |_| {
        if let Some(ref rt) = svc_close.rt_handle {
            rt.shutdown();
        }
        let _ = svc_close.audio.stop();
        win_close.close();
    };

    let logo_url = format!("{}/logo", protocol_origin());
    let avatar_url = format!("{}/avatar", protocol_origin());
    let vi = language() == "vi";

    // ─── Mini Player View (StandaloneMiniPlayer.tsx exact) ──────────
    if window_mode() == WindowMode::Mini {
        let cur = current_track();
        let dur_val = duration().max(1.0);
        let cur_val = current_time().clamp(0.0, dur_val);
        let pct = (cur_val / dur_val * 100.0).clamp(0.0, 100.0);
        let win_mini_drag = win.clone();
        let win_pin = win.clone();
        let mut sw_full = switch_window_mode.clone();

        return rsx! {
            div {
                class: "mini-shell",
                style: "--accent:{accent_color()};",
                div {
                    class: "mini-top",
                    onmousedown: move |_| win_mini_drag.drag(),
                    div {
                        style: "display:flex;align-items:center;gap:6px;",
                        button {
                            class: if always_on_top() { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                            style: "width:22px;height:22px;",
                            onclick: move |_| {
                                let next = !always_on_top();
                                always_on_top.set(next);
                                win_pin.window.set_always_on_top(next);
                            },
                            SvgIcon { path_html: ICON_PIN, size: 12 }
                        }
                        span { "SPYTIFY MINI" }
                        if is_playing() {
                            span { class: "emerald-dot" }
                        }
                    }
                    div {
                        style: "display:flex;align-items:center;gap:2px;",
                        button {
                            class: "ghost-icon-btn",
                            style: "width:24px;height:24px;",
                            title: "Mở rộng",
                            onclick: move |_| sw_full(WindowMode::Full),
                            SvgIcon { path_html: ICON_MAXIMIZE, size: 12 }
                        }
                        button {
                            class: "ghost-icon-btn",
                            style: "width:24px;height:24px;",
                            onclick: handle_close.clone(),
                            SvgIcon { path_html: ICON_CLOSE, size: 13 }
                        }
                    }
                }
                div {
                    class: "mini-mid",
                    div {
                        class: "track-cover",
                        style: "width:44px;height:44px;border-radius:10px;",
                        if let Some(ref cover) = cur.as_ref().and_then(|t| t.cover_art.clone()) {
                            img { src: "{cover}" }
                        } else {
                            SvgIcon { path_html: ICON_MUSIC, size: 16 }
                        }
                    }
                    div {
                        class: "track-meta",
                        div {
                            class: "track-title",
                            {cur.as_ref().map(|t| t.title.clone()).unwrap_or_else(|| "Chưa chọn bài hát".to_string())}
                        }
                        div {
                            class: "track-artist",
                            {cur.as_ref().map(|t| t.artist.clone()).unwrap_or_else(|| "—".to_string())}
                        }
                    }
                    div {
                        style: "display:flex;align-items:center;gap:4px;",
                        button {
                            class: "ghost-icon-btn",
                            onclick: handle_prev.clone(),
                            SvgIcon { path_html: ICON_SKIP_BACK, size: 14 }
                        }
                        button {
                            class: "circle-play-btn",
                            style: "width:32px;height:32px;",
                            onclick: handle_toggle_play.clone(),
                            SvgIcon { path_html: if is_playing() { ICON_PAUSE } else { ICON_PLAY }, size: 14 }
                        }
                        button {
                            class: "ghost-icon-btn",
                            onclick: handle_next.clone(),
                            SvgIcon { path_html: ICON_SKIP_FORWARD, size: 14 }
                        }
                    }
                }
                div {
                    style: "display:flex;flex-direction:column;gap:2px;",
                    div {
                        class: "range-layer",
                        div { class: "range-track", div { class: "range-fill", style: "width:{pct}%;" } }
                        input {
                            r#type: "range",
                            class: "range-input-overlay",
                            min: "0",
                            max: "{dur_val}",
                            value: "{cur_val}",
                            oninput: handle_seek.clone(),
                        }
                    }
                    div {
                        style: "display:flex;justify-content:space-between;",
                        span { class: "time-label", "{format_duration(cur_val)}" }
                        span { class: "time-label", style: "text-align:right;", "{format_duration(duration())}" }
                    }
                }
            }
        };
    }

    // ─── Full Spytify Shell ─────────────────────────────────────────
    let cur_view = nav().current();
    let cur_track = current_track();
    let cur_dur = duration().max(1.0);
    let cur_pos = current_time().clamp(0.0, cur_dur);
    let seek_pct = if duration() > 0.0 {
        (cur_pos / cur_dur * 100.0).clamp(0.0, 100.0)
    } else {
        0.0
    };
    let vol_pct = (volume() * 100.0).round().clamp(0.0, 100.0);

    let win_title_drag = win.clone();
    let win_title_drag_l = win.clone();
    let win_min = win.clone();
    let win_max = win.clone();
    let mut sw_mini_pb = switch_window_mode.clone();
    let mut nav_menu = navigate_view.clone();
    let mut nav_title = navigate_view.clone();
    let mut nav_browse = navigate_view.clone();
    let mut nav_prof = navigate_view.clone();
    let mut nav_local_btn = navigate_view.clone();
    let mut nav_yt_find = navigate_view.clone();
    let mut nav_sc_find = navigate_view.clone();
    let mut nav_aud_find = navigate_view.clone();
    let mut search_submit_tb = handle_search_submit.clone();

    let shell_class = if theme_mode() == "light" {
        "app-shell light-mode"
    } else {
        "app-shell"
    };
    let shell_style = format!("--accent:{};", accent_color());

    let top_list = trending_tracks();
    let recent_cards = build_recent_artists(&history_tracks(), &favorites(), &top_list);
    let hero_idx = hero_index() % recent_cards.len().max(1);
    let active_hero = recent_cards.get(hero_idx).cloned();

    let current_cat_label = GENRE_CATEGORIES
        .iter()
        .find(|(id, _, _)| *id == active_genre())
        .map(|(_, lbl, _)| *lbl)
        .unwrap_or("Tất cả Top Hits");

    let effective_avatar_src: Option<String> = {
        let preset_id = avatar_preset();
        if let Some((_, _, url)) = SPY_PRESET_AVATARS.iter().find(|(id, _, _)| *id == preset_id) {
            Some((*url).to_string())
        } else if svc.has_avatar {
            Some(avatar_url.clone())
        } else {
            None
        }
    };

    let search_q_lower = search_query().trim().to_lowercase();
    let filtered_search: Vec<Track> = match search_filter() {
        SearchSourceFilter::Local => local_tracks()
            .into_iter()
            .filter(|t| {
                search_q_lower.is_empty()
                    || t.title.to_lowercase().contains(&search_q_lower)
                    || t.artist.to_lowercase().contains(&search_q_lower)
            })
            .collect(),
        other => search_results()
            .into_iter()
            .filter(|t| match other {
                SearchSourceFilter::All => true,
                SearchSourceFilter::YouTube => t.source == TrackSource::YouTube,
                SearchSourceFilter::Audius => t.source == TrackSource::Audius,
                SearchSourceFilter::SoundCloud => t.source == TrackSource::SoundCloud,
                SearchSourceFilter::Local => false,
            })
            .collect(),
    };

    let search_active = is_search_expanded() || !search_query().trim().is_empty() || cur_view == AppView::Search;
    let search_wrap_class = if search_active {
        "search-pill-wrap expanded"
    } else {
        "search-pill-wrap"
    };

    rsx! {
        div {
            class: "{shell_class}",
            style: "{shell_style}",

            // ── CustomTitleBar (CustomTitleBar.tsx 100%) ─────────────
            header {
                class: "titlebar",
                div {
                    class: "titlebar-left",
                    button {
                        class: "menu-circle-btn",
                        title: "Menu Spytify",
                        onclick: move |_| is_menu_open.set(!is_menu_open()),
                        SvgIcon { path_html: ICON_MORE_HORIZONTAL, size: 16 }
                    }
                    if is_menu_open() {
                        div {
                            class: "dropdown-menu",
                            button {
                                class: "dropdown-item",
                                onclick: move |_| nav_menu(AppView::Home),
                                span { style: "color:var(--emerald);display:flex;", SvgIcon { path_html: ICON_AUDIO_LINES, size: 15 } }
                                span { {if vi { "Trang chủ & Smart DJ" } else { "Home & Smart DJ" }} }
                            }
                            button {
                                class: "dropdown-item",
                                onclick: move |_| nav_menu(AppView::Search),
                                SvgIcon { path_html: ICON_SEARCH, size: 15 }
                                span { {if vi { "Tìm kiếm" } else { "Search" }} }
                            }
                            button {
                                class: "dropdown-item",
                                onclick: move |_| nav_menu(AppView::Profile),
                                SvgIcon { path_html: ICON_USER, size: 15 }
                                span { {if vi { "Hồ sơ & Cài đặt" } else { "Profile & Settings" }} }
                            }
                            button {
                                class: "dropdown-item",
                                onclick: move |_| {
                                    is_menu_open.set(false);
                                    show_whats_new.set(true);
                                },
                                span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_SPARKLES, size: 15 } }
                                span { {if vi { "Có gì mới (What's New)" } else { "What's New" }} }
                            }
                            div { class: "dropdown-sep" }
                            button {
                                class: "dropdown-item danger",
                                onclick: handle_close.clone(),
                                SvgIcon { path_html: ICON_LOGOUT, size: 15 }
                                span { {if vi { "Thoát ứng dụng" } else { "Quit Spytify" }} }
                            }
                        }
                    }
                    button {
                        class: "nav-circle-btn",
                        disabled: !nav().can_back(),
                        title: "Quay lại",
                        onclick: move |_| { nav.write().back(); },
                        SvgIcon { path_html: ICON_CHEVRON_LEFT, size: 15 }
                    }
                    button {
                        class: "nav-circle-btn",
                        disabled: !nav().can_forward(),
                        title: "Tiến lên",
                        onclick: move |_| { nav.write().forward(); },
                        SvgIcon { path_html: ICON_CHEVRON_RIGHT, size: 15 }
                    }
                    div {
                        class: "titlebar-drag",
                        onmousedown: move |_| win_title_drag_l.drag(),
                    }
                }

                div {
                    class: "titlebar-center",
                    button {
                        class: if cur_view == AppView::Home { "home-pill-btn active" } else { "home-pill-btn" },
                        title: "Trang chủ Spytify",
                        onclick: move |_| {
                            is_search_expanded.set(false);
                            nav_title(AppView::Home);
                        },
                        SvgIcon { path_html: ICON_HOME, size: 15 }
                    }

                    // Carpet-Unroll Search Pill
                    div {
                        class: "{search_wrap_class}",
                        onclick: move |_| {
                            if !is_search_expanded() {
                                is_search_expanded.set(true);
                                nav_title(AppView::Search);
                            }
                        },
                        button {
                            class: "search-icon-btn",
                            SvgIcon { path_html: ICON_SEARCH, size: 14 }
                        }
                        input {
                            class: "search-pill-input",
                            placeholder: if vi { "Bạn muốn nghe gì?" } else { "What do you want to play?" },
                            value: "{search_query()}",
                            onfocus: move |_| {
                                is_search_expanded.set(true);
                                if cur_view != AppView::Search {
                                    nav_title(AppView::Search);
                                }
                            },
                            oninput: move |e| search_query.set(e.value()),
                            onkeydown: move |e: KeyboardEvent| {
                                if e.key() == Key::Enter {
                                    search_submit_tb();
                                } else if e.key() == Key::Escape {
                                    is_search_expanded.set(false);
                                    search_query.set(String::new());
                                }
                            }
                        }
                        if search_active {
                            div {
                                class: "search-trailing",
                                button {
                                    class: "search-trail-btn",
                                    onclick: move |e| {
                                        e.stop_propagation();
                                        if !search_query().is_empty() {
                                            search_query.set(String::new());
                                        } else {
                                            is_search_expanded.set(false);
                                            nav_browse(AppView::Home);
                                        }
                                    },
                                    SvgIcon { path_html: ICON_CLOSE, size: 13 }
                                }
                                button {
                                    class: "search-trail-btn",
                                    title: "Khám phá",
                                    onclick: move |e| {
                                        e.stop_propagation();
                                        is_search_expanded.set(false);
                                        nav_browse(AppView::Home);
                                    },
                                    SvgIcon { path_html: ICON_LAYERS, size: 13 }
                                }
                            }
                        }
                    }
                }

                div {
                    class: "titlebar-right",
                    div {
                        class: "titlebar-drag",
                        onmousedown: move |_| win_title_drag.drag(),
                    }
                    div {
                        style: "position:relative;",
                        button {
                            class: "titlebar-circle-btn",
                            title: if vi { "Chọn ngôn ngữ" } else { "Language" },
                            onclick: move |_| is_lang_menu_open.set(!is_lang_menu_open()),
                            SvgIcon { path_html: ICON_GLOBE, size: 15 }
                        }
                        if is_lang_menu_open() {
                            div {
                                class: "lang-dropdown-menu",
                                for (l_code, l_name) in [("vi", "Tiếng Việt"), ("en", "English")] {
                                    {
                                        let is_l = language() == l_code;
                                        let db_l = svc.db.clone();
                                        let code_s = l_code.to_string();
                                        rsx! {
                                            button {
                                                key: "{l_code}",
                                                class: "dropdown-item",
                                                style: "justify-content:space-between;",
                                                onclick: move |_| {
                                                    language.set(code_s.clone());
                                                    is_lang_menu_open.set(false);
                                                    if let Some(ref db) = db_l {
                                                        let _ = db.kv_set("ferrum_prefs", "language", &code_s);
                                                    }
                                                },
                                                span { "{l_name}" }
                                                if is_l {
                                                    span { style: "color:var(--emerald);display:flex;", SvgIcon { path_html: ICON_CHECK, size: 13 } }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    button {
                        class: "titlebar-avatar-btn",
                        title: if vi { "Hồ sơ & Cài đặt" } else { "Profile & Settings" },
                        onclick: move |_| nav_prof(AppView::Profile),
                        if let Some(ref av_src) = effective_avatar_src {
                            img { src: "{av_src}" }
                        } else {
                            SvgIcon { path_html: ICON_USER, size: 15 }
                        }
                    }
                    button {
                        class: "win-btn",
                        title: "Thu nhỏ",
                        onclick: move |_| win_min.window.set_minimized(true),
                        SvgIcon { path_html: ICON_MINUS, size: 14 }
                    }
                    button {
                        class: "win-btn",
                        title: "Phóng to",
                        onclick: move |_| win_max.toggle_maximized(),
                        SvgIcon { path_html: ICON_SQUARE, size: 12 }
                    }
                    button {
                        class: "win-btn close",
                        title: "Đóng Spytify",
                        onclick: handle_close.clone(),
                        SvgIcon { path_html: ICON_CLOSE, size: 14 }
                    }
                }
            }

            // ── Main Workspace ───────────────────────────────────────
            div {
                class: "workspace-body",

                aside {
                    class: if sidebar_collapsed() { "sidebar collapsed" } else { "sidebar" },

                    div {
                        class: "brand-header",
                        div {
                            class: "brand-left",
                            onclick: move |_| sidebar_collapsed.set(!sidebar_collapsed()),
                            img { class: "brand-logo", src: "{logo_url}" }
                            if !sidebar_collapsed() {
                                div {
                                    div {
                                        class: "brand-title",
                                        span { "Spytify" }
                                        span {
                                            class: "pulse-dot-wrap",
                                            span { class: "pulse-dot-ping" }
                                            span { class: "pulse-dot" }
                                        }
                                    }
                                    div { class: "brand-sub", "SPY MUSIC" }
                                }
                            }
                        }
                        if !sidebar_collapsed() {
                            button {
                                class: "ghost-icon-btn",
                                onclick: move |_| sidebar_collapsed.set(true),
                                SvgIcon { path_html: ICON_PANEL_CLOSE, size: 15 }
                            }
                        }
                    }

                    div {
                        class: "nav-section",
                        {sidebar_btn(AppView::Home, if vi { "Trang chủ & Smart DJ" } else { "Home & Smart DJ" }, ICON_AUDIO_LINES, None, cur_view == AppView::Home, sidebar_collapsed(), navigate_view.clone())}
                        {sidebar_btn(AppView::Search, if vi { "Tìm kiếm" } else { "Search" }, ICON_SEARCH, None, cur_view == AppView::Search, sidebar_collapsed(), navigate_view.clone())}
                        {sidebar_btn(
                            AppView::SpyJam,
                            "Spy Jam",
                            ICON_RADIO,
                            if !online_peers().is_empty() {
                                Some((format!("{}", online_peers().len()), "badge-pill badge-emerald"))
                            } else {
                                None
                            },
                            cur_view == AppView::SpyJam,
                            sidebar_collapsed(),
                            navigate_view.clone(),
                        )}
                        {sidebar_btn(
                            AppView::Albums,
                            if vi { "Album của tôi" } else { "My Albums" },
                            ICON_LAYERS,
                            Some((format!("{}", albums().len()), "nav-count-plain")),
                            cur_view == AppView::Albums,
                            sidebar_collapsed(),
                            navigate_view.clone(),
                        )}
                    }

                    if !sidebar_collapsed() {
                        div {
                            class: "nav-group-row",
                            span { {if vi { "THƯ VIỆN" } else { "LIBRARY" }} }
                            button {
                                class: "ghost-icon-btn",
                                style: "width:22px;height:22px;",
                                title: "Quét thư mục nhạc máy tính",
                                onclick: move |_| nav_local_btn(AppView::Local),
                                SvgIcon { path_html: ICON_FOLDER_PLUS, size: 13 }
                            }
                        }
                    }

                    div {
                        class: "sidebar-scroll",
                        {sidebar_btn(AppView::Local, if vi { "Nhạc máy tính" } else { "Local Music" }, ICON_HARD_DRIVE, Some((format!("{}", local_tracks().len()), "nav-count-plain")), cur_view == AppView::Local, sidebar_collapsed(), navigate_view.clone())}
                        {sidebar_btn(AppView::YouTube, "YouTube", ICON_YOUTUBE, Some(("YT".to_string(), "badge-pill badge-yt")), cur_view == AppView::YouTube, sidebar_collapsed(), navigate_view.clone())}
                        {sidebar_btn(AppView::SoundCloud, "SoundCloud", ICON_SOUNDCLOUD, Some(("SC".to_string(), "badge-pill badge-sc")), cur_view == AppView::SoundCloud, sidebar_collapsed(), navigate_view.clone())}
                        {sidebar_btn(AppView::Audius, "Audius (320k)", ICON_AUDIUS, Some(("320K".to_string(), "badge-pill badge-aud")), cur_view == AppView::Audius, sidebar_collapsed(), navigate_view.clone())}
                        {sidebar_btn(AppView::Favorites, if vi { "Bài hát yêu thích" } else { "Favorites" }, ICON_HEART, Some((format!("{}", favorites().len()), "nav-count-plain")), cur_view == AppView::Favorites, sidebar_collapsed(), navigate_view.clone())}
                        {sidebar_btn(AppView::History, if vi { "Lịch sử nghe" } else { "History" }, ICON_HISTORY, Some((format!("{}", history_tracks().len()), "nav-count-plain")), cur_view == AppView::History, sidebar_collapsed(), navigate_view.clone())}
                    }

                    div {
                        class: "sidebar-footer",
                        if sidebar_collapsed() {
                            span { "v0.2" }
                        } else {
                            span { "Spytify Client" }
                            button {
                                class: "version-chip",
                                title: if vi { "Xem có gì mới trong v0.2-ferrum" } else { "What's new in v0.2-ferrum" },
                                onclick: move |_| show_whats_new.set(true),
                                "v0.2-ferrum"
                            }
                        }
                    }
                }

                main {
                    class: if cur_view == AppView::SpyJam { "main-content spyjam-shell" } else { "main-content" },

                    match cur_view {
                        AppView::Home => {
                            let rank1_opt = top_list.first().cloned();
                            rsx! {
                                // Unified Smart DJ Header
                                div {
                                    class: "smartdj-header",
                                    div {
                                        div {
                                            class: "smartdj-meta-row",
                                            span {
                                                class: "smartdj-pill",
                                                SvgIcon { path_html: ICON_AUDIO_LINES, size: 13 }
                                                span { {if vi { "Trang chủ & Smart DJ" } else { "Home & Smart DJ" }} }
                                            }
                                            span {
                                                style: "font-size:11px;color:var(--text-muted);font-family:ui-monospace,Consolas,monospace;",
                                                {if vi { format!("Gợi ý cho {}", svc.user_label) } else { format!("Curated for {}", svc.user_label) }}
                                            }
                                        }
                                        h1 {
                                            class: "smartdj-h1",
                                            {if vi { "Khám phá âm nhạc cùng Smart DJ" } else { "Discover Music & Smart DJ" }}
                                        }
                                    }
                                }

                                // Hero Showcase Billboard (Grayscale Backdrop + Artwork + Dots)
                                if let Some(hero) = active_hero {
                                    div {
                                        class: "hero-billboard",
                                        onmouseenter: move |_| is_hero_paused.set(true),
                                        onmouseleave: move |_| is_hero_paused.set(false),
                                        if !hero.avatar.is_empty() {
                                            img { class: "hero-backdrop-img", src: "{hero.avatar}" }
                                        }
                                        div { class: "hero-backdrop-grad" }

                                        div {
                                            class: "hero-left",
                                            div {
                                                class: "hero-badges",
                                                span {
                                                    class: "hero-artist-badge",
                                                    SvgIcon { path_html: ICON_SPARKLES, size: 13 }
                                                    span { {if vi { "Nghệ sĩ bạn hay nghe" } else { "Top Listened Artist" }} }
                                                }
                                                span { class: "hero-rank-badge", "#{hero_idx + 1}" }
                                            }
                                            h2 { class: "hero-title", "{hero.artist}" }
                                            div {
                                                class: "hero-meta",
                                                SvgIcon { path_html: ICON_HEADPHONES, size: 14 }
                                                span { "{hero.count} lượt nghe · {hero.top_track.title}" }
                                            }
                                            div {
                                                style: "display:flex;align-items:center;gap:10px;flex-wrap:wrap;",
                                                button {
                                                    class: "btn-primary-cta",
                                                    onclick: {
                                                        let mut p = play_track_now.clone();
                                                        let tr = hero.top_track.clone();
                                                        let mix = top_list.clone();
                                                        move |_| {
                                                            let mut q = mix.clone();
                                                            q.retain(|t| t.id != tr.id);
                                                            q.insert(0, tr.clone());
                                                            if let Some(picked) = queue.write().set_queue_and_play(q, 0) {
                                                                p(picked);
                                                            }
                                                        }
                                                    },
                                                    SvgIcon { path_html: ICON_PLAY, size: 15 }
                                                    span { {if vi { "Phát Album Mix" } else { "Play Artist Mix" }} }
                                                }
                                                button {
                                                    class: "btn-secondary-pill",
                                                    onclick: {
                                                        let mut om = open_artist_mix.clone();
                                                        let h_art = hero.artist.clone();
                                                        let h_av = hero.avatar.clone();
                                                        move |_| om(h_art.clone(), h_av.clone())
                                                    },
                                                    SvgIcon { path_html: ICON_SPARKLES, size: 14 }
                                                    span { {if vi { "Xem Mix nghệ sĩ" } else { "Open Artist Mix" }} }
                                                }
                                            }
                                        }

                                        div {
                                            class: "hero-right",
                                            div {
                                                class: "hero-art-box",
                                                onclick: {
                                                    let mut p = play_track_now.clone();
                                                    let tr = hero.top_track.clone();
                                                    move |_| p(tr.clone())
                                                },
                                                if !hero.avatar.is_empty() {
                                                    img { src: "{hero.avatar}" }
                                                }
                                            }
                                            if recent_cards.len() > 1 {
                                                div {
                                                    class: "hero-dots",
                                                    for i in 0..recent_cards.len().min(10) {
                                                        button {
                                                            key: "{i}",
                                                            class: if i == hero_idx { "hero-dot active" } else { "hero-dot" },
                                                            onclick: move |_| hero_index.set(i),
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Recent Artists 1-Row Horizontal Shelf
                                if !recent_cards.is_empty() {
                                    div {
                                        class: "section-header",
                                        div {
                                            class: "section-title-group",
                                            span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_MIC2, size: 15 } }
                                            span { {if vi { "Nghệ sĩ bạn hay nghe gần đây" } else { "Recent Artists" }} }
                                        }
                                        span {
                                            style: "font-size:11px;color:var(--text-muted);font-family:ui-monospace,Consolas,monospace;",
                                            "{svc.user_label}"
                                        }
                                    }
                                    div {
                                        class: "artist-h-scroll",
                                        for (idx, ac) in recent_cards.iter().enumerate() {
                                            {
                                                let is_sel = idx == hero_idx;
                                                let tr_play = ac.top_track.clone();
                                                let ac_art = ac.artist.clone();
                                                let ac_av = ac.avatar.clone();
                                                let mut p = play_track_now.clone();
                                                let mut om = open_artist_mix.clone();
                                                rsx! {
                                                    div {
                                                        key: "{ac.artist}_{idx}",
                                                        class: if is_sel { "artist-h-card active" } else { "artist-h-card" },
                                                        onclick: move |_| hero_index.set(idx),
                                                        div {
                                                            class: "artist-card-img-wrap",
                                                            if !ac.avatar.is_empty() {
                                                                img { src: "{ac.avatar}" }
                                                            }
                                                            button {
                                                                class: "mix-tag",
                                                                title: "Mở Artist Mix",
                                                                onclick: move |e| {
                                                                    e.stop_propagation();
                                                                    om(ac_art.clone(), ac_av.clone());
                                                                },
                                                                "Mix"
                                                            }
                                                            button {
                                                                class: "card-play-fab",
                                                                onclick: move |e| {
                                                                    e.stop_propagation();
                                                                    hero_index.set(idx);
                                                                    p(tr_play.clone());
                                                                },
                                                                SvgIcon { path_html: ICON_PLAY, size: 14 }
                                                            }
                                                        }
                                                        div { class: "card-title", "{ac.artist}" }
                                                        div {
                                                            class: "card-sub",
                                                            {if ac.count > 0 { format!("{} lượt nghe", ac.count) } else { "Đề xuất".to_string() }}
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Top 10 Trending Showcase Header + Dropdown
                                div {
                                    class: "section-header",
                                    div {
                                        class: "section-title-group",
                                        span { class: "trending-icon-tile", SvgIcon { path_html: ICON_TRENDING, size: 15 } }
                                        span { {if vi { "Bảng Xếp Hạng Thịnh Hành" } else { "Trending Charts" }} }
                                        span { class: "badge-pill", "TOP 10" }

                                        div {
                                            class: "genre-dropdown-wrap",
                                            button {
                                                class: "btn-secondary-pill",
                                                onclick: move |_| is_genre_menu_open.set(!is_genre_menu_open()),
                                                SvgIcon { path_html: ICON_MUSIC, size: 13 }
                                                span { "{current_cat_label}" }
                                                SvgIcon { path_html: ICON_CHEVRON_DOWN, size: 13 }
                                            }
                                            if is_genre_menu_open() {
                                                div {
                                                    class: "genre-dropdown-panel",
                                                    for (gid, glabel, gquery) in GENRE_CATEGORIES {
                                                        {
                                                            let is_cat_sel = active_genre() == *gid;
                                                            let gid_s = (*gid).to_string();
                                                            let gq_s = (*gquery).to_string();
                                                            rsx! {
                                                                button {
                                                                    key: "{gid}",
                                                                    class: if is_cat_sel { "genre-opt active" } else { "genre-opt" },
                                                                    onclick: move |_| {
                                                                        active_genre.set(gid_s.clone());
                                                                        is_genre_menu_open.set(false);
                                                                        is_loading_trending.set(true);
                                                                        let id_run = gid_s.clone();
                                                                        let q_run = gq_s.clone();
                                                                        spawn(async move {
                                                                            let res = if id_run == "audius" {
                                                                                sources::audius::get_trending_audius(12).await
                                                                            } else {
                                                                                sources::youtube::search_youtube(&q_run).await
                                                                            };
                                                                            if let Ok(items) = res {
                                                                                let mapped: Vec<Track> = items.into_iter().take(12).map(search_result_to_track).collect();
                                                                                if !mapped.is_empty() {
                                                                                    trending_tracks.set(mapped);
                                                                                    hero_index.set(0);
                                                                                }
                                                                            }
                                                                            is_loading_trending.set(false);
                                                                        });
                                                                    },
                                                                    span { "{glabel}" }
                                                                    if is_cat_sel {
                                                                        SvgIcon { path_html: ICON_CHECK, size: 13 }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    div {
                                        style: "display:flex;align-items:center;gap:8px;",
                                        button {
                                            class: "btn-secondary-pill",
                                            onclick: move |_| {
                                                is_loading_trending.set(true);
                                                let cur_g = active_genre();
                                                let gq = GENRE_CATEGORIES.iter().find(|(id, _, _)| *id == cur_g).map(|(_, _, q)| *q).unwrap_or("Top Hits 2025 official music").to_string();
                                                spawn(async move {
                                                    let res = if cur_g == "audius" {
                                                        sources::audius::get_trending_audius(12).await
                                                    } else {
                                                        sources::youtube::search_youtube(&gq).await
                                                    };
                                                    if let Ok(items) = res {
                                                        trending_tracks.set(items.into_iter().take(12).map(search_result_to_track).collect());
                                                    }
                                                    is_loading_trending.set(false);
                                                });
                                            },
                                            SvgIcon { path_html: ICON_REFRESH, size: 13 }
                                            span { {if vi { "Làm mới" } else { "Refresh" }} }
                                        }
                                        if !top_list.is_empty() {
                                            button {
                                                class: "btn-primary-cta",
                                                style: "padding:7px 14px;font-size:12px;",
                                                onclick: {
                                                    let mut p = play_track_now.clone();
                                                    let l = top_list.clone();
                                                    move |_| {
                                                        if let Some(tr) = queue.write().set_queue_and_play(l.clone(), 0) {
                                                            p(tr);
                                                        }
                                                    }
                                                },
                                                SvgIcon { path_html: ICON_PLAY, size: 13 }
                                                span { "Phát Top 10" }
                                            }
                                        }
                                    }
                                }

                                // Champion #1 Left + Runner-ups 02..10 Right
                                if is_loading_trending() {
                                    p { style: "color:var(--text-muted);padding:16px;", "Đang tải Bảng Xếp Hạng..." }
                                } else if let Some(rank1) = rank1_opt {
                                    div {
                                        class: "top10-showcase",
                                        {
                                            let r1_active = cur_track.as_ref().map(|c| c.id == rank1.id).unwrap_or(false);
                                            let r1_list = top_list.clone();
                                            let mut p = play_track_now.clone();
                                            rsx! {
                                                div {
                                                    class: if r1_active { "champion-card active" } else { "champion-card" },
                                                    onclick: move |_| {
                                                        if let Some(tr) = queue.write().set_queue_and_play(r1_list.clone(), 0) {
                                                            p(tr);
                                                        }
                                                    },
                                                    div {
                                                        class: "champion-top",
                                                        div {
                                                            style: "display:flex;align-items:center;gap:6px;",
                                                            span { style: "color:#fbbf24;display:flex;", SvgIcon { path_html: ICON_CROWN, size: 14 } }
                                                            span { "Top 1 Thịnh Hành" }
                                                        }
                                                        if rank1.duration_secs == 0 {
                                                            span { class: "badge-pill badge-yt", "LIVE" }
                                                        } else {
                                                            span { "{format_duration(rank1.duration_secs as f64)}" }
                                                        }
                                                    }
                                                    div {
                                                        class: "champion-art",
                                                        if let Some(ref cov) = rank1.cover_art {
                                                            img { src: "{cov}" }
                                                        }
                                                    }
                                                    div {
                                                        div {
                                                            class: "card-title",
                                                            style: "font-size:16px;",
                                                            "{rank1.title}"
                                                        }
                                                        div { class: "card-sub", "{rank1.artist}" }
                                                        div {
                                                            class: "champion-play-btn",
                                                            SvgIcon { path_html: ICON_PLAY, size: 14 }
                                                            span { "Phát Top 1" }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        div {
                                            class: "runnerups-panel",
                                            for (offset, item) in top_list.iter().skip(1).take(9).enumerate() {
                                                {
                                                    let real_idx = offset + 1;
                                                    let rank_num = offset + 2;
                                                    let rank_lbl = if rank_num < 10 {
                                                        format!("0{rank_num}")
                                                    } else {
                                                        format!("{rank_num}")
                                                    };
                                                    let is_cur = cur_track.as_ref().map(|c| c.id == item.id).unwrap_or(false);
                                                    let r_list = top_list.clone();
                                                    let item_fav = item.clone();
                                                    let item_alb = item.clone();
                                                    let is_fav = favorite_ids().contains(&item.id);
                                                    let mut p = play_track_now.clone();
                                                    let mut f = toggle_favorite.clone();
                                                    let mut a = open_add_to_album.clone();
                                                    rsx! {
                                                        div {
                                                            key: "{item.id}_{real_idx}",
                                                            class: if is_cur { "runner-row active" } else { "runner-row" },
                                                            button {
                                                                class: "track-row-main",
                                                                onclick: move |_| {
                                                                    if let Some(tr) = queue.write().set_queue_and_play(r_list.clone(), real_idx) {
                                                                        p(tr);
                                                                    }
                                                                },
                                                                if is_cur && is_playing() {
                                                                    div { class: "eq-bars", span {} span {} span {} }
                                                                } else {
                                                                    span { class: "track-idx", "{rank_lbl}" }
                                                                }
                                                                div {
                                                                    class: "track-cover",
                                                                    if let Some(ref cov) = item.cover_art {
                                                                        img { src: "{cov}" }
                                                                    } else {
                                                                        SvgIcon { path_html: ICON_MUSIC, size: 14 }
                                                                    }
                                                                }
                                                                div {
                                                                    class: "track-meta",
                                                                    div { class: "track-title", "{item.title}" }
                                                                    div { class: "track-artist", "{item.artist}" }
                                                                }
                                                            }
                                                            button {
                                                                class: "ghost-icon-btn",
                                                                style: "width:26px;height:26px;",
                                                                title: "Thêm vào Album",
                                                                onclick: move |_| a(item_alb.clone()),
                                                                SvgIcon { path_html: ICON_PLUS, size: 13 }
                                                            }
                                                            button {
                                                                class: if is_fav { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                                                                style: "width:26px;height:26px;",
                                                                onclick: move |_| f(item_fav.clone()),
                                                                SvgIcon { path_html: if is_fav { ICON_HEART_FILLED } else { ICON_HEART }, size: 13 }
                                                            }
                                                            span { class: "track-dur", "{format_duration(item.duration_secs as f64)}" }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        AppView::Albums => {
                            let albs = albums();
                            let active_alb = selected_album_id()
                                .as_deref()
                                .and_then(|id| albs.iter().find(|a| a.id == id))
                                .cloned();
                            let svc_del_alb = svc.clone();
                            let svc_del_card = svc.clone();
                            let svc_ren_alb = svc.clone();
                            let svc_rem_tr = svc.clone();
                            rsx! {
                                div {
                                    class: "section-header",
                                    style: "margin-top:0;",
                                    div {
                                        style: "display:flex;align-items:center;gap:12px;",
                                        if active_alb.is_some() {
                                            button {
                                                class: "btn-secondary-pill",
                                                style: "padding:6px 11px;",
                                                onclick: move |_| {
                                                    selected_album_id.set(None);
                                                    is_renaming_album.set(false);
                                                },
                                                SvgIcon { path_html: ICON_CHEVRON_LEFT, size: 14 }
                                                span { {if vi { "Tất cả Album" } else { "All Albums" }} }
                                            }
                                        }
                                        div {
                                            h2 {
                                                style: "font-size:20px;font-weight:700;display:flex;align-items:center;gap:8px;",
                                                span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_LAYERS, size: 20 } }
                                                span { {if vi { format!("Album của tôi ({})", albs.len()) } else { format!("My Albums ({})", albs.len()) }} }
                                            }
                                            p {
                                                style: "font-size:11px;color:var(--text-muted);font-family:ui-monospace,Consolas,monospace;margin-top:3px;",
                                                {if vi { "Tạo danh sách phát & tuyển tập âm nhạc cá nhân hóa" } else { "Create personalized playlists & music collections" }}
                                            }
                                        }
                                    }
                                    button {
                                        class: "btn-primary-cta",
                                        style: "padding:9px 16px;",
                                        onclick: move |_| show_create_album_modal.set(true),
                                        SvgIcon { path_html: ICON_PLUS, size: 15 }
                                        span { {if vi { "Tạo Album mới" } else { "Create New Album" }} }
                                    }
                                }

                                if let Some(alb) = active_alb {
                                    {
                                        let alb_id_del = alb.id.clone();
                                        let alb_id_ren = alb.id.clone();
                                        let alb_tracks = alb.tracks.clone();
                                        let alb_cover = alb.tracks.iter().find_map(|t| t.cover_art.clone());
                                        let shown_alb = filter_and_sort_tracks(&alb_tracks, &table_filter(), table_sort());
                                        rsx! {
                                            div {
                                                class: "album-detail-banner",
                                                div {
                                                    class: "player-art",
                                                    style: "width:84px;height:84px;border-radius:16px;",
                                                    if let Some(ref cov) = alb_cover {
                                                        img { src: "{cov}" }
                                                    } else {
                                                        SvgIcon { path_html: ICON_LAYERS, size: 28 }
                                                    }
                                                }
                                                div {
                                                    style: "flex:1;min-width:180px;",
                                                    if is_renaming_album() {
                                                        div {
                                                            style: "display:flex;gap:8px;align-items:center;",
                                                            input {
                                                                class: "plain-input",
                                                                style: "max-width:260px;",
                                                                value: "{renaming_album_title()}",
                                                                oninput: move |e| renaming_album_title.set(e.value()),
                                                            }
                                                            button {
                                                                class: "btn-primary-cta",
                                                                style: "padding:7px 12px;font-size:12px;",
                                                                onclick: move |_| {
                                                                    let next_name = renaming_album_title().trim().to_string();
                                                                    if !next_name.is_empty() {
                                                                        let mut w = albums.write();
                                                                        if let Some(a) = w.iter_mut().find(|a| a.id == alb_id_ren) {
                                                                            a.title = next_name;
                                                                        }
                                                                        persist_albums(&svc_ren_alb.db, &svc_ren_alb.user_id, &w);
                                                                    }
                                                                    is_renaming_album.set(false);
                                                                },
                                                                SvgIcon { path_html: ICON_CHECK, size: 13 }
                                                                span { {if vi { "Lưu" } else { "Save" }} }
                                                            }
                                                        }
                                                    } else {
                                                        h3 { style: "font-size:22px;font-weight:800;", "{alb.title}" }
                                                    }
                                                    p { style: "font-size:12px;color:var(--text-muted);margin-top:4px;", "{alb.tracks.len()} bài hát • Lưu cục bộ SQLite" }
                                                }
                                                div {
                                                    style: "display:flex;align-items:center;gap:8px;flex-wrap:wrap;",
                                                    if !alb_tracks.is_empty() {
                                                        button {
                                                            class: "btn-primary-cta",
                                                            style: "padding:8px 14px;",
                                                            onclick: {
                                                                let mut p = play_track_now.clone();
                                                                let q_list = alb_tracks.clone();
                                                                move |_| {
                                                                    if let Some(tr) = queue.write().set_queue_and_play(q_list.clone(), 0) {
                                                                        p(tr);
                                                                    }
                                                                }
                                                            },
                                                            SvgIcon { path_html: ICON_PLAY, size: 14 }
                                                            span { {if vi { "Phát Album" } else { "Play Album" }} }
                                                        }
                                                    }
                                                    button {
                                                        class: "btn-secondary-pill",
                                                        onclick: {
                                                            let cur_title = alb.title.clone();
                                                            move |_| {
                                                                renaming_album_title.set(cur_title.clone());
                                                                is_renaming_album.set(!is_renaming_album());
                                                            }
                                                        },
                                                        SvgIcon { path_html: ICON_EDIT, size: 13 }
                                                        span { {if vi { "Đổi tên" } else { "Rename" }} }
                                                    }
                                                    button {
                                                        class: "btn-secondary-pill",
                                                        style: "color:#fb7185;",
                                                        onclick: move |_| {
                                                            let mut w = albums.write();
                                                            w.retain(|a| a.id != alb_id_del);
                                                            persist_albums(&svc_del_alb.db, &svc_del_alb.user_id, &w);
                                                            selected_album_id.set(None);
                                                            is_renaming_album.set(false);
                                                        },
                                                        SvgIcon { path_html: ICON_TRASH, size: 13 }
                                                        span { {if vi { "Xóa Album" } else { "Delete" }} }
                                                    }
                                                }
                                            }
                                            if alb_tracks.is_empty() {
                                                p { style: "color:var(--text-muted);padding:14px;", "Album \"{alb.title}\" chưa có bài nào. Bấm nút `+` ở cạnh bài hát bất kỳ để thêm!" }
                                            } else {
                                                {render_track_toolbar(table_filter, table_sort, alb_tracks.len(), vi)}
                                                div {
                                                    class: "track-table",
                                                    div {
                                                        class: "track-table-head",
                                                        span { style: "text-align:center;", "#" }
                                                        span { {if vi { "TIÊU ĐỀ" } else { "TITLE" }} }
                                                        span { {if vi { "NGHỆ SĨ / ALBUM" } else { "ARTIST / ALBUM" }} }
                                                        span { style: "text-align:center;", {if vi { "NGUỒN" } else { "SOURCE" }} }
                                                        span { style: "text-align:right;padding-right:6px;", {if vi { "THỜI LƯỢNG" } else { "TIME" }} }
                                                    }
                                                    for (idx, tr) in shown_alb.iter().enumerate() {
                                                        {
                                                            let is_active = cur_track.as_ref().map(|c| c.id == tr.id).unwrap_or(false);
                                                            let is_fav = favorite_ids().contains(&tr.id);
                                                            let list_click = shown_alb.clone();
                                                            let tr_fav = tr.clone();
                                                            let tid_rem = tr.id.clone();
                                                            let aid_rem = alb.id.clone();
                                                            let mut play_fn = play_track_now.clone();
                                                            let mut fav_fn = toggle_favorite.clone();
                                                            let svc_r = svc_rem_tr.clone();
                                                            rsx! {
                                                                div {
                                                                    key: "alb_tr_{tr.id}_{idx}",
                                                                    class: if is_active { "track-grid-row active" } else { "track-grid-row" },
                                                                    onclick: move |_| {
                                                                        if let Some(picked) = queue.write().set_queue_and_play(list_click.clone(), idx) {
                                                                            play_fn(picked);
                                                                        }
                                                                    },
                                                                    div {
                                                                        style: "display:flex;align-items:center;justify-content:center;",
                                                                        if is_active && is_playing() {
                                                                            div { class: "eq-bars", span {} span {} span {} }
                                                                        } else {
                                                                            span { class: "track-idx", "{idx + 1}" }
                                                                        }
                                                                    }
                                                                    div {
                                                                        class: "track-col-title",
                                                                        div {
                                                                            class: "track-cover",
                                                                            if let Some(ref cov) = tr.cover_art {
                                                                                img { src: "{cov}" }
                                                                            } else {
                                                                                span { style: "color:var(--text-muted);", SvgIcon { path_html: ICON_MUSIC, size: 15 } }
                                                                            }
                                                                        }
                                                                        div {
                                                                            class: "track-meta",
                                                                            div { class: "track-title", "{tr.title}" }
                                                                        }
                                                                    }
                                                                    div {
                                                                        class: "track-col-artist",
                                                                        div { style: "font-size:12px;color:#d4d4d8;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{tr.artist}" }
                                                                        div { style: "font-size:10px;color:var(--text-muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{tr.album}" }
                                                                    }
                                                                    div {
                                                                        class: "track-col-source",
                                                                        span { class: "{source_badge_class(&tr.source)}", "{source_badge_label(&tr.source)}" }
                                                                    }
                                                                    div {
                                                                        class: "track-col-actions",
                                                                        button {
                                                                            class: if is_fav { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                                                                            style: "width:26px;height:26px;",
                                                                            onclick: move |e| {
                                                                                e.stop_propagation();
                                                                                fav_fn(tr_fav.clone());
                                                                            },
                                                                            SvgIcon { path_html: if is_fav { ICON_HEART_FILLED } else { ICON_HEART }, size: 14 }
                                                                        }
                                                                        button {
                                                                            class: "ghost-icon-btn",
                                                                            style: "width:26px;height:26px;color:#fb7185;",
                                                                            title: if vi { "Xóa khỏi Album" } else { "Remove from Album" },
                                                                            onclick: move |e| {
                                                                                e.stop_propagation();
                                                                                let mut w = albums.write();
                                                                                if let Some(a) = w.iter_mut().find(|a| a.id == aid_rem) {
                                                                                    a.tracks.retain(|t| t.id != tid_rem);
                                                                                }
                                                                                persist_albums(&svc_r.db, &svc_r.user_id, &w);
                                                                            },
                                                                            SvgIcon { path_html: ICON_CLOSE, size: 13 }
                                                                        }
                                                                        span { class: "track-dur", "{format_duration(tr.duration_secs as f64)}" }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                } else if albs.is_empty() {
                                    div {
                                        class: "album-empty-card",
                                        div {
                                            class: "album-empty-icon",
                                            SvgIcon { path_html: ICON_FOLDER_PLUS, size: 24 }
                                        }
                                        h3 { style: "font-size:15px;font-weight:700;", {if vi { "Chưa có Album nào" } else { "No Albums Yet" }} }
                                        p {
                                            style: "font-size:12px;color:var(--text-muted);max-width:340px;line-height:1.5;",
                                            {if vi { "Hãy tạo Album đầu tiên của bạn hoặc nhấn nút `+` bên cạnh bài hát để thêm vào." } else { "Create your first album or click the `+` button next to any song to add it." }}
                                        }
                                        button {
                                            class: "btn-primary-cta",
                                            style: "margin-top:8px;padding:10px 20px;font-size:12px;text-transform:uppercase;letter-spacing:0.06em;",
                                            onclick: move |_| show_create_album_modal.set(true),
                                            SvgIcon { path_html: ICON_PLUS, size: 14 }
                                            span { {if vi { "Tạo Album ngay" } else { "Create Album Now" }} }
                                        }
                                    }
                                } else {
                                    div {
                                        class: "album-grid",
                                        for alb in albs.iter() {
                                            {
                                                let aid = alb.id.clone();
                                                let aid_del = alb.id.clone();
                                                let cov = alb.tracks.iter().find_map(|t| t.cover_art.clone());
                                                let alb_tr = alb.tracks.clone();
                                                let mut p = play_track_now.clone();
                                                let svc_dc = svc_del_card.clone();
                                                rsx! {
                                                    div {
                                                        key: "card_{alb.id}",
                                                        class: "album-card",
                                                        onclick: move |_| selected_album_id.set(Some(aid.clone())),
                                                        div {
                                                            class: "album-card-art",
                                                            if let Some(ref c_url) = cov {
                                                                img { src: "{c_url}" }
                                                            } else {
                                                                span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_DISC, size: 36 } }
                                                            }
                                                            button {
                                                                class: "album-card-del",
                                                                title: if vi { "Xóa Album này" } else { "Delete album" },
                                                                onclick: move |e| {
                                                                    e.stop_propagation();
                                                                    let mut w = albums.write();
                                                                    w.retain(|a| a.id != aid_del);
                                                                    persist_albums(&svc_dc.db, &svc_dc.user_id, &w);
                                                                },
                                                                SvgIcon { path_html: ICON_TRASH, size: 13 }
                                                            }
                                                            if !alb_tr.is_empty() {
                                                                button {
                                                                    class: "card-play-fab",
                                                                    onclick: move |e| {
                                                                        e.stop_propagation();
                                                                        if let Some(tr) = queue.write().set_queue_and_play(alb_tr.clone(), 0) {
                                                                            p(tr);
                                                                        }
                                                                    },
                                                                    SvgIcon { path_html: ICON_PLAY, size: 14 }
                                                                }
                                                            }
                                                        }
                                                        div { class: "card-title", "{alb.title}" }
                                                        div { class: "card-sub", "{alb.tracks.len()} bài hát" }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        AppView::Local => {
                            let list = local_tracks();
                            let shown = filter_and_sort_tracks(&list, &table_filter(), table_sort());
                            let svc_scan = svc.clone();
                            rsx! {
                                h2 { style: "font-size:20px;font-weight:700;margin-bottom:4px;", {if vi { "Nhạc máy tính (Rodio Native)" } else { "Local Music (Rodio Native)" }} }
                                p { style: "color:var(--text-muted);font-size:12px;margin-bottom:14px;", {if vi { "Quét & phát trực tiếp MP3, FLAC, WAV, OGG, M4A trên máy bằng Rust rodio" } else { "Scan & play local MP3, FLAC, WAV, OGG, M4A natively with Rust rodio" }} }
                                div {
                                    style: "display:flex;gap:8px;margin-bottom:16px;",
                                    input {
                                        class: "plain-input",
                                        value: "{local_folder_input()}",
                                        placeholder: "Đường dẫn thư mục nhạc (VD: C:\\Users\\...\\Music)...",
                                        oninput: move |e| local_folder_input.set(e.value()),
                                    }
                                    button {
                                        class: "btn-primary-cta",
                                        onclick: move |_| {
                                            let folder = local_folder_input().trim().to_string();
                                            if folder.is_empty() { return; }
                                            if let Some(ref db) = svc_scan.db {
                                                let _ = db.kv_set("ferrum_prefs", "local_dir", &folder);
                                            }
                                            spawn(async move {
                                                let p = PathBuf::from(folder);
                                                if let Ok(found) = tokio::task::spawn_blocking(move || scan_local_audio_dir(&p)).await {
                                                    status_note.set(format!("Đã quét {} bài hát từ thư mục máy tính", found.len()));
                                                    local_tracks.set(found);
                                                }
                                            });
                                        },
                                        SvgIcon { path_html: ICON_FOLDER_PLUS, size: 14 }
                                        span { {if vi { "Quét thư mục" } else { "Scan Folder" }} }
                                    }
                                }
                                if list.is_empty() {
                                    p { style: "color:var(--text-muted);padding:12px;", {if vi { "Chưa thấy file nhạc trong thư mục này." } else { "No audio files found in this folder." }} }
                                } else {
                                    {render_track_toolbar(table_filter, table_sort, list.len(), vi)}
                                    {render_track_table(&shown, &cur_track, is_playing(), true, false, Some(table_sort), vi, &favorite_ids(), queue, play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone())}
                                }
                            }
                        }

                        AppView::Profile => {
                            let stats_snap = disk_cache_stats();
                            let svc_pref_accent = svc.clone();
                            let svc_pref_theme = svc.clone();
                            let svc_pref_lang = svc.clone();
                            let svc_pref_prof = svc.clone();
                            let svc_pref_av = svc.clone();
                            let svc_clear = svc.clone();
                            rsx! {
                                div {
                                    class: "smartdj-header",
                                    div {
                                        style: "display:flex;align-items:center;gap:14px;",
                                        div {
                                            class: "player-art",
                                            style: "width:62px;height:62px;border-radius:18px;",
                                            if let Some(ref av_src) = effective_avatar_src {
                                                img { src: "{av_src}" }
                                            } else {
                                                SvgIcon { path_html: ICON_USER, size: 24 }
                                            }
                                        }
                                        div {
                                            h1 { class: "smartdj-h1", "{profile_name()}" }
                                            p { style: "color:var(--text-muted);font-size:12px;margin-top:2px;", "{profile_bio()}" }
                                            p { style: "color:var(--text-muted);font-size:11px;margin-top:2px;", "{svc.user_label} • {stats_plays()} lượt phát • {favorites().len()} yêu thích • {albums().len()} Album" }
                                        }
                                    }
                                }

                                div {
                                    class: "settings-grid",
                                    div {
                                        class: "settings-card",
                                        div {
                                            style: "display:flex;align-items:center;gap:8px;",
                                            SvgIcon { path_html: ICON_EDIT, size: 15 }
                                            h3 { style: "font-size:14px;font-weight:700;", {if vi { "Hồ sơ Đặc vụ Spytify" } else { "Spytify Agent Profile" }} }
                                        }
                                        input {
                                            class: "plain-input",
                                            placeholder: if vi { "Tên hiển thị..." } else { "Display name..." },
                                            value: "{profile_name()}",
                                            oninput: move |e| profile_name.set(e.value()),
                                        }
                                        input {
                                            class: "plain-input",
                                            placeholder: if vi { "Tiểu sử / trạng thái..." } else { "Bio / status..." },
                                            value: "{profile_bio()}",
                                            oninput: move |e| profile_bio.set(e.value()),
                                        }
                                        button {
                                            class: "btn-primary-cta",
                                            style: "padding:7px 14px;font-size:12px;",
                                            onclick: move |_| {
                                                let nm = profile_name().trim().to_string();
                                                let bi = profile_bio().trim().to_string();
                                                if let Some(ref db) = svc_pref_prof.db {
                                                    if !nm.is_empty() {
                                                        let _ = db.kv_set("ferrum_prefs", "ferrum_profile_name", &nm);
                                                    }
                                                    let _ = db.kv_set("ferrum_prefs", "ferrum_profile_bio", &bi);
                                                }
                                                status_note.set(if vi { "Đã lưu thông tin hồ sơ.".to_string() } else { "Profile saved.".to_string() });
                                            },
                                            SvgIcon { path_html: ICON_CHECK, size: 13 }
                                            span { {if vi { "Lưu hồ sơ" } else { "Save Profile" }} }
                                        }
                                    }

                                    div {
                                        class: "settings-card",
                                        h3 { style: "font-size:14px;font-weight:700;", {if vi { "Avatar Đặc vụ & Ảnh đại diện" } else { "Spy Agent Presets" }} }
                                        div {
                                            class: "avatar-preset-grid",
                                            for (aid, alabel, aurl) in SPY_PRESET_AVATARS {
                                                {
                                                    let is_sel = avatar_preset() == *aid;
                                                    let aid_s = (*aid).to_string();
                                                    let db_c = svc_pref_av.db.clone();
                                                    rsx! {
                                                        button {
                                                            key: "{aid}",
                                                            class: if is_sel { "avatar-preset-btn active" } else { "avatar-preset-btn" },
                                                            title: "{alabel}",
                                                            onclick: move |_| {
                                                                avatar_preset.set(aid_s.clone());
                                                                if let Some(ref db) = db_c {
                                                                    let _ = db.kv_set("ferrum_prefs", "ferrum_profile_avatar_preset", &aid_s);
                                                                }
                                                            },
                                                            img { src: "{aurl}" }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        if svc.has_avatar {
                                            button {
                                                class: "btn-secondary-pill",
                                                style: "width:fit-content;font-size:11px;",
                                                onclick: {
                                                    let db_c = svc_pref_av.db.clone();
                                                    move |_| {
                                                        avatar_preset.set(String::new());
                                                        if let Some(ref db) = db_c {
                                                            let _ = db.kv_set("ferrum_prefs", "ferrum_profile_avatar_preset", "");
                                                        }
                                                    }
                                                },
                                                span { {if vi { "Dùng ảnh gốc tài khoản" } else { "Use Original Account Avatar" }} }
                                            }
                                        }
                                    }

                                    div {
                                        class: "settings-card",
                                        h3 { style: "font-size:14px;font-weight:700;", {if vi { "Màu chủ đạo (8 Spy Themes)" } else { "Accent Color (8 Spy Themes)" }} }
                                        div {
                                            class: "swatch-row",
                                            for (hex, label) in THEME_PALETTE {
                                                {
                                                    let is_on = accent_color().eq_ignore_ascii_case(hex);
                                                    let hex_s = (*hex).to_string();
                                                    let db_c = svc_pref_accent.db.clone();
                                                    rsx! {
                                                        button {
                                                            key: "{hex}",
                                                            class: if is_on { "swatch-btn active" } else { "swatch-btn" },
                                                            style: "background:{hex};",
                                                            title: "{label}",
                                                            onclick: move |_| {
                                                                accent_color.set(hex_s.clone());
                                                                if let Some(ref db) = db_c {
                                                                    let _ = db.kv_set("ferrum_prefs", "accent_color", &hex_s);
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    div {
                                        class: "settings-card",
                                        h3 { style: "font-size:14px;font-weight:700;", {if vi { "Giao diện & Ngôn ngữ" } else { "Theme & Language" }} }
                                        div {
                                            style: "display:flex;gap:8px;flex-wrap:wrap;",
                                            button {
                                                class: if theme_mode() == "dark" { "btn-secondary-pill active" } else { "btn-secondary-pill" },
                                                onclick: {
                                                    let db_c = svc_pref_theme.db.clone();
                                                    move |_| {
                                                        theme_mode.set("dark".to_string());
                                                        if let Some(ref db) = db_c {
                                                            let _ = db.kv_set("ferrum_prefs", "theme_mode", "dark");
                                                        }
                                                    }
                                                },
                                                SvgIcon { path_html: ICON_MOON, size: 13 }
                                                span { {if vi { "Tối (Obsidian)" } else { "Dark (Obsidian)" }} }
                                            }
                                            button {
                                                class: if theme_mode() == "light" { "btn-secondary-pill active" } else { "btn-secondary-pill" },
                                                onclick: {
                                                    let db_c = svc_pref_theme.db.clone();
                                                    move |_| {
                                                        theme_mode.set("light".to_string());
                                                        if let Some(ref db) = db_c {
                                                            let _ = db.kv_set("ferrum_prefs", "theme_mode", "light");
                                                        }
                                                    }
                                                },
                                                SvgIcon { path_html: ICON_SUN, size: 13 }
                                                span { {if vi { "Sáng (Light)" } else { "Light" }} }
                                            }
                                            button {
                                                class: "btn-secondary-pill",
                                                onclick: {
                                                    let db_c = svc_pref_lang.db.clone();
                                                    move |_| {
                                                        let next = if language() == "vi" { "en" } else { "vi" };
                                                        language.set(next.to_string());
                                                        if let Some(ref db) = db_c {
                                                            let _ = db.kv_set("ferrum_prefs", "language", next);
                                                        }
                                                    }
                                                },
                                                SvgIcon { path_html: ICON_GLOBE, size: 13 }
                                                span { {if vi { "Tiếng Việt" } else { "English" }} }
                                            }
                                        }
                                    }

                                    div {
                                        class: "settings-card",
                                        h3 { style: "font-size:14px;font-weight:700;", {if vi { "Cache nhị phân AppData (Ferrum)" } else { "AppData Binary Disk Cache" }} }
                                        p { style: "font-size:12px;color:var(--text-secondary);", "{stats_snap.file_count} ảnh ({stats_snap.cover_count} bìa, {stats_snap.avatar_count} avatar) • {format_bytes(stats_snap.total_bytes)} / 64 MB" }
                                        button {
                                            class: "btn-secondary-pill",
                                            style: "width:fit-content;",
                                            disabled: stats_snap.file_count == 0,
                                            onclick: move |_| {
                                                let c = svc_clear.disk_cache.clone();
                                                spawn(async move {
                                                    if let Some(disk) = c {
                                                        let _ = tokio::task::spawn_blocking(move || {
                                                            let _ = disk.clear_all();
                                                            disk.stats()
                                                        }).await.map(|st| disk_cache_stats.set(st));
                                                    }
                                                });
                                            },
                                            SvgIcon { path_html: ICON_TRASH, size: 13 }
                                            span { {if vi { "Dọn cache đĩa" } else { "Clear Disk Cache" }} }
                                        }
                                    }
                                }
                            }
                        }

                        AppView::Search => {
                            let svc_clr_hist = svc.clone();
                            let hist_list = search_history();
                            let shown_search = filter_and_sort_tracks(&filtered_search, &table_filter(), table_sort());
                            rsx! {
                                h2 { style: "font-size:20px;font-weight:700;margin-bottom:4px;", {if vi { "Tìm kiếm đa nguồn" } else { "Multi-Source Search" }} }
                                p { style: "color:var(--text-muted);font-size:12px;margin-bottom:14px;", "{status_note()}" }
                                div {
                                    class: "chip-row",
                                    button {
                                        class: if search_filter() == SearchSourceFilter::All { "btn-secondary-pill active" } else { "btn-secondary-pill" },
                                        onclick: move |_| search_filter.set(SearchSourceFilter::All),
                                        {if vi { "Tất cả" } else { "All" }}
                                    }
                                    button {
                                        class: if search_filter() == SearchSourceFilter::YouTube { "btn-secondary-pill active" } else { "btn-secondary-pill" },
                                        onclick: move |_| search_filter.set(SearchSourceFilter::YouTube),
                                        "YouTube"
                                    }
                                    button {
                                        class: if search_filter() == SearchSourceFilter::Audius { "btn-secondary-pill active" } else { "btn-secondary-pill" },
                                        onclick: move |_| search_filter.set(SearchSourceFilter::Audius),
                                        "Audius 320K"
                                    }
                                    button {
                                        class: if search_filter() == SearchSourceFilter::SoundCloud { "btn-secondary-pill active" } else { "btn-secondary-pill" },
                                        onclick: move |_| search_filter.set(SearchSourceFilter::SoundCloud),
                                        "SoundCloud"
                                    }
                                    button {
                                        class: if search_filter() == SearchSourceFilter::Local { "btn-secondary-pill active" } else { "btn-secondary-pill" },
                                        onclick: move |_| search_filter.set(SearchSourceFilter::Local),
                                        {if vi { "Nhạc máy tính" } else { "Local Music" }}
                                    }
                                }
                                if is_searching() {
                                    p { style: "color:var(--text-muted);padding:12px;", {if vi { "Đang tìm kiếm trên YouTube, Audius & SoundCloud..." } else { "Searching YouTube, Audius & SoundCloud..." }} }
                                } else if filtered_search.is_empty() {
                                    div {
                                        class: "search-suggest-section",
                                        p { style: "color:var(--text-muted);font-size:12px;", {if vi { "Gõ tên bài hát, nghệ sĩ lên thanh tìm kiếm hoặc chạm gợi ý bên dưới:" } else { "Type a song or artist in the search bar, or tap a suggestion below:" }} }
                                        if !hist_list.is_empty() {
                                            div {
                                                div {
                                                    style: "display:flex;align-items:center;justify-content:space-between;margin-bottom:8px;",
                                                    span { style: "font-size:11px;font-weight:700;color:var(--text-secondary);", {if vi { "Tìm kiếm gần đây" } else { "Recent Searches" }} }
                                                    button {
                                                        style: "font-size:11px;color:var(--text-muted);",
                                                        onclick: move |_| {
                                                            search_history.set(Vec::new());
                                                            if let Some(ref db) = svc_clr_hist.db {
                                                                let _ = db.kv_set("ferrum_prefs", "ferrum_search_history", "[]");
                                                            }
                                                        },
                                                        {if vi { "Xóa lịch sử" } else { "Clear" }}
                                                    }
                                                }
                                                div {
                                                    class: "chip-row",
                                                    for hq in hist_list.iter() {
                                                        {
                                                            let hq_s = hq.clone();
                                                            let mut run_h = run_multi_search.clone();
                                                            rsx! {
                                                                button {
                                                                    key: "hist_{hq}",
                                                                    class: "search-chip",
                                                                    onclick: move |_| run_h(hq_s.clone()),
                                                                    SvgIcon { path_html: ICON_HISTORY, size: 12 }
                                                                    span { "{hq}" }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        div {
                                            div {
                                                style: "display:flex;align-items:center;gap:6px;margin-bottom:8px;font-size:11px;font-weight:700;color:var(--text-secondary);",
                                                SvgIcon { path_html: ICON_TRENDING, size: 13 }
                                                span { {if vi { "Xu hướng tìm kiếm" } else { "Popular Searches" }} }
                                            }
                                            div {
                                                class: "chip-row",
                                                style: "margin-bottom:0;",
                                                for pq in POPULAR_SEARCHES {
                                                    {
                                                        let pq_s = (*pq).to_string();
                                                        let mut run_p = run_multi_search.clone();
                                                        rsx! {
                                                            button {
                                                                key: "pop_{pq}",
                                                                class: "search-chip",
                                                                onclick: move |_| run_p(pq_s.clone()),
                                                                SvgIcon { path_html: ICON_SPARKLES, size: 12 }
                                                                span { "{pq}" }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                } else {
                                    {render_track_toolbar(table_filter, table_sort, filtered_search.len(), vi)}
                                    {render_track_table(&shown_search, &cur_track, is_playing(), true, false, Some(table_sort), vi, &favorite_ids(), queue, play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone())}
                                }
                            }
                        }

                        AppView::YouTube => {
                            let list = youtube_tracks();
                            let shown = filter_and_sort_tracks(&list, &table_filter(), table_sort());
                            rsx! {
                                div {
                                    class: "stream-banner-card",
                                    div {
                                        span {
                                            class: "stream-banner-tag",
                                            style: "color:#f87171;",
                                            SvgIcon { path_html: ICON_RADIO, size: 12 }
                                            span { "YOUTUBE AUDIO STREAM" }
                                        }
                                        h2 { style: "font-size:21px;font-weight:800;margin-top:4px;letter-spacing:-0.02em;", "YouTube Music" }
                                        p { style: "color:var(--text-muted);font-size:12px;margin-top:3px;", {if vi { "Phát trực tuyến hàng triệu bài hát & MV chuẩn gốc từ YouTube" } else { "Stream millions of official songs & music videos from YouTube" }} }
                                    }
                                    button {
                                        class: "stream-find-btn",
                                        onclick: move |_| nav_yt_find(AppView::Search),
                                        span { {if vi { "Tìm bài hát" } else { "Find Songs" }} }
                                        SvgIcon { path_html: ICON_ARROW_UP_RIGHT, size: 14 }
                                    }
                                }
                                div {
                                    class: "chip-row",
                                    for mood in ["Sơn Tùng M-TP", "V-Pop Hot Hits", "Lo-Fi Chill", "Alan Walker", "YOASOBI", "The Weeknd"] {
                                        button {
                                            key: "{mood}",
                                            class: "stream-quick-chip",
                                            onclick: move |_| {
                                                is_discovering.set(true);
                                                let q = mood.to_string();
                                                spawn(async move {
                                                    if let Ok(items) = sources::youtube::search_youtube(&q).await {
                                                        youtube_tracks.set(items.into_iter().take(20).map(search_result_to_track).collect());
                                                    }
                                                    is_discovering.set(false);
                                                });
                                            },
                                            span { style: "color:#f87171;display:flex;", SvgIcon { path_html: ICON_YOUTUBE, size: 13 } }
                                            span { "{mood}" }
                                        }
                                    }
                                }
                                {render_track_toolbar(table_filter, table_sort, list.len(), vi)}
                                {render_track_table(&shown, &cur_track, is_playing(), true, false, Some(table_sort), vi, &favorite_ids(), queue, play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone())}
                            }
                        }

                        AppView::SoundCloud => {
                            let list = soundcloud_tracks();
                            let shown = filter_and_sort_tracks(&list, &table_filter(), table_sort());
                            rsx! {
                                div {
                                    class: "stream-banner-card",
                                    div {
                                        span {
                                            class: "stream-banner-tag",
                                            style: "color:#fb923c;",
                                            SvgIcon { path_html: ICON_SOUNDCLOUD, size: 13 }
                                            span { "SOUNDCLOUD STREAM" }
                                        }
                                        h2 { style: "font-size:21px;font-weight:800;margin-top:4px;letter-spacing:-0.02em;", {if vi { "Khám phá SoundCloud" } else { "SoundCloud Discover" }} }
                                        p { style: "color:var(--text-muted);font-size:12px;margin-top:3px;", {if vi { "Remix, Indie, Underground & DJ Sets từ cộng đồng SoundCloud" } else { "Remix, Indie, Underground & DJ Sets from SoundCloud" }} }
                                    }
                                    button {
                                        class: "stream-find-btn",
                                        onclick: move |_| nav_sc_find(AppView::Search),
                                        span { {if vi { "Tìm bài hát" } else { "Find Songs" }} }
                                        SvgIcon { path_html: ICON_ARROW_UP_RIGHT, size: 14 }
                                    }
                                }
                                div {
                                    class: "chip-row",
                                    for mood in ["Lofi Chill Vietnam", "Deep House", "Indie Vietnam", "Trap Remix", "V-Pop Remix"] {
                                        button {
                                            key: "{mood}",
                                            class: "stream-quick-chip",
                                            onclick: move |_| {
                                                is_discovering.set(true);
                                                let q = mood.to_string();
                                                spawn(async move {
                                                    if let Ok(items) = sources::soundcloud::search_soundcloud(&q).await {
                                                        soundcloud_tracks.set(items.into_iter().take(20).map(search_result_to_track).collect());
                                                    }
                                                    is_discovering.set(false);
                                                });
                                            },
                                            span { style: "color:#fb923c;display:flex;", SvgIcon { path_html: ICON_SOUNDCLOUD, size: 13 } }
                                            span { "{mood}" }
                                        }
                                    }
                                }
                                if list.is_empty() {
                                    p { style: "color:var(--text-muted);padding:12px;", "Đang tải gợi ý SoundCloud..." }
                                } else {
                                    {render_track_toolbar(table_filter, table_sort, list.len(), vi)}
                                    {render_track_table(&shown, &cur_track, is_playing(), true, false, Some(table_sort), vi, &favorite_ids(), queue, play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone())}
                                }
                            }
                        }

                        AppView::Audius => {
                            let list = audius_tracks();
                            let shown = filter_and_sort_tracks(&list, &table_filter(), table_sort());
                            rsx! {
                                div {
                                    class: "stream-banner-card",
                                    div {
                                        span {
                                            class: "stream-banner-tag",
                                            style: "color:var(--accent);",
                                            SvgIcon { path_html: ICON_AUDIUS, size: 13 }
                                            span { "AUDIUS OPEN HI-FI (320KBPS)" }
                                        }
                                        h2 { style: "font-size:21px;font-weight:800;margin-top:4px;letter-spacing:-0.02em;", "Audius Studio (320K)" }
                                        p { style: "color:var(--text-muted);font-size:12px;margin-top:3px;", {if vi { "Streaming MP3 320kbps mở tức thì từ mạng lưới Audius" } else { "Instant 320kbps MP3 streaming powered by Audius" }} }
                                    }
                                    button {
                                        class: "stream-find-btn",
                                        onclick: move |_| nav_aud_find(AppView::Search),
                                        span { {if vi { "Tìm bài hát" } else { "Find Songs" }} }
                                        SvgIcon { path_html: ICON_ARROW_UP_RIGHT, size: 14 }
                                    }
                                }
                                div {
                                    class: "chip-row",
                                    for mood in ["EDM Festival", "Synthwave Retro", "Trap & Bass", "Lo-Fi Study Beats", "Future Bass", "Deep House 320K"] {
                                        button {
                                            key: "{mood}",
                                            class: "stream-quick-chip",
                                            onclick: move |_| {
                                                is_discovering.set(true);
                                                let q = mood.to_string();
                                                spawn(async move {
                                                    if let Ok(items) = sources::audius::search_audius(&q).await {
                                                        audius_tracks.set(items.into_iter().take(20).map(search_result_to_track).collect());
                                                    }
                                                    is_discovering.set(false);
                                                });
                                            },
                                            span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_AUDIUS, size: 13 } }
                                            span { "{mood}" }
                                        }
                                    }
                                }
                                if list.is_empty() {
                                    p { style: "color:var(--text-muted);padding:12px;", {if vi { "Đang tải nhạc 320K từ Audius..." } else { "Loading Audius 320K tracks..." }} }
                                } else {
                                    {render_track_toolbar(table_filter, table_sort, list.len(), vi)}
                                    {render_track_table(&shown, &cur_track, is_playing(), true, false, Some(table_sort), vi, &favorite_ids(), queue, play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone())}
                                }
                            }
                        }

                        AppView::Favorites => {
                            let list = favorites();
                            let shown = filter_and_sort_tracks(&list, &table_filter(), table_sort());
                            rsx! {
                                div {
                                    class: "section-header",
                                    style: "margin-top:0;",
                                    h2 { style: "font-size:20px;font-weight:700;", {if vi { format!("Bài hát yêu thích ({})", list.len()) } else { format!("Favorites ({})", list.len()) }} }
                                    button {
                                        class: "btn-primary-cta",
                                        onclick: {
                                            let mut p = play_track_now.clone();
                                            let l = list.clone();
                                            move |_| {
                                                if let Some(tr) = queue.write().set_queue_and_play(l.clone(), 0) {
                                                    p(tr);
                                                }
                                            }
                                        },
                                        SvgIcon { path_html: ICON_PLAY, size: 14 }
                                        span { {if vi { "Phát tất cả" } else { "Play All" }} }
                                    }
                                }
                                if list.is_empty() {
                                    p { style: "color:var(--text-muted);padding:12px;", {if vi { "Chưa có bài hát yêu thích trong SQLite." } else { "No favorite tracks yet." }} }
                                } else {
                                    {render_track_toolbar(table_filter, table_sort, list.len(), vi)}
                                    {render_track_table(&shown, &cur_track, is_playing(), true, false, Some(table_sort), vi, &favorite_ids(), queue, play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone())}
                                }
                            }
                        }

                        AppView::History => {
                            let list = history_tracks();
                            let shown = filter_and_sort_tracks(&list, &table_filter(), table_sort());
                            rsx! {
                                div {
                                    class: "section-header",
                                    style: "margin-top:0;",
                                    h2 { style: "font-size:20px;font-weight:700;", {if vi { format!("Lịch sử nghe gần đây ({})", list.len()) } else { format!("Listening History ({})", list.len()) }} }
                                    button {
                                        class: "btn-primary-cta",
                                        onclick: {
                                            let mut p = play_track_now.clone();
                                            let l = list.clone();
                                            move |_| {
                                                if let Some(tr) = queue.write().set_queue_and_play(l.clone(), 0) {
                                                    p(tr);
                                                }
                                            }
                                        },
                                        SvgIcon { path_html: ICON_PLAY, size: 14 }
                                        span { {if vi { "Phát tất cả" } else { "Play All" }} }
                                    }
                                }
                                {render_track_toolbar(table_filter, table_sort, list.len(), vi)}
                                {render_track_table(&shown, &cur_track, is_playing(), true, false, Some(table_sort), vi, &favorite_ids(), queue, play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone())}
                            }
                        }

                        AppView::Queue => {
                            let list = queue().tracks.clone();
                            rsx! {
                                h2 { style: "font-size:20px;font-weight:700;margin-bottom:14px;", {if vi { format!("Hàng đợi phát ({})", list.len()) } else { format!("Play Queue ({})", list.len()) }} }
                                {render_track_table(&list, &cur_track, is_playing(), true, false, Some(table_sort), vi, &favorite_ids(), queue, play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone())}
                            }
                        }

                        AppView::SpyJam => {
                            let srvs = spyjam_servers();
                            let active_srv = selected_server_id()
                                .as_deref()
                                .and_then(|id| srvs.iter().find(|s| s.id == id))
                                .or_else(|| srvs.first())
                                .cloned();
                            let active_ch = active_srv.as_ref().and_then(|s| {
                                selected_channel_id()
                                    .as_deref()
                                    .and_then(|cid| s.channels.iter().find(|c| c.id == cid))
                                    .or_else(|| s.channels.first())
                                    .cloned()
                            });
                            let svc_srv = svc.clone();
                            let svc_create = svc.clone();
                            let svc_chat = svc.clone();
                            let svc_voice = svc.clone();
                            let mut play_bot_cb = play_track_now.clone();
                            let srv_header_name = active_srv
                                .as_ref()
                                .map(|s| s.name.clone())
                                .unwrap_or_else(|| "Spy Jam".to_string());
                            let ch_header_name = active_ch
                                .as_ref()
                                .map(|c| c.name.clone())
                                .unwrap_or_else(|| "general".to_string());
                            let mic_btn_lbl = if voice_muted() { "Bật Mic" } else { "Tắt Mic" };

                            rsx! {
                                div {
                                    class: "spyjam-layout",

                                    // Column 1: Discord-style Server Icon Rail (64px)
                                    div {
                                        class: "spyjam-server-strip",
                                        for srv in srvs.iter() {
                                            {
                                                let is_srv_sel = active_srv.as_ref().map(|a| &a.id) == Some(&srv.id);
                                                let abbr: String = srv.name.split_whitespace().take(2).filter_map(|w| w.chars().next()).collect::<String>().to_uppercase();
                                                let abbr = if abbr.is_empty() { "SJ".to_string() } else { abbr };
                                                let sid = srv.id.clone();
                                                let cid = srv.channels.iter().find(|c| c.kind != "voice").or_else(|| srv.channels.first()).map(|c| c.id.clone());
                                                let s = svc_srv.clone();
                                                rsx! {
                                                    div {
                                                        key: "rail_{srv.id}",
                                                        class: if is_srv_sel { "srv-pill-wrap active" } else { "srv-pill-wrap" },
                                                        div { class: "srv-pill-indicator" }
                                                        button {
                                                            class: "srv-icon-btn",
                                                            title: "{srv.name}",
                                                            onclick: move |_| {
                                                                selected_server_id.set(Some(sid.clone()));
                                                                selected_channel_id.set(cid.clone());
                                                                if let Some(ref rt) = s.rt_handle {
                                                                    rt.set_active_server(sid.clone());
                                                                }
                                                                if let Some(ch_id) = cid.clone() {
                                                                    let cfg = s.cloud_cfg.clone();
                                                                    let sid_c = sid.clone();
                                                                    spawn(async move {
                                                                        if let Ok((_, _, msgs)) = fetch_channel_messages(cfg, sid_c, ch_id, 50).await {
                                                                            spyjam_messages.set(msgs);
                                                                        }
                                                                    });
                                                                }
                                                            },
                                                            "{abbr}"
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        button {
                                            class: "srv-add-btn",
                                            title: if vi { "Tạo máy chủ mới" } else { "Create Server" },
                                            onclick: move |_| show_create_server_input.set(!show_create_server_input()),
                                            SvgIcon { path_html: ICON_PLUS, size: 17 }
                                        }
                                        button {
                                            class: "ghost-icon-btn",
                                            title: if vi { "Làm mới danh sách" } else { "Refresh Servers" },
                                            onclick: {
                                                let cfg = svc.cloud_cfg.clone();
                                                move |_| {
                                                    let c = cfg.clone();
                                                    spawn(async move {
                                                        if let Ok(list) = fetch_cloud_servers(c).await {
                                                            spyjam_servers.set(list);
                                                        }
                                                    });
                                                }
                                            },
                                            SvgIcon { path_html: ICON_REFRESH, size: 14 }
                                        }
                                    }

                                    // Column 2: Channels & Bottom User Voice Footer (214px)
                                    div {
                                        class: "spyjam-channel-col",
                                        div {
                                            class: "spyjam-srv-header",
                                            span { class: "nav-item-label", "{srv_header_name}" }
                                            if rt_connected() {
                                                span { class: "emerald-dot" }
                                            }
                                        }
                                        if show_create_server_input() {
                                            div {
                                                style: "display:flex;gap:6px;padding:8px 10px;border-bottom:1px solid var(--border);",
                                                input {
                                                    class: "plain-input",
                                                    style: "height:28px;padding:0 8px;",
                                                    placeholder: "Tên server mới...",
                                                    value: "{new_server_name()}",
                                                    oninput: move |e| new_server_name.set(e.value()),
                                                }
                                                button {
                                                    class: "circle-play-btn",
                                                    style: "width:28px;height:28px;border-radius:8px;flex-shrink:0;",
                                                    onclick: move |_| {
                                                        let name = new_server_name().trim().to_string();
                                                        if name.is_empty() { return; }
                                                        new_server_name.set(String::new());
                                                        show_create_server_input.set(false);
                                                        let s = svc_create.clone();
                                                        spawn(async move {
                                                            match create_cloud_server(s.cloud_cfg.clone(), s.user_id.clone(), name).await {
                                                                Ok(created) => {
                                                                    let sid = created.id.clone();
                                                                    let cid = created.channels.first().map(|c| c.id.clone());
                                                                    spyjam_servers.write().insert(0, created);
                                                                    selected_server_id.set(Some(sid.clone()));
                                                                    selected_channel_id.set(cid);
                                                                    if let Some(ref rt) = s.rt_handle {
                                                                        rt.set_active_server(sid);
                                                                    }
                                                                }
                                                                Err(err) => spyjam_notice.set(err),
                                                            }
                                                        });
                                                    },
                                                    SvgIcon { path_html: ICON_CHECK, size: 13 }
                                                }
                                            }
                                        }
                                        div {
                                            style: "flex:1;overflow-y:auto;padding:8px 10px;display:flex;flex-direction:column;gap:3px;",
                                            if let Some(ref srv) = active_srv {
                                                div { class: "nav-group-row", style: "padding:6px 4px 2px;", {if vi { "KÊNH CHAT" } else { "TEXT CHANNELS" }} }
                                                for ch in srv.channels.iter().filter(|c| c.kind != "voice") {
                                                    button {
                                                        key: "{ch.id}",
                                                        class: if active_ch.as_ref().map(|a| &a.id) == Some(&ch.id) { "nav-item active" } else { "nav-item" },
                                                        onclick: {
                                                            let sid = srv.id.clone();
                                                            let cid = ch.id.clone();
                                                            let cfg = svc.cloud_cfg.clone();
                                                            move |_| {
                                                                selected_channel_id.set(Some(cid.clone()));
                                                                let c = cfg.clone();
                                                                let sid_c = sid.clone();
                                                                let cid_c = cid.clone();
                                                                spawn(async move {
                                                                    if let Ok((_, _, msgs)) = fetch_channel_messages(c, sid_c, cid_c, 50).await {
                                                                        spyjam_messages.set(msgs);
                                                                    }
                                                                });
                                                            }
                                                        },
                                                        div {
                                                            class: "nav-item-left",
                                                            SvgIcon { path_html: ICON_HASH, size: 13 }
                                                            span { class: "nav-item-label", "{ch.name}" }
                                                        }
                                                    }
                                                }
                                                div { class: "nav-group-row", style: "padding:10px 4px 2px;", {if vi { "PHÒNG THOẠI (LIVEKIT)" } else { "VOICE ROOMS" }} }
                                                for ch in srv.channels.iter().filter(|c| c.kind == "voice") {
                                                    button {
                                                        key: "{ch.id}",
                                                        class: if active_voice().as_ref().map(|v| &v.1) == Some(&ch.id) { "nav-item active" } else { "nav-item" },
                                                        onclick: {
                                                            let sid = srv.id.clone();
                                                            let cid = ch.id.clone();
                                                            let cname = ch.name.clone();
                                                            let s = svc_voice.clone();
                                                            let dname_now = profile_name();
                                                            move |_| {
                                                                let room = format!("spytify_{sid}_{cid}");
                                                                active_voice.set(Some((sid.clone(), cid.clone(), cname.clone())));
                                                                if let Some(ref rt) = s.rt_handle {
                                                                    rt.set_voice_state(sid.clone(), cid.clone(), voice_muted());
                                                                }
                                                                if !s.cloud_cfg.is_livekit_ready() {
                                                                    livekit_status.set("Thiếu LIVEKIT_API_SECRET".to_string());
                                                                    return;
                                                                }
                                                                match create_livekit_token(
                                                                    &s.cloud_cfg.livekit_api_key,
                                                                    &s.cloud_cfg.livekit_api_secret,
                                                                    &room,
                                                                    &s.user_id,
                                                                    &dname_now,
                                                                    3600,
                                                                ) {
                                                                    Ok(tok) => {
                                                                        livekit_status.set("Đang xác thực SFU...".to_string());
                                                                        let ws = s.cloud_cfg.livekit_url.clone();
                                                                        spawn(async move {
                                                                            match validate_livekit_session(&ws, &tok).await {
                                                                                Ok(msg) => livekit_status.set(format!("{msg} • {room}")),
                                                                                Err(e) => livekit_status.set(e),
                                                                            }
                                                                        });
                                                                    }
                                                                    Err(e) => livekit_status.set(e),
                                                                }
                                                            }
                                                        },
                                                        div {
                                                            class: "nav-item-left",
                                                            span { style: "color:var(--emerald);display:flex;", SvgIcon { path_html: ICON_MIC, size: 13 } }
                                                            span { class: "nav-item-label", "{ch.name}" }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        div {
                                            class: "spyjam-user-footer",
                                            div {
                                                style: "display:flex;align-items:center;gap:8px;min-width:0;",
                                                if let Some(ref av_src) = effective_avatar_src {
                                                    img { class: "user-avatar-img", style: "width:26px;height:26px;", src: "{av_src}" }
                                                } else {
                                                    span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_USER, size: 15 } }
                                                }
                                                div {
                                                    class: "track-meta",
                                                    div { style: "font-size:11px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{profile_name()}" }
                                                    div { style: "font-size:10px;color:var(--text-muted);", "{svc.user_label}" }
                                                }
                                            }
                                            button {
                                                class: if voice_muted() { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                                                style: "width:26px;height:26px;",
                                                title: "{mic_btn_lbl}",
                                                onclick: {
                                                    let rt = svc.rt_handle.clone();
                                                    move |_| {
                                                        let next = !voice_muted();
                                                        voice_muted.set(next);
                                                        if let (Some((sid, cid, _)), Some(ref r)) = (active_voice(), &rt) {
                                                            r.set_voice_state(sid, cid, next);
                                                        }
                                                    }
                                                },
                                                SvgIcon { path_html: if voice_muted() { ICON_MIC_OFF } else { ICON_MIC }, size: 13 }
                                            }
                                        }
                                    }

                                    div {
                                        class: "spyjam-center",
                                        div {
                                            class: "spyjam-chat-header",
                                            div {
                                                style: "display:flex;align-items:center;gap:8px;font-weight:700;",
                                                span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_HASH, size: 16 } }
                                                span { "{ch_header_name}" }
                                            }
                                            div {
                                                style: "display:flex;align-items:center;gap:6px;font-size:11px;color:var(--text-muted);",
                                                span { class: if rt_connected() { "emerald-dot" } else { "pulse-dot" } }
                                                span { "{rt_status()}" }
                                            }
                                        }
                                        if !spyjam_notice().is_empty() {
                                            div {
                                                style: "padding:6px 16px;font-size:11px;color:var(--text-secondary);background:rgba(255,255,255,0.02);border-bottom:1px solid var(--border);",
                                                "{spyjam_notice()}"
                                            }
                                        }
                                        div {
                                            class: "spyjam-messages",
                                            if spyjam_messages().is_empty() {
                                                p {
                                                    style: "color:var(--text-muted);font-size:12px;",
                                                    "Chưa có tin nhắn. Gõ lời chào hoặc `/play tên bài hát` để gọi Rust Music Bot!"
                                                }
                                            }
                                            for m in spyjam_messages().iter() {
                                                {
                                                    let sender_style = if m.sender_id == "usr_music_bot" {
                                                        "font-weight:700;color:var(--emerald);"
                                                    } else if m.sender_id == svc.user_id {
                                                        "font-weight:700;color:var(--accent);"
                                                    } else {
                                                        "font-weight:700;color:#fff;"
                                                    };
                                                    let sender_name = if m.sender_display_name.is_empty() {
                                                        m.sender_username.clone()
                                                    } else {
                                                        m.sender_display_name.clone()
                                                    };
                                                    rsx! {
                                                        div {
                                                            key: "{m.id}",
                                                            class: "spyjam-msg-item",
                                                            div {
                                                                class: "spyjam-msg-head",
                                                                span { style: "{sender_style}", "{sender_name}" }
                                                                span { style: "font-size:10px;color:var(--text-muted);", "@{m.sender_username}" }
                                                            }
                                                            p { style: "color:#d4d4d8;font-size:12.5px;", "{m.content}" }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        div {
                                            class: "spyjam-chat-input-bar",
                                            input {
                                                class: "plain-input",
                                                placeholder: "Nhắn vào kênh hoặc gõ `/play tên bài hát`...",
                                                value: "{spyjam_draft()}",
                                                oninput: move |e| spyjam_draft.set(e.value()),
                                                onkeydown: {
                                                    let s = svc_chat.clone();
                                                    let mut pb = play_bot_cb.clone();
                                                    move |e: KeyboardEvent| {
                                                        if e.key() == Key::Enter {
                                                            send_spyjam_msg(&s, selected_server_id(), selected_channel_id(), spyjam_draft, spyjam_messages, spyjam_notice, &mut pb);
                                                        }
                                                    }
                                                }
                                            }
                                            button {
                                                class: "spyjam-send-btn",
                                                onclick: move |_| {
                                                    send_spyjam_msg(&svc_chat, selected_server_id(), selected_channel_id(), spyjam_draft, spyjam_messages, spyjam_notice, &mut play_bot_cb);
                                                },
                                                SvgIcon { path_html: ICON_SEND, size: 14 }
                                            }
                                        }
                                    }

                                    div {
                                        class: "spyjam-rail-right",
                                        if let Some((ref vsid, _, ref cname)) = active_voice() {
                                            div {
                                                class: "voice-card",
                                                div {
                                                    style: "display:flex;align-items:center;gap:6px;color:var(--emerald);font-weight:700;font-size:12px;",
                                                    SvgIcon { path_html: ICON_MIC, size: 13 }
                                                    span { "{cname}" }
                                                }
                                                div { style: "font-size:10px;color:var(--text-muted);", "{livekit_status()}" }
                                                div {
                                                    style: "display:flex;gap:6px;margin-top:4px;",
                                                    button {
                                                        class: "btn-secondary-pill",
                                                        style: "padding:5px 10px;font-size:11px;",
                                                        onclick: {
                                                            let rt = svc.rt_handle.clone();
                                                            move |_| {
                                                                let next = !voice_muted();
                                                                voice_muted.set(next);
                                                                if let (Some((sid, cid, _)), Some(ref r)) = (active_voice(), &rt) {
                                                                    r.set_voice_state(sid, cid, next);
                                                                }
                                                            }
                                                        },
                                                        SvgIcon { path_html: if voice_muted() { ICON_MIC_OFF } else { ICON_MIC }, size: 12 }
                                                        span { "{mic_btn_lbl}" }
                                                    }
                                                    button {
                                                        class: "btn-secondary-pill",
                                                        style: "padding:5px 9px;color:#ef4444;",
                                                        onclick: {
                                                            let rt = svc.rt_handle.clone();
                                                            let sid_leave = vsid.clone();
                                                            move |_| {
                                                                if let Some(ref r) = rt {
                                                                    r.leave_voice(sid_leave.clone());
                                                                }
                                                                active_voice.set(None);
                                                                voice_muted.set(false);
                                                            }
                                                        },
                                                        SvgIcon { path_html: ICON_PHONE_OFF, size: 12 }
                                                    }
                                                }
                                            }
                                        } else {
                                            div {
                                                class: "user-pill",
                                                style: "border-radius:10px;padding:10px;height:auto;flex-direction:column;align-items:flex-start;gap:4px;",
                                                span { style: "font-size:10px;color:var(--text-muted);", "LIVEKIT VOICE" }
                                                span { style: "font-size:11px;color:var(--text-secondary);", "{livekit_status()}" }
                                            }
                                        }

                                        div {
                                            style: "display:flex;align-items:center;gap:6px;margin-top:6px;font-size:10px;color:var(--text-muted);font-weight:700;",
                                            SvgIcon { path_html: ICON_USERS, size: 13 }
                                            span { "TRỰC TUYẾN ({online_peers().len()})" }
                                        }
                                        div {
                                            style: "flex:1;overflow-y:auto;display:flex;flex-direction:column;gap:8px;",
                                            if online_peers().is_empty() {
                                                p { style: "font-size:11px;color:var(--text-muted);", "Chưa có thành viên khác online." }
                                            }
                                            for p in online_peers().values() {
                                                div {
                                                    key: "{p.id}",
                                                    style: "display:flex;flex-direction:column;gap:2px;",
                                                    div {
                                                        style: "display:flex;align-items:center;gap:6px;font-size:12px;font-weight:600;",
                                                        span { class: "emerald-dot" }
                                                        span { "{p.display_name}" }
                                                    }
                                                    if let Some(ref tr_name) = p.listening {
                                                        span { style: "font-size:10px;color:var(--accent);", "♪ {tr_name}" }
                                                    } else {
                                                        span { style: "font-size:10px;color:var(--text-muted);", "@{p.username}" }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Slide-in Queue Drawer (with Shuffle / Repeat / Remove / Clear)
                if show_queue_drawer() {
                    aside {
                        class: "side-drawer",
                        div {
                            class: "drawer-head",
                            div {
                                style: "display:flex;align-items:center;gap:8px;",
                                span { "Hàng đợi phát ({queue().tracks.len()})" }
                            }
                            div {
                                style: "display:flex;align-items:center;gap:6px;",
                                button {
                                    class: if queue().is_shuffle { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                                    style: "width:26px;height:26px;",
                                    title: "Trộn bài",
                                    onclick: move |_| {
                                        let mut q = queue.write();
                                        q.is_shuffle = !q.is_shuffle;
                                    },
                                    SvgIcon { path_html: ICON_SHUFFLE, size: 13 }
                                }
                                button {
                                    class: if queue().repeat_mode != RepeatMode::Off { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                                    style: "width:26px;height:26px;",
                                    title: "Lặp lại",
                                    onclick: move |_| {
                                        let mut q = queue.write();
                                        q.repeat_mode = q.repeat_mode.cycle();
                                    },
                                    SvgIcon { path_html: ICON_REPEAT, size: 13 }
                                }
                                button {
                                    class: "ghost-icon-btn",
                                    style: "width:26px;height:26px;color:#fb7185;",
                                    title: if vi { "Xóa hàng đợi" } else { "Clear Queue" },
                                    onclick: move |_| queue.write().clear(),
                                    SvgIcon { path_html: ICON_TRASH, size: 13 }
                                }
                                button {
                                    class: "ghost-icon-btn",
                                    style: "width:26px;height:26px;",
                                    onclick: move |_| show_queue_drawer.set(false),
                                    SvgIcon { path_html: ICON_CLOSE, size: 15 }
                                }
                            }
                        }
                        div {
                            class: "drawer-body",
                            if queue().tracks.is_empty() {
                                p { style: "color:var(--text-muted);font-size:12px;", {if vi { "Hàng đợi đang trống." } else { "Queue is empty." }} }
                            } else {
                                {
                                    let q_tracks = queue().tracks.clone();
                                    rsx! {
                                        for (idx, tr) in q_tracks.iter().enumerate() {
                                            {
                                                let is_active = cur_track.as_ref().map(|c| c.id == tr.id).unwrap_or(false);
                                                let list_click = q_tracks.clone();
                                                let mut play_fn = play_track_now.clone();
                                                rsx! {
                                                    div {
                                                        key: "q_{tr.id}_{idx}",
                                                        class: if is_active { "track-row active" } else { "track-row" },
                                                        button {
                                                            class: "track-row-main",
                                                            onclick: move |_| {
                                                                if let Some(picked) = queue.write().set_queue_and_play(list_click.clone(), idx) {
                                                                    play_fn(picked);
                                                                }
                                                            },
                                                            if is_active && is_playing() {
                                                                div { class: "eq-bars", span {} span {} span {} }
                                                            } else {
                                                                span { class: "track-idx", "{idx + 1}" }
                                                            }
                                                            div {
                                                                class: "track-cover",
                                                                if let Some(ref cov) = tr.cover_art {
                                                                    img { src: "{cov}" }
                                                                } else {
                                                                    SvgIcon { path_html: ICON_MUSIC, size: 14 }
                                                                }
                                                            }
                                                            div {
                                                                class: "track-meta",
                                                                div { class: "track-title", "{tr.title}" }
                                                                div { class: "track-artist", "{tr.artist}" }
                                                            }
                                                        }
                                                        button {
                                                            class: "ghost-icon-btn",
                                                            style: "width:24px;height:24px;color:#fb7185;",
                                                            title: if vi { "Xóa khỏi hàng đợi" } else { "Remove" },
                                                            onclick: move |_| queue.write().remove_at(idx),
                                                            SvgIcon { path_html: ICON_CLOSE, size: 12 }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Fullscreen Karaoke Studio Overlay (KaraokeModal.tsx parity)
                if show_lyrics_drawer() {
                    div {
                        class: "karaoke-overlay",
                        if let Some(ref cov) = cur_track.as_ref().and_then(|t| t.cover_art.clone()) {
                            img { class: "karaoke-bg", src: "{cov}" }
                        }
                        div { class: "karaoke-scrim" }
                        div {
                            class: "karaoke-head",
                            div {
                                style: "display:flex;align-items:center;gap:12px;min-width:0;",
                                div {
                                    class: "player-art",
                                    style: "width:44px;height:44px;",
                                    if let Some(ref cov) = cur_track.as_ref().and_then(|t| t.cover_art.clone()) {
                                        img { src: "{cov}" }
                                    } else {
                                        SvgIcon { path_html: ICON_MIC2, size: 18 }
                                    }
                                }
                                div {
                                    class: "track-meta",
                                    div { style: "font-size:15px;font-weight:700;", {cur_track.as_ref().map(|t| t.title.clone()).unwrap_or_else(|| "Karaoke Studio".to_string())} }
                                    div { style: "font-size:12px;color:#a1a1aa;", {cur_track.as_ref().map(|t| t.artist.clone()).unwrap_or_else(|| "Spytify • Synced Lyrics".to_string())} }
                                }
                            }
                            div {
                                style: "display:flex;align-items:center;gap:6px;flex-wrap:wrap;",
                                button {
                                    class: "btn-secondary-pill",
                                    style: "padding:5px 10px;font-size:11px;",
                                    onclick: move |_| lyric_offset.set(lyric_offset() - 0.5),
                                    "-0.5s"
                                }
                                span { style: "font-size:11px;font-family:ui-monospace,Consolas,monospace;color:var(--accent);min-width:44px;text-align:center;", "{lyric_offset():+.1}s" }
                                button {
                                    class: "btn-secondary-pill",
                                    style: "padding:5px 10px;font-size:11px;",
                                    onclick: move |_| lyric_offset.set(lyric_offset() + 0.5),
                                    "+0.5s"
                                }
                                if lyric_offset().abs() > 0.05 {
                                    button {
                                        class: "btn-secondary-pill",
                                        style: "padding:5px 10px;font-size:11px;",
                                        onclick: move |_| lyric_offset.set(0.0),
                                        "0s"
                                    }
                                }
                                button {
                                    class: "ghost-icon-btn",
                                    title: if vi { "Tải lại lời bài hát" } else { "Refetch Lyrics" },
                                    onclick: move |_| {
                                        if let Some(tr) = current_track() {
                                            is_loading_lyrics.set(true);
                                            let t_n = tr.title.clone();
                                            let a_n = tr.artist.clone();
                                            spawn(async move {
                                                match fetch_lyrics_native(&t_n, &a_n).await {
                                                    Ok(lines) => {
                                                        lyrics_status.set(String::new());
                                                        lyrics_lines.set(lines);
                                                    }
                                                    Err(e) => lyrics_status.set(e),
                                                }
                                                is_loading_lyrics.set(false);
                                            });
                                        }
                                    },
                                    SvgIcon { path_html: ICON_REFRESH, size: 14 }
                                }
                                button {
                                    class: "ghost-icon-btn",
                                    onclick: move |_| show_lyrics_drawer.set(false),
                                    SvgIcon { path_html: ICON_CLOSE, size: 16 }
                                }
                            }
                        }

                        div {
                            class: "karaoke-body",
                            if is_loading_lyrics() {
                                p { style: "color:#a1a1aa;font-size:15px;margin-top:40px;", "Đang tải lời bài hát đồng bộ..." }
                            } else if lyrics_lines().is_empty() {
                                p { style: "color:#a1a1aa;font-size:15px;margin-top:40px;", "{lyrics_status()}" }
                            } else {
                                {
                                    let lines = lyrics_lines();
                                    let ct = current_time() + lyric_offset();
                                    let active_line_idx = lines
                                        .iter()
                                        .rposition(|l| l.time_secs <= ct + 0.25);
                                    rsx! {
                                        for (i, ln) in lines.iter().enumerate() {
                                            {
                                                let t_seek = ln.time_secs;
                                                rsx! {
                                                    button {
                                                        key: "kar_{i}",
                                                        class: if active_line_idx == Some(i) { "karaoke-line active" } else { "karaoke-line" },
                                                        onclick: move |_| {
                                                            let _ = document::eval(&format!(
                                                                "window.__spytifyPlayer && window.__spytifyPlayer.seek({t_seek});"
                                                            ));
                                                        },
                                                        "{ln.text}"
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        div {
                            class: "karaoke-footer",
                            span { class: "time-label", "{format_duration(cur_pos)}" }
                            div {
                                class: "transport-row",
                                button {
                                    class: "ghost-icon-btn",
                                    onclick: handle_prev.clone(),
                                    SvgIcon { path_html: ICON_SKIP_BACK, size: 17 }
                                }
                                button {
                                    class: "circle-play-btn",
                                    onclick: handle_toggle_play.clone(),
                                    SvgIcon { path_html: if is_playing() { ICON_PAUSE } else { ICON_PLAY }, size: 17 }
                                }
                                button {
                                    class: "ghost-icon-btn",
                                    onclick: handle_next.clone(),
                                    SvgIcon { path_html: ICON_SKIP_FORWARD, size: 17 }
                                }
                            }
                            span { class: "time-label", style: "text-align:right;", "{format_duration(duration())}" }
                        }
                    }
                }
            }

            // Live YouTube MV 4-Corner PiP Header Pill
            if show_mv_pip() {
                {
                    let mv_bar_class = format!("mv-pip-bar mv-pos-{}", mv_corner());
                    let cur_c = mv_corner();
                    rsx! {
                        div {
                            class: "{mv_bar_class}",
                            span {
                                class: "mv-pip-title",
                                {cur_track.as_ref().map(|t| format!("MV • {}", t.title)).unwrap_or_else(|| "YouTube MV".to_string())}
                            }
                            div {
                                style: "display:flex;align-items:center;gap:2px;flex-shrink:0;",
                                for (cid, arrow) in [("tl", "↖"), ("tr", "↗"), ("bl", "↙"), ("br", "↘")] {
                                    button {
                                        key: "snap_{cid}",
                                        class: if cur_c == cid { "mv-snap-btn active" } else { "mv-snap-btn" },
                                        onclick: move |_| {
                                            mv_corner.set(cid);
                                            let js = format!(
                                                "window.__spytifyPlayer && window.__spytifyPlayer.setMvCorner(\"{cid}\");"
                                            );
                                            let _ = document::eval(&js);
                                        },
                                        "{arrow}"
                                    }
                                }
                                button {
                                    class: "ghost-icon-btn",
                                    style: "width:22px;height:22px;",
                                    onclick: move |_| {
                                        show_mv_pip.set(false);
                                        let _ = document::eval("window.__spytifyPlayer && window.__spytifyPlayer.setMvVisible(false);");
                                    },
                                    SvgIcon { path_html: ICON_CLOSE, size: 13 }
                                }
                            }
                        }
                    }
                }
            }

            // Full Equalizer & Audio FX Modal (EqualizerModal.tsx parity)
            if show_eq_modal() {
                {
                    let svc_vis = svc.clone();
                    let cur_gains = eq_gains();
                    let cur_rate = playback_rate();
                    rsx! {
                        div {
                            class: "eq-modal-backdrop",
                            onclick: move |_| show_eq_modal.set(false),
                            div {
                                class: "eq-modal",
                                onclick: move |e| e.stop_propagation(),
                                div {
                                    style: "display:flex;align-items:center;justify-content:space-between;",
                                    div {
                                        style: "display:flex;align-items:center;gap:8px;font-weight:700;font-size:15px;",
                                        span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_SLIDERS, size: 17 } }
                                        span { {if vi { "Bộ chỉnh âm & Hiệu ứng (Equalizer FX)" } else { "Equalizer & Audio FX" }} }
                                    }
                                    div {
                                        style: "display:flex;align-items:center;gap:6px;",
                                        button {
                                            class: "ghost-icon-btn",
                                            title: if vi { "Đặt lại Flat 1.0x" } else { "Reset Flat 1.0x" },
                                            onclick: move |_| {
                                                eq_preset.set("flat".to_string());
                                                eq_gains.set([0.0; 5]);
                                                playback_rate.set(1.0);
                                                let _ = document::eval(
                                                    "window.__spytifyPlayer && window.__spytifyPlayer.setEqGains([0,0,0,0,0]); window.__spytifyPlayer && window.__spytifyPlayer.setPlaybackRate(1.0);"
                                                );
                                            },
                                            SvgIcon { path_html: ICON_ROTATE_CCW, size: 14 }
                                        }
                                        button {
                                            class: "ghost-icon-btn",
                                            onclick: move |_| show_eq_modal.set(false),
                                            SvgIcon { path_html: ICON_CLOSE, size: 15 }
                                        }
                                    }
                                }

                                // EQ Presets
                                div {
                                    class: "chip-row",
                                    style: "margin-bottom:0;",
                                    for (pid, plabel, pgains) in EQ_PRESETS {
                                        {
                                            let is_p = eq_preset() == *pid;
                                            let pid_s = (*pid).to_string();
                                            let g_arr = *pgains;
                                            rsx! {
                                                button {
                                                    key: "{pid}",
                                                    class: if is_p { "btn-secondary-pill active" } else { "btn-secondary-pill" },
                                                    style: "padding:5px 11px;font-size:11px;",
                                                    onclick: move |_| {
                                                        eq_preset.set(pid_s.clone());
                                                        eq_gains.set(g_arr);
                                                        let js = format!(
                                                            "window.__spytifyPlayer && window.__spytifyPlayer.setEqGains([{:.1},{:.1},{:.1},{:.1},{:.1}]);",
                                                            g_arr[0], g_arr[1], g_arr[2], g_arr[3], g_arr[4]
                                                        );
                                                        let _ = document::eval(&js);
                                                    },
                                                    "{plabel}"
                                                }
                                            }
                                        }
                                    }
                                }

                                // 5-Band Equalizer Sliders
                                div {
                                    class: "eq-band-grid",
                                    for idx in 0..5usize {
                                        {
                                            let band_lbl = EQ_BAND_LABELS[idx];
                                            let val_db = cur_gains[idx];
                                            rsx! {
                                                div {
                                                    key: "band_{idx}",
                                                    class: "eq-band-col",
                                                    span { style: "font-size:11px;font-weight:700;color:var(--accent);", "{val_db:+.0} dB" }
                                                    input {
                                                        r#type: "range",
                                                        class: "eq-slider-track",
                                                        min: "-12",
                                                        max: "12",
                                                        step: "0.5",
                                                        value: "{val_db}",
                                                        oninput: move |e| {
                                                            if let Ok(v) = e.value().parse::<f32>() {
                                                                eq_preset.set("custom".to_string());
                                                                let mut g = eq_gains();
                                                                g[idx] = v.clamp(-12.0, 12.0);
                                                                eq_gains.set(g);
                                                                let js = format!(
                                                                    "window.__spytifyPlayer && window.__spytifyPlayer.setEqGains([{:.1},{:.1},{:.1},{:.1},{:.1}]);",
                                                                    g[0], g[1], g[2], g[3], g[4]
                                                                );
                                                                let _ = document::eval(&js);
                                                            }
                                                        }
                                                    }
                                                    span { style: "font-size:10px;font-family:ui-monospace,Consolas,monospace;color:var(--text-muted);", "{band_lbl}" }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Audio Speed / Nightcore / Slowed + Visualizer
                                div {
                                    class: "eq-fx-row",
                                    div {
                                        style: "display:flex;align-items:center;gap:6px;flex-wrap:wrap;",
                                        for (rate, fx_lbl) in [(0.85f32, "0.85x Slowed"), (1.0f32, "1.0x Normal"), (1.15f32, "1.15x Fast"), (1.22f32, "1.22x Nightcore")] {
                                            {
                                                let is_r = (cur_rate - rate).abs() < 0.02;
                                                rsx! {
                                                    button {
                                                        key: "{fx_lbl}",
                                                        class: if is_r { "btn-secondary-pill active" } else { "btn-secondary-pill" },
                                                        style: "padding:5px 9px;font-size:11px;",
                                                        onclick: move |_| {
                                                            playback_rate.set(rate);
                                                            let _ = document::eval(&format!(
                                                                "window.__spytifyPlayer && window.__spytifyPlayer.setPlaybackRate({rate});"
                                                            ));
                                                        },
                                                        "{fx_lbl}"
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    button {
                                        class: if show_visualizer() { "btn-secondary-pill active" } else { "btn-secondary-pill" },
                                        style: "padding:5px 10px;font-size:11px;",
                                        onclick: move |_| {
                                            let next = !show_visualizer();
                                            show_visualizer.set(next);
                                            if let Some(ref db) = svc_vis.db {
                                                let _ = db.kv_set("ferrum_prefs", "ferrum_visualizer", if next { "1" } else { "0" });
                                            }
                                        },
                                        SvgIcon { path_html: ICON_ACTIVITY, size: 13 }
                                        span { {if vi { "Visualizer" } else { "Visualizer" }} }
                                    }
                                }

                                // Sleep Timer
                                div {
                                    class: "eq-fx-row",
                                    div {
                                        style: "display:flex;align-items:center;gap:6px;font-size:12px;font-weight:700;",
                                        SvgIcon { path_html: ICON_CLOCK, size: 14 }
                                        span { {if vi { "Hẹn giờ tắt nhạc:" } else { "Sleep Timer:" }} }
                                    }
                                    div {
                                        style: "display:flex;gap:6px;flex-wrap:wrap;",
                                        for mins in [15u64, 30, 45, 60] {
                                            button {
                                                key: "{mins}",
                                                class: "btn-secondary-pill",
                                                style: "padding:4px 10px;font-size:11px;",
                                                onclick: move |_| {
                                                    sleep_timer_end_ms.set(Some(now_millis() + mins * 60_000));
                                                    show_eq_modal.set(false);
                                                    status_note.set(format!("Đã hẹn giờ tắt nhạc sau {mins} phút."));
                                                },
                                                "{mins}m"
                                            }
                                        }
                                        if sleep_timer_end_ms().is_some() {
                                            button {
                                                class: "btn-secondary-pill",
                                                style: "padding:4px 10px;font-size:11px;color:#fb7185;",
                                                onclick: move |_| sleep_timer_end_ms.set(None),
                                                {if vi { "Hủy" } else { "Cancel" }}
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── Bottom PlayerBar (PlayerBar.tsx 100%) ───────────────
            if is_player_minimized() {
                {
                    let disc_style = if is_playing() { "color:var(--accent);display:flex;" } else { "color:#666677;display:flex;" };
                    let disc_class = if is_playing() { "disc-spin" } else { "" };
                    let mini_label = cur_track
                        .as_ref()
                        .map(|t| format!("{} — {}", t.title, t.artist))
                        .unwrap_or_else(|| if vi { "Chưa phát bài hát".to_string() } else { "No track playing".to_string() });
                    rsx! {
                        footer {
                            class: "playerbar minimized",
                            onclick: move |_| is_player_minimized.set(false),
                            div {
                                style: "display:flex;align-items:center;gap:8px;min-width:0;flex:1;",
                                span {
                                    class: "{disc_class}",
                                    style: "{disc_style}",
                                    SvgIcon { path_html: ICON_DISC, size: 14 }
                                }
                                span {
                                    style: "font-size:12px;font-weight:500;color:#d4d4d8;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;",
                                    "{mini_label}"
                                }
                            }
                            div {
                                style: "display:flex;align-items:center;gap:6px;font-size:11px;color:#a1a1aa;flex-shrink:0;",
                                span { {if vi { "Mở trình phát" } else { "Expand" }} }
                                SvgIcon { path_html: ICON_CHEVRON_UP, size: 14 }
                            }
                        }
                    }
                }
            } else {
                {
                let is_compact_bar = cur_view == AppView::SpyJam;
                let player_bar_class = if is_compact_bar { "playerbar compact" } else { "playerbar" };
                let yt_pill_class = if show_mv_pip() { "yt-stream-pill active" } else { "yt-stream-pill" };
                let shuf_class = if queue().is_shuffle { "transport-icon-btn active" } else { "transport-icon-btn" };
                let rep_class = if queue().repeat_mode != RepeatMode::Off { "transport-icon-btn active" } else { "transport-icon-btn" };
                let is_rep_one = queue().repeat_mode == RepeatMode::One;
                let handle_seek_compact = handle_seek.clone();
                let handle_prev_pb = handle_prev.clone();
                let handle_toggle_pb = handle_toggle_play.clone();
                let handle_next_pb = handle_next.clone();
                let handle_seek_full = handle_seek.clone();
                rsx! {
                    footer {
                        class: "{player_bar_class}",
                        if is_compact_bar {
                            div {
                                class: "compact-top-seek",
                                div {
                                    class: "compact-top-seek-fill",
                                    style: "width:{seek_pct}%;",
                                }
                                input {
                                    r#type: "range",
                                    class: "range-input-overlay",
                                    min: "0",
                                    max: "{cur_dur}",
                                    value: "{cur_pos}",
                                    oninput: handle_seek_compact,
                                }
                            }
                        } else if show_visualizer() && is_playing() {
                            div {
                                class: "player-vis-strip",
                                for bar_i in 0..24usize {
                                    div { key: "vis_{bar_i}", class: "player-vis-bar" }
                                }
                            }
                        }
                        div {
                            class: "player-left",
                            div {
                                class: "player-art",
                                if let Some(ref cov) = cur_track.as_ref().and_then(|t| t.cover_art.clone()) {
                                    img { src: "{cov}" }
                                } else {
                                    SvgIcon { path_html: ICON_MUSIC, size: 18 }
                                }
                            }
                            div {
                                class: "track-meta",
                                div {
                                    class: "track-title",
                                    {cur_track.as_ref().map(|t| t.title.clone()).unwrap_or_else(|| "Chưa phát bài hát".to_string())}
                                }
                                div {
                                    class: "track-artist",
                                    {cur_track.as_ref().map(|t| t.artist.clone()).unwrap_or_else(|| "Spytify • Ready".to_string())}
                                }
                            }
                            if let Some(ref tr) = cur_track {
                                {
                                    let is_fav = favorite_ids().contains(&tr.id);
                                    let mut fav_fn = toggle_favorite.clone();
                                    let mut alb_fn = open_add_to_album.clone();
                                    let tr_c = tr.clone();
                                    let tr_a = tr.clone();
                                    rsx! {
                                        button {
                                            class: if is_fav { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                                            onclick: move |_| fav_fn(tr_c.clone()),
                                            SvgIcon { path_html: if is_fav { ICON_HEART_FILLED } else { ICON_HEART }, size: 15 }
                                        }
                                        button {
                                            class: "ghost-icon-btn",
                                            title: "Thêm vào Album",
                                            onclick: move |_| alb_fn(tr_a.clone()),
                                            SvgIcon { path_html: ICON_FOLDER_PLUS, size: 15 }
                                        }
                                    }
                                }
                            }
                        }

                        div {
                            class: "player-center",
                            div {
                                class: "transport-row",
                                button {
                                    class: "{shuf_class}",
                                    title: "Trộn bài",
                                    onclick: move |_| {
                                        let mut q = queue.write();
                                        q.is_shuffle = !q.is_shuffle;
                                    },
                                    SvgIcon { path_html: ICON_SHUFFLE, size: 14 }
                                }
                                button {
                                    class: "transport-icon-btn",
                                    title: "Bài trước",
                                    onclick: handle_prev_pb,
                                    SvgIcon { path_html: ICON_SKIP_BACK, size: 16 }
                                }
                                button {
                                    class: "circle-play-btn",
                                    onclick: handle_toggle_pb,
                                    SvgIcon { path_html: if is_playing() { ICON_PAUSE } else { ICON_PLAY }, size: 16 }
                                }
                                button {
                                    class: "transport-icon-btn",
                                    title: "Bài tiếp",
                                    onclick: handle_next_pb,
                                    SvgIcon { path_html: ICON_SKIP_FORWARD, size: 16 }
                                }
                                button {
                                    class: "{rep_class}",
                                    title: "Lặp lại",
                                    onclick: move |_| {
                                        let mut q = queue.write();
                                        q.repeat_mode = q.repeat_mode.cycle();
                                    },
                                    SvgIcon { path_html: ICON_REPEAT, size: 14 }
                                    if is_rep_one {
                                        span { class: "repeat-one-badge", "1" }
                                    }
                                }
                                if is_compact_bar {
                                    span {
                                        class: "time-label",
                                        style: "margin-left:6px;min-width:auto;",
                                        "{format_duration(cur_pos)} / {format_duration(duration())}"
                                    }
                                }
                            }

                            if !is_compact_bar {
                                if cur_track.as_ref().map(|t| t.duration_secs == 0 && duration() <= 0.0).unwrap_or(false) {
                                    div {
                                        class: "seek-row",
                                        span { class: "time-label current", style: "color:var(--accent);", "{format_duration(cur_pos)}" }
                                        div { class: "range-layer", div { class: "range-track", div { class: "range-fill", style: "width:100%;" } } }
                                        span { class: "badge-pill badge-yt", "LIVE" }
                                    }
                                } else {
                                    div {
                                        class: "seek-row",
                                        span { class: "time-label current", "{format_duration(cur_pos)}" }
                                        div {
                                            class: "range-layer",
                                            div {
                                                class: "range-track",
                                                div { class: "range-fill", style: "width:{seek_pct}%;" }
                                            }
                                            div { class: "range-thumb", style: "left:{seek_pct}%;" }
                                            input {
                                                r#type: "range",
                                                class: "range-input-overlay",
                                                min: "0",
                                                max: "{cur_dur}",
                                                value: "{cur_pos}",
                                                oninput: handle_seek_full,
                                            }
                                        }
                                        span { class: "time-label", "{format_duration(duration())}" }
                                    }
                                }
                            }
                        }

                        div {
                            class: "player-right",
                            button {
                                class: if show_eq_modal() || sleep_timer_end_ms().is_some() || eq_preset() != "flat" || (playback_rate() - 1.0).abs() > 0.02 { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                                title: if vi { "Equalizer & Hiệu ứng âm thanh" } else { "Equalizer & Audio FX" },
                                onclick: move |_| show_eq_modal.set(!show_eq_modal()),
                                SvgIcon { path_html: ICON_SLIDERS, size: 15 }
                            }
                            button {
                                class: if show_lyrics_drawer() { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                                title: "Karaoke & Lời bài hát",
                                onclick: move |_| {
                                    let next = !show_lyrics_drawer();
                                    show_lyrics_drawer.set(next);
                                    if next {
                                        show_queue_drawer.set(false);
                                        if let Some(tr) = current_track() {
                                            is_loading_lyrics.set(true);
                                            let t_n = tr.title.clone();
                                            let a_n = tr.artist.clone();
                                            spawn(async move {
                                                match fetch_lyrics_native(&t_n, &a_n).await {
                                                    Ok(lines) => {
                                                        lyrics_status.set(String::new());
                                                        lyrics_lines.set(lines);
                                                    }
                                                    Err(e) => lyrics_status.set(e),
                                                }
                                                is_loading_lyrics.set(false);
                                            });
                                        } else {
                                            lyrics_status.set("Hãy phát một bài hát để xem lời đồng bộ.".to_string());
                                        }
                                    }
                                },
                                SvgIcon { path_html: ICON_MIC2, size: 15 }
                            }
                            button {
                                class: if show_queue_drawer() { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                                title: "Hàng đợi phát nhạc",
                                onclick: move |_| {
                                    let next = !show_queue_drawer();
                                    show_queue_drawer.set(next);
                                    if next {
                                        show_lyrics_drawer.set(false);
                                    }
                                },
                                SvgIcon { path_html: ICON_QUEUE, size: 15 }
                            }
                            button {
                                class: "ghost-icon-btn",
                                title: "Mini Player nổi (Always on Top)",
                                onclick: move |_| sw_mini_pb(WindowMode::Mini),
                                SvgIcon { path_html: ICON_PIN, size: 15 }
                            }
                            if let Some(ref tr) = cur_track {
                                if tr.source == TrackSource::YouTube {
                                    button {
                                        class: "{yt_pill_class}",
                                        title: if vi { "Nhấn để bật/tắt Video MV nổi" } else { "Click to toggle YouTube MV" },
                                        onclick: move |_| {
                                            let next = !show_mv_pip();
                                            show_mv_pip.set(next);
                                            let js = format!(
                                                "window.__spytifyPlayer && window.__spytifyPlayer.setMvVisible({next});"
                                            );
                                            let _ = document::eval(&js);
                                        },
                                        SvgIcon { path_html: if show_mv_pip() { ICON_TV } else { ICON_YOUTUBE }, size: 11 }
                                        span { "YT STREAM" }
                                    }
                                } else {
                                    span { class: "{source_badge_class(&tr.source)}", "{source_badge_label(&tr.source)}" }
                                }
                            }
                            button {
                                class: "ghost-icon-btn",
                                title: "Tắt / Mở tiếng",
                                onclick: handle_mute,
                                SvgIcon { path_html: if is_muted() { ICON_VOLUME_X } else { ICON_VOLUME }, size: 15 }
                            }
                            div {
                                class: "range-layer",
                                style: "max-width:86px;",
                                div {
                                    class: "range-track",
                                    div { class: "range-fill", style: "width:{vol_pct}%;" }
                                }
                                div { class: "range-thumb", style: "left:{vol_pct}%;" }
                                input {
                                    r#type: "range",
                                    class: "range-input-overlay",
                                    min: "0",
                                    max: "100",
                                    value: "{vol_pct}",
                                    oninput: move |e| {
                                        if let Ok(v) = e.value().parse::<f32>() {
                                            apply_volume(v / 100.0);
                                        }
                                    }
                                }
                            }
                            button {
                                class: "minimize-bar-btn",
                                title: if vi { "Thu gọn thanh phát nhạc" } else { "Minimize Player Bar" },
                                onclick: move |_| is_player_minimized.set(true),
                                SvgIcon { path_html: ICON_CHEVRON_DOWN, size: 15 }
                            }
                        }
                    }
                }
                }
            }

            // AddToAlbumModal
            if let Some(tr_add) = album_modal_track() {
                {
                    let svc_a1 = svc.clone();
                    let svc_a2 = svc.clone();
                    let cur_albs = albums();
                    rsx! {
                        div {
                            class: "eq-modal-backdrop",
                            onclick: move |_| album_modal_track.set(None),
                            div {
                                class: "eq-modal modal-card-sm",
                                onclick: move |e| e.stop_propagation(),
                                div {
                                    style: "display:flex;align-items:center;justify-content:space-between;",
                                    div {
                                        style: "display:flex;align-items:center;gap:8px;min-width:0;",
                                        span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_FOLDER_PLUS, size: 16 } }
                                        div {
                                            class: "track-meta",
                                            div { style: "font-weight:700;font-size:14px;", {if vi { "Thêm vào Album" } else { "Add to Album" }} }
                                            div { style: "font-size:11px;color:var(--text-muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{tr_add.title}" }
                                        }
                                    }
                                    button {
                                        class: "ghost-icon-btn",
                                        onclick: move |_| album_modal_track.set(None),
                                        SvgIcon { path_html: ICON_CLOSE, size: 15 }
                                    }
                                }
                                div {
                                    style: "display:flex;flex-direction:column;gap:8px;max-height:240px;overflow-y:auto;",
                                    if cur_albs.is_empty() {
                                        p { style: "font-size:12px;color:var(--text-muted);", {if vi { "Chưa có Album nào, hãy tạo Album mới bên dưới." } else { "No albums yet. Create one below." }} }
                                    }
                                    for alb in cur_albs.iter() {
                                        {
                                            let aid = alb.id.clone();
                                            let already = alb.tracks.iter().any(|t| t.id == tr_add.id);
                                            let tr_c = tr_add.clone();
                                            let s_add = svc_a1.clone();
                                            let alb_title_msg = alb.title.clone();
                                            rsx! {
                                                button {
                                                    key: "pick_{alb.id}",
                                                    class: "modal-list-row",
                                                    onclick: move |_| {
                                                        let mut w = albums.write();
                                                        if let Some(target) = w.iter_mut().find(|a| a.id == aid) {
                                                            if !target.tracks.iter().any(|t| t.id == tr_c.id) {
                                                                target.tracks.push(tr_c.clone());
                                                            }
                                                        }
                                                        persist_albums(&s_add.db, &s_add.user_id, &w);
                                                        status_note.set(format!("Đã thêm \"{}\" vào Album \"{}\".", tr_c.title, alb_title_msg));
                                                        album_modal_track.set(None);
                                                    },
                                                    div {
                                                        style: "display:flex;align-items:center;gap:10px;",
                                                        SvgIcon { path_html: ICON_LAYERS, size: 15 }
                                                        span { style: "font-weight:600;font-size:12.5px;", "{alb.title}" }
                                                        span { style: "font-size:11px;color:var(--text-muted);", "({alb.tracks.len()})" }
                                                    }
                                                    if already {
                                                        span { style: "color:var(--emerald);display:flex;", SvgIcon { path_html: ICON_CHECK, size: 14 } }
                                                    } else {
                                                        span { style: "color:var(--text-muted);display:flex;", SvgIcon { path_html: ICON_PLUS, size: 14 } }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                div {
                                    style: "display:flex;gap:8px;padding-top:8px;border-top:1px solid var(--border-subtle);",
                                    input {
                                        class: "plain-input",
                                        placeholder: if vi { "Hoặc tạo Album mới & thêm ngay..." } else { "Or create new album..." },
                                        value: "{album_modal_new_name()}",
                                        oninput: move |e| album_modal_new_name.set(e.value()),
                                    }
                                    button {
                                        class: "btn-primary-cta",
                                        style: "padding:7px 13px;font-size:12px;",
                                        onclick: {
                                            let tr_new = tr_add.clone();
                                            move |_| {
                                                let name = album_modal_new_name().trim().to_string();
                                                if name.is_empty() { return; }
                                                album_modal_new_name.set(String::new());
                                                let new_alb = FerrumAlbum {
                                                    id: format!("alb_{}", &Uuid::new_v4().simple().to_string()[..8]),
                                                    title: name.clone(),
                                                    tracks: vec![tr_new.clone()],
                                                };
                                                let mut w = albums.write();
                                                w.insert(0, new_alb);
                                                persist_albums(&svc_a2.db, &svc_a2.user_id, &w);
                                                status_note.set(format!("Đã tạo Album \"{name}\" và thêm bài hát."));
                                                album_modal_track.set(None);
                                            }
                                        },
                                        SvgIcon { path_html: ICON_PLUS, size: 13 }
                                        span { {if vi { "Tạo" } else { "Create" }} }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ArtistMixModal
            if let Some((art_name, art_av)) = artist_mix_modal() {
                {
                    let mix_list = artist_mix_tracks();
                    rsx! {
                        div {
                            class: "eq-modal-backdrop",
                            onclick: move |_| artist_mix_modal.set(None),
                            div {
                                class: "eq-modal modal-card-lg",
                                onclick: move |e| e.stop_propagation(),
                                div {
                                    style: "display:flex;align-items:center;justify-content:space-between;gap:12px;",
                                    div {
                                        style: "display:flex;align-items:center;gap:12px;",
                                        div {
                                            class: "player-art",
                                            style: "width:48px;height:48px;border-radius:12px;",
                                            if !art_av.is_empty() {
                                                img { src: "{art_av}" }
                                            } else {
                                                SvgIcon { path_html: ICON_MIC2, size: 18 }
                                            }
                                        }
                                        div {
                                            div { style: "font-size:11px;color:var(--accent);font-weight:700;", "ARTIST MIX" }
                                            h3 { style: "font-size:17px;font-weight:800;", "{art_name}" }
                                        }
                                    }
                                    div {
                                        style: "display:flex;align-items:center;gap:8px;",
                                        if !mix_list.is_empty() {
                                            button {
                                                class: "btn-primary-cta",
                                                style: "padding:7px 14px;font-size:12px;",
                                                onclick: {
                                                    let mut p = play_track_now.clone();
                                                    let ml = mix_list.clone();
                                                    move |_| {
                                                        if let Some(tr) = queue.write().set_queue_and_play(ml.clone(), 0) {
                                                            p(tr);
                                                        }
                                                    }
                                                },
                                                SvgIcon { path_html: ICON_PLAY, size: 13 }
                                                span { {if vi { "Phát Mix" } else { "Play Mix" }} }
                                            }
                                        }
                                        button {
                                            class: "ghost-icon-btn",
                                            onclick: move |_| artist_mix_modal.set(None),
                                            SvgIcon { path_html: ICON_CLOSE, size: 15 }
                                        }
                                    }
                                }
                                div {
                                    style: "overflow-y:auto;flex:1;",
                                    if is_loading_artist_mix() {
                                        p { style: "color:var(--text-muted);padding:16px;", "Đang tổng hợp Artist Mix..." }
                                    } else if mix_list.is_empty() {
                                        p { style: "color:var(--text-muted);padding:16px;", "Không tìm thấy bài hát cho nghệ sĩ này." }
                                    } else {
                                        {render_track_table(&mix_list, &cur_track, is_playing(), false, true, None, vi, &favorite_ids(), queue, play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone())}
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // WhatsNewModal
            if show_whats_new() {
                div {
                    class: "eq-modal-backdrop",
                    onclick: move |_| show_whats_new.set(false),
                    div {
                        class: "eq-modal modal-card-lg",
                        onclick: move |e| e.stop_propagation(),
                        div {
                            style: "display:flex;align-items:center;justify-content:space-between;",
                            div {
                                style: "display:flex;align-items:center;gap:10px;",
                                span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_SPARKLES, size: 18 } }
                                div {
                                    span { class: "badge-pill badge-crimson", "v0.2-ferrum" }
                                    h3 { style: "font-size:17px;font-weight:800;margin-top:4px;", {if vi { "Có gì mới trong Spytify Ferrum?" } else { "What's New in Spytify Ferrum" }} }
                                }
                            }
                            button {
                                class: "ghost-icon-btn",
                                onclick: move |_| show_whats_new.set(false),
                                SvgIcon { path_html: ICON_CLOSE, size: 15 }
                            }
                        }
                        div {
                            class: "whatsnew-item",
                            div { style: "font-weight:700;font-size:13px;", "Equalizer 5 băng tần, Audio FX & Visualizer" }
                            p { style: "font-size:12px;color:var(--text-secondary);", "Chỉnh bass/treble bằng BiquadFilterNode, tốc độ Slowed/Nightcore và dải sóng Visualizer ngay trên PlayerBar." }
                        }
                        div {
                            class: "whatsnew-item",
                            div { style: "font-weight:700;font-size:13px;", "YouTube MV PiP 4 góc & Fullscreen Karaoke Studio" }
                            p { style: "font-size:12px;color:var(--text-secondary);", "Ghim cửa sổ YouTube MV vào 4 góc màn hình (↖ ↗ ↙ ↘) và hát Karaoke toàn màn hình kèm chỉnh độ trễ lời (-0.5s / +0.5s)." }
                        }
                        div {
                            class: "whatsnew-item",
                            div { style: "font-weight:700;font-size:13px;", "Album CRUD, Artist Mix & Hàng đợi thông minh" }
                            p { style: "font-size:12px;color:var(--text-secondary);", "Thêm bài hát vào Album tùy chọn, đổi tên/xóa Album, xem Artist Mix và quản lý xóa/trộn từng bài trong hàng đợi." }
                        }
                        div {
                            class: "whatsnew-item",
                            div { style: "font-weight:700;font-size:13px;", "Spy Jam Realtime + LiveKit Voice + Dioxus Rust Shell" }
                            p { style: "font-size:12px;color:var(--text-secondary);", "Kiến trúc Wrapper + State Sync nhẹ RAM, tiến trình Windows hiển thị chuẩn logo & tên Spytify." }
                        }
                    }
                }
            }

            // CreateAlbumModal
            if show_create_album_modal() {
                {
                    let svc_create_alb = svc.clone();
                    rsx! {
                        div {
                            class: "eq-modal-backdrop",
                            onclick: move |_| show_create_album_modal.set(false),
                            div {
                                class: "eq-modal modal-card-sm",
                                onclick: move |e| e.stop_propagation(),
                                div {
                                    style: "display:flex;align-items:center;justify-content:space-between;",
                                    div {
                                        style: "display:flex;align-items:center;gap:10px;",
                                        span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_FOLDER_PLUS, size: 18 } }
                                        h3 { style: "font-size:15px;font-weight:700;", {if vi { "Tạo Album mới" } else { "Create New Album" }} }
                                    }
                                    button {
                                        class: "ghost-icon-btn",
                                        onclick: move |_| show_create_album_modal.set(false),
                                        SvgIcon { path_html: ICON_CLOSE, size: 15 }
                                    }
                                }
                                input {
                                    class: "plain-input",
                                    placeholder: if vi { "Nhập tên Album..." } else { "Enter album name..." },
                                    value: "{new_album_title()}",
                                    oninput: move |e| new_album_title.set(e.value()),
                                }
                                div {
                                    style: "display:flex;justify-content:flex-end;gap:8px;",
                                    button {
                                        class: "btn-secondary-pill",
                                        onclick: move |_| show_create_album_modal.set(false),
                                        {if vi { "Hủy" } else { "Cancel" }}
                                    }
                                    button {
                                        class: "btn-primary-cta",
                                        style: "padding:8px 16px;font-size:12px;",
                                        onclick: move |_| {
                                            let t = new_album_title().trim().to_string();
                                            if t.is_empty() { return; }
                                            new_album_title.set(String::new());
                                            let alb = FerrumAlbum {
                                                id: format!("alb_{}", &Uuid::new_v4().simple().to_string()[..8]),
                                                title: t,
                                                tracks: Vec::new(),
                                            };
                                            let aid = alb.id.clone();
                                            let mut w = albums.write();
                                            w.insert(0, alb);
                                            selected_album_id.set(Some(aid));
                                            persist_albums(&svc_create_alb.db, &svc_create_alb.user_id, &w);
                                            show_create_album_modal.set(false);
                                        },
                                        SvgIcon { path_html: ICON_PLUS, size: 14 }
                                        span { {if vi { "Tạo Album" } else { "Create Album" }} }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

fn sidebar_btn(
    view: AppView,
    label: &str,
    icon_svg: &'static str,
    badge: Option<(String, &'static str)>,
    active: bool,
    collapsed: bool,
    mut on_nav: impl FnMut(AppView) + 'static,
) -> Element {
    let icon_style = if active {
        "color:var(--accent);display:flex;"
    } else {
        "color:#777788;display:flex;"
    };
    rsx! {
        button {
            class: if active { "nav-item active" } else { "nav-item" },
            title: "{label}",
            onclick: move |_| on_nav(view),
            div {
                class: "nav-item-left",
                span {
                    style: "{icon_style}",
                    SvgIcon { path_html: icon_svg, size: 15 }
                }
                if !collapsed {
                    span { class: "nav-item-label", "{label}" }
                }
            }
            if !collapsed {
                if let Some((b_text, b_class)) = badge {
                    span { class: "{b_class}", "{b_text}" }
                }
            }
        }
    }
}

fn render_track_toolbar(
    mut table_filter: Signal<String>,
    mut table_sort: Signal<TrackSortMode>,
    total_count: usize,
    vi: bool,
) -> Element {
    let sort_lbl = table_sort().label(vi);
    rsx! {
        div {
            class: "track-toolbar",
            input {
                class: "plain-input",
                style: "max-width:260px;height:32px;",
                placeholder: if vi { "Lọc nhanh theo tên bài hoặc nghệ sĩ..." } else { "Filter by title or artist..." },
                value: "{table_filter()}",
                oninput: move |e| table_filter.set(e.value()),
            }
            div {
                style: "display:flex;align-items:center;gap:8px;",
                span { style: "font-size:11px;color:var(--text-muted);font-family:ui-monospace,Consolas,monospace;", "{total_count} bài" }
                button {
                    class: "btn-secondary-pill",
                    style: "padding:5px 11px;font-size:11px;",
                    onclick: move |_| table_sort.set(table_sort().cycle()),
                    SvgIcon { path_html: ICON_ARROW_UP_DOWN, size: 13 }
                    span { "{sort_lbl}" }
                }
            }
        }
    }
}

fn render_track_table(
    tracks: &[Track],
    cur_track: &Option<Track>,
    is_playing_now: bool,
    show_header: bool,
    compact: bool,
    table_sort: Option<Signal<TrackSortMode>>,
    vi: bool,
    fav_ids: &HashSet<String>,
    mut queue: Signal<QueueNavigator>,
    on_play: impl FnMut(Track) + Clone + 'static,
    on_fav: impl FnMut(Track) + Clone + 'static,
    on_album: impl FnMut(Track) + Clone + 'static,
) -> Element {
    let list_vec = tracks.to_vec();
    let tbl_class = if compact { "track-table compact" } else { "track-table" };
    rsx! {
        div {
            class: "{tbl_class}",
            if show_header && !compact {
                div {
                    class: "track-table-head",
                    button {
                        class: "track-head-btn",
                        style: "justify-content:center;",
                        onclick: move |_| {
                            if let Some(mut s) = table_sort {
                                s.set(TrackSortMode::Default);
                            }
                        },
                        "#"
                    }
                    button {
                        class: "track-head-btn",
                        onclick: move |_| {
                            if let Some(mut s) = table_sort {
                                s.set(TrackSortMode::TitleAsc);
                            }
                        },
                        {if vi { "TIÊU ĐỀ" } else { "TITLE" }}
                    }
                    button {
                        class: "track-head-btn",
                        onclick: move |_| {
                            if let Some(mut s) = table_sort {
                                s.set(TrackSortMode::ArtistAsc);
                            }
                        },
                        {if vi { "NGHỆ SĨ / ALBUM" } else { "ARTIST / ALBUM" }}
                    }
                    span { style: "text-align:center;", {if vi { "NGUỒN" } else { "SOURCE" }} }
                    button {
                        class: "track-head-btn",
                        style: "justify-content:flex-end;padding-right:6px;",
                        onclick: move |_| {
                            if let Some(mut s) = table_sort {
                                s.set(TrackSortMode::DurationDesc);
                            }
                        },
                        SvgIcon { path_html: ICON_CLOCK, size: 13 }
                    }
                }
            }
            for (idx, tr) in tracks.iter().take(60).enumerate() {
                {
                    let is_active = cur_track.as_ref().map(|c| c.id == tr.id).unwrap_or(false);
                    let is_fav = fav_ids.contains(&tr.id);
                    let list_click = list_vec.clone();
                    let tr_fav = tr.clone();
                    let tr_alb = tr.clone();
                    let mut play_fn = on_play.clone();
                    let mut fav_fn = on_fav.clone();
                    let mut alb_fn = on_album.clone();
                    rsx! {
                        div {
                            key: "{tr.id}_{idx}",
                            class: if is_active { "track-grid-row active" } else { "track-grid-row" },
                            onclick: move |_| {
                                if let Some(picked) = queue.write().set_queue_and_play(list_click.clone(), idx) {
                                    play_fn(picked);
                                }
                            },
                            div {
                                style: "display:flex;align-items:center;justify-content:center;",
                                if is_active && is_playing_now {
                                    div { class: "eq-bars", span {} span {} span {} }
                                } else {
                                    span { class: "track-idx", "{idx + 1}" }
                                }
                            }
                            div {
                                class: "track-col-title",
                                div {
                                    class: "track-cover",
                                    if let Some(ref cov) = tr.cover_art {
                                        img { src: "{cov}" }
                                    } else {
                                        span { style: "color:var(--text-muted);", SvgIcon { path_html: ICON_MUSIC, size: 15 } }
                                    }
                                }
                                div {
                                    class: "track-meta",
                                    div { class: "track-title", "{tr.title}" }
                                    if compact {
                                        div { class: "track-artist", "{tr.artist}" }
                                    }
                                }
                            }
                            if !compact {
                                div {
                                    class: "track-col-artist",
                                    div { style: "font-size:12px;color:#d4d4d8;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{tr.artist}" }
                                    div { style: "font-size:10px;color:var(--text-muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{tr.album}" }
                                }
                                div {
                                    class: "track-col-source",
                                    span { class: "{source_badge_class(&tr.source)}", "{source_badge_label(&tr.source)}" }
                                }
                            }
                            div {
                                class: "track-col-actions",
                                button {
                                    class: "ghost-icon-btn",
                                    style: "width:26px;height:26px;",
                                    title: "Thêm vào Album",
                                    onclick: move |e| {
                                        e.stop_propagation();
                                        alb_fn(tr_alb.clone());
                                    },
                                    SvgIcon { path_html: ICON_PLUS, size: 13 }
                                }
                                button {
                                    class: if is_fav { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                                    style: "width:26px;height:26px;",
                                    onclick: move |e| {
                                        e.stop_propagation();
                                        fav_fn(tr_fav.clone());
                                    },
                                    SvgIcon { path_html: if is_fav { ICON_HEART_FILLED } else { ICON_HEART }, size: 14 }
                                }
                                span { class: "track-dur", "{format_duration(tr.duration_secs as f64)}" }
                            }
                        }
                    }
                }
            }
        }
    }
}

fn send_spyjam_msg(
    svc: &AppServices,
    server_opt: Option<String>,
    channel_opt: Option<String>,
    mut draft: Signal<String>,
    mut messages: Signal<Vec<SpyJamMessage>>,
    mut notice: Signal<String>,
    on_bot_play: &mut (impl FnMut(Track) + Clone + 'static),
) {
    let text_body = draft().trim().to_string();
    let (Some(srv_id), Some(ch_id)) = (server_opt, channel_opt) else {
        return;
    };
    if text_body.is_empty() {
        return;
    }
    draft.set(String::new());

    let bot_query = text_body
        .strip_prefix("/play ")
        .or_else(|| text_body.strip_prefix("!play "))
        .map(|q| q.trim().to_string())
        .filter(|q| !q.is_empty());

    let msg = SpyJamMessage {
        id: format!("msg_{}", &Uuid::new_v4().simple().to_string()[..12]),
        server_id: srv_id.clone(),
        channel_id: ch_id.clone(),
        sender_id: svc.user_id.clone(),
        sender_username: svc.username.clone(),
        sender_display_name: svc.display_name.clone(),
        content: text_body,
        created_at: String::new(),
    };
    messages.write().push(msg.clone());
    if let Some(ref db) = svc.db {
        if let Ok(j) = serde_json::to_string(&msg) {
            let _ = db.save_server_chat_message(
                &msg.id,
                &msg.server_id,
                &msg.channel_id,
                now_millis() as i64,
                &j,
                500,
            );
        }
    }
    if let Some(ref rt) = svc.rt_handle {
        rt.send_chat_broadcast(msg.clone());
    }
    if svc.cloud_cfg.is_supabase_ready() {
        let cfg = svc.cloud_cfg.clone();
        spawn(async move {
            if let Err(err) = post_channel_message(cfg, msg).await {
                notice.set(err);
            }
        });
    }

    if let Some(q) = bot_query {
        notice.set(format!("Rust Bot đang tìm \"{q}\"..."));
        let svc_bot = svc.clone();
        let mut play_fn = on_bot_play.clone();
        spawn(async move {
            match ferrum::bot_engine::resolve_play_query(&q).await {
                Ok(resolved) => {
                    let track = Track {
                        id: format!("yt_{}", resolved.video_id),
                        title: resolved.title.clone(),
                        artist: resolved.artist.clone(),
                        album: "Spy Jam Bot".to_string(),
                        duration_secs: resolved.duration_secs.unwrap_or(0),
                        path_or_url: resolved.video_id,
                        cover_art: resolved.thumbnail,
                        source: TrackSource::YouTube,
                        file_size_bytes: None,
                    };
                    let note = format!("🎵 Music Bot đang phát: {} — {}", track.title, track.artist);
                    notice.set(note.clone());
                    let bot_msg = SpyJamMessage {
                        id: format!("bot_{}", &Uuid::new_v4().simple().to_string()[..10]),
                        server_id: srv_id,
                        channel_id: ch_id,
                        sender_id: "usr_music_bot".to_string(),
                        sender_username: "ferrum_bot".to_string(),
                        sender_display_name: "Ferrum Music Bot".to_string(),
                        content: note,
                        created_at: String::new(),
                    };
                    messages.write().push(bot_msg.clone());
                    if let Some(ref rt) = svc_bot.rt_handle {
                        rt.send_chat_broadcast(bot_msg);
                    }
                    play_fn(track);
                }
                Err(err) => {
                    notice.set(format!("Bot /play lỗi: {err}"));
                }
            }
        });
    }
}
